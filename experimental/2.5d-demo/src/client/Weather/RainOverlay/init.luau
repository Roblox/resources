-- Rain on the screen, as rain between the fixed camera and the field: a few thin, faint streaks fall across the view
-- and lean as the world's rain leans (the wind over the streaks' fall speed, WeatherConfig.drop). It draws over the
-- world and under every other screen element, at the rain's level, and does no work between showers. With the
-- player's Reduce Motion setting on it draws no streaks. Ported from Roblox's weather-island
-- (github.com/Roblox/resources, experiences/weather-island, RainOverlay), Copyright (c) 2021 Roblox Corporation,
-- under the MIT License.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local Types = require(Shared.Types)
local WeatherConfig = require(Shared.WeatherConfig) :: Types.WeatherConfig
local Constants = require(script.Constants)

type Streak = {
	frame: Frame,
	x: number,
	y: number,
	baseWidth: number,
	baseLength: number,
	baseSpeed: number,
	length: number,
	speed: number,
	baseTransparency: number,
}

local RainOverlay = {}

local gui: ScreenGui? = nil
local container: Frame? = nil
local streaks: { Streak } = {}
local built = -1
local layoutSize = Vector2.zero
local applied = -1
local random = Random.new()

-- The overlay's GUI, made on the first step that has a PlayerGui; it runs inside a render step, so it never waits.
local function make(): (ScreenGui?, Frame?)
	if gui and container then
		return gui, container
	end
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return nil, nil
	end
	local screen = Instance.new("ScreenGui")
	screen.Name = "RainOverlay"
	screen.IgnoreGuiInset = true
	screen.ResetOnSpawn = false
	screen.DisplayOrder = Constants.DISPLAY_ORDER
	screen.Enabled = false
	local root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.ClipsDescendants = true
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = screen
	local frame = Instance.new("Frame")
	frame.Name = "Streaks"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(Constants.SPREAD, Constants.SPREAD)
	frame.Parent = root
	screen.Parent = playerGui
	gui = screen
	container = frame
	return screen, frame
end

local function fill(parent: Frame, count: number)
	for _, streak in streaks do
		streak.frame:Destroy()
	end
	streaks = {}
	for _, band in Constants.BANDS do
		for _ = 1, math.floor(count * band.share + 0.5) do
			local length = band.length * random:NextNumber(Constants.LENGTH_JITTER[1], Constants.LENGTH_JITTER[2])
			local frame = Instance.new("Frame")
			frame.BackgroundColor3 = Constants.STREAK_COLOUR
			frame.BackgroundTransparency = 1
			frame.BorderSizePixel = 0
			frame.Size = UDim2.fromOffset(band.width, length)
			local trail = Instance.new("UIGradient")
			trail.Rotation = 90
			trail.Transparency = Constants.TRAIL_TRANSPARENCY
			trail.Parent = frame
			frame.Parent = parent
			table.insert(streaks, {
				frame = frame,
				x = 0,
				y = 0,
				baseWidth = band.width,
				baseLength = length,
				baseSpeed = random:NextNumber(band.speed[1], band.speed[2]),
				length = length,
				speed = 0,
				baseTransparency = band.transparency,
			})
		end
	end
	built = count
	layoutSize = Vector2.zero
	applied = -1
end

-- Scales the streaks to the view, and scatters them over it when they have no place yet.
local function layout(parent: Frame): Vector2
	local size = parent.AbsoluteSize
	local camera = workspace.CurrentCamera
	if (size.X < 1 or size.Y < 1) and camera then
		-- AbsoluteSize is still zero on the frame the GUI first shows.
		size = camera.ViewportSize * Constants.SPREAD
	end
	if size.X < 1 or size.Y < 1 or size == layoutSize then
		return size
	end
	local scatter = layoutSize.X < 1 or layoutSize.Y < 1
	local scale = size.Y / Constants.SPREAD / Constants.REFERENCE_HEIGHT_PIXELS
	for _, streak in streaks do
		streak.length = streak.baseLength * scale
		streak.speed = streak.baseSpeed * scale
		-- A streak thinner than a pixel breaks up, so none scales under one pixel.
		streak.frame.Size = UDim2.fromOffset(math.max(streak.baseWidth * scale, 1), streak.length)
		if scatter then
			streak.x = random:NextNumber() * size.X
			streak.y = random:NextNumber() * size.Y
		else
			streak.x *= size.X / layoutSize.X
			streak.y *= size.Y / layoutSize.Y
		end
		streak.frame.Position = UDim2.fromOffset(streak.x, streak.y)
	end
	layoutSize = size
	return size
end

-- One step of a shower: `rain` is its rain level and `quality` the share of WeatherConfig.density.overlay drawn.
function RainOverlay.update(dt: number, rain: number, quality: number)
	local screen, parent = make()
	if not (screen and parent) then
		return
	end
	local count = math.floor(WeatherConfig.density.overlay * quality + 0.5)
	if count ~= built then
		fill(parent, count)
	end
	local visible = rain > 0 and count > 0 and not GuiService.ReducedMotionEnabled
	if screen.Enabled ~= visible then
		screen.Enabled = visible
	end
	if not visible then
		return
	end
	if math.abs(rain - applied) > 0.005 then
		applied = rain
		for _, streak in streaks do
			streak.frame.BackgroundTransparency = 1 - (1 - streak.baseTransparency) * rain
		end
	end
	-- A positive Rotation turns the frame clockwise, which leans the fall toward screen-left.
	parent.Rotation = -math.deg(math.atan2(workspace.GlobalWind.X, Constants.FALL_SPEED))
	local size = layout(parent)
	if size.X < 1 or size.Y < 1 then
		return
	end
	local pace = Constants.MIN_PACE + (1 - Constants.MIN_PACE) * rain
	for _, streak in streaks do
		streak.y += streak.speed * pace * dt
		if streak.y > size.Y then
			streak.x = random:NextNumber() * size.X
			-- Each streak comes back at its own height above the view, so they do not fall in rows.
			streak.y = -streak.length - random:NextNumber() * size.Y * 0.35
		end
		streak.frame.Position = UDim2.fromOffset(streak.x, streak.y)
	end
end

function RainOverlay.stop()
	if gui then
		gui.Enabled = false
	end
	applied = -1
end

return RainOverlay
