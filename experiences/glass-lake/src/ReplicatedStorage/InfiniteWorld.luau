--!strict
-- Shared layout of the wrapping world: the playable area is one period on X and Z,
-- and crossing an edge moves the character to the opposite edge, where content repeats

local World = {}

World.CHUNK_SIZE = 512
-- 8,192 studs across: a straight line comes back around in about 5 minutes sprinting, or 8.5 at walking pace. The
-- period stays a multiple of ICE_TILE so the tile grid lines up across the seam
World.CHUNKS_PER_AXIS = 16
World.PERIOD = World.CHUNK_SIZE * World.CHUNKS_PER_AXIS
World.HALF_PERIOD = World.PERIOD / 2
World.ICE_TILE = 2048
World.ICE_Y = 0
World.STREAM_RADIUS = 2

-- Multiple of PERIOD on X/Z that turns `delta` into its shortest equivalent across the seam
function World.seamShift(delta: Vector3): Vector3
	local period = World.PERIOD
	return Vector3.new(-math.round(delta.X / period) * period, 0, -math.round(delta.Z / period) * period)
end

function World.chunkIndex(coordinate: number): number
	return math.floor(coordinate / World.CHUNK_SIZE)
end

-- Chunk placements a period apart share the same content index
function World.wrapChunk(index: number): number
	return index % World.CHUNKS_PER_AXIS
end

function World.logical(coordinate: number, wraps: number): number
	return coordinate + wraps * World.PERIOD
end

return table.freeze(World)
