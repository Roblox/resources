--!strict
-- A debug view for filming the wrap. While workspace's DebugSeams attribute is true, the seams nearest the local
-- character are drawn as glowing lines on the ice, and a readout shows the character's Roblox position next to its
-- logical one. The readout counts wraps itself, so it changes in the same frame as the jump; the server only
-- counts a wrap once it sees the character arrive, a moment later

local SeamDebug = {}
local started = false

function SeamDebug.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))

	local player = Players.LocalPlayer

	local ATTRIBUTE = "DebugSeams"
	local LINE_LENGTH = 2000
	local LINE_WIDTH = 1.2
	local LINE_THICKNESS = 0.02
	-- Each line is drawn in segments that widen with distance to stay at least MIN_PIXELS thick on screen; seen across
	-- from afar, a strip this thin is under a pixel and flickers in and out as the camera moves
	local SEGMENT_LENGTH = 40
	local MIN_PIXELS = 2.5
	local MAX_WIDTH = 80
	local LINE_COLOR = Color3.fromRGB(255, 96, 72)
	-- Above the carved marks, so the two never fight over the same depth
	local LINE_LIFT = 0.06
	-- A jump this close to a whole period is a wrap; anything else (a respawn, fast travel) isn't counted
	local WRAP_TOLERANCE = 50
	-- The server's lap count can trail one counted here by this long, and isn't taken up until then
	local SERVER_LAG = 2

	local folder: Folder? = nil
	local seamX: { BasePart }? = nil
	local seamZ: { BasePart }? = nil
	local gui: ScreenGui? = nil
	local readout: TextLabel? = nil
	local connection: RBXScriptConnection? = nil
	local lapConnections: { RBXScriptConnection } = {}
	local lapX, lapZ = 0, 0
	local lastWrap = -math.huge
	local lastRoot: Vector3? = nil

	-- The seam on one axis nearest `value`: seams sit at HALF_PERIOD plus whole periods
	local function nearestSeam(value: number): number
		return World.HALF_PERIOD + math.round((value - World.HALF_PERIOD) / World.PERIOD) * World.PERIOD
	end

	local function studs(value: number): string
		local digits = string.format("%.1f", math.abs(value))
		local whole, fraction = string.match(digits, "^(%d+)(%.%d)$")
		local grouped = string.reverse((string.gsub(string.reverse(whole :: string), "(%d%d%d)", "%1,")))
		grouped = string.gsub(grouped, "^,", "")
		return (if value < 0 then "-" else "") .. grouped .. (fraction :: string)
	end

	local function makeLine(parent: Folder): { BasePart }
		local segments = {}
		for i = 1, math.ceil(LINE_LENGTH / SEGMENT_LENGTH) do
			local segment = Instance.new("Part")
			segment.Name = "Seam"
			segment.Anchored = true
			segment.CanCollide = false
			segment.CanQuery = false
			segment.CanTouch = false
			segment.CastShadow = false
			segment.Material = Enum.Material.Neon
			segment.Color = LINE_COLOR
			segment.Parent = parent
			segments[i] = segment
		end
		return segments
	end

	-- Lays a line's segments end to end through `center` along `along`, each just wide enough to show from the camera
	local function placeLine(segments: { BasePart }, center: Vector3, along: Vector3)
		local camera = workspace.CurrentCamera
		local eye = camera.CFrame.Position
		local focal = camera.ViewportSize.Y / 2 / math.tan(math.rad(camera.FieldOfView) / 2)
		local across = Vector3.new(along.Z, 0, -along.X)
		local height = math.max(eye.Y - center.Y, 0.5)
		local first = -LINE_LENGTH / 2 + SEGMENT_LENGTH / 2
		for i, segment in segments do
			local middle = center + along * (first + (i - 1) * SEGMENT_LENGTH)
			local flat = Vector3.new(middle.X - eye.X, 0, middle.Z - eye.Z)
			local distance = math.max((middle - eye).Magnitude, 1)
			-- How much of the strip's width faces the camera: all of it side to side, foreshortened by the camera's
			-- height when the width runs away from it
			local facing = 1
			if flat.Magnitude > 1e-3 then
				local away = math.abs(flat.Unit:Dot(across))
				facing = math.sqrt(1 - away * away) + away * height / distance
			end
			local width = math.clamp(MIN_PIXELS * distance / (focal * facing), LINE_WIDTH, MAX_WIDTH)
			segment.Size = Vector3.new(width, LINE_THICKNESS, SEGMENT_LENGTH)
			segment.CFrame = CFrame.lookAlong(middle, along)
		end
	end

	local function makeReadout(): (ScreenGui, TextLabel)
		local screen = Instance.new("ScreenGui")
		screen.Name = "SeamDebug"
		screen.ResetOnSpawn = false
		screen.IgnoreGuiInset = true
		screen.DisplayOrder = 10

		local label = Instance.new("TextLabel")
		label.AutomaticSize = Enum.AutomaticSize.XY
		label.Size = UDim2.fromOffset(0, 0)
		label.Position = UDim2.fromOffset(24, 24)
		label.BackgroundColor3 = Color3.new(0, 0, 0)
		label.BackgroundTransparency = 0.4
		label.BorderSizePixel = 0
		label.Font = Enum.Font.RobotoMono
		label.TextSize = 18
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextYAlignment = Enum.TextYAlignment.Top
		local padding = Instance.new("UIPadding")
		padding.PaddingTop = UDim.new(0, 10)
		padding.PaddingBottom = UDim.new(0, 10)
		padding.PaddingLeft = UDim.new(0, 14)
		padding.PaddingRight = UDim.new(0, 14)
		padding.Parent = label
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = label
		label.Parent = screen

		screen.Parent = player:WaitForChild("PlayerGui")
		return screen, label
	end

	local function update()
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root or not seamX or not seamZ or not readout then
			return
		end
		local position = root.Position
		if lastRoot then
			local step = position - lastRoot
			local shift = -World.seamShift(step)
			if shift ~= Vector3.zero and (step - shift).Magnitude <= WRAP_TOLERANCE then
				lapX -= shift.X / World.PERIOD
				lapZ -= shift.Z / World.PERIOD
				lastWrap = os.clock()
			end
		end
		lastRoot = position

		local y = World.ICE_Y + LINE_LIFT
		placeLine(seamX, Vector3.new(nearestSeam(position.X), y, position.Z), Vector3.zAxis)
		placeLine(seamZ, Vector3.new(position.X, y, nearestSeam(position.Z)), Vector3.xAxis)

		local row = "%-10s%12s%12s"
		readout.Text = table.concat({
			string.format(row, "", "X", "Z"),
			string.format(row, "Position", studs(position.X), studs(position.Z)),
			string.format(
				row,
				"Logical",
				studs(World.logical(position.X, lapX)),
				studs(World.logical(position.Z, lapZ))
			),
			string.format(row, "Laps", tostring(lapX), tostring(lapZ)),
		}, "\n")
	end

	local function enable()
		local newFolder = Instance.new("Folder")
		newFolder.Name = "SeamDebug"
		newFolder.Parent = workspace
		folder = newFolder
		seamX = makeLine(newFolder)
		seamZ = makeLine(newFolder)
		gui, readout = makeReadout()
		lapX = (player:GetAttribute("WrapX") :: number?) or 0
		lapZ = (player:GetAttribute("WrapZ") :: number?) or 0
		lastRoot = nil
		connection = RunService.PreRender:Connect(update)
		-- The server's count catches up to a wrap counted here, and is the only one to change on fast travel, which can
		-- count as a wrap when the trip's short way crosses the seam
		local function adopt()
			if os.clock() - lastWrap >= SERVER_LAG then
				lapX = (player:GetAttribute("WrapX") :: number?) or lapX
				lapZ = (player:GetAttribute("WrapZ") :: number?) or lapZ
			end
		end
		table.insert(lapConnections, player:GetAttributeChangedSignal("WrapX"):Connect(adopt))
		table.insert(lapConnections, player:GetAttributeChangedSignal("WrapZ"):Connect(adopt))
	end

	local function disable()
		if connection then
			connection:Disconnect()
			connection = nil
		end
		for _, lapConnection in lapConnections do
			lapConnection:Disconnect()
		end
		table.clear(lapConnections)
		if folder then
			folder:Destroy()
			folder = nil
		end
		if gui then
			gui:Destroy()
			gui = nil
		end
		seamX, seamZ, readout = nil, nil, nil
	end

	local function apply()
		local wanted = workspace:GetAttribute(ATTRIBUTE) == true
		if wanted and not connection then
			enable()
		elseif not wanted and connection then
			disable()
		end
	end

	-- Respawning returns the player to the logical origin, as the server counts it
	player.CharacterAdded:Connect(function()
		lapX, lapZ = 0, 0
		lastRoot = nil
	end)

	workspace:GetAttributeChangedSignal(ATTRIBUTE):Connect(apply)
	apply()
end

return SeamDebug
