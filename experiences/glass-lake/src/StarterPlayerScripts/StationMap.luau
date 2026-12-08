--!strict
-- Top-down map of the area around a relic station, to look over the carving there: drag or use WASD to pan,
-- scroll or pinch to zoom. Panning stops before the station would leave the picture. While the map is open
-- the skater is held in place, the film camera and the skater's controls pause, and the aurora and mountain
-- ring are hidden, since they're built to be seen from the ice. A glow filter lights up everyone's trails or
-- just the skater's own, since marks carved to be seen from the ice are hard to make out from this high

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Stations = require(ReplicatedStorage:WaitForChild("Stations"))
local Glass = require(script.Parent:WaitForChild("Glass"))
local CarveRenderer = require(script.Parent:WaitForChild("CarveRenderer"))

-- Camera heights in studs. Zoomed all the way out and panned to the edge, the view still ends well inside the
-- thousand or so studs of carving loaded around the skater, who stays at the station
local MIN_HEIGHT, MAX_HEIGHT = 80, 480
local START_HEIGHT = 320
local FIELD_OF_VIEW = 50
-- Fraction of the picture kept between the station's edge and the edge of the view
local STATION_MARGIN = 0.1
-- Height multiplier per wheel notch
local ZOOM_STEP = 0.85
-- Screen heights per second while a pan key is held
local KEY_PAN_SPEED = 0.8
local EASE_RATE = 10
local HIDDEN = { "Aurora", "Landscape", "Stars" }
local MARGIN = 24
local GLOW_NAMES = { "Off", "Mine", "All" }
local GLOW_MODES: { CarveRenderer.Highlight } = { "none", "mine", "everyone" }
local GLOW_WIDTH = 168

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local StationMap = {}

local open = false
local anchor = Vector3.zero
local center, goal = Vector3.zero, Vector3.zero
local height, goalHeight = START_HEIGHT, START_HEIGHT
local forward, right = Vector3.new(0, 0, -1), Vector3.new(1, 0, 0)
local dragging: InputObject? = nil
local lastDrag = Vector3.zero
local pinchStart = START_HEIGHT
local hiddenBeams: { Beam } = {}
local pausedDepthOfField: DepthOfFieldEffect? = nil
-- Anchored on this client, which owns the character's physics, so no movement script can carry it off
local heldRoot: BasePart? = nil
-- Kept between visits
local glowChoice = 3

-- Overlay along the bottom, clear of the player list and chat: the station's name, a hint, and a Done button
-- with the glow filter above it
local gui = Instance.new("ScreenGui")
gui.Name = "StationMapGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 5
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local picture = Instance.new("Frame")
picture.BackgroundTransparency = 1
picture.Parent = gui
local function applyLetterbox()
	local inset = (player:GetAttribute("LetterboxInset") :: number?) or 0
	picture.Position = UDim2.fromOffset(0, inset)
	picture.Size = UDim2.new(1, 0, 1, -2 * inset)
end
applyLetterbox()
player:GetAttributeChangedSignal("LetterboxInset"):Connect(applyLetterbox)

-- Captions sit straight on the map with no glass behind them, so they get a stronger outline
local OUTLINED = 0.5

local caption = Glass.text(picture, "OVERHEAD VIEW", 11, Glass.SOFT, Enum.Font.GothamBold)
caption.AnchorPoint = Vector2.new(0, 1)
caption.Position = UDim2.new(0, MARGIN, 1, -(MARGIN + 22))
caption.Size = UDim2.new(0.3, 0, 0, 14)
caption.TextStrokeTransparency = OUTLINED
local title = Glass.text(picture, "", 18, Glass.WHITE, Enum.Font.GothamBold)
title.AnchorPoint = Vector2.new(0, 1)
title.Position = UDim2.new(0, MARGIN, 1, -MARGIN)
title.Size = UDim2.new(0.3, 0, 0, 22)
title.TextStrokeTransparency = OUTLINED

local hint = Glass.text(picture, "", 12, Glass.SOFT, Enum.Font.GothamMedium)
hint.AnchorPoint = Vector2.new(0.5, 1)
hint.Position = UDim2.new(0.5, 0, 1, -(MARGIN + 7))
hint.Size = UDim2.new(0.4, 0, 0, 16)
hint.TextXAlignment = Enum.TextXAlignment.Center
hint.TextStrokeTransparency = OUTLINED

