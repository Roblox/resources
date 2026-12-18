--# selene: allow(shadowing)
-- Collision for top-down maps, where a round body such as a player moves freely and not from cell
-- to cell. The field is built from the map's saved shapes and can be thrown away and built again.
-- Its solid area is B union (S minus O), plus everything outside the map: B is the Block colliders,
-- S is the solid shapes of tiles and placed copies, and O is the Open colliders, open exits and
-- decks. Only the outer boundary of that area grows by the body's radius. To grow each shape first
-- and take away the Open shapes after would close doorways that are wide enough.
local Shapes = require(script.Parent.Shapes)
local Field = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Field.__index = Field
Field.epsilon = 1 / 1024
Field.limits = table.freeze({ primitives = 4096, pairs = 262144, pieces = 65536, slides = 4, cache = 8 })
local EPS, TINY, TAU = Field.epsilon, 1e-9, math.pi * 2

local function finite(value)
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function overlaps(a, b)
	return a[1] <= b[3] + EPS and b[1] <= a[3] + EPS and a[2] <= b[4] + EPS and b[2] <= a[4] + EPS
end

local function angle(x, y)
	return math.atan2(y, x) % TAU
end

local function point(edge, t)
	if edge.kind == "line" then
		return edge.ax + (edge.bx - edge.ax) * t, edge.ay + (edge.by - edge.ay) * t
	end
	return edge.x + edge.r * math.cos(t), edge.y + edge.r * math.sin(t)
end

local function line(ax, ay, bx, by)
	return {
		kind = "line",
		ax = ax,
		ay = ay,
		bx = bx,
		by = by,
		cuts = { 0, 1 },
		box = { math.min(ax, bx), math.min(ay, by), math.max(ax, bx), math.max(ay, by) },
	}
end

local function edgesOf(shape, result)
	if shape.shape == "circle" then
		table.insert(result, {
			kind = "arc",
			x = shape.x,
			y = shape.y,
			r = shape.r,
			cuts = { 0, TAU },
			box = { shape.x - shape.r, shape.y - shape.r, shape.x + shape.r, shape.y + shape.r },
		})
		return
	end
	local c, s = math.cos(math.rad(shape.rotation or 0)), math.sin(math.rad(shape.rotation or 0))
	local corners = {}
	for _, p in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
		local x, y = p[1] * shape.w / 2, p[2] * shape.h / 2
		table.insert(corners, { shape.x + c * x - s * y, shape.y + s * x + c * y })
	end
	for i = 1, 4 do
		local a, b = corners[i], corners[i % 4 + 1]
		table.insert(result, line(a[1], a[2], b[1], b[2]))
	end
end

local function cut(edge, t)
	if edge.kind == "arc" then
		table.insert(edge.cuts, t % TAU)
	elseif t >= -TINY and t <= 1 + TINY then
		table.insert(edge.cuts, math.clamp(t, 0, 1))
	end
end

local function cross(ax, ay, bx, by)
	return ax * by - ay * bx
end

local function circleRoots(x, y, dx, dy, cx, cy, radius)
	local px, py = x - cx, y - cy
	local a = dx * dx + dy * dy
	if a <= TINY * TINY then
		return nil
	end
	local b, c = 2 * (px * dx + py * dy), px * px + py * py - radius * radius
	local discriminant = b * b - 4 * a * c
	if discriminant < -TINY * math.max(1, b * b, math.abs(4 * a * c)) then
		return nil
	end
	local d = math.sqrt(math.max(0, discriminant))
	return (-b - d) / (2 * a), (-b + d) / (2 * a)
end

