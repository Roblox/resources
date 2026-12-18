--!strict
-- Collision shapes in world art pixels: circles and rotated rectangles,
-- tested against a round body such as a player. A spatial hash on the map's
-- cells finds the shapes near a point, so a movement step tests only those.
-- The client's movement, the server's checks and the editors share this.
local Types = require(script.Parent.Types)

type Shape = Types.Shape
type Index = Types.ShapeIndex

local Shapes = {}

local function localDelta(shape: Shape, px: number, py: number): (number, number)
	local dx, dy = px - shape.x, py - shape.y
	local rotation = shape.rotation or 0
	if rotation == 0 then
		return dx, dy
	end
	local radians = math.rad(-rotation)
	local c, s = math.cos(radians), math.sin(radians)
	return dx * c - dy * s, dx * s + dy * c
end

-- True when a round body of radius at (px, py) overlaps the shape.
function Shapes.hits(shape: Shape, px: number, py: number, radius: number): boolean
	if shape.shape == "circle" then
		local reach = (shape.r :: number) + radius
		local dx, dy = px - shape.x, py - shape.y
		return dx * dx + dy * dy < reach * reach
	end
	local lx, ly = localDelta(shape, px, py)
	local ex = math.max(math.abs(lx) - (shape.w :: number) / 2, 0)
	local ey = math.max(math.abs(ly) - (shape.h :: number) / 2, 0)
	if radius <= 0 then
		return math.abs(lx) < (shape.w :: number) / 2 and math.abs(ly) < (shape.h :: number) / 2
	end
	return ex * ex + ey * ey < radius * radius
end

-- True when the point lies inside the shape.
function Shapes.contains(shape: Shape, px: number, py: number, closed: boolean?): boolean
	-- Closed membership is needed when classifying a Boolean union: a shared
	-- edge between two solids is inside that union, not an escape corridor.
	if closed then
		if shape.shape == "circle" then
			return (px - shape.x) ^ 2 + (py - shape.y) ^ 2 <= (shape.r :: number) ^ 2
		end
		local x, y = localDelta(shape, px, py)
		return math.abs(x) <= (shape.w :: number) / 2 and math.abs(y) <= (shape.h :: number) / 2
	end
	return Shapes.hits(shape, px, py, 0)
end

-- The shape's bounding box: left, top, right, bottom.
function Shapes.bounds(shape: Shape): (number, number, number, number)
	if shape.shape == "circle" then
		local r = shape.r :: number
		return shape.x - r, shape.y - r, shape.x + r, shape.y + r
	end
	local hw, hh = (shape.w :: number) / 2, (shape.h :: number) / 2
	local rotation = shape.rotation or 0
	if rotation == 0 then
		return shape.x - hw, shape.y - hh, shape.x + hw, shape.y + hh
	end
	local radians = math.rad(rotation)
	local c, s = math.abs(math.cos(radians)), math.abs(math.sin(radians))
	local ex, ey = hw * c + hh * s, hw * s + hh * c
	return shape.x - ex, shape.y - ey, shape.x + ex, shape.y + ey
end

-- Shapes bucketed by the map cells their bounds cover.
function Shapes.index(shapes: { Shape }, cellW: number, cellH: number): Index
	local buckets: { [string]: { Shape } } = {}
	for _, shape in ipairs(shapes) do
		local left, top, right, bottom = Shapes.bounds(shape)
		for cy = math.floor(top / cellH), math.floor(bottom / cellH) do
			for cx = math.floor(left / cellW), math.floor(right / cellW) do
				local key = cx .. ":" .. cy
				local bucket = buckets[key]
				if not bucket then
					bucket = {}
					buckets[key] = bucket
				end
				table.insert(bucket, shape)
			end
		end
	end
	return { buckets = buckets, cellW = cellW, cellH = cellH, shapes = shapes }
end

-- The first shape that a round body at (px, py) overlaps, or nil.
function Shapes.hit(index: Index, px: number, py: number, radius: number): Shape?
	local cw, ch = index.cellW, index.cellH
	for cy = math.floor((py - radius) / ch), math.floor((py + radius) / ch) do
		for cx = math.floor((px - radius) / cw), math.floor((px + radius) / cw) do
			local bucket = index.buckets[cx .. ":" .. cy]
			if bucket then
				for _, shape in ipairs(bucket) do
					if Shapes.hits(shape, px, py, radius) then
						return shape
					end
				end
			end
		end
	end
	return nil
end

function Shapes.blocked(index: Index, px: number, py: number, radius: number): boolean
	return Shapes.hit(index, px, py, radius) ~= nil
end

-- Moves a round body by (dx, dy), sliding along what it meets: each substep
-- tries both axes, then x alone, then y alone. Substeps are at most half the
-- radius, or 4 pixels, so a fast step cannot pass through a thin wall.
function Shapes.move(index: Index, px: number, py: number, dx: number, dy: number, radius: number): (number, number)
	local length = math.max(math.abs(dx), math.abs(dy))
	if length == 0 then
		return px, py
	end
	local stride = math.max(math.min(radius * 0.5, 4), 0.5)
	local steps = math.min(math.ceil(length / stride), 512)
	local sx, sy = dx / steps, dy / steps
	local x, y = px, py
	for _ = 1, steps do
		if not Shapes.blocked(index, x + sx, y + sy, radius) then
			x, y = x + sx, y + sy
		elseif sx ~= 0 and not Shapes.blocked(index, x + sx, y, radius) then
			x = x + sx
		elseif sy ~= 0 and not Shapes.blocked(index, x, y + sy, radius) then
			y = y + sy
		end
	end
	return x, y
end

return Shapes