local done = Glass.button(picture, "Done", 96)
done.AnchorPoint = Vector2.new(1, 1)
done.Position = UDim2.new(1, -MARGIN, 1, -MARGIN)

local glow, chooseGlow = Glass.segmented(picture, GLOW_NAMES, function(i)
	glowChoice = i
	CarveRenderer.setHighlight(GLOW_MODES[i])
end)
glow.Name = "TrailGlow"
glow.AnchorPoint = Vector2.new(1, 1)
glow.Position = UDim2.new(1, -MARGIN, 1, -(MARGIN + 30 + 12))
glow.Size = UDim2.fromOffset(GLOW_WIDTH, 28)
chooseGlow(glowChoice)
local glowCaption = Glass.text(picture, "TRAIL GLOW", 11, Glass.SOFT, Enum.Font.GothamBold)
glowCaption.AnchorPoint = Vector2.new(1, 1)
glowCaption.Position = UDim2.new(1, -MARGIN, 1, -(MARGIN + 30 + 12 + 28 + 6))
glowCaption.Size = UDim2.fromOffset(GLOW_WIDTH, 14)
glowCaption.TextXAlignment = Enum.TextXAlignment.Right
glowCaption.TextStrokeTransparency = OUTLINED

local function controls(): any?
	local scripts = player:FindFirstChild("PlayerScripts")
	local module = scripts and scripts:FindFirstChild("PlayerModule")
	if not module then
		return nil
	end
	local ok, result = pcall(function()
		return (require(module :: ModuleScript) :: any):GetControls()
	end)
	return if ok then result else nil
end

-- Half the ground the picture shows at a camera height, across and along the screen; the film camera's
-- letterbox bars cover part of the view
local function visibleHalfExtents(atHeight: number): (number, number)
	local viewport = camera.ViewportSize
	local inset = (player:GetAttribute("LetterboxInset") :: number?) or 0
	local along = atHeight * math.tan(math.rad(FIELD_OF_VIEW / 2))
	return along * viewport.X / viewport.Y, along * (1 - 2 * inset / viewport.Y)
end

-- Keeps the whole station in the picture at the zoom the camera is heading for
local function clampGoal()
	local across, along = visibleHalfExtents(goalHeight)
	local limitAcross = math.max(0, across * (1 - STATION_MARGIN) - Stations.RADIUS)
	local limitAlong = math.max(0, along * (1 - STATION_MARGIN) - Stations.RADIUS)
	local offset = goal - anchor
	local x = math.clamp(offset:Dot(right), -limitAcross, limitAcross)
	local y = math.clamp(offset:Dot(forward), -limitAlong, limitAlong)
	goal = anchor + right * x + forward * y
end

local function held(...: Enum.KeyCode): number
	for _, key in { ... } do
		if UserInputService:IsKeyDown(key) then
			return 1
		end
	end
	return 0
end

local function step(dt: number)
	if not UserInputService:GetFocusedTextBox() then
		local across = held(Enum.KeyCode.D, Enum.KeyCode.Right) - held(Enum.KeyCode.A, Enum.KeyCode.Left)
		local along = held(Enum.KeyCode.W, Enum.KeyCode.Up) - held(Enum.KeyCode.S, Enum.KeyCode.Down)
		local viewHeight = 2 * height * math.tan(math.rad(FIELD_OF_VIEW / 2))
		goal += (right * across + forward * along) * KEY_PAN_SPEED * viewHeight * dt
	end
	clampGoal()
	local ease = 1 - math.exp(-EASE_RATE * dt)
	center = center:Lerp(goal, ease)
	height += (goalHeight - height) * ease
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = FIELD_OF_VIEW
	-- Straight down, with the top of the screen toward where the skater's camera was facing
	camera.CFrame = CFrame.lookAt(center + Vector3.new(0, height, 0), center, forward)
	camera.Focus = CFrame.new(center)
end

function StationMap.isOpen(): boolean
	return open
end