local function intersect(a, b)
	if a.kind == "line" and b.kind == "line" then
		local rx, ry, sx, sy = a.bx - a.ax, a.by - a.ay, b.bx - b.ax, b.by - b.ay
		local qx, qy = b.ax - a.ax, b.ay - a.ay
		local d = cross(rx, ry, sx, sy)
		if math.abs(d) > TINY then
			local t, u = cross(qx, qy, sx, sy) / d, cross(qx, qy, rx, ry) / d
			if t >= -TINY and t <= 1 + TINY and u >= -TINY and u <= 1 + TINY then
				cut(a, t)
				cut(b, u)
			end
		elseif math.abs(cross(qx, qy, rx, ry)) <= TINY * math.max(1, math.abs(rx), math.abs(ry)) then
			local rr, ss = rx * rx + ry * ry, sx * sx + sy * sy
			cut(a, (qx * rx + qy * ry) / rr)
			cut(a, ((b.bx - a.ax) * rx + (b.by - a.ay) * ry) / rr)
			cut(b, (-qx * sx - qy * sy) / ss)
			cut(b, ((a.bx - b.ax) * sx + (a.by - b.ay) * sy) / ss)
		end
	elseif a.kind == "line" or b.kind == "line" then
		if b.kind == "line" then
			a, b = b, a
		end
		local dx, dy = a.bx - a.ax, a.by - a.ay
		local t1, t2 = circleRoots(a.ax, a.ay, dx, dy, b.x, b.y, b.r)
		for _, t in ipairs(if t1 then { t1, t2 } else {}) do
			if t >= -TINY and t <= 1 + TINY then
				cut(a, t)
				local x, y = point(a, t)
				cut(b, angle(x - b.x, y - b.y))
			end
		end
	else
		local dx, dy = b.x - a.x, b.y - a.y
		local d = math.sqrt(dx * dx + dy * dy)
		if d <= TINY or d > a.r + b.r + TINY or d < math.abs(a.r - b.r) - TINY then
			return
		end
		local along = (a.r * a.r - b.r * b.r + d * d) / (2 * d)
		local h = math.sqrt(math.max(0, a.r * a.r - along * along))
		local x, y = a.x + along * dx / d, a.y + along * dy / d
		for _, sign in ipairs({ -1, 1 }) do
			local px, py = x - sign * h * dy / d, y + sign * h * dx / d
			cut(a, angle(px - a.x, py - a.y))
			cut(b, angle(px - b.x, py - b.y))
		end
	end
end

local function occupied(query, x, y)
	if x < 0 or y < 0 or x > query.width or y > query.height then
		return true
	end
	local solid, opened = false, false
	for _, shape in ipairs(query.shapes) do
		if Shapes.contains(shape, x, y, true) then
			if shape.kind == "block" then
				return true
			end
			if shape.kind == "open" then
				opened = true
			else
				solid = true
			end
		end
	end
	return solid and not opened
end

local function inArc(t, first, last)
	return t >= first - TINY and t <= last + TINY or t <= TINY and last >= TAU - TINY
end

local function nearest(query, x, y, dx, dy)
	local best, qx, qy, chosen = math.huge, nil, nil, nil
	local inside, preference = occupied(query, x, y), -math.huge
	for _, piece in ipairs(query.pieces) do
		local px, py
		if piece.kind == "line" then
			local dx, dy = piece.bx - piece.ax, piece.by - piece.ay
			local t = math.clamp(((x - piece.ax) * dx + (y - piece.ay) * dy) / (dx * dx + dy * dy), 0, 1)
			px, py = piece.ax + t * dx, piece.ay + t * dy
		else
			local t = angle(x - piece.x, y - piece.y)
			if not inArc(t, piece.first, piece.last) then
				local ax, ay = point(piece, piece.first)
				local bx, by = point(piece, piece.last)
				t = if (x - ax) ^ 2 + (y - ay) ^ 2 <= (x - bx) ^ 2 + (y - by) ^ 2 then piece.first else piece.last
			end
			px, py = point(piece, t)
		end
		local d = (x - px) ^ 2 + (y - py) ^ 2
		local toward = if dx and d > TINY * TINY
			then (if inside then -1 else 1) * ((x - px) * dx + (y - py) * dy) / math.sqrt(d)
			else 0
		if d < best - TINY or math.abs(d - best) <= TINY and toward > preference then
			best, qx, qy, chosen = d, px, py, piece
			preference = toward
		end
	end
	local distance = math.sqrt(best)
	local nx, ny = 0, 0
	if chosen then
		if distance > TINY then
			local sign = if inside then -1 else 1
			nx, ny = sign * (x - qx) / distance, sign * (y - qy) / distance
		elseif chosen.kind == "line" then
			nx, ny = chosen.nx, chosen.ny
		else
			nx, ny = chosen.sign * (qx - chosen.x) / chosen.r, chosen.sign * (qy - chosen.y) / chosen.r
		end
	end
	return if inside then -distance else distance, nx, ny, chosen
end

