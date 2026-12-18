-- The weather on this client. It reads the shower that WeatherServer publishes (workspace attributes,
-- WeatherSchedule.read) and, from the moment the shower starts until it is clear, draws it each frame by the
-- server's clock: the sky (Sky: the wind, the clouds, WindStrength), the light (the mood's rain block, through
-- LookApply.rain), the rain around the camera's focus (RainField), the screen's streaks (RainOverlay) and the sounds
-- (WeatherSounds). Between showers it does no work: it waits for the next shower's start.
--
-- Quality: WeatherConfig.quality (quality.touch on a touch device without a keyboard) scales the rain's streaks,
-- splashes, mist and screen streaks; the local player's WeatherQuality attribute (0 to 1) replaces it, and 0
-- draws none of them. The light, the sky and the sounds do not change with quality.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.GameShared
local Types = require(Shared.Types)
local SharedConstants = require(Shared.Constants)
local Look = require(Shared.Look) :: Types.Look
local LookApply = require(Shared.LookApply)
local WeatherConfig = require(Shared.WeatherConfig) :: Types.WeatherConfig
local WeatherSchedule = require(Shared.WeatherSchedule)
local RainField = require(script.Parent.RainField)
local RainOverlay = require(script.Parent.RainOverlay)
local Sky = require(script.Parent.Sky)
local WeatherSounds = require(script.Parent.WeatherSounds)
local Constants = require(script.Constants)

local BIND = "Weather"

local WeatherClient = {}

local shower: Types.Shower? = nil
local running = false
local wake: thread? = nil
local light = 0
local quality = 1

local function readQuality()
	local own = Players.LocalPlayer:GetAttribute(SharedConstants.WEATHER_QUALITY_ATTRIBUTE)
	if type(own) == "number" then
		quality = math.clamp(own, 0, 1)
		return
	end
	local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	quality = math.clamp(if touch then WeatherConfig.quality.touch else WeatherConfig.quality.default, 0, 1)
end

local function setLight(amount: number)
	local stepped = math.floor(amount / Constants.LIGHT_STEP + 0.5) * Constants.LIGHT_STEP
	if stepped ~= light then
		light = stepped
		LookApply.rain(Lighting, Look, stepped)
	end
end

local function stop()
	if not running then
		return
	end
	running = false
	RunService:UnbindFromRenderStep(BIND)
	setLight(0)
	Sky.stop()
	RainField.stop()
	RainOverlay.stop()
	WeatherSounds.stop()
end

local function step(dt: number)
	local t = workspace:GetServerTimeNow()
	if not shower or t >= shower.finish then
		stop()
		return
	end
	local sky, rain, mist = WeatherSchedule.levels(shower, t)
	local windX, windZ, wind = WeatherSchedule.wind(shower, t, WeatherConfig)
	setLight(sky)
	Sky.update(dt, sky, windX, windZ, wind)
	RainField.update(dt, rain, mist, quality)
	RainOverlay.update(dt, rain, quality)
	WeatherSounds.update(dt, rain)
end

local function run()
	if running then
		return
	end
	running = true
	-- After the field and battle cameras (Camera + 1 and + 2), so the rain follows this frame's focus.
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 3, step)
end

-- Reads the published shower, then runs it, waits for its start, or stops.
local function refresh()
	shower = WeatherSchedule.read(function(name: string): unknown
		return workspace:GetAttribute(name)
	end)
	if wake then
		task.cancel(wake)
		wake = nil
	end
	local t = workspace:GetServerTimeNow()
	if not shower or t >= shower.finish then
		stop()
	elseif t < shower.start then
		stop()
		wake = task.delay(shower.start - t, function()
			wake = nil
			run()
		end)
	else
		run()
	end
end

function WeatherClient.start()
	readQuality()
	Players.LocalPlayer:GetAttributeChangedSignal(SharedConstants.WEATHER_QUALITY_ATTRIBUTE):Connect(readQuality)
	-- The server writes a shower's attributes one by one, so one read follows them all.
	local pending = false
	local function changed()
		if not pending then
			pending = true
			task.defer(function()
				pending = false
				refresh()
			end)
		end
	end
	for _, name in WeatherSchedule.ATTRIBUTES do
		workspace:GetAttributeChangedSignal(name):Connect(changed)
	end
	refresh()
end

return WeatherClient
