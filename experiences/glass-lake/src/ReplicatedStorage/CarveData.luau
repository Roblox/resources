--!strict
-- Compact carve records, shared by the server, the carving client, and the renderer so they all agree on
-- what's carved. A record is a segment in chunk-local coordinates quantized to 1/100 stud, plus a width
-- byte, a palette color byte, the user ID of the skater who carved it, and when the server took it. Its
-- endpoints double as its ID, so identical marks from any source merge into one; that makes combining the
-- same chunk from several servers a plain set union

local World = require(script.Parent:WaitForChild("InfiniteWorld"))
local CarveStyle = require(script.Parent:WaitForChild("CarveStyle"))

local CarveData = {}

-- Bytes per record as stored and streamed: x1, z1, x2, z2 as u16, width and palette color as u8, the record's
-- owner as a u16 index into the owner list at the start of the message, then when it was carved as u32 Unix
-- seconds
CarveData.RECORD_SIZE = 16
-- Records saved before they had times: the same without the time
local VERSION_1_RECORD_SIZE = 12
-- The owner list: a u16 count, then each user ID as f64, since user IDs outgrow 32 bits
local OWNER_SIZE = 8
-- Bytes per segment a carving client sends: world x1, z1, x2, z2 as f32 plus width as u8
CarveData.WORLD_RECORD_SIZE = 17

-- Chunk-local coordinates are offset so endpoints slightly outside their chunk still fit in a u16
local OFFSET = 16
local SCALE = 100
local MAX_QUANTIZED = 65535

-- The ice is divided into cells that each keep their newest CELL_CAPACITY marks, so only heavily skated
-- spots ever overwrite older carving; everywhere else, marks stay
CarveData.CELL_SIZE = 8
CarveData.CELL_CAPACITY = 24
local CELLS_PER_AXIS = World.CHUNK_SIZE // CarveData.CELL_SIZE

export type Record = {
	id: string,
	-- Content key of the chunk, "wx,wz"
	chunk: string,
	qx1: number,
	qz1: number,
	qx2: number,
	qz2: number,
	widthByte: number,
	-- Index into CarveStyle.PALETTE
	color: number,
	-- User ID of the skater who carved it; the first to carve an identical mark keeps it
	owner: number,
	-- Server time it was carved, in Unix seconds
	time: number,
	cell: number,
}

export type ChunkState = {
	records: { [string]: Record },
	-- Oldest first within each cell
	cells: { [number]: { Record } },
	count: number,
}

function CarveData.chunkKey(wx: number, wz: number): string
	return wx .. "," .. wz
end

local scratch = buffer.create(4)

-- Values sent as f32 lose precision; clients compute IDs from the same rounded values the server reads
function CarveData.toF32(value: number): number
	buffer.writef32(scratch, 0, value)
	return buffer.readf32(scratch, 0)
end

function CarveData.widthByte(width: number): number
	return math.clamp(math.round(width / CarveStyle.WIDTH * 255), 1, 255)
end

function CarveData.width(widthByte: number): number
	return widthByte / 255 * CarveStyle.WIDTH
end

local function quantize(value: number): number?
	local q = math.round((value + OFFSET) * SCALE)
	if q < 0 or q > MAX_QUANTIZED then
		return nil
	end
	return q
end

local function dequantize(q: number): number
	return q / SCALE - OFFSET
end