local function boundaries(query, size, limits)
	local box, edges = query.box, {}
	for _, shape in ipairs(query.shapes) do
		edgesOf(shape, edges)
	end
	edgesOf({ shape = "rect", x = query.width / 2, y = query.height / 2, w = query.width, h = query.height }, edges)
	local clips = {
		line(box[1], box[2], box[3], box[2]),
		line(box[3], box[2], box[3], box[4]),
		line(box[3], box[4], box[1], box[4]),
		line(box[1], box[4], box[1], box[2]),
	}
	local buckets, large, active = {}, {}, {}
	for i, edge in ipairs(edges) do
		if not overlaps(edge.box, box) then
			continue
		end
		table.insert(active, i)
		for _, clip in ipairs(clips) do
			intersect(edge, clip)
		end
		local left, top =
			math.floor(math.max(edge.box[1], box[1]) / size), math.floor(math.max(edge.box[2], box[2]) / size)
		local right, bottom =
			math.floor(math.min(edge.box[3], box[3]) / size), math.floor(math.min(edge.box[4], box[4]) / size)
		if (right - left + 1) * (bottom - top + 1) > 64 then
			table.insert(large, i)
			continue
		end
		for y = top, bottom do
			for x = left, right do
				local key = x .. ":" .. y
				buckets[key] = buckets[key] or {}
				table.insert(buckets[key], i)
			end
		end
	end
	local seen, pairsTested = {}, 0
	local function pair(i, j)
		if i == j then
			return true
		end
		if j < i then
			i, j = j, i
		end
		local key = i .. ":" .. j
		if seen[key] or not overlaps(edges[i].box, edges[j].box) then
			return true
		end
		seen[key] = true
		pairsTested += 1
		if pairsTested > limits.pairs then
			return false
		end
		intersect(edges[i], edges[j])
		return true
	end
	for _, bucket in pairs(buckets) do
		for a = 1, #bucket do
			for b = a + 1, #bucket do
				if not pair(bucket[a], bucket[b]) then
					return nil, "Collision boundary pair budget exceeded"
				end
			end
		end
	end
	for _, i in ipairs(large) do
		for _, j in ipairs(active) do
			if not pair(i, j) then
				return nil, "Collision boundary pair budget exceeded"
			end
		end
	end
	local pieces = {}
	for _, i in ipairs(active) do
		local edge = edges[i]
		table.sort(edge.cuts)
		for index = 1, #edge.cuts - 1 do
			local first, last = edge.cuts[index], edge.cuts[index + 1]
			if last - first <= TINY then
				continue
			end
			local x, y = point(edge, (first + last) / 2)
			if x < box[1] - TINY or y < box[2] - TINY or x > box[3] + TINY or y > box[4] + TINY then
				continue
			end
			local nx, ny
			if edge.kind == "line" then
				local dx, dy = edge.bx - edge.ax, edge.by - edge.ay
				local length = math.sqrt(dx * dx + dy * dy)
				nx, ny = -dy / length, dx / length
			else
				nx, ny = (x - edge.x) / edge.r, (y - edge.y) / edge.r
			end
			local plus = occupied(query, x + nx * EPS / 16, y + ny * EPS / 16)
			local minus = occupied(query, x - nx * EPS / 16, y - ny * EPS / 16)
			if plus == minus then
				continue
			end
			local sign = if plus then -1 else 1
			local piece
			if edge.kind == "line" then
				local ax, ay = point(edge, first)
				local bx, by = point(edge, last)
				piece = { kind = "line", ax = ax, ay = ay, bx = bx, by = by, nx = nx * sign, ny = ny * sign }
			else
				piece = { kind = "arc", x = edge.x, y = edge.y, r = edge.r, first = first, last = last, sign = sign }
			end
			table.insert(pieces, piece)
			if #pieces > limits.pieces then
				return nil, "Collision boundary piece budget exceeded"
			end
		end
	end
	return pieces
end

function Field.new(shapes, width, height, size, limits)
	assert(
		finite(width) and finite(height) and finite(size) and width > 0 and height > 0 and size > 0,
		"Collision field needs positive finite bounds and cell size"
	)
	local self = setmetatable({
		shapes = shapes,
		width = width,
		height = height,
		size = size,
		buckets = {},
		large = {},
		boxes = {},
		cache = {},
		cacheCount = 0,
		limits = limits or Field.limits,
	}, Field)
	for i, shape in pairs(shapes) do
		assert(shape.kind == "solid" or shape.kind == "block" or shape.kind == "open", "Unknown collision precedence")
		local box = { Shapes.bounds(shape) }
		self.boxes[i] = box
		local left, top = math.floor(math.max(-size, box[1]) / size), math.floor(math.max(-size, box[2]) / size)
		local right, bottom =
			math.floor(math.min(width + size, box[3]) / size), math.floor(math.min(height + size, box[4]) / size)
		if (right - left + 1) * (bottom - top + 1) > 256 then
			table.insert(self.large, i)
			continue
		end
		for y = top, bottom do
			for x = left, right do
				local key = x .. ":" .. y
				self.buckets[key] = self.buckets[key] or {}
				table.insert(self.buckets[key], i)
			end
		end
	end
	return self
