--!strict
-- Moves skaters to relic stations: every new character spawns out from one, and fast travel reaches one from
-- anywhere on the lake. WorldStreamer keeps the ice around every station built, so skaters always land on loaded
-- ground

local StationServer = {}
local started = false

function StationServer.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
	local Stations = require(ReplicatedStorage:WaitForChild("Stations"))
	local travel = ReplicatedStorage:WaitForChild("TravelToStation") :: RemoteEvent
	-- WorldStreamer's, which moves the character and keeps its logical location in step with the trip
	local relocate = ServerScriptService:WaitForChild("Relocate") :: BindableFunction

	local COOLDOWN = 3
	-- Arrivals land in the clear ring between a station relic's font and its columns (see StationRelic),
	-- scattered so travelers don't land on top of each other
	local ARRIVAL_INNER, ARRIVAL_OUTER = 8, 12
	local STREAM_TIMEOUT = 2
	-- A new character spawns SPAWN_AHEAD studs out from a station, away from all the others (give or take SPAWN_SCATTER,
	-- outward and to the side), and faces on outward, so no station is in the first view. The station is picked at random
	-- from those with the fewest other skaters within CROWD_RADIUS studs, which takes in its spawning ground
	local SPAWN_AHEAD = 280
	local SPAWN_SCATTER = 30
	local CROWD_RADIUS = 350

	local lastTravel: { [Player]: number } = {}

	-- A random spot in the station's arrival ring, `height` studs above the ice
	local function arrivalPoint(station: Stations.Station, height: number): Vector3
		local angle = math.random() * 2 * math.pi
		local spread = math.sqrt(ARRIVAL_INNER ^ 2 + math.random() * (ARRIVAL_OUTER ^ 2 - ARRIVAL_INNER ^ 2))
		return station.position + Vector3.new(math.cos(angle) * spread, height, math.sin(angle) * spread)
	end

	travel.OnServerEvent:Connect(function(player: Player, index: any)
		if typeof(index) ~= "number" or not Stations.LIST[index] then
			return
		end
		local now = os.clock()
		if now - (lastTravel[player] or -math.huge) < COOLDOWN then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not character or not root then
			return
		end
		local _, here = Stations.at(root.Position)
		if here == index then
			return
		end
		lastTravel[player] = now

		local destination = arrivalPoint(Stations.LIST[index], math.max(root.Position.Y - World.ICE_Y, 3))
		pcall(player.RequestStreamAroundAsync, player, destination, STREAM_TIMEOUT)
		if player.Character ~= character or not root.Parent then
			return
		end
		root.AssemblyLinearVelocity = Vector3.zero
		relocate:Invoke(player, root.CFrame.Rotation + destination)
	end)

	local function spawnStation(player: Player): Stations.Station
		local fewest, choices = math.huge, {}
		for _, station in Stations.LIST do
			local crowd = 0
			for _, other in Players:GetPlayers() do
				local character = other.Character
				local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if other ~= player and root and Stations.offset(root.Position, station).Magnitude <= CROWD_RADIUS then
					crowd += 1
				end
			end
			if crowd < fewest then
				fewest, choices = crowd, { station }
			elseif crowd == fewest then
				table.insert(choices, station)
			end
		end
		return choices[math.random(#choices)]
	end

	-- The way out from a station, away from all the others: against the sum of the directions to them
	local function outward(station: Stations.Station): Vector3
		local toward = Vector3.zero
		for _, other in Stations.LIST do
			if other ~= station then
				toward += Stations.offset(station.position, other).Unit
			end
		end
		return if toward.Magnitude > 1e-3 then -toward.Unit else Vector3.new(0, 0, -1)
	end

	-- A random spot on the station's spawning ground, `height` studs above the ice, facing outward
	local function spawnCFrame(station: Stations.Station, height: number): CFrame
		local ahead = outward(station)
		local across = ahead:Cross(Vector3.yAxis)
		local position = station.position
			+ ahead * (SPAWN_AHEAD + (math.random() * 2 - 1) * SPAWN_SCATTER)
			+ across * ((math.random() * 2 - 1) * SPAWN_SCATTER)
			+ Vector3.new(0, height, 0)
		return CFrame.lookAt(position, position + ahead)
	end

	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character)
			local root = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
			if not root or player.Character ~= character then
				return
			end
			local height = math.max(root.Position.Y - World.ICE_Y, 3)
			character:PivotTo(spawnCFrame(spawnStation(player), height))
		end)
	end

	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(player)
		lastTravel[player] = nil
	end)
end

return StationServer
