--!strict
-- The weather's schedule: showers that come and go, and how far a shower has come at a moment. The server
-- (src/server/WeatherServer.luau) rolls each shower and publishes it as workspace attributes (ATTRIBUTES); every
-- client reads it back and draws it by the server's clock (workspace:GetServerTimeNow()), so all of them show the
-- same sky at the same moment. Pure: no Roblox API, and random numbers come in as `roll`, a function that gives 0
-- up to 1, so a check can repeat a schedule.
--
-- A shower's sky (its clouds, its wind and the mood's rain light) fills over its first ramp and clears over its
-- last. The rain lags the sky at both ends: none falls until the sky is half in, and the last is gone when the sky
-- is half out. The mist rises with the rain and clears with the sky, so it stays a little after the rain. This
-- staging follows Roblox's weather-island (github.com/Roblox/resources, experiences/weather-island, WeatherSystem),
-- Copyright (c) 2021 Roblox Corporation, under the MIT License.
local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local WeatherSchedule = {}

export type Shower = Types.Shower

-- Gives a random number from 0 up to 1.
type Roll = () -> number

-- Gives an attribute's value by its name.
type AttributeReader = (name: string) -> unknown

-- A shower's fields by name, to walk them beside WeatherSchedule.ATTRIBUTES; every field is a number.
type ShowerFields = { [string]: number }

-- The workspace attribute that publishes each field of a shower.
WeatherSchedule.ATTRIBUTES = {
	start = Constants.WEATHER_START_ATTRIBUTE,
	finish = Constants.WEATHER_END_ATTRIBUTE,
	ramp = Constants.WEATHER_RAMP_ATTRIBUTE,
	strength = Constants.WEATHER_STRENGTH_ATTRIBUTE,
	windX = Constants.WEATHER_WIND_X_ATTRIBUTE,
	windZ = Constants.WEATHER_WIND_Z_ATTRIBUTE,
} :: { [string]: string }

local function between(range: { number }, roll: Roll): number
	return range[1] + (range[2] - range[1]) * roll()
end

local function smooth(x: number): number
	local s = math.clamp(x, 0, 1)
	return s * s * (3 - 2 * s)
end

-- When the shower after a clear spell that begins at `after` starts.
function WeatherSchedule.nextStart(config: Types.WeatherConfig, after: number, roll: Roll): number
	return after + between(config.schedule.gap, roll)
end

-- A shower that starts at `start`, with its length, strength and wind rolled from the config. The wind blows along
-- X, either way (across the field camera's view), and a little along Z.
function WeatherSchedule.shower(config: Types.WeatherConfig, start: number, roll: Roll): Shower
	local schedule = config.schedule
	local wind = config.wind
	local length = math.max(between(schedule.length, roll), 2 * schedule.ramp)
	local strength = between(schedule.strength, roll)
	local speed = between(wind.speed, roll)
	local windX = if roll() < 0.5 then -speed else speed
	return {
		start = start,
		finish = start + length,
		ramp = schedule.ramp,
		strength = strength,
		windX = windX,
		windZ = speed * wind.across * (2 * roll() - 1),
	}
end

-- The sky, the rain and the mist at server time t, each from 0 to the shower's strength; all 0 outside a shower.
-- A ramp of 0 starts and ends the shower at full.
function WeatherSchedule.levels(shower: Shower?, t: number): (number, number, number)
	if not shower or t < shower.start or t >= shower.finish then
		return 0, 0, 0
	end
	local strength = shower.strength
	if shower.ramp <= 0 then
		return strength, strength, strength
	end
	local into = (t - shower.start) / shower.ramp
	local left = (shower.finish - t) / shower.ramp
	local wet = smooth(2 * into - 1)
	return strength * math.min(smooth(into), smooth(left)),
		strength * math.min(wet, smooth(2 * left - 1)),
		strength * math.min(wet, smooth(left))
end

-- The wind at server time t: its X and Z in studs a second (added to the place's own wind), and its strength: 0 in
-- calm weather, the sky's level in a steady storm, and up to (1 + gust) times that in a gust. Gusts follow smooth
-- noise of the time since the shower started, so every client has the same gust at the same moment.
function WeatherSchedule.wind(shower: Shower?, t: number, config: Types.WeatherConfig): (number, number, number)
	local sky = WeatherSchedule.levels(shower, t)
	if not shower or sky <= 0 then
		return 0, 0, 0
	end
	local wind = config.wind
	local gust = 1 + wind.gust * math.clamp(2 * math.noise((t - shower.start) / wind.gustPeriod, 7.31), 0, 1)
	local strength = sky * gust
	return shower.windX * strength, shower.windZ * strength, strength
end

-- The workspace attributes that publish a shower, by name.
function WeatherSchedule.attributes(shower: Shower): { [string]: number }
	local fields = shower :: ShowerFields
	local out = {}
	for key, name in WeatherSchedule.ATTRIBUTES do
		out[name] = fields[key]
	end
	return out
end

-- The published shower, read through `get` (an attribute's value by its name); nil while one of its attributes is
-- missing.
function WeatherSchedule.read(get: AttributeReader): Shower?
	local fields: ShowerFields = {}
	for key, name in WeatherSchedule.ATTRIBUTES do
		local value = get(name)
		if type(value) ~= "number" then
			return nil
		end
		fields[key] = value
	end
	return fields :: Shower
end

return WeatherSchedule