end

-- Copy-on-write primitive/bucket updates. Query boundaries remain reusable only
-- outside every changed old/new bound; an earlier field remains fully usable.
function Field:patch(changes)
	if not next(changes) then
		return self
	end
	local result = setmetatable(table.clone(self), Field)
	result.shapes, result.boxes = table.clone(self.shapes), table.clone(self.boxes)
	result.buckets, result.large = table.clone(self.buckets), table.clone(self.large)
	result.cache, result.cacheCount, result.lastError = {}, 0, nil
	local touched, bounds = {}, {}
	local function membership(id, box, adding)
		local size = self.size
		local left, top = math.floor(math.max(-size, box[1]) / size), math.floor(math.max(-size, box[2]) / size)
		local right, bottom =
			math.floor(math.min(self.width + size, box[3]) / size),
			math.floor(math.min(self.height + size, box[4]) / size)
		if (right - left + 1) * (bottom - top + 1) > 256 then
			if adding then
				table.insert(result.large, id)
			else
				table.remove(result.large, assert(table.find(result.large, id)))
			end
			return
		end
		for y = top, bottom do
			for x = left, right do
				local key = x .. ":" .. y
				if not touched[key] then
					result.buckets[key] = table.clone(result.buckets[key] or {})
					touched[key] = true
				end
				local bucket = result.buckets[key]
				if adding then
					table.insert(bucket, id)
				else
					table.remove(bucket, assert(table.find(bucket, id)))
				end
			end
		end
	end
	for id, shape in pairs(changes) do
		local old = self.boxes[id]
		if old then
			table.insert(bounds, old)
			membership(id, old, false)
		end
		result.shapes[id], result.boxes[id] = nil, nil
		if shape then
			assert(
				shape.kind == "solid" or shape.kind == "block" or shape.kind == "open",
				"Unknown collision precedence"
			)
			local box = { Shapes.bounds(shape) }
			result.shapes[id], result.boxes[id] = shape, box
			table.insert(bounds, box)
			membership(id, box, true)
		end
	end
	for key in pairs(touched) do
		if #result.buckets[key] == 0 then
			result.buckets[key] = nil
		end
	end
	for key, query in pairs(self.cache) do
		local keep = true
		for _, box in ipairs(bounds) do
			if overlaps(query.box, box) then
				keep = false
				break
			end
		end
		if keep then
			result.cache[key] = query
			result.cacheCount += 1
		end
	end
	return result
end

function Field:_query(box)
	local size = self.size
	local left, top = math.floor(box[1] / size), math.floor(box[2] / size)
	local right, bottom = math.ceil(box[3] / size), math.ceil(box[4] / size)
	local key = left .. ":" .. top .. ":" .. right .. ":" .. bottom
	if self.cache[key] then
		return self.cache[key]
	end
	box = { left * size, top * size, right * size, bottom * size }
	local indices, seen = {}, {}
	local function add(i)
		if not seen[i] and overlaps(self.boxes[i], box) then
			seen[i] = true
			table.insert(indices, i)
		end
	end
	for _, i in ipairs(self.large) do
		add(i)
	end
	for y = math.max(-1, top), math.min(math.ceil(self.height / size) + 1, bottom) do
		for x = math.max(-1, left), math.min(math.ceil(self.width / size) + 1, right) do
			for _, i in ipairs(self.buckets[x .. ":" .. y] or {}) do
				add(i)
			end
		end
	end
	if #indices > self.limits.primitives then
		return nil, "Collision primitive budget exceeded"
	end
	table.sort(indices)
	local query = { box = box, width = self.width, height = self.height, shapes = {} }
	for _, i in ipairs(indices) do
		table.insert(query.shapes, self.shapes[i])
	end
	local pieces, problem = boundaries(query, size, self.limits)
	if not pieces then
		return nil, problem
	end
	query.pieces = pieces
	if self.cacheCount >= self.limits.cache then
		self.cache, self.cacheCount = {}, 0
	end
	self.cache[key], self.cacheCount = query, self.cacheCount + 1
	return query
end

