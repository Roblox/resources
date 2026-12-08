--!strict
-- Shooting stars, the same for everyone on the server: once a minute there's a CHANCE of one. The server picks where
-- it streaks across the sky, when it starts by the server clock, the hue it leans toward, and which of the ice singing
-- sounds goes with it, and sends that to every player through ReplicatedStorage.ShootingStar for ShootingStar.client to
-- draw and play

local ShootingStars = {}
local started = false

function ShootingStars.start()
	if started then
		return
	end
	started = true

	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))
	local shootingStar = ReplicatedStorage:WaitForChild("ShootingStar") :: RemoteEvent

	local INTERVAL = 60
	local CHANCE = 0.25
	-- Where a streak starts, in degrees: the dark sky between the thick of the aurora and the sunset, where the stars are
	-- thickest (Stars.client), and low enough for the camera, which takes in about the first 33 degrees of sky
	local AZIMUTH_FROM, AZIMUTH_TO = 105, 160
	local ELEVATION_FROM, ELEVATION_TO = 18, 30
	-- Degrees it travels, sweeping to the left or right and never downward: level, or climbing by up to CLIMB degrees over
	-- its length, though never past HIGHEST degrees up
	local LENGTH_FROM, LENGTH_TO = 125, 200
	local CLIMB = 20
	local HIGHEST = 75
	local DURATION_FROM, DURATION_TO = 4.5, 7.5
	-- Hues a streak's color leans toward, as real meteors' do: gold, green, cyan, blue, and violet
	local HUES = { 0.12, 0.33, 0.52, 0.62, 0.78 }
	-- Seconds' notice, so the message reaches every player before the streak starts
	local NOTICE = 0.3

	local random = Random.new()

	local function launch()
		local azimuth = math.rad(random:NextNumber(AZIMUTH_FROM, AZIMUTH_TO))
		local elevation = math.rad(random:NextNumber(ELEVATION_FROM, ELEVATION_TO))
		local length = math.rad(random:NextNumber(LENGTH_FROM, LENGTH_TO))
		local climb = math.min(math.rad(random:NextNumber(0, CLIMB)), math.rad(HIGHEST) - elevation)
		local across = math.sqrt(length ^ 2 - climb ^ 2) * (if random:NextNumber() < 0.5 then -1 else 1)
		shootingStar:FireAllClients(
			workspace:GetServerTimeNow() + NOTICE,
			random:NextNumber(DURATION_FROM, DURATION_TO),
			azimuth,
			elevation,
			azimuth + across / math.cos(elevation),
			elevation + climb,
			random:NextInteger(1, #SkatingStyles.sounds.iceSing),
			HUES[random:NextInteger(1, #HUES)]
		)
	end

	task.spawn(function()
		while true do
			task.wait(INTERVAL)
			if random:NextNumber() < CHANCE then
				launch()
			end
		end
	end)
end

return ShootingStars