function StationMap.open(station: Stations.Station)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if open or not root then
		return
	end
	open = true
	player:SetAttribute("MapView", true)

	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	forward = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	right = forward:Cross(Vector3.yAxis)
	anchor = root.Position + Stations.offset(root.Position, station)
	anchor = Vector3.new(anchor.X, station.position.Y, anchor.Z)
	center, goal = anchor, anchor
	height, goalHeight = START_HEIGHT, START_HEIGHT

	for _, name in HIDDEN do
		local holder = workspace:FindFirstChild(name)
		if holder then
			for _, descendant in holder:GetDescendants() do
				if descendant:IsA("Beam") and descendant.Enabled then
					descendant.Enabled = false
					table.insert(hiddenBeams, descendant)
				end
			end
		end
	end
	local depthOfField = camera:FindFirstChildOfClass("DepthOfFieldEffect")
	if depthOfField and depthOfField.Enabled then
		depthOfField.Enabled = false
		pausedDepthOfField = depthOfField
	end
	local playerControls = controls()
	if playerControls then
		playerControls:Disable()
	end
	if not root.Anchored then
		root.AssemblyLinearVelocity = Vector3.zero
		root.Anchored = true
		heldRoot = root
	end

	title.Text = station.name
	hint.Text = if UserInputService.TouchEnabled and not UserInputService.MouseEnabled
		then "Drag to pan  ·  Pinch to zoom"
		else "Drag or WASD to pan  ·  Scroll to zoom"
	CarveRenderer.setHighlight(GLOW_MODES[glowChoice])
	gui.Enabled = true
	RunService:BindToRenderStep("StationMap", Enum.RenderPriority.Camera.Value + 2, step)
end

function StationMap.close()
	if not open then
		return
	end
	open = false
	dragging = nil
	RunService:UnbindFromRenderStep("StationMap")
	for _, beam in hiddenBeams do
		beam.Enabled = true
	end
	table.clear(hiddenBeams)
	if pausedDepthOfField then
		pausedDepthOfField.Enabled = true
		pausedDepthOfField = nil
	end
	local playerControls = controls()
	if playerControls then
		playerControls:Enable()
	end
	if heldRoot then
		if heldRoot.Parent then
			heldRoot.Anchored = false
		end
		heldRoot = nil
	end
	CarveRenderer.setHighlight("none")
	gui.Enabled = false
	player:SetAttribute("MapView", nil)
end

done.Activated:Connect(StationMap.close)
player.CharacterRemoving:Connect(StationMap.close)

UserInputService.InputBegan:Connect(function(input, processed)
	if not open or processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = input
		lastDrag = input.Position
	end
end)

UserInputService.InputChanged:Connect(function(input, processed)
	if not open then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseWheel then
		if not processed then
			goalHeight = math.clamp(goalHeight * ZOOM_STEP ^ input.Position.Z, MIN_HEIGHT, MAX_HEIGHT)
			clampGoal()
		end
		return
	end
	local drag = dragging
	if not drag then
		return
	end
	local follows = input == drag
		or (
			drag.UserInputType == Enum.UserInputType.MouseButton1
			and input.UserInputType == Enum.UserInputType.MouseMovement
		)
	if not follows then
		return
	end
	local delta = input.Position - lastDrag
	lastDrag = input.Position
	-- The ground under the pointer stays under it
	local perPixel = 2 * height * math.tan(math.rad(FIELD_OF_VIEW / 2)) / camera.ViewportSize.Y
	goal += (-right * delta.X + forward * delta.Y) * perPixel
	clampGoal()
	center = goal
end)

UserInputService.InputEnded:Connect(function(input)
	local drag = dragging
	if drag and (input == drag or input.UserInputType == drag.UserInputType) then
		dragging = nil
	end
end)

UserInputService.TouchPinch:Connect(function(_, scale, _, state, processed)
	if not open or processed then
		return
	end
	if state == Enum.UserInputState.Begin then
		pinchStart = goalHeight
	end
	goalHeight = math.clamp(pinchStart / math.max(scale, 0.05), MIN_HEIGHT, MAX_HEIGHT)
	clampGoal()
end)

return StationMap
