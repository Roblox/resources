-- Foliage that moves, grass and trees that sway: the field's plant cards near the camera's focus tilt
-- about their bottom edge, with a slow gust that runs across the field. Client only; Edit stays still.
-- Cards are clear parts named after their card; a card leaves the set and
-- stands straight again once it is far from the focus.
--
-- In wind the cards swing wider, flutter faster and lean downwind: the workspace attribute WindStrength (0 in
-- calm weather, 1 in a full storm, more in a gust; src/client/Weather/Sky) scales each, and the sign of
-- workspace.GlobalWind.X gives the lean's way. At 0 the sway is the calm one.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)
local Constants = require(script.Constants)

local FoliageSway = {}

local SWAY = Constants.SWAY_DEGREES

local base: { [BasePart]: CFrame } = {}
local active: { BasePart } = {}
local wind = 0

local function readWind()
	local strength = workspace:GetAttribute(SharedConstants.WIND_STRENGTH_ATTRIBUTE)
	wind = if type(strength) == "number" then math.max(strength, 0) else 0
end

local function gather()
	local focus = workspace.CurrentCamera.Focus.Position
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	local keep = {}
	for _, item in (areas and areas:GetDescendants() or {}) do
		if item:IsA("BasePart") and SWAY[item.Name] then
			local at = base[item] and base[item].Position or item.Position
			if (Vector2.new(at.X - focus.X, at.Z - focus.Z)).Magnitude < Constants.RANGE_STUDS then
				base[item] = base[item] or item.CFrame
				keep[item] = true
			end
		end
	end
	-- Cards that left the range stand straight again.
	local straight: { BasePart } = {}
	local frames: { CFrame } = {}
	for part, cframe in base do
		if not keep[part] then
			if part.Parent then
				table.insert(straight, part)
				table.insert(frames, cframe)
			end
			base[part] = nil
		end
	end
	if #straight > 0 then
		workspace:BulkMoveTo(straight, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
	active = {}
	for part in keep do
		table.insert(active, part)
	end
end

function FoliageSway.start()
	readWind()
	workspace:GetAttributeChangedSignal(SharedConstants.WIND_STRENGTH_ATTRIBUTE):Connect(readWind)
	task.spawn(function()
		while true do
			gather()
			task.wait(Constants.GATHER_SECONDS)
		end
	end)
	local last = 0
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		if now - last < Constants.STEP_SECONDS or #active == 0 then
			return
		end
		last = now
		local lean = if wind > 0 then Constants.STORM_LEAN * math.sign(workspace.GlobalWind.X) else 0
		local parts: { BasePart } = {}
		local frames: { CFrame } = {}
		for _, part in active do
			local rest = base[part]
			if rest and part.Parent then
				local p = rest.Position
				-- A gust rolls across the field from the left; each card has its own small flutter.
				local gust = 0.6 + 0.4 * math.sin(now * 0.55 - p.X * 0.035)
				local flutter = math.sin(now * 1.9 + p.X * 0.71 + p.Z * 1.37)
				local storm = 0
				if wind > 0 then
					local fast = math.sin(now * 4.3 + p.X * 1.13 + p.Z * 0.53)
					storm = SWAY[part.Name] * wind * (Constants.STORM_FLUTTER * fast + lean * gust)
				end
				local angle = math.rad(SWAY[part.Name] * gust * flutter * (1 + Constants.STORM_SWING * wind) + storm)
				local half = part.Size.Y / 2
				table.insert(parts, part)
				table.insert(
					frames,
					rest * CFrame.new(0, -half, 0) * CFrame.Angles(0, 0, angle) * CFrame.new(0, half, 0)
				)
			end
		end
		workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end)
end

return FoliageSway
