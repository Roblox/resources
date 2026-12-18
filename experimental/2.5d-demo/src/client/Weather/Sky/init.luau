-- The sky in a shower, on this client. workspace.GlobalWind (it moves Roblox's clouds and every particle that the
-- wind drags, the rain's streaks among them) blows the storm's wind over the place's own; Terrain's Clouds gather
-- toward WeatherConfig.clouds as the sky fills; and the workspace attribute WindStrength (0 in calm weather, 1 in a
-- full storm, more in a gust) tells FoliageSway how hard to sway. Each starts from the place's own values when a
-- shower starts and goes back to them when it is clear. The field camera sees little sky (the top of its view looks
-- 4.5 degrees under the horizon), so in the field a shower shows through its light (Look.json's rain blocks) more
-- than through its clouds. The blend follows Roblox's weather-island (github.com/Roblox/resources,
-- experiences/weather-island, SkyState), Copyright (c) 2021 Roblox Corporation, under the MIT License.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local Types = require(Shared.Types)
local SharedConstants = require(Shared.Constants)
local WeatherConfig = require(Shared.WeatherConfig) :: Types.WeatherConfig
local Constants = require(script.Constants)

local STORM = WeatherConfig.clouds

local Sky = {}

type Calm = { wind: Vector3, clouds: Clouds, made: boolean, cover: number, density: number, colour: Color3 }

local calm: Calm? = nil
local since = math.huge

local function begin(): Calm
	local clouds = workspace.Terrain:FindFirstChildOfClass("Clouds") :: Clouds?
	local made = clouds == nil
	if not clouds then
		local fresh = Instance.new("Clouds")
		fresh.Cover = 0
		fresh.Density = 0
		fresh.Parent = workspace.Terrain
		clouds = fresh
	end
	local sky = clouds :: Clouds
	return {
		wind = workspace.GlobalWind,
		clouds = sky,
		made = made,
		cover = sky.Cover,
		density = sky.Density,
		colour = sky.Color,
	}
end

-- `sky` is the shower's sky level, windX and windZ its wind (studs a second) and `strength` the wind's strength
-- (WeatherSchedule.wind).
function Sky.update(dt: number, sky: number, windX: number, windZ: number, strength: number)
	local base = calm or begin()
	calm = base
	since += dt
	if since < Constants.WRITE_EVERY_SECONDS then
		return
	end
	since = 0
	workspace.GlobalWind = base.wind + Vector3.new(windX, 0, windZ)
	base.clouds.Cover = base.cover + (STORM.Cover - base.cover) * sky
	base.clouds.Density = base.density + (STORM.Density - base.density) * sky
	base.clouds.Color = base.colour:Lerp(Constants.STORM_COLOUR, sky)
	workspace:SetAttribute(SharedConstants.WIND_STRENGTH_ATTRIBUTE, math.floor(strength * 100 + 0.5) / 100)
end

function Sky.stop()
	local base = calm
	if not base then
		return
	end
	calm = nil
	since = math.huge
	workspace.GlobalWind = base.wind
	if base.made then
		base.clouds:Destroy()
	else
		base.clouds.Cover = base.cover
		base.clouds.Density = base.density
		base.clouds.Color = base.colour
	end
	workspace:SetAttribute(SharedConstants.WIND_STRENGTH_ATTRIBUTE, 0)
end

return Sky
