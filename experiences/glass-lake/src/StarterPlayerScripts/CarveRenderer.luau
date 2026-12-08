--!strict
-- Keeps the carve records of chunks near the local player, applying the same per-cell overwrite as the
-- server so both hold the same marks, and draws them as pooled parts within a budget set by the player's
-- graphics quality. Only marks within DRAW_DISTANCE of the camera's focus are drawn; farther out they'd be
-- thinner than a pixel. The budget goes to 64-stud blocks nearest first, the skater's own marks before other
-- skaters', so when it runs out the block at the edge keeps its newest marks and farther blocks go undrawn.
-- Blocks already drawn hold their place until they're clearly farther than the next ones, so marks at the
-- edge don't trade places as the camera moves, and fresh marks are only drawn where they'll stay. Marks age
-- (CarveStyle.decay): their color drains over their first minutes and they fade out at the end of their life.
-- Other skaters' marks show at the local player's chosen fade, and the overhead view can light marks up so
-- they read from high above

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
local CarveStyle = require(ReplicatedStorage:WaitForChild("CarveStyle"))
local CarveData = require(ReplicatedStorage:WaitForChild("CarveData"))
local carveSync = ReplicatedStorage:WaitForChild("CarveSync") :: RemoteEvent

-- Most marks drawn at once, across every chunk, at each of the graphics quality levels 1 to 10. Automatic doesn't
-- say which level it has picked, so there phones and tablets draw AUTO_TOUCH_MARKS and everything else AUTO_MARKS
local MARKS_BY_QUALITY = { 1000, 1500, 2000, 2500, 3000, 4000, 5000, 6000, 7000, 8000 }
local AUTO_MARKS = 8000
local AUTO_TOUCH_MARKS = 3000
-- Studs from the camera's focus to the farthest block center drawn. The overhead view (the MapView player
-- attribute) looks straight down from up to 480 studs, so it draws as far as it can see
local DRAW_DISTANCE = 300
local MAP_DRAW_DISTANCE = 480
-- The budget is shared out in square blocks this many studs across
local BLOCK_SIZE = 64
-- Blocks already drawn count as this much nearer when sharing out the budget
local STICKY = BLOCK_SIZE / 2
-- Parts drawn or released, and records looked over, per frame while catching up, so a dense chunk arriving
-- never causes a hitch
local WORK_PER_FRAME = 400
local SCAN_PER_FRAME = 20000
local REFRESH_INTERVAL = 0.5
-- Batches this small are fresh carving, drawn the moment they arrive; larger ones are existing marks
local LIVE_BATCH = 64
local POOL_LIMIT = 2000
-- Seconds between restyles of marks that are still ageing
local DECAY_STEP = 2
-- Lit marks are this much wider and more opaque; with "mine" lit, other skaters' marks dim by HIGHLIGHT_DIM
local HIGHLIGHT_WIDTH = 3
local HIGHLIGHT_OPACITY = 1.6
local HIGHLIGHT_DIM = 0.35

-- Which marks the overhead view lights up
export type Highlight = "none" | "mine" | "everyone"

type Block = {
	chunk: ClientChunk,
	-- Cell coordinates of the block's first cell
	cellX: number,
	cellZ: number,
	-- Center relative to the chunk's origin
	centerX: number,
	centerZ: number,
	-- Records here carved by the local player, and by everyone else
	mine: number,
	others: number,
	-- How many of each the budget allows
	mineAllowance: number,
	othersAllowance: number,
	-- Within the budget with some left over, so marks carved here are drawn as they arrive
	open: boolean,
	-- Distance used to order blocks at the last budget pass; math.huge when out of range
	rank: number,
}

type ClientChunk = {
	wx: number,
	wz: number,
	state: CarveData.ChunkState,
	parts: { [string]: BasePart },
	blocks: { Block },
	-- When each record arrived, counting up across chunks; breaks ties between marks carved in the same second
	arrival: { [string]: number },
	originX: number,
	originZ: number,
}

local player = Players.LocalPlayer
local gameSettings = UserSettings():GetService("UserGameSettings")
local CHUNK = World.CHUNK_SIZE
local CELLS_PER_AXIS = CHUNK // CarveData.CELL_SIZE
local CELLS_PER_BLOCK = BLOCK_SIZE // CarveData.CELL_SIZE
local BLOCKS_PER_AXIS = CHUNK // BLOCK_SIZE

