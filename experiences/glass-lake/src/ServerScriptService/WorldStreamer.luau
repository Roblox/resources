--!strict
-- Streams ice tiles around players on the wrapping world, and tracks each player's logical location across
-- wraps. The ice is bare apart from the relic stations, which their own scripts build

local WorldStreamer = {}
local started = false

function WorldStreamer.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
	local Stations = require(ReplicatedStorage:WaitForChild("Stations"))
	local worldWrapped = ReplicatedStorage:WaitForChild("WorldWrapped") :: RemoteEvent
	local relocate = ServerScriptService:WaitForChild("Relocate") :: BindableFunction

	local PERIOD = World.PERIOD
	local HALF = World.HALF_PERIOD
	local TILE = World.ICE_TILE
	local ICE_Y = World.ICE_Y
	local ICE_THICKNESS = 0.4
	-- Within this distance of an edge, the far side is preloaded so the wrap lands on loaded ground
	local SEAM_MARGIN = (World.STREAM_RADIUS + 2) * World.CHUNK_SIZE

	local STREAM_INTERVAL = 0.25
	local TRACK_INTERVAL = 0.1
	-- A reported wrap counts only if the server saw the character within EDGE_SLACK studs of the edge it crossed in the
	-- last EDGE_MEMORY seconds, and sees it arrive that close to the opposite edge within ARRIVAL_WAIT seconds
	local EDGE_SLACK = 1500
	local EDGE_MEMORY = 2
	local ARRIVAL_WAIT = 1.5
	-- Faster than any skater moves: the server's copy is sliding to where its client teleported or wrapped it, and the
	-- logical location holds until it settles
	local SLIDE_SPEED = 1000

	local ICE_COLOR = Color3.fromRGB(90, 125, 160)
	-- Near-frictionless; clients drive the visible transparency for the Fresnel effect
	local ICE_PHYSICS = PhysicalProperties.new(0.9, 0.02, 0, 100, 1)

	local lake = workspace:WaitForChild("AuroraLake")
	local surface = lake:WaitForChild("Surface")
	local spawnLocation = workspace:FindFirstChildWhichIsA("SpawnLocation")
	local spawnPoint = if spawnLocation
		then Vector3.new(spawnLocation.Position.X, ICE_Y, spawnLocation.Position.Z)
		else Vector3.zero

	local function key(x: number, z: number): string
		return x .. "," .. z
	end

	-- Ice tiles ----------------------------------------------------------------

	local tiles: { [string]: BasePart } = {}

	local function createTile(ix: number, iz: number): BasePart
		local tile = Instance.new("Part")
		tile.Name = "Ice"
		tile.Anchored = true
		tile.TopSurface = Enum.SurfaceType.Smooth
		tile.BottomSurface = Enum.SurfaceType.Smooth
		tile.Size = Vector3.new(TILE, ICE_THICKNESS, TILE)
		tile.Position = Vector3.new(ix * TILE, ICE_Y - ICE_THICKNESS / 2, iz * TILE)
		tile.Material = Enum.Material.SmoothPlastic
		tile.Color = ICE_COLOR
		tile.Transparency = 0.5
		tile.CustomPhysicalProperties = ICE_PHYSICS
		tile.Parent = surface
		return tile
	end

	-- Streaming ----------------------------------------------------------------

	type Tracker = {
		wrapX: number,
		wrapZ: number,
		-- When the server last saw the character near each edge ("+X", "-X", "+Z" and "-Z")
		nearEdge: { [string]: number },
		-- Reported wraps still waiting to see the character arrive; the logical location holds meanwhile
		pending: number,
		-- Where track last saw the character, and when
		lastPosition: Vector3?,
		lastSeen: number,
	}

	local trackers: { [Player]: Tracker } = {}

	local function rootOf(player: Player): BasePart?
		local character = player.Character
		return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	end

	local function stream()
		local wantTiles: { [string]: { number } } = {}
		local keepTiles: { [string]: boolean } = {}

		local function consider(p: Vector3)
			local tx, tz = math.round(p.X / TILE), math.round(p.Z / TILE)
			for dx = -2, 2 do
				for dz = -2, 2 do
					local k = key(tx + dx, tz + dz)
					keepTiles[k] = true
					if math.abs(dx) <= 1 and math.abs(dz) <= 1 then
						wantTiles[k] = { tx + dx, tz + dz }
					end
				end
			end
		end

		local function considerWithSeamImages(p: Vector3)
			local xs, zs = { 0 }, { 0 }
			if p.X > HALF - SEAM_MARGIN then
				table.insert(xs, -PERIOD)
			elseif p.X < -HALF + SEAM_MARGIN then
				table.insert(xs, PERIOD)
			end
			if p.Z > HALF - SEAM_MARGIN then
				table.insert(zs, -PERIOD)
			elseif p.Z < -HALF + SEAM_MARGIN then
				table.insert(zs, PERIOD)
			end
			for _, sx in xs do
				for _, sz in zs do
					consider(p + Vector3.new(sx, 0, sz))
				end
			end
		end

		-- The spawn and station areas stay loaded so new players and travelers always land on ice
		considerWithSeamImages(spawnPoint)
		for _, station in Stations.LIST do
			considerWithSeamImages(station.position)
		end
		for player in trackers do
			local root = rootOf(player)
			if root then
				considerWithSeamImages(root.Position)
			end
		end

		for k, index in wantTiles do
			if not tiles[k] then
				tiles[k] = createTile(index[1], index[2])
			end
		end
		for k, tile in tiles do
			if not keepTiles[k] then
				tile:Destroy()
				tiles[k] = nil
			end
		end
	end

	-- Logical location -----------------------------------------------------------

	local function track()
		local now = os.clock()
		for player, tracker in trackers do
			local root = rootOf(player)
			if not root then
				continue
			end
			local p = root.Position
			local near = tracker.nearEdge
			if p.X > HALF - EDGE_SLACK then
				near["+X"] = now
			elseif p.X < -HALF + EDGE_SLACK then
				near["-X"] = now
			end
			if p.Z > HALF - EDGE_SLACK then
				near["+Z"] = now
			elseif p.Z < -HALF + EDGE_SLACK then
				near["-Z"] = now
			end

			local last = tracker.lastPosition
			local sliding = last ~= nil
				and (Vector3.new(p.X, 0, p.Z) - Vector3.new(last.X, 0, last.Z)).Magnitude
					> SLIDE_SPEED * (now - tracker.lastSeen)
			tracker.lastPosition, tracker.lastSeen = p, now
			if sliding or tracker.pending > 0 then
				continue
			end
			player:SetAttribute("LogicalX", World.logical(p.X, tracker.wrapX))
			player:SetAttribute("LogicalZ", World.logical(p.Z, tracker.wrapZ))
			player:SetAttribute("WrapX", tracker.wrapX)
			player:SetAttribute("WrapZ", tracker.wrapZ)
		end
	end

	local function crossed(tracker: Tracker, edge: string): boolean
		local seen = tracker.nearEdge[edge]
		if seen and os.clock() - seen <= EDGE_MEMORY then
			tracker.nearEdge[edge] = nil
			return true
		end
		return false
	end

	-- Whether the server's copy of the character reaches the edge on the `sign` side of `axis` within ARRIVAL_WAIT
	local function arrives(player: Player, axis: string, sign: number): boolean
		local deadline = os.clock() + ARRIVAL_WAIT
		while os.clock() < deadline do
			local root = rootOf(player)
			if not root then
				return false
			end
			local value = if axis == "X" then root.Position.X else root.Position.Z
			if value * sign > HALF - EDGE_SLACK then
				return true
			end
			task.wait(TRACK_INTERVAL)
		end
		return false
	end

	-- Roblox slides the server's copy of a character across the world over several frames when its own client moves
	-- it a long way, rather than jumping it, so a wrap never shows up here as a jump. Each client reports its wraps
	-- instead, as how many periods it moved on each axis: -1 means it crossed the + edge and landed by the - edge
	worldWrapped.OnServerEvent:Connect(function(player: Player, sx: any, sz: any)
		local tracker = trackers[player]
		if not tracker or (sx ~= -1 and sx ~= 0 and sx ~= 1) or (sz ~= -1 and sz ~= 0 and sz ~= 1) then
			return
		end
		tracker.pending += 1
		if sx ~= 0 and crossed(tracker, if sx < 0 then "+X" else "-X") and arrives(player, "X", sx) then
			tracker.wrapX -= sx
		end
		if sz ~= 0 and crossed(tracker, if sz < 0 then "+Z" else "-Z") and arrives(player, "Z", sz) then
			tracker.wrapZ -= sz
		end
		tracker.pending -= 1
	end)

	-- Moves a player's character elsewhere on the lake, as fast travel does. A move counts the short way across the
	-- seam, as the station list measures it, so the logical location changes by the distance the trip appeared to cover
	relocate.OnInvoke = function(player: Player, destination: CFrame)
		local character = player.Character
		local root = rootOf(player)
		if not character or not root then
			return
		end
		local tracker = trackers[player]
		if tracker then
			local shift = World.seamShift(destination.Position - root.Position)
			tracker.wrapX += shift.X / PERIOD
			tracker.wrapZ += shift.Z / PERIOD
			table.clear(tracker.nearEdge)
		end
		character:PivotTo(destination)
	end

	local function watch(player: Player)
		local tracker: Tracker = { wrapX = 0, wrapZ = 0, nearEdge = {}, pending = 0, lastPosition = nil, lastSeen = 0 }
		trackers[player] = tracker
		-- Characters stay replicated at any distance so players across the seam can be shown
		local function persist(character: Model)
			character.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
		end
		if player.Character then
			persist(player.Character)
		end
		-- Respawning returns the player to the logical origin
		player.CharacterAdded:Connect(function(character)
			persist(character)
			tracker.wrapX, tracker.wrapZ = 0, 0
			table.clear(tracker.nearEdge)
		end)
	end

	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(player)
		trackers[player] = nil
	end)

	task.spawn(function()
		while true do
			stream()
			task.wait(STREAM_INTERVAL)
		end
	end)
	task.spawn(function()
		while true do
			track()
			task.wait(TRACK_INTERVAL)
		end
	end)
end

return WorldStreamer