local function build(
	chunk: string,
	qx1: number,
	qz1: number,
	qx2: number,
	qz2: number,
	widthByte: number,
	color: number,
	owner: number,
	time: number
): Record
	local midX = dequantize((qx1 + qx2) / 2)
	local midZ = dequantize((qz1 + qz2) / 2)
	local cellX = math.clamp(midX // CarveData.CELL_SIZE, 0, CELLS_PER_AXIS - 1)
	local cellZ = math.clamp(midZ // CarveData.CELL_SIZE, 0, CELLS_PER_AXIS - 1)
	return {
		id = string.pack("<I2I2I2I2", qx1, qz1, qx2, qz2),
		chunk = chunk,
		qx1 = qx1,
		qz1 = qz1,
		qx2 = qx2,
		qz2 = qz2,
		widthByte = widthByte,
		color = color,
		owner = owner,
		time = time,
		cell = cellX * CELLS_PER_AXIS + cellZ,
	}
end

-- Record for a world-space segment, assigned to the chunk under its midpoint, plus that chunk's placement
-- indices (which placement of the wrapping world the coordinates were relative to). Only the server knows
-- `time`; a client predicting its own record leaves it out
function CarveData.fromWorld(
	x1: number,
	z1: number,
	x2: number,
	z2: number,
	widthByte: number,
	color: number,
	owner: number,
	time: number?
): (Record?, number, number)
	local cx = World.chunkIndex((x1 + x2) / 2)
	local cz = World.chunkIndex((z1 + z2) / 2)
	local ox, oz = cx * World.CHUNK_SIZE, cz * World.CHUNK_SIZE
	local qx1, qz1 = quantize(x1 - ox), quantize(z1 - oz)
	local qx2, qz2 = quantize(x2 - ox), quantize(z2 - oz)
	if not (qx1 and qz1 and qx2 and qz2) then
		return nil, cx, cz
	end
	local chunk = CarveData.chunkKey(World.wrapChunk(cx), World.wrapChunk(cz))
	return build(chunk, qx1, qz1, qx2, qz2, widthByte, color, owner, time or 0), cx, cz
end

-- World endpoints of a record drawn at the placement whose origin is (originX, originZ)
function CarveData.endpoints(record: Record, originX: number, originZ: number): (Vector3, Vector3)
	local y = World.ICE_Y
	return Vector3.new(originX + dequantize(record.qx1), y, originZ + dequantize(record.qz1)),
		Vector3.new(originX + dequantize(record.qx2), y, originZ + dequantize(record.qz2))
end

function CarveData.newChunk(): ChunkState
	return { records = {}, cells = {}, count = 0 }
end

-- Adds a record unless an identical one exists. Returns whether it was added, and the record it pushed out
-- of a full cell, if any. The server and every client apply this in the same order, so they stay identical
function CarveData.insert(state: ChunkState, record: Record): (boolean, Record?)
	if state.records[record.id] then
		return false, nil
	end
	state.records[record.id] = record
	state.count += 1
	local cell = state.cells[record.cell]
	if not cell then
		cell = {}
		state.cells[record.cell] = cell
	end
	table.insert(cell, record)
	if #cell > CarveData.CELL_CAPACITY then
		local evicted = table.remove(cell, 1) :: Record
		state.records[evicted.id] = nil
		state.count -= 1
		return true, evicted
	end
	return true, nil
end

-- Every record, in an order that rebuilds the same cells when inserted into an empty state
function CarveData.ordered(state: ChunkState): { Record }
	local list = {}
	for _, cell in state.cells do
		for _, record in cell do
			table.insert(list, record)
		end
	end
	return list
end

-- Removes every record `doomed` picks, keeping the order within each cell, and returns them. The server and
-- every client holding the chunk apply removals at the same point in its history, so they stay identical
local function removeWhere(state: ChunkState, doomed: (Record) -> boolean): { Record }
	local removed = {}
	for index, cell in state.cells do
		local kept = {}
		for _, record in cell do
			if doomed(record) then
				state.records[record.id] = nil
				table.insert(removed, record)
			else
				table.insert(kept, record)
			end
		end
		state.cells[index] = if #kept > 0 then kept else nil
	end
	state.count -= #removed
	return removed
end

-- Removes every record carved by `owner`
function CarveData.removeOwner(state: ChunkState, owner: number): { Record }
	return removeWhere(state, function(record)
		return record.owner == owner
	end)
end

-- Removes the records whose IDs are keys of `ids`
function CarveData.removeIds(state: ChunkState, ids: { [string]: any }): { Record }
	return removeWhere(state, function(record)
		return ids[record.id] ~= nil
	end)
end

-- Whether a record has outlived CarveStyle.LIFETIME at server time `now`
function CarveData.expired(record: Record, now: number): boolean
	return now - record.time >= CarveStyle.LIFETIME
end

-- Removes every record that has expired at server time `now`
function CarveData.removeExpired(state: ChunkState, now: number): { Record }
	return removeWhere(state, function(record)
		return CarveData.expired(record, now)
	end)
end

function CarveData.encode(records: { Record }): buffer
	local owners: { number } = {}
	local ownerIndex: { [number]: number } = {}
	for _, record in records do
		if not ownerIndex[record.owner] then
			table.insert(owners, record.owner)
			ownerIndex[record.owner] = #owners - 1
		end
	end
	local header = 2 + #owners * OWNER_SIZE
	local size = CarveData.RECORD_SIZE
	local out = buffer.create(header + #records * size)
	buffer.writeu16(out, 0, #owners)
	for i, owner in owners do
		buffer.writef64(out, 2 + (i - 1) * OWNER_SIZE, owner)
	end
	for i, record in records do
		local at = header + (i - 1) * size
		buffer.writeu16(out, at, record.qx1)
		buffer.writeu16(out, at + 2, record.qz1)
		buffer.writeu16(out, at + 4, record.qx2)
		buffer.writeu16(out, at + 6, record.qz2)
		buffer.writeu8(out, at + 8, record.widthByte)
		buffer.writeu8(out, at + 9, record.color)
		buffer.writeu16(out, at + 10, ownerIndex[record.owner])
		buffer.writeu32(out, at + 12, record.time)
	end
	return out
end

-- Records of `size` bytes each, carved at `time` if they don't say
local function decodeRecords(data: buffer, chunk: string, size: number, time: number?): { Record }
	local records = {}
	local length = buffer.len(data)
	if length < 2 then
		return records
	end
	local header = 2 + buffer.readu16(data, 0) * OWNER_SIZE
	for at = header, length - size, size do
		local ownerAt = 2 + buffer.readu16(data, at + 10) * OWNER_SIZE
		local owner = if ownerAt < header then buffer.readf64(data, ownerAt) else 0
		table.insert(
			records,
			build(
				chunk,
				buffer.readu16(data, at),
				buffer.readu16(data, at + 2),
				buffer.readu16(data, at + 4),
				buffer.readu16(data, at + 6),
				buffer.readu8(data, at + 8),
				buffer.readu8(data, at + 9),
				owner,
				time or buffer.readu32(data, at + 12)
			)
		)
	end
	return records
end

function CarveData.decode(data: buffer, chunk: string): { Record }
	return decodeRecords(data, chunk, CarveData.RECORD_SIZE)
end

-- Records saved before they had times, taken as carved at `time`
function CarveData.decodeVersion1(data: buffer, chunk: string, time: number): { Record }
	return decodeRecords(data, chunk, VERSION_1_RECORD_SIZE, time)
end

export type WorldSegment = { x1: number, z1: number, x2: number, z2: number, widthByte: number }

function CarveData.encodeWorld(segments: { WorldSegment }): buffer
	local size = CarveData.WORLD_RECORD_SIZE
	local out = buffer.create(#segments * size)
	for i, s in segments do
		local at = (i - 1) * size
		buffer.writef32(out, at, s.x1)
		buffer.writef32(out, at + 4, s.z1)
		buffer.writef32(out, at + 8, s.x2)
		buffer.writef32(out, at + 12, s.z2)
		buffer.writeu8(out, at + 16, s.widthByte)
	end
	return out
end

function CarveData.decodeWorld(data: buffer): { WorldSegment }
	local size = CarveData.WORLD_RECORD_SIZE
	local segments = {}
	for at = 0, buffer.len(data) - size, size do
		table.insert(segments, {
			x1 = buffer.readf32(data, at),
			z1 = buffer.readf32(data, at + 4),
			x2 = buffer.readf32(data, at + 8),
			z2 = buffer.readf32(data, at + 12),
			widthByte = buffer.readu8(data, at + 16),
		})
	end
	return segments
end

return table.freeze(CarveData)
