--!strict
-- The showcase scenes (src/server/Showcase): key 7 goes to the painted strip, 8 to the baked-light cave, 9
-- back to StarterTown, and 0 steps every sprite through the cave's three lights: an unlit billboard (the cast's
-- AnimatedImage as it is), baked light (BakedLight's painted firelight, AnimatedImage still) and lit quads
-- (SpriteView.setLit). Away from a BakedFire the first two look the same. The tour panel (src/client/Tour)
-- offers the same on any screen.
-- An area with the attribute `AxisZ` (a number) holds the character on that depth: it walks left and right only, as a
-- 2D side view does, with the 3D engine's floor and collisions under it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.GameShared
local CameraFrame = require(Shared.CameraFrame)
local SharedConstants = require(Shared.Constants)
local BakedLight = require(script.Parent.BakedLight)
local SpriteView = require(script.Parent.SpriteView)
local TextureResidency = require(script.Parent.TextureResidency)
local TextureResidencyConstants = require(script.Parent.TextureResidency.Constants)
local UiKit = require(script.Parent.Battle.UiKit)
local Constants = require(script.Constants)

local MODES = Constants.MODES
local SCOPES = TextureResidencyConstants.SCOPES
-- The character is moved back onto its area's depth once it stands farther than this from it.
local AXIS_TOLERANCE_STUDS = 1e-3

local Showcase = {}
local started = false

Showcase.mode = Constants.DEFAULT_MODE
local caption: TextLabel? = nil
local shownAt = 0

local function say(text: string)
	if not caption then
		local gui = Instance.new("ScreenGui")
		gui.Name = "ShowcaseCaption"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = Constants.CAPTION_DISPLAY_ORDER
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		caption = UiKit.text(gui, "", 34, UiKit.STRONG, nil, {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 0.92),
			Size = UDim2.new(0.6, 0, 0, 44),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextStrokeTransparency = Constants.CAPTION_STROKE_TRANSPARENCY,
		})
	end
	local label = caption :: TextLabel
	label.Text = text
	label.TextTransparency = 0
	label.TextStrokeTransparency = Constants.CAPTION_STROKE_TRANSPARENCY
	shownAt = os.clock()
	local at = shownAt
	task.delay(Constants.CAPTION_SECONDS, function()
		if shownAt == at then
			label.TextTransparency = 1
			label.TextStrokeTransparency = 1
		end
	end)
end

local warming = false

-- Holds every drawn sprite's lit textures under a black cover until they are ready (TextureResidency), then shows the
-- sprites as lit quads and lifts the cover; the caption gives how many are held and the time the cover stood.
local function warmed()
	warming = true
	local gui = Instance.new("ScreenGui")
	gui.Name = "ShowcaseWarmCover"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = Constants.COVER_DISPLAY_ORDER
	local black = Instance.new("Frame")
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BackgroundTransparency = 0
	black.BorderSizePixel = 0
	black.Parent = gui
	local text = UiKit.text(gui, Constants.WARMING_TEXT, 34, UiKit.STRONG, nil, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.8, 0, 0, 44),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	local began = os.clock()
	local ticking = RunService.RenderStepped:Connect(function()
		text.Text = string.format(Constants.WARMING_PROGRESS_FORMAT, os.clock() - began)
	end)
	-- Under the cover: back to billboards if the quads are up, so every sprite is drawn again as a lit quad once its
	-- texture is held and ready.
	SpriteView.setLit(false)
	TextureResidency.hold(SCOPES.SHOWCASE, { sprites = SpriteView.names(), animated = true })
	TextureResidency.await()
	ticking:Disconnect()
	SpriteView.setLit(true)
	text.Text = string.format(Constants.WARMED_REPORT_FORMAT, #TextureResidency.report().keepers, os.clock() - began)
	task.wait(Constants.WARMED_REPORT_SECONDS)
	gui:Destroy()
	warming = false
	say(Constants.MODE_NAMES[MODES.WARMED])
end

function Showcase.setMode(mode: string)
	if warming then
		return
	end
	local was = Showcase.mode
	Showcase.mode = mode
	BakedLight.enabled = mode == MODES.BAKED
	TextureResidency.release(SCOPES.SHOWCASE)
	-- The billboard step draws as a plain billboard: lit by the world at LightInfluence 1, the light a flat sheen over
	-- the figure, no tint and no blob (the same in both).
	local plain = SpriteView.plain
	if mode == MODES.UNLIT then
		SpriteView.plain = true
	elseif was == MODES.UNLIT then
		SpriteView.plain = false
	end
	if mode == MODES.WARMED then
		task.spawn(warmed)
		return
	end
	local lit = SpriteView.lit
	SpriteView.setLit(mode == MODES.QUADS)
	if SpriteView.plain ~= plain and SpriteView.lit == lit then
		SpriteView.redraw()
	end
	say(Constants.MODE_NAMES[mode] or mode)
end

-- Asks the server to send this player to an area under workspace.Areas ("go", its name) or back to StarterTown
-- ("back"), unless it is in a battle or already on its way.
function Showcase.go(kind: string, name: string?)
	local player = Players.LocalPlayer
	if
		player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE)
		or player:GetAttribute(SharedConstants.TRAVELLING_ATTRIBUTE)
	then
		return
	end
	local remote = ReplicatedStorage:FindFirstChild(SharedConstants.SHOWCASE_REMOTE_NAME)
	if remote and remote:IsA("RemoteEvent") then
		remote:FireServer(kind, name)
	end
end

function Showcase.start()
	if started then
		return
	end
	started = true
	local player = Players.LocalPlayer
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if
			not processed
			and input.KeyCode == Constants.MODE_KEY
			and not player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE)
		then
			-- Shift+0 goes straight to the warmed lit quads, so a fresh session shows the warm before any cold draw.
			if
				UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
				or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
			then
				Showcase.setMode(MODES.WARMED)
				return
			end
			local next = 1
			for i, mode in Constants.MODE_ORDER do
				if mode == Showcase.mode then
					next = i % #Constants.MODE_ORDER + 1
				end
			end
			Showcase.setMode(Constants.MODE_ORDER[next])
			return
		end
		local ask = Constants.TRAVEL_KEYS[input.KeyCode]
		if not processed and ask then
			Showcase.go(ask.kind, ask.area)
		end
	end)
	RunService.Stepped:Connect(function()
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root or root.Anchored then
			return
		end
		local _, _, area = CameraFrame.area(workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME), root.Position)
		local z = area and area:GetAttribute(SharedConstants.AXIS_Z_ATTRIBUTE)
		if typeof(z) ~= "number" then
			return
		end
		local p = root.Position
		if math.abs(p.Z - z) > AXIS_TOLERANCE_STUDS then
			root.CFrame = root.CFrame + Vector3.new(0, 0, z - p.Z)
		end
		local v = root.AssemblyLinearVelocity
		if v.Z ~= 0 then
			root.AssemblyLinearVelocity = Vector3.new(v.X, v.Y, 0)
		end
	end)
end

return Showcase