function Field:query(x, y, dx, dy, radius)
	if not finite(x) or not finite(y) or not finite(dx) or not finite(dy) or not finite(radius) or radius < 0 then
		self.lastError = "Collision query needs finite coordinates and a nonnegative radius"
		return nil, self.lastError
	end
	local margin = radius + self.size
	local box = {
		math.min(x, x + dx) - margin,
		math.min(y, y + dy) - margin,
		math.max(x, x + dx) + margin,
		math.max(y, y + dy) + margin,
	}
	for _ = 1, 12 do
		local query, problem = self:_query(box)
		if not query then
			self.lastError = problem
			return nil, problem
		end
		local distance = nearest(query, x, y)
		local reach = math.min(x - query.box[1], y - query.box[2], query.box[3] - x, query.box[4] - y)
		if distance >= 0 or -distance < reach - EPS then
			self.lastError = nil
			return query
		end
		-- A player enclosed by an edit needs the true nearest escape boundary,
		-- not an arbitrary edge of a clipped query. Expand, with the same caps.
		margin *= 2
		box = {
			math.min(x, x + dx) - margin,
			math.min(y, y + dy) - margin,
			math.max(x, x + dx) + margin,
			math.max(y, y + dy) + margin,
		}
	end
	self.lastError = "Collision escape query budget exceeded"
	return nil, self.lastError
end

function Field:clearance(x, y, radius, dx, dy)
	local query, problem = self:query(x, y, 0, 0, radius or 0)
	if not query then
		return nil, problem
	end
	local distance, nx, ny, piece = nearest(query, x, y, dx, dy)
	return distance - (radius or 0), nx, ny, piece
end

function Field:clear(x, y, radius)
	local clearance = self:clearance(x, y, radius)
	return clearance ~= nil and clearance >= -EPS - TINY
end

-- First entry into a boundary piece's radius-neighbourhood. A tangent root
-- is not an entry, except a start tangent on the inside of a circular hole.
local function contact(query, x, y, dx, dy, radius)
	local best, hit = 1, nil
	local function keep(t, nx, ny, piece, concave)
		if t < -TINY or t > best + TINY or t > 1 then
			return
		end
		local closing = dx * nx + dy * ny
		if closing >= -TINY and not (concave and t <= TINY and math.abs(closing) <= TINY) then
			return
		end
		if not hit or t < best - TINY then
			best, hit = math.max(0, t), { nx = nx, ny = ny, piece = piece }
		end
	end
	local function endpoint(px, py, piece)
		if radius <= TINY then
			return
		end
		local t1, t2 = circleRoots(x, y, dx, dy, px, py, radius)
		for _, t in ipairs(if t1 then { t1, t2 } else {}) do
			keep(t, (x + dx * t - px) / radius, (y + dy * t - py) / radius, piece, false)
		end
	end
	for _, piece in ipairs(query.pieces) do
		if piece.kind == "line" then
			local sx, sy = piece.bx - piece.ax, piece.by - piece.ay
			local square = sx * sx + sy * sy
			local speed = dx * piece.nx + dy * piece.ny
			if math.abs(speed) > TINY then
				local start = (x - piece.ax) * piece.nx + (y - piece.ay) * piece.ny
				for _, sign in ipairs(if radius <= TINY then { 1 } else { 1, -1 }) do
					local t = (sign * radius - start) / speed
					local u = ((x + dx * t - piece.ax) * sx + (y + dy * t - piece.ay) * sy) / square
					if u >= -TINY and u <= 1 + TINY then
						keep(t, sign * piece.nx, sign * piece.ny, piece, false)
					end
				end
			end
			endpoint(piece.ax, piece.ay, piece)
			endpoint(piece.bx, piece.by, piece)
		else
			for _, sign in ipairs(if radius <= TINY then { piece.sign } else { 1, -1 }) do
				local reach = piece.r + sign * radius
				if reach <= TINY then
					continue
				end
				local t1, t2 = circleRoots(x, y, dx, dy, piece.x, piece.y, reach)
				for _, t in ipairs(if t1 then { t1, t2 } else {}) do
					local px, py = x + dx * t - piece.x, y + dy * t - piece.y
					if inArc(angle(px, py), piece.first, piece.last) then
						keep(t, sign * px / reach, sign * py / reach, piece, sign < 0)
					end
				end
			end
			if piece.last - piece.first < TAU - TINY then
				local ax, ay = point(piece, piece.first)
				local bx, by = point(piece, piece.last)
				endpoint(ax, ay, piece)
				endpoint(bx, by, piece)
			end
		end
	end
	return best, hit
