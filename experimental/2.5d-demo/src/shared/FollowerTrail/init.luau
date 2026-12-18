-- A bounded path measured in travelled studs. Sampling by distance keeps spacing stable
-- at different speeds and follows visited corners. Coordinates are plain data for tests.
local Constants = require(script.Constants)
local Types = require(script.Parent.Types)

type Point = Types.TrailPoint

-- A point the path keeps, with the studs travelled to reach it.
type Mark = { x: number, y: number, z: number, travelled: number }

type Fields = { points: { Mark }, latest: Point?, total: number, maxDistance: number }

local Trail = {}
Trail.__index = Trail
Trail.SPACING = Constants.SPACING_STUDS

export type Trail = typeof(setmetatable({} :: Fields, Trail))

local function distance(a: Point, b: Point): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

local function copy(point: Point): Point
	return { x = point.x, y = point.y, z = point.z }
end

local function mark(point: Point, travelled: number): Mark
	return { x = point.x, y = point.y, z = point.z, travelled = travelled }
end

local function isFinite(value: unknown): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function finite(point: Point): boolean
	return isFinite(point.x) and isFinite(point.y) and isFinite(point.z)
end

function Trail.new(maxDistance: number?): Trail
	local fields: Fields = {
		points = {},
		latest = nil,
		total = 0,
		maxDistance = maxDistance or Constants.DEFAULT_MAX_DISTANCE_STUDS,
	}
	return setmetatable(fields, Trail)
end

function Trail.clear(self: Trail)
	table.clear(self.points)
	self.latest = nil
	self.total = 0
end

-- Returns true after a discontinuity. An unvisited gap is never added to the path.
function Trail.push(self: Trail, point: Point): boolean
	assert(finite(point), "trail point must contain finite coordinates")
	local latest = self.latest
	local reset = latest ~= nil and distance(point, latest) > Constants.TELEPORT_DISTANCE_STUDS
	if reset then
		self:clear()
	end
	if #self.points == 0 then
		self.points[1] = mark(point, 0)
		self.latest = copy(point)
		return reset
	end
	local tail = self.points[#self.points]
	local span = distance(tail, point)
	self.total = tail.travelled + span
	self.latest = copy(point)
	if span >= Constants.SAMPLE_DISTANCE_STUDS then
		table.insert(self.points, mark(point, self.total))
	end
	local cutoff = self.total - self.maxDistance
	while #self.points > 2 and self.points[2].travelled < cutoff do
		table.remove(self.points, 1)
	end
	return reset
end

-- nil until enough real history exists. This lets followers emerge one at a time after
-- spawn/portal, rather than placing a row through a wall or stacking all three at the feet.
function Trail.sample(self: Trail, behind: number): Types.TrailSample?
	assert(behind >= 0, "sample distance must be nonnegative")
	local points = self.points
	local target = self.total - behind
	if #points == 0 or target < points[1].travelled - 1e-6 then
		return nil
	end
	local latest = self.latest
	assert(latest, "a trail that holds points holds its latest point")
	local right = mark(latest, self.total)
	for i = #points, 1, -1 do
		local left = points[i]
		if left.travelled <= target then
			local span = right.travelled - left.travelled
			local alpha = if span > 1e-6 then math.clamp((target - left.travelled) / span, 0, 1) else 0
			local dx = right.x - left.x
			local dz = right.z - left.z
			-- An exact sample at the newest committed point still uses the preceding segment.
			if dx * dx + dz * dz < 1e-9 and i > 1 then
				dx = left.x - points[i - 1].x
				dz = left.z - points[i - 1].z
			end
			return {
				x = left.x + (right.x - left.x) * alpha,
				y = left.y + (right.y - left.y) * alpha,
				z = left.z + (right.z - left.z) * alpha,
				lookX = dx,
				lookZ = dz,
			}
		end
		right = left
	end
	return nil
end

return Trail
