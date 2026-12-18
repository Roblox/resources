local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local Types = require(Shared.Types)
local WeatherConfig = require(Shared.WeatherConfig) :: Types.WeatherConfig

local STORM = WeatherConfig.clouds

local Constants = {
	-- The wind and the clouds change slowly, so they are written at most this often.
	WRITE_EVERY_SECONDS = 1 / 15,
	-- The clouds' colour in a full shower (WeatherConfig.clouds).
	STORM_COLOUR = Color3.fromRGB(STORM.Color[1], STORM.Color[2], STORM.Color[3]),
}

return Constants