end

function Field:trace(x, y, dx, dy, radius)
	local query, problem = self:query(x, y, dx, dy, radius)
	if not query then
		return 0, nil, problem
	end
	local distance, nx, ny, piece = nearest(query, x, y)
	if distance < radius - EPS - TINY then
		return 0, { nx = nx, ny = ny, piece = piece }
	end
	local t, hit = contact(query, x, y, dx, dy, math.max(0, radius - EPS))
	return t, hit
end

function Field:canMove(x, y, dx, dy, radius)
	if not finite(dx) or not finite(dy) then
		return false
	end
	local clearance = self:clearance(x, y, radius)
	if clearance == nil then
		return false
	end
	if dx * dx + dy * dy <= TINY * TINY then
		return true
	end
	if clearance < -EPS - TINY then
		local nx, ny = self:move(x, y, dx, dy, radius)
		local after = self:clearance(x + dx, y + dy, radius)
		return after ~= nil and after > clearance + TINY and (nx - x - dx) ^ 2 + (ny - y - dy) ^ 2 <= EPS * EPS
	end
	local t, _, problem = self:trace(x, y, dx, dy, radius)
	return problem == nil and t >= 1 - TINY
end

function Field:move(x, y, dx, dy, radius, constraint)
	local path = {}
	local function append(ex, ey, sx, sy)
		if (ex - sx) ^ 2 + (ey - sy) ^ 2 > TINY * TINY then
			table.insert(path, { x = ex, y = ey })
		end
	end
	local function finish(ex, ey, problem)
		if constraint then
			local t = constraint(x, y, ex - x, ey - y, radius)
			ex, ey = x + (ex - x) * t, y + (ey - y) * t
		end
		append(ex, ey, x, y)
		return ex, ey, problem, path
	end
	if not finite(dx) or not finite(dy) then
		return x, y, "Collision movement needs finite displacement", path
	end
	if dx * dx + dy * dy <= TINY * TINY then
		return x, y, nil, path
	end
	local clearance, nx, ny = self:clearance(x, y, radius, dx, dy)
	if clearance == nil then
		return x, y, self.lastError, path
	end
	if clearance < -EPS - TINY then
		local distance = clearance + radius
		local toward = dx * nx + dy * ny
		if toward <= TINY then
			return x, y, nil, path
		end
		if distance < -EPS then
			-- The segment to the nearest boundary decreases penetration at
			-- every point (triangle inequality). Never ignore other walls.
			local amount = math.min(toward, -distance)
			return finish(x + nx * amount, y + ny * amount)
		end
		-- Its centre is free: sweep at its current clearance to prevent any
		-- increase in penetration, and require an actual improvement at end.
		local t, _, problem = self:trace(x, y, dx, dy, math.max(0, distance))
		if problem then
			return x, y, problem, path
		end
		local ex, ey = x + dx * t, y + dy * t
		local after = self:clearance(ex, ey, radius)
		if after and after > clearance + EPS then
			return finish(ex, ey)
		end
		return x, y, nil, path
	end
	local px, py, rx, ry = x, y, dx, dy
	for _ = 1, self.limits.slides do
		local t, hit, problem = self:trace(px, py, rx, ry, radius)
		if problem then
			return px, py, problem, path
		end
		if constraint then
			local ct, ch = constraint(px, py, rx, ry, radius)
			if ct < t then
				t, hit = ct, ch
			end
		end
		local sx, sy = px, py
		px, py = px + rx * t, py + ry * t
		append(px, py, sx, sy)
		if not hit then
			return px, py, nil, path
		end
		rx, ry = rx * (1 - t), ry * (1 - t)
		local into = rx * hit.nx + ry * hit.ny
		if into < 0 then
			rx, ry = rx - hit.nx * into, ry - hit.ny * into
		end
		local piece = hit.piece
		if piece and piece.kind == "arc" and piece.sign < 0 and piece.r > radius + EPS then
			local tx, ty = px + rx - piece.x, py + ry - piece.y
			local length = math.sqrt(tx * tx + ty * ty)
			local allowed = piece.r - radius
			if length > allowed and length > TINY then
				rx, ry = piece.x + tx / length * allowed - px, piece.y + ty / length * allowed - py
			end
		end
		if rx * rx + ry * ry <= TINY * TINY then
			return px, py, nil, path
		end
	end
	return px, py, nil, path
end

return Field