local folder = Instance.new("Folder")
folder.Name = "CarveMarks"
folder.Parent = workspace

local chunks: { [string]: ClientChunk } = {}
-- Blocks whose drawn marks may not match their allowances
local dirty: { [Block]: boolean } = {}
local pool: { BasePart } = {}
local arrivals = 0
local lastRefresh = 0
local lastDecay = 0
local playerChunkX: number?, playerChunkZ: number? = nil, nil
-- 1 shows other skaters' marks as carved; 0 doesn't draw them at all
local othersOpacity = 1
local highlight: Highlight = "none"

local function markBudget(): number
	local level = gameSettings.SavedQualityLevel.Value
	if level >= 1 then
		return MARKS_BY_QUALITY[math.min(level, #MARKS_BY_QUALITY)]
	end
	return if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		then AUTO_TOUCH_MARKS
		else AUTO_MARKS
end
local maxMarks = markBudget()

local CarveRenderer = {}
-- Called with each record ID the server confirms, so the carving client can retire its instant copy
CarveRenderer.onConfirmed = nil :: ((id: string) -> ())?

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local function currentChunk(): (number, number)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return playerChunkX or 0, playerChunkZ or 0
	end
	return World.chunkIndex(root.Position.X), World.chunkIndex(root.Position.Z)
end

-- Placement of wrapped index `w` nearest to the player's chunk index
local function placementOf(w: number, near: number): number
	return w + World.CHUNKS_PER_AXIS * math.round((near - w) / World.CHUNKS_PER_AXIS)
end

local function acquire(): BasePart
	return table.remove(pool) or CarveStyle.makePart(Vector3.zero, 0, 0, CarveStyle.WIDTH)
end

local function release(part: BasePart)
	if #pool < POOL_LIMIT then
		part.Parent = nil
		table.insert(pool, part)
	else
		part:Destroy()
	end
end

local function isMine(record: CarveData.Record): boolean
	return record.owner == player.UserId
end

local function visible(record: CarveData.Record, now: number): boolean
	return (othersOpacity > 0 or isMine(record)) and not CarveData.expired(record, now)
end

-- Whether a mark is still changing look at server time `now`: losing its glow, or fading out
local function ageing(record: CarveData.Record, now: number): boolean
	local age = now - record.time
	return age < CarveStyle.GLOW_LIFE or age > CarveStyle.LIFETIME - CarveStyle.FADE_TIME
end

-- Width, color, transparency, and local fade of a drawn mark under its age and the current look
local function style(part: BasePart, record: CarveData.Record, now: number)
	local mine = isMine(record)
	local glow, presence = CarveStyle.decay(now - record.time)
	local width = CarveData.width(record.widthByte)
	local opacity = (1 - CarveStyle.TRANSPARENCY) * width / CarveStyle.WIDTH * presence
	if highlight == "everyone" or (highlight == "mine" and mine) then
		width *= HIGHLIGHT_WIDTH
		opacity = math.min(1, opacity * HIGHLIGHT_OPACITY)
	end
	local fade = if mine then 1 else othersOpacity
	if highlight == "mine" and not mine then
		fade *= HIGHLIGHT_DIM
	end
	part.Size = Vector3.new(width, CarveStyle.THICKNESS, part.Size.Z)
	part.Color = CarveStyle.agedColor(record.color, glow)
	part.Transparency = 1 - opacity
	part.LocalTransparencyModifier = 1 - fade
end

local function draw(chunk: ClientChunk, record: CarveData.Record, now: number)
	if chunk.parts[record.id] then
		return
	end
	local from, to = CarveData.endpoints(record, chunk.originX, chunk.originZ)
	local mid, angle, length = CarveStyle.segment(from, to)
	local part = acquire()
	CarveStyle.place(part, mid, angle, length + CarveStyle.OVERLAP, CarveData.width(record.widthByte))
	style(part, record, now)
	part.Parent = folder
	chunk.parts[record.id] = part
end

local function undraw(chunk: ClientChunk, id: string): boolean
	local part = chunk.parts[id]
	if not part then
		return false
	end
	chunk.parts[id] = nil
	release(part)
	return true
end

local function blockOf(chunk: ClientChunk, record: CarveData.Record): Block
	local cellX, cellZ = record.cell // CELLS_PER_AXIS, record.cell % CELLS_PER_AXIS
	return chunk.blocks[(cellX // CELLS_PER_BLOCK) * BLOCKS_PER_AXIS + cellZ // CELLS_PER_BLOCK + 1]
end

-- Adds `delta` to the count of the record's kind in its block, and returns the block
local function tally(chunk: ClientChunk, record: CarveData.Record, delta: number): Block
	local block = blockOf(chunk, record)
	if isMine(record) then
		block.mine += delta
	else
		block.others += delta
	end
	return block
end

local function hasAllowance(block: Block): boolean
	return block.mineAllowance > 0 or block.othersAllowance > 0
end

-- Whether the budget leaves out some of the block's visible marks, so which ones are drawn depends on their age
local function partial(block: Block): boolean
	return block.mineAllowance < block.mine or (othersOpacity > 0 and block.othersAllowance < block.others)
end

local function blockRecords(block: Block): { CarveData.Record }
	local cells = block.chunk.state.cells
	local list = {}
	for x = block.cellX, block.cellX + CELLS_PER_BLOCK - 1 do
		for z = block.cellZ, block.cellZ + CELLS_PER_BLOCK - 1 do
			local cell = cells[x * CELLS_PER_AXIS + z]
			if cell then
				table.move(cell, 1, #cell, #list + 1, list)
			end
		end
	end
	return list
end

local function addRecords(chunk: ClientChunk, records: { CarveData.Record }, live: boolean)
	local now = serverNow()
	for _, record in records do
		local added, evicted = CarveData.insert(chunk.state, record)
		if evicted then
			-- Its slot stays empty until the next budget change, so a mark already dropped doesn't come back
			tally(chunk, evicted, -1)
			undraw(chunk, evicted.id)
			chunk.arrival[evicted.id] = nil
		end
		if added then
			arrivals += 1
			chunk.arrival[record.id] = arrivals
			local block = tally(chunk, record, 1)
			local mine = isMine(record)
			local room = block.open or (if mine then block.mineAllowance else block.othersAllowance) > 0
			if live and room and visible(record, now) then
				draw(chunk, record, now)
				-- Fresh marks keep their place until the next budget pass decides otherwise
				if mine then
					block.mineAllowance += 1
				else
					block.othersAllowance += 1
				end
			elseif hasAllowance(block) then
				dirty[block] = true
			end
		end
		if CarveRenderer.onConfirmed then
			CarveRenderer.onConfirmed(record.id)
		end
	end
	if not live then
		lastRefresh = 0
	end
end

local function closeChunk(key: string)
	local chunk = chunks[key]
	if not chunk then
		return
	end
	chunks[key] = nil
	for id in chunk.parts do
		undraw(chunk, id)
	end
	for _, block in chunk.blocks do
		dirty[block] = nil
	end
end

local function openChunk(key: string): ClientChunk
	closeChunk(key)
	local wx, wz = string.match(key, "^(%d+),(%d+)$")
	local cx, cz = currentChunk()
	local chunk: ClientChunk = {
		wx = tonumber(wx) :: number,
		wz = tonumber(wz) :: number,
		state = CarveData.newChunk(),
		parts = {},
		blocks = {},
		arrival = {},
		originX = 0,
		originZ = 0,
	}
	for bx = 0, BLOCKS_PER_AXIS - 1 do
		for bz = 0, BLOCKS_PER_AXIS - 1 do
			table.insert(chunk.blocks, {
				chunk = chunk,
				cellX = bx * CELLS_PER_BLOCK,
				cellZ = bz * CELLS_PER_BLOCK,
				centerX = (bx + 0.5) * BLOCK_SIZE,
				centerZ = (bz + 0.5) * BLOCK_SIZE,
				mine = 0,
				others = 0,
				mineAllowance = 0,
				othersAllowance = 0,
				open = false,
				rank = math.huge,
			})
		end
	end
	chunk.originX = placementOf(chunk.wx, cx) * CHUNK
	chunk.originZ = placementOf(chunk.wz, cz) * CHUNK
	chunks[key] = chunk
	lastRefresh = 0
	return chunk
end

-- Undraws records the server removed: cleared by their skater, expired, or removed on another server
local function forget(chunk: ClientChunk, removed: { CarveData.Record })
	for _, record in removed do
		undraw(chunk, record.id)
		chunk.arrival[record.id] = nil
		local block = tally(chunk, record, -1)
		-- Older marks the removed ones were crowding out of the budget can show now
		if hasAllowance(block) then
			dirty[block] = true
		end
	end
	lastRefresh = 0
end

carveSync.OnClientEvent:Connect(function(kind: string, key: string, data: buffer?, owner: number?)
	if kind == "open" then
		local chunk = openChunk(key)
		if data then
			addRecords(chunk, CarveData.decode(data, key), false)
		end
	elseif kind == "add" then
		local chunk = chunks[key]
		if chunk and data then
			local records = CarveData.decode(data, key)
			addRecords(chunk, records, #records <= LIVE_BATCH)
		end
	elseif kind == "close" then
		closeChunk(key)
	elseif kind == "clear" then
		local chunk = chunks[key]
		if chunk and owner then
			forget(chunk, CarveData.removeOwner(chunk.state, owner))
		end
	elseif kind == "remove" then
		local chunk = chunks[key]
		if chunk and data then
			local ids = {}
			for _, record in CarveData.decode(data, key) do
				ids[record.id] = true
			end
			forget(chunk, CarveData.removeIds(chunk.state, ids))
		end
	end
end)

-- After a wrap (or crossing into a new chunk) each chunk may be nearest to the player at a different
-- placement of the wrapping world, so its marks move there
local function updatePlacements(): boolean
	local cx, cz = currentChunk()
	if cx == playerChunkX and cz == playerChunkZ then
		return false
	end
	playerChunkX, playerChunkZ = cx, cz
	for _, chunk in chunks do
		local ox = placementOf(chunk.wx, cx) * CHUNK
		local oz = placementOf(chunk.wz, cz) * CHUNK
		if ox ~= chunk.originX or oz ~= chunk.originZ then
			local shift = Vector3.new(ox - chunk.originX, 0, oz - chunk.originZ)
			chunk.originX, chunk.originZ = ox, oz
			local parts, targets = {}, {}
			for _, part in chunk.parts do
				table.insert(parts, part)
				table.insert(targets, part.CFrame + shift)
			end
			if #parts > 0 then
				workspace:BulkMoveTo(parts, targets, Enum.BulkMoveMode.FireCFrameChanged)
			end
		end
	end
	return true
end

local function byRank(a: Block, b: Block): boolean
	return a.rank < b.rank
end

local function setAllowances(block: Block, mine: number, others: number)
	if mine ~= block.mineAllowance or others ~= block.othersAllowance then
		block.mineAllowance = mine
		block.othersAllowance = others
		dirty[block] = true
	end
end

-- Shares the mark budget out between the blocks in range, nearest first: the local player's own marks, then
-- everyone else's with what's left, so lowering the graphics quality drops other skaters' marks before the
-- player's own
local function refresh()
	local focus = (workspace.CurrentCamera :: Camera).Focus.Position
	local reach = if player:GetAttribute("MapView") then MAP_DRAW_DISTANCE else DRAW_DISTANCE
	local inRange: { Block } = {}
	for _, chunk in chunks do
		for _, block in chunk.blocks do
			-- Measured the short way round: until the camera's next frame after a wrap, its focus is still on the
			-- far side of the seam
			local offset =
				Vector3.new(chunk.originX + block.centerX - focus.X, 0, chunk.originZ + block.centerZ - focus.Z)
			local rank = (offset + World.seamShift(offset)).Magnitude
			if block.open or hasAllowance(block) then
				rank -= STICKY
			end
			if rank <= reach then
				block.rank = rank
				table.insert(inRange, block)
			else
				block.rank = math.huge
				setAllowances(block, 0, 0)
				block.open = false
			end
		end
	end
	table.sort(inRange, byRank)

	local remaining = maxMarks
	local mineAllowances: { [Block]: number } = {}
	for _, block in inRange do
		local allowance = math.min(block.mine, remaining)
		mineAllowances[block] = allowance
		remaining -= allowance
	end
	for _, block in inRange do
		local others = if othersOpacity > 0 then math.min(block.others, remaining) else 0
		remaining -= others
		setAllowances(block, mineAllowances[block], others)
		block.open = remaining > 0
	end
end

-- Draws the block's newest visible marks within its allowances, the local player's and everyone else's, and
-- releases the rest, spending at most `work` part changes. Returns the part changes made and the records
-- looked over
local function reconcile(block: Block, work: number, now: number): (number, number)
	local chunk = block.chunk
	local records = blockRecords(block)
	if partial(block) then
		local arrival = chunk.arrival
		table.sort(records, function(a, b)
			if a.time ~= b.time then
				return a.time > b.time
			end
			return (arrival[a.id] or 0) > (arrival[b.id] or 0)
		end)
	end
	local used, mineRank, othersRank = 0, 0, 0
	for _, record in records do
		local wanted = false
		if visible(record, now) then
			if isMine(record) then
				mineRank += 1
				wanted = mineRank <= block.mineAllowance
			else
				othersRank += 1
				wanted = othersRank <= block.othersAllowance
			end
		end
		if wanted and not chunk.parts[record.id] then
			draw(chunk, record, now)
			used += 1
		elseif not wanted and undraw(chunk, record.id) then
			used += 1
		end
		if used >= work then
			return used, #records
		end
	end
	dirty[block] = nil
	return used, #records
end

-- Restyles the marks that are still ageing. A mark at the end of its life has faded out completely, and keeps its
-- place in the budget until the server's sweep removes it
local function decay(now: number)
	for _, chunk in chunks do
		for id, part in chunk.parts do
			local record = chunk.state.records[id]
			if record and ageing(record, now) then
				style(part, record, now)
			end
		end
	end
end

gameSettings:GetPropertyChangedSignal("SavedQualityLevel"):Connect(function()
	maxMarks = markBudget()
	lastRefresh = 0
end)

-- A wrap can land after this frame's Heartbeat, so placements are checked again before the frame is drawn
RunService.PreRender:Connect(function()
	if updatePlacements() then
		lastRefresh = 0
	end
end)

RunService.Heartbeat:Connect(function()
	debug.profilebegin("Carve placements")
	local moved = updatePlacements()
	debug.profileend()
	local clock = os.clock()
	local now = serverNow()
	if moved or clock - lastRefresh >= REFRESH_INTERVAL then
		lastRefresh = clock
		debug.profilebegin("Carve refresh")
		refresh()
		debug.profileend()
	end
	if clock - lastDecay >= DECAY_STEP then
		lastDecay = clock
		debug.profilebegin("Carve decay")
		decay(now)
		debug.profileend()
	end
	if next(dirty) then
		debug.profilebegin("Carve reconcile")
		-- Nearest first, so a backlog fills in from the skater outward
		local queue: { Block } = {}
		for block in dirty do
			table.insert(queue, block)
		end
		table.sort(queue, byRank)
		local work, scan = WORK_PER_FRAME, SCAN_PER_FRAME
		for _, block in queue do
			if work <= 0 or scan <= 0 then
				break
			end
			local used, scanned = reconcile(block, work, now)
			work -= used
			scan -= scanned
		end
		debug.profileend()
	end
end)

-- Re-applies the look to every drawn mark and rebalances the budget, since hidden marks don't use it
local function restyle()
	local now = serverNow()
	for _, chunk in chunks do
		for id, part in chunk.parts do
			local record = chunk.state.records[id]
			if record then
				style(part, record, now)
			end
		end
	end
	lastRefresh = 0
end

-- How strongly other skaters' marks show for the local player, from 1 (as carved) to 0 (not drawn at all)
function CarveRenderer.setOthersOpacity(value: number)
	value = math.clamp(value, 0, 1)
	if value ~= othersOpacity then
		othersOpacity = value
		restyle()
	end
end

-- Lit marks are drawn wider and brighter, for the overhead view
function CarveRenderer.setHighlight(value: Highlight)
	if value ~= highlight then
		highlight = value
		restyle()
	end
end

function CarveRenderer.stats(): { chunks: number, records: number, drawn: number, budget: number }
	local count, records, drawn = 0, 0, 0
	for _, chunk in chunks do
		count += 1
		records += chunk.state.count
		for _ in chunk.parts do
			drawn += 1
		end
	end
	return { chunks = count, records = records, drawn = drawn, budget = maxMarks }
end

return CarveRenderer
