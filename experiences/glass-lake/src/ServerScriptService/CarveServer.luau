--!strict
-- Owns carve records: validates segments sent by skaters, stamps each with its carver and the time, keeps every
-- chunk's records, and streams them to the players near each chunk. Skaters can clear everything they've carved,
-- and marks are removed everywhere once they reach the end of their life (CarveStyle.LIFETIME).
--
-- Each chunk's records are also saved in a data store under its content key, so carving survives restarts and
-- servers pick up each other's carving. A chunk loads the first time it's needed, merges its local changes into
-- the store SAVE_INTERVAL after they happen, and rereads the store every REFRESH_INTERVAL while anyone is near
-- it, all within the data store request budget. Merges are three-way, against the store as this server last saw
-- it, so marks added or removed on either side carry over; a record's endpoints are its ID, so the same mark
-- saved by two servers is one record. Chunks nobody is near are dropped from memory once saved.
--
-- Saving is switched off for now (PERSIST): each server starts with clean ice, and carving lasts only as long as
-- the server, which then keeps every chunk in memory. What's already in the store is left untouched.

local CarveServer = {}
local started = false

function CarveServer.start()
	if started then
		return
	end
	started = true

	local DataStoreService = game:GetService("DataStoreService")
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
	local CarveStyle = require(ReplicatedStorage:WaitForChild("CarveStyle"))
	local CarveData = require(ReplicatedStorage:WaitForChild("CarveData"))

	local carveStrokes = ReplicatedStorage:WaitForChild("CarveStrokes") :: RemoteEvent
	local carveSync = ReplicatedStorage:WaitForChild("CarveSync") :: RemoteEvent
	local setCarveColor = ReplicatedStorage:WaitForChild("SetCarveColor") :: RemoteEvent
	local clearCarves = ReplicatedStorage:WaitForChild("ClearCarves") :: RemoteEvent

	-- Chunks within this many chunks of a player are streamed to them; they're released one chunk farther out
	local INTEREST_RADIUS = World.STREAM_RADIUS
	local RELEASE_RADIUS = World.STREAM_RADIUS + 1
	local INTEREST_INTERVAL = 0.5
	local BROADCAST_INTERVAL = 0.1
	-- Records per message when sending a chunk's existing marks
	local SNAPSHOT_PAGE = 2000

	local MIN_SEGMENT = 0.3
	local MAX_SEGMENT = 8
	-- How far from the character's replicated position a reported blade point may be; covers batching and latency
	local REACH = 24
	-- How long the last position a player carved from still vouches for their segments. After a wrap, Roblox slides
	-- the server's copy of the character across the world for about half a second, nowhere near the blades
	local TRUST_WINDOW = 1.5
	-- Segments per second a player may add, with a short burst allowance
	local RATE = 120
	local BURST = 180
	local MAX_SEGMENTS_PER_MESSAGE = 256
	-- One step of slack below the narrowest taper, for rounding
	local MIN_WIDTH_BYTE = CarveData.widthByte(CarveStyle.WIDTH * CarveStyle.MIN_TAPER) - 1
	-- Seconds between one player's clears
	local CLEAR_COOLDOWN = 3
	-- Seconds between sweeps for marks that have reached the end of their life
	local EXPIRY_INTERVAL = 10

	-- Whether carving is loaded from and saved to the data store
	local PERSIST = false
	-- Studio playtests keep their own store, so test carving never reaches live servers
	local STORE_NAME = if RunService:IsStudio() then "CarveChunksStudio" else "CarveChunks"
	-- Version 1 records had no times
	local STORE_VERSION = 2
	local SAVE_INTERVAL = 30 -- seconds after a chunk changes before the change is merged into the store
	local REFRESH_INTERVAL = 60 -- seconds between rereads of a chunk someone is near
	local RETRY_INTERVAL = 15 -- seconds after a failed read or write
	local UNLOAD_AFTER = 120 -- seconds a saved chunk stays in memory after the last player leaves its area
	local SYNC_TICK = 0.5
	local MAX_SYNCS_IN_FLIGHT = 4
	-- Requests of each kind left for PlayerSettings and anything else sharing the budget
	local BUDGET_RESERVE = 10
	local SHUTDOWN_WAIT = 25
	local SHUTDOWN_RETRY = 2

	type Chunk = {
		key: string,
		state: CarveData.ChunkState,
		subscribers: { [Player]: boolean },
		-- Accepted since the last broadcast, in the order they were applied
		outgoing: { CarveData.Record },
		-- IDs of the records in the store as of this server's last read or write of it; nil until the first
		base: { [string]: boolean }?,
		-- Changed here since the last write
		dirty: boolean,
		syncing: boolean,
		nextSync: number,
		failedAt: number,
		lastWatched: number,
		-- Skaters who cleared their marks since the last sync; the next write drops their saved marks too
		clearedOwners: { [number]: boolean },
	}

	type Watcher = {
		subscribed: { [string]: boolean },
		budget: number,
		budgetAt: number,
		clearedAt: number,
		trusted: Vector3?,
		trustedAt: number,
		-- The chunk the player was in at the last interest pass
		chunkX: number?,
		chunkZ: number?,
	}

	local chunks: { [string]: Chunk } = {}
	local watchers: { [Player]: Watcher } = {}

	local function chunkFor(key: string): Chunk
		local chunk = chunks[key]
		if not chunk then
			chunk = {
				key = key,
				state = CarveData.newChunk(),
				subscribers = {},
				outgoing = {},
				base = nil,
				dirty = false,
				syncing = false,
				nextSync = 0,
				failedAt = -math.huge,
				lastWatched = os.clock(),
				clearedOwners = {},
			}
			chunks[key] = chunk
		end
		return chunk
	end

	local function markDirty(chunk: Chunk)
		if not chunk.dirty then
			chunk.dirty = true
			chunk.nextSync = math.min(chunk.nextSync, os.clock() + SAVE_INTERVAL)
		end
	end

	local function rootOf(player: Player): BasePart?
		local character = player.Character
		return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	end

	-- The first message opens the chunk on the client; later pages arrive as ordinary additions
	local function sendSnapshot(player: Player, key: string, chunk: Chunk)
		local ordered = CarveData.ordered(chunk.state)
		local first = table.move(ordered, 1, math.min(SNAPSHOT_PAGE, #ordered), 1, {})
		carveSync:FireClient(player, "open", key, CarveData.encode(first))
		for start = SNAPSHOT_PAGE + 1, #ordered, SNAPSHOT_PAGE do
			local page = table.move(ordered, start, math.min(start + SNAPSHOT_PAGE - 1, #ordered), 1, {})
			carveSync:FireClient(player, "add", key, CarveData.encode(page))
		end
	end

	local function updateInterest(player: Player, watcher: Watcher)
		local root = rootOf(player)
		if not root then
			return
		end
		local cx, cz = World.chunkIndex(root.Position.X), World.chunkIndex(root.Position.Z)
		-- The window only follows a player into a chunk they're still in on the next pass. For a moment after a
		-- wrap, the server's copy of the character slides across the world, and a pass caught mid-slide would
		-- release every chunk on one side of the seam
		if cx ~= watcher.chunkX or cz ~= watcher.chunkZ then
			watcher.chunkX, watcher.chunkZ = cx, cz
			if next(watcher.subscribed) then
				return
			end
		end
		local keep: { [string]: boolean } = {}
		-- Content indices wrap, so chunks just across the seam are already in this neighbourhood
		for dx = -RELEASE_RADIUS, RELEASE_RADIUS do
			for dz = -RELEASE_RADIUS, RELEASE_RADIUS do
				local key = CarveData.chunkKey(World.wrapChunk(cx + dx), World.wrapChunk(cz + dz))
				keep[key] = true
				if
					math.abs(dx) <= INTEREST_RADIUS
					and math.abs(dz) <= INTEREST_RADIUS
					and not watcher.subscribed[key]
				then
					watcher.subscribed[key] = true
					local chunk = chunkFor(key)
					chunk.subscribers[player] = true
					sendSnapshot(player, key, chunk)
				end
			end
		end
		for key in watcher.subscribed do
			if not keep[key] then
				watcher.subscribed[key] = nil
				local chunk = chunks[key]
				if chunk then
					chunk.subscribers[player] = nil
				end
				carveSync:FireClient(player, "close", key)
			end
		end
	end

	local function isFinite(value: number): boolean
		return value == value and math.abs(value) < World.PERIOD
	end

	carveStrokes.OnServerEvent:Connect(function(player: Player, payload: any)
		local watcher = watchers[player]
		local root = rootOf(player)
		if not watcher or not root or typeof(payload) ~= "buffer" then
			return
		end
		local size = buffer.len(payload)
		if size % CarveData.WORLD_RECORD_SIZE ~= 0 or size > MAX_SEGMENTS_PER_MESSAGE * CarveData.WORLD_RECORD_SIZE then
			return
		end

		local now = os.clock()
		watcher.budget = math.min(BURST, watcher.budget + (now - watcher.budgetAt) * RATE)
		watcher.budgetAt = now

		local color = (player:GetAttribute("CarveColor") :: number?) or CarveStyle.DEFAULT_COLOR
		local stamp = os.time()
		local position = root.Position
		local trusted = if watcher.trusted and now - watcher.trustedAt <= TRUST_WINDOW then watcher.trusted else nil
		local nearCurrent = false
		-- Measured the short way round, so a blade just across the seam from the character still counts
		local function within(x: number, z: number, from: Vector3): boolean
			local offset = Vector3.new(x - from.X, 0, z - from.Z)
			return (offset + World.seamShift(offset)).Magnitude <= REACH
		end
		local function nearRoot(x: number, z: number): boolean
			if within(x, z, position) then
				nearCurrent = true
				return true
			end
			return trusted ~= nil and within(x, z, trusted)
		end

		for _, s in CarveData.decodeWorld(payload) do
			if watcher.budget < 1 then
				break
			end
			if not (isFinite(s.x1) and isFinite(s.z1) and isFinite(s.x2) and isFinite(s.z2)) then
				continue
			end
			local length = math.sqrt((s.x2 - s.x1) ^ 2 + (s.z2 - s.z1) ^ 2)
			if length < MIN_SEGMENT or length > MAX_SEGMENT or s.widthByte < MIN_WIDTH_BYTE then
				continue
			end
			if not (nearRoot(s.x1, s.z1) and nearRoot(s.x2, s.z2)) then
				continue
			end
			local record = CarveData.fromWorld(s.x1, s.z1, s.x2, s.z2, s.widthByte, color, player.UserId, stamp)
			if not record then
				continue
			end
			watcher.budget -= 1
			local chunk = chunkFor(record.chunk)
			if CarveData.insert(chunk.state, record) then
				table.insert(chunk.outgoing, record)
				markDirty(chunk)
			end
		end
		if nearCurrent then
			watcher.trusted = position
			watcher.trustedAt = now
		end
	end)

	local function broadcast()
		for key, chunk in chunks do
			if #chunk.outgoing == 0 then
				continue
			end
			local data = CarveData.encode(chunk.outgoing)
			table.clear(chunk.outgoing)
			for player in chunk.subscribers do
				carveSync:FireClient(player, "add", key, data)
			end
		end
	end

	-- Everything accepted so far goes out first, so each client removes the marks at the same point in the chunk's
	-- history as the server and every cell ends up the same everywhere
	clearCarves.OnServerEvent:Connect(function(player: Player)
		local watcher = watchers[player]
		local now = os.clock()
		if not watcher or now - watcher.clearedAt < CLEAR_COOLDOWN then
			return
		end
		watcher.clearedAt = now
		broadcast()
		for key, chunk in chunks do
			local removed = #CarveData.removeOwner(chunk.state, player.UserId) > 0
			if removed then
				for subscriber in chunk.subscribers do
					carveSync:FireClient(subscriber, "clear", key, nil, player.UserId)
				end
			end
			-- The store may hold more of their marks than this server does: carved elsewhere, or not loaded yet
			if removed or not chunk.base or chunk.syncing then
				chunk.clearedOwners[player.UserId] = true
				markDirty(chunk)
			end
		end
	end)

	-- Marks at the end of their life go everywhere at once, the same way: everything accepted so far goes out first,
	-- then each chunk's players remove them at the same point in its history
	local function expire()
		local now = os.time()
		broadcast()
		for key, chunk in chunks do
			local gone = CarveData.removeExpired(chunk.state, now)
			if #gone > 0 then
				local data = CarveData.encode(gone)
				for subscriber in chunk.subscribers do
					carveSync:FireClient(subscriber, "remove", key, data)
				end
				markDirty(chunk)
			end
		end
	end

	setCarveColor.OnServerEvent:Connect(function(player: Player, index: any)
		if typeof(index) == "number" and index % 1 == 0 and CarveStyle.PALETTE[index] then
			player:SetAttribute("CarveColor", index)
		end
	end)

	-- Persistence

	local storeOk, store = pcall(DataStoreService.GetDataStore, DataStoreService, STORE_NAME)
	if PERSIST and not storeOk then
		warn("CarveServer: data store unavailable, so carving won't be saved:", store)
	end
	local saving = PERSIST and storeOk
	local syncsInFlight = 0

	local function idSet(records: { CarveData.Record }): { [string]: boolean }
		local set = {}
		for _, record in records do
			set[record.id] = true
		end
		return set
	end

	-- A chunk's saved records, and whether the saved copy needs rewriting: it's in the old version, whose records
	-- had no times and start ageing when they're first read, or it held expired marks, which are left out
	local function readStored(key: string, value: any): ({ CarveData.Record }, boolean)
		if type(value) ~= "table" or typeof(value.records) ~= "buffer" then
			return {}, false
		end
		local now = os.time()
		local records
		if value.version == STORE_VERSION then
			records = CarveData.decode(value.records, key)
		elseif value.version == 1 then
			records = CarveData.decodeVersion1(value.records, key, now)
		else
			return {}, false
		end
		local live = {}
		for _, record in records do
			if not CarveData.expired(record, now) then
				table.insert(live, record)
			end
		end
		return live, value.version ~= STORE_VERSION or #live < #records
	end

	-- A sync's outcome, worked out against the store's records as just read
	type Merge = {
		read: { CarveData.Record },
		-- The store's records with this server's changes merged in, oldest first within each cell
		merged: { CarveData.Record },
		-- Whether this server's changes mean the store needs writing
		changed: boolean,
		-- Carved elsewhere since this server last saw the store
		added: { CarveData.Record },
		-- Removed elsewhere since this server last saw the store
		removed: { [string]: boolean },
	}

	local function merge(chunk: Chunk, read: { CarveData.Record }): Merge
		local base = chunk.base or {}
		local held = chunk.state.records
		local readIds = idSet(read)
		local merged, added, removed = {}, {}, {}
		local changed = false
		for _, record in read do
			if held[record.id] then
				table.insert(merged, record)
			elseif base[record.id] or chunk.clearedOwners[record.owner] then
				-- Removed here: cleared, or pushed out of a full cell
				changed = true
			else
				table.insert(merged, record)
				table.insert(added, record)
			end
		end
		for _, record in CarveData.ordered(chunk.state) do
			if readIds[record.id] then
				continue
			elseif base[record.id] then
				removed[record.id] = true
			else
				table.insert(merged, record)
				changed = true
			end
		end
		return { read = read, merged = merged, changed = changed, added = added, removed = removed }
	end

	-- Brings the chunk in line with the store: removes what was removed elsewhere, then adds what was carved
	-- elsewhere, telling subscribers in the same order so their copies stay identical
	local function apply(chunk: Chunk, result: Merge, wrote: boolean)
		chunk.base = idSet(if wrote then result.merged else result.read)
		if not wrote and result.changed then
			markDirty(chunk)
		end
		if next(result.removed) then
			broadcast()
			local gone = CarveData.removeIds(chunk.state, result.removed)
			if #gone > 0 then
				local data = CarveData.encode(gone)
				for player in chunk.subscribers do
					carveSync:FireClient(player, "remove", chunk.key, data)
				end
			end
		end
		for _, record in result.added do
			-- Cleared while the sync was under way; the next write takes it out of the store
			if chunk.clearedOwners[record.owner] then
				markDirty(chunk)
				continue
			end
			local inserted, evicted = CarveData.insert(chunk.state, record)
			if inserted then
				table.insert(chunk.outgoing, record)
			end
			if evicted then
				markDirty(chunk)
			end
		end
		table.clear(chunk.clearedOwners)
	end

	-- Reads the chunk's saved records, or merges this server's changes into them if it has any
	local function sync(chunk: Chunk)
		chunk.syncing = true
		syncsInFlight += 1
		local write = chunk.dirty
		chunk.dirty = false
		local result: Merge? = nil
		local wrote = false
		local ok, err = pcall(function()
			if write then
				store:UpdateAsync(chunk.key, function(old)
					local read, stale = readStored(chunk.key, old)
					local attempt = merge(chunk, read)
					attempt.changed = attempt.changed or stale
					result = attempt
					wrote = attempt.changed
					if not attempt.changed then
						return nil
					end
					return { version = STORE_VERSION, records = CarveData.encode(attempt.merged) }
				end)
			else
				local read, stale = readStored(chunk.key, store:GetAsync(chunk.key))
				local attempt = merge(chunk, read)
				attempt.changed = attempt.changed or stale
				result = attempt
			end
		end)
		syncsInFlight -= 1
		chunk.syncing = false
		if ok and result then
			apply(chunk, result, wrote)
			chunk.nextSync = os.clock() + (if chunk.dirty then SAVE_INTERVAL else REFRESH_INTERVAL)
		else
			warn("CarveServer: couldn't sync chunk", chunk.key, err)
			chunk.dirty = chunk.dirty or write
			chunk.failedAt = os.clock()
			chunk.nextSync = os.clock() + RETRY_INTERVAL
		end
	end

	local function due(chunk: Chunk, now: number): boolean
		if chunk.syncing or now < chunk.nextSync then
			return false
		end
		return chunk.base == nil or chunk.dirty or next(chunk.subscribers) ~= nil
	end

	-- First loads of chunks someone is near come first, then other first loads, then saves, then rereads
	local function priority(chunk: Chunk): number
		if chunk.base == nil then
			return if next(chunk.subscribers) then 0 else 1
		end
		return if chunk.dirty then 2 else 3
	end

	local function budgetFor(chunk: Chunk): number
		local kind = if chunk.dirty then Enum.DataStoreRequestType.UpdateAsync else Enum.DataStoreRequestType.GetAsync
		return DataStoreService:GetRequestBudgetForRequestType(kind)
	end

	local function schedule()
		local now = os.clock()
		local waiting: { Chunk } = {}
		for key, chunk in chunks do
			if next(chunk.subscribers) then
				chunk.lastWatched = now
			elseif
				chunk.base
				and not chunk.dirty
				and not chunk.syncing
				and #chunk.outgoing == 0
				and now - chunk.lastWatched > UNLOAD_AFTER
			then
				chunks[key] = nil
				continue
			end
			if due(chunk, now) then
				table.insert(waiting, chunk)
			end
		end
		table.sort(waiting, function(a, b)
			local pa, pb = priority(a), priority(b)
			return pa < pb or (pa == pb and a.nextSync < b.nextSync)
		end)
		for _, chunk in waiting do
			if syncsInFlight >= MAX_SYNCS_IN_FLIGHT or budgetFor(chunk) <= BUDGET_RESERVE then
				break
			end
			task.spawn(sync, chunk)
		end
	end

	-- Unsaved changes are written before the server closes, retrying failures until SHUTDOWN_WAIT runs out
	game:BindToClose(function()
		if not saving then
			return
		end
		local deadline = os.clock() + SHUTDOWN_WAIT
		while os.clock() < deadline do
			local pending = false
			for _, chunk in chunks do
				if chunk.syncing then
					pending = true
				elseif chunk.dirty then
					pending = true
					if os.clock() - chunk.failedAt > SHUTDOWN_RETRY then
						task.spawn(sync, chunk)
					end
				end
			end
			if not pending then
				break
			end
			task.wait(0.2)
		end
	end)

	-- PlayerSettings gives each player their saved or random CarveColor; until it does, records fall
	-- back to the default
	local function watch(player: Player)
		watchers[player] =
			{ subscribed = {}, budget = BURST, budgetAt = os.clock(), clearedAt = -math.huge, trustedAt = -math.huge }
	end

	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(player)
		local watcher = watchers[player]
		watchers[player] = nil
		if watcher then
			for key in watcher.subscribed do
				local chunk = chunks[key]
				if chunk then
					chunk.subscribers[player] = nil
				end
			end
		end
	end)

	task.spawn(function()
		while true do
			for player, watcher in watchers do
				updateInterest(player, watcher)
			end
			task.wait(INTEREST_INTERVAL)
		end
	end)
	task.spawn(function()
		while true do
			broadcast()
			task.wait(BROADCAST_INTERVAL)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(EXPIRY_INTERVAL)
			expire()
		end
	end)
	if saving then
		task.spawn(function()
			while true do
				schedule()
				task.wait(SYNC_TICK)
			end
		end)
	end
end

return CarveServer
