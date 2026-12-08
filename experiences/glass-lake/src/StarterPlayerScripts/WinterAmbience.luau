--!strict
-- Quiet winter soundscape. Soft wind and a faint aurora shimmer come and go: about half the time the lake is silent,
-- and otherwise one of them swells in to a volume of its own and fades back out, the two taking turns and now and
-- then playing together. The lake ice booms from far off in the direction of a relic station or another skater as
-- it comes into view, at most once every few minutes

local WinterAmbience = {}
local started = false

function WinterAmbience.start()
	if started then
		return
	end
	started = true

	local Debris = game:GetService("Debris")
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local SoundService = game:GetService("SoundService")
	local TweenService = game:GetService("TweenService")

	local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))
	local Stations = require(ReplicatedStorage:WaitForChild("Stations"))
	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
	local StationMap = require(script.Parent:WaitForChild("StationMap"))

	-- Silences and swells are equally long on average, so the lake is quiet half the time; a swell's fades count as
	-- part of it
	local SILENCE = NumberRange.new(20, 50) -- seconds
	local SWELL = NumberRange.new(20, 50)
	local FADE = 5
	-- Chance that the other ambient joins partway through a swell, leaving by the time it ends
	local LAYER_CHANCE = 0.3

	local ICE_BOOM_VOLUME = 0.8
	local ICE_BOOM_COOLDOWN = 180 -- seconds
	local BOOM_LIMIT = 15 -- seconds before a boom is cleaned up even if it never ends; it's 8 long
	local ICE_DISTANCE = NumberRange.new(90, 220) -- studs from the listener
	-- Within these distances a station or skater counts as in view while it's on screen; StationMarkers puts relics
	-- away beyond 650
	local STATION_VIEW_RANGE = 650
	local SKATER_VIEW_RANGE = 250
	local RELIC_MIDDLE = 12 -- studs above the ice
	local VIEW_CHECK_INTERVAL = 0.5

	local sounds = SkatingStyles.sounds
	local random = Random.new()
	local player = Players.LocalPlayer

	type Ambient = { sound: Sound, volume: NumberRange }

	local function loop(name: string, soundId: string): Sound
		local sound = Instance.new("Sound")
		sound.Name = name
		sound.SoundId = soundId
		sound.Volume = 0
		sound.Looped = true
		sound.Parent = SoundService
		sound:Play()
		return sound
	end

	-- Each swell picks its volume from the ambient's range
	local ambients: { Ambient } = {
		{ sound = loop("WinterWind", sounds.wind), volume = NumberRange.new(0.25, 0.5) },
		{ sound = loop("AuroraShimmer", sounds.aurora), volume = NumberRange.new(0.15, 0.35) },
	}

	local function fadeTo(sound: Sound, volume: number, seconds: number): Tween
		local tween = TweenService:Create(sound, TweenInfo.new(seconds, Enum.EasingStyle.Sine), { Volume = volume })
		tween:Play()
		return tween
	end

	-- Fades an ambient in, holds it, and fades it back out over `seconds`, returning once it's silent
	local function swell(ambient: Ambient, seconds: number)
		local fade = math.min(FADE, seconds / 2)
		fadeTo(ambient.sound, random:NextNumber(ambient.volume.Min, ambient.volume.Max), fade)
		task.wait(seconds - fade)
		fadeTo(ambient.sound, 0, fade).Completed:Wait()
	end

	task.spawn(function()
		local turn = random:NextInteger(1, #ambients)
		while true do
			task.wait(random:NextNumber(SILENCE.Min, SILENCE.Max))
			local ambient = ambients[turn]
			turn = turn % #ambients + 1
			local seconds = random:NextNumber(SWELL.Min, SWELL.Max)
			if random:NextNumber() < LAYER_CHANCE then
				local joinAt = random:NextNumber(0.2, 0.5) * seconds
				task.delay(joinAt, swell, ambients[turn], random:NextNumber(0.5, 1) * (seconds - joinAt))
			end
			swell(ambient, seconds)
		end
	end)

	-- A boom from out on the ice toward `direction`, at a random distance
	local function boomToward(direction: Vector3)
		local camera = workspace.CurrentCamera
		local flat = Vector3.new(direction.X, 0, direction.Z)
		if not camera or flat.Magnitude < 1e-3 then
			return
		end
		local listener = camera.CFrame.Position
		local at = listener + flat.Unit * random:NextNumber(ICE_DISTANCE.Min, ICE_DISTANCE.Max)
		local source = Instance.new("Attachment")
		source.Name = "DistantIce"
		source.Position = Vector3.new(at.X, World.ICE_Y, at.Z)
		source.Parent = workspace.Terrain
		local sound = Instance.new("Sound")
		sound.SoundId = sounds.iceBoom[random:NextInteger(1, #sounds.iceBoom)]
		sound.Volume = ICE_BOOM_VOLUME
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMinDistance = 60
		sound.RollOffMaxDistance = 600
		sound.Parent = source
		sound.Ended:Once(function()
			source:Destroy()
		end)
		-- A sound that fails to load never ends
		Debris:AddItem(source, BOOM_LIMIT)
		sound:Play()
	end

	-- Offsets from the camera to every station and other skater in view, by station index or character
	local function inView(camera: Camera): { [any]: Vector3 }
		local here = camera.CFrame.Position
		local found: { [any]: Vector3 } = {}
		local function consider(key: any, offset: Vector3, range: number)
			if Vector3.new(offset.X, 0, offset.Z).Magnitude <= range then
				local _, onScreen = camera:WorldToViewportPoint(here + offset)
				if onScreen then
					found[key] = offset
				end
			end
		end
		for i, station in Stations.LIST do
			local offset = Stations.offset(here, station)
			consider(i, Vector3.new(offset.X, World.ICE_Y + RELIC_MIDDLE - here.Y, offset.Z), STATION_VIEW_RANGE)
		end
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local root = if other ~= player and character
				then character:FindFirstChild("HumanoidRootPart") :: BasePart?
				else nil
			if root and character then
				local offset = root.Position - here
				consider(character, offset + World.seamShift(offset), SKATER_VIEW_RANGE)
			end
		end
		return found
	end

	-- What was in view at the last check; nothing booms behind the loading veil or in the overhead view, and whatever
	-- is in view when the veil clears has been seen already
	task.spawn(function()
		local seen: { [any]: boolean }? = nil
		local lastBoom = -math.huge
		while true do
			task.wait(VIEW_CHECK_INTERVAL)
			local camera = workspace.CurrentCamera
			if not camera or player:GetAttribute("LoadingVeil") or StationMap.isOpen() then
				continue
			end
			local found = inView(camera)
			local now = os.clock()
			if seen and now - lastBoom >= ICE_BOOM_COOLDOWN then
				for key, offset in found do
					if not seen[key] then
						boomToward(offset)
						lastBoom = now
						break
					end
				end
			end
			local nowSeen: { [any]: boolean } = {}
			for key in found do
				nowSeen[key] = true
			end
			seen = nowSeen
		end
	end)
end

return WinterAmbience
