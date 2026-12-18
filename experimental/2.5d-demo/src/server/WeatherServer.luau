-- The weather's authority: rolls the showers (WeatherSchedule from WeatherConfig.json) and publishes the shower to
-- come, or the one that runs now, as workspace attributes. Every client draws it from those
-- attributes by the server's clock (src/client/Weather), so the server writes nothing while a shower runs: one timer
-- waits for the shower's end, and then the next shower is rolled after a clear spell.
local Shared = game:GetService("ReplicatedStorage").GameShared
local WeatherConfig = require(Shared.WeatherConfig)
local WeatherSchedule = require(Shared.WeatherSchedule)

local WeatherServer = {}

local random = Random.new()
local timer: thread? = nil

local function roll(): number
	return random:NextNumber()
end

local function now(): number
	return workspace:GetServerTimeNow()
end

local function publish(shower: WeatherSchedule.Shower)
	for name, value in WeatherSchedule.attributes(shower) do
		workspace:SetAttribute(name, value)
	end
	if timer then
		task.cancel(timer)
	end
	timer = task.delay(math.max(shower.finish - now(), 0), function()
		timer = nil
		publish(WeatherSchedule.shower(WeatherConfig, WeatherSchedule.nextStart(WeatherConfig, now(), roll), roll))
	end)
end

function WeatherServer.start()
	publish(WeatherSchedule.shower(WeatherConfig, WeatherSchedule.nextStart(WeatherConfig, now(), roll), roll))
end

return WeatherServer
