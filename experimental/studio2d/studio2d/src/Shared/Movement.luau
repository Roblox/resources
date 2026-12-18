-- The rules of player movement for both views: the body's size, the limits on speed, and the
-- server's check that a move which a client reports is possible.
local U = require(script.Parent.Util)
local Movement = {}
local EPS = 1 / 16384
function Movement.body(library, view)
	if library.player then
		return library.player.body[view]
	end
	return if view == "top" then { radius = 0.17 } else { w = 0.6, h = 0.9 }
end
function Movement.settings(map)
	local m = map.movement or {}
	return {
		walkSpeed = m.walkSpeed or 4,
		jumpSpeed = m.jumpSpeed or 10,
		gravity = m.gravity or 26,
		maxFallSpeed = m.maxFallSpeed or 24,
		climbSpeed = m.climbSpeed or 3,
	}
end
function Movement.new(x, y)
	return {
		x = x,
		y = y,
		vx = 0,
		vy = 0,
		grounded = false,
		climbing = false,
		facing = "down",
		motion = "idle",
		riseOrigin = y,
		path = {},
	}
end
-- One server-owned bank, not a new allowance for each packet's arrival interval.
function Movement.budget(at)
	return { at = at, x = 0.25, y = 0.25, reports = 10 }
end
function Movement.refill(budget, at, view, settings)
	local elapsed = math.max(0, at - budget.at)
	local horizontal = if view == "top" then 4 else math.max(settings.walkSpeed, settings.climbSpeed)
	local vertical = if view == "top"
		then 4
		else math.max(settings.jumpSpeed, settings.maxFallSpeed, settings.climbSpeed)
	return {
		at = math.max(at, budget.at),
		x = math.min(horizontal * 0.5 + 0.25, budget.x + elapsed * horizontal),
		y = math.min(vertical * 0.5 + 0.25, budget.y + elapsed * vertical),
		reports = math.min(10, budget.reports + elapsed * 20),
	}
end
function Movement.spend(budget, cost)
	budget.x = math.max(0, budget.x - cost.x)
	budget.y = math.max(0, budget.y - cost.y)
end
function Movement.top(field, body, input, dt, cell, radius)
	local nextBody = U.copy(body)
	local x, y = input.x or 0, input.y or 0
	local length = math.sqrt(x * x + y * y)
	if length > 1 then
		x /= length
		y /= length
	end
	dt = math.clamp(dt, 0, 0.05)
	local px, py, problem, path =
		field:move(body.x * cell, body.y * cell, x * 4 * dt * cell, y * 4 * dt * cell, radius * cell)
	nextBody.x, nextBody.y = px / cell, py / cell
	nextBody.path = {}
	for _, p in ipairs(path or {}) do
		table.insert(nextBody.path, { x = p.x / cell, y = p.y / cell })
	end
	if math.abs(x) + math.abs(y) > 0 then
		nextBody.facing = if math.abs(x) > math.abs(y)
			then (if x < 0 then "left" else "right")
			else (if y < 0 then "up" else "down")
	end
	nextBody.motion = if math.abs(nextBody.x - body.x) + math.abs(nextBody.y - body.y) > EPS then "walk" else "idle"
	nextBody.problem = problem
	return nextBody
end
function Movement.kind(grid, u, v)
	if u < 0 or v < 0 or u >= grid.width or v >= grid.height then
		return "solid"
	end
	return grid.cells[u .. ":" .. v] or "none"
end
local function inside(x, y, l, t, r, b)
	return x > l + EPS and x < r - EPS and y > t + EPS and y < b - EPS
end
local function slab(x, y, dx, dy, l, t, r, b)
	local enter, leave = 0, 1
	for _, axis in ipairs({ { x, dx, l, r }, { y, dy, t, b } }) do
		if math.abs(axis[2]) < 1e-12 then
			if axis[1] <= axis[3] + EPS or axis[1] >= axis[4] - EPS then
				return nil
			end
		else
			local a = (axis[3] - axis[1]) / axis[2]
			local z = (axis[4] - axis[1]) / axis[2]
			if a > z then
				a, z = z, a
			end
			enter = math.max(enter, a)
			leave = math.min(leave, z)
			if enter >= leave - EPS then
				return nil
			end
		end
	end
	return if enter < 1 - EPS and leave > EPS then math.max(0, enter) else nil
end
local function penetration(x, y, l, t, r, b)
	if not inside(x, y, l, t, r, b) then
		return 0
	end
	return math.min(x - l, r - x, y - t, b - y)
end
function Movement.sweepSide(grid, x, y, dx, dy, body, drop)
	local hw, h = body.w / 2, body.h
	local hit = 1
	local minU = math.floor(math.min(x, x + dx) - hw)
	local maxU = math.floor(math.max(x, x + dx) + hw)
	local minV = math.floor(math.min(y, y + dy) - h)
	local maxV = math.floor(math.max(y, y + dy))
	assert((maxU - minU + 1) * (maxV - minV + 1) <= 65536, "Side sweep exceeds work budget")
	for v = minV, maxV do
		for u = minU, maxU do
			local kind = Movement.kind(grid, u, v)
			if kind == "solid" then
				local l, t, r, b = u - hw, v, u + 1 + hw, v + 1 + h
				if inside(x, y, l, t, r, b) then
					if penetration(x + dx, y + dy, l, t, r, b) >= penetration(x, y, l, t, r, b) - EPS then
						hit = 0
					end
				else
					local time = slab(x, y, dx, dy, l, t, r, b)
					if time then
						hit = math.min(hit, time)
					end
				end
			elseif
				(kind == "platform" or kind == "ladder")
				and not drop
				and dy > 0
				and y <= v + EPS
				and y + dy >= v - EPS
			then
				local time = (v - y) / dy
				local at = x + dx * time
				if time >= -EPS and time <= 1 and at + hw > u + EPS and at - hw < u + 1 - EPS then
					hit = math.min(hit, math.max(0, time))
				end
			end
		end
	end
	return x + dx * hit, y + dy * hit, hit < 1 - EPS
end
function Movement.grounded(grid, x, y, body)
	local _, _, hit = Movement.sweepSide(grid, x, y, 0, EPS * 8, body, false)
	return hit
end
function Movement.clearSide(grid, x, y, body)
	for v = math.floor(y - body.h + EPS), math.floor(y - EPS) do
		for u = math.floor(x - body.w / 2 + EPS), math.floor(x + body.w / 2 - EPS) do
			if Movement.kind(grid, u, v) == "solid" then
				return false
			end
		end
	end
	return true
end
function Movement.ladder(grid, x, y, body)
	for v = math.floor(y - body.h + EPS), math.floor(y - EPS) do
		for u = math.floor(x - body.w / 2 + EPS), math.floor(x + body.w / 2 - EPS) do
			if Movement.kind(grid, u, v) == "ladder" then
				return true
			end
		end
	end
	return false
end
function Movement.side(grid, body, input, dt, size, settings)
	local b = U.copy(body)
	dt = math.clamp(dt, 0, 0.05)
	local sx = math.clamp(input.x or 0, -1, 1)
	local sy = math.clamp(input.y or 0, -1, 1)
	b.grounded = Movement.grounded(grid, b.x, b.y, size)
	local onLadder = Movement.ladder(grid, b.x, b.y, size)
	local wasClimbing = b.climbing
	b.climbing = onLadder and (b.climbing or sy ~= 0)
	b.drop = math.max(0, (b.drop or 0) - dt)
	if input.jump and not b.jumpHeld then
		if sy > 0 and b.grounded then
			b.drop = 0.2
			b.grounded = false
			b.climbing = false
			b.vy = 1
		elseif b.grounded or wasClimbing then
			b.climbing = false
			b.grounded = false
			b.vy = -settings.jumpSpeed
			b.riseOrigin = b.y
		end
	end
	b.jumpHeld = input.jump == true
	if b.climbing then
		b.vy = sy * settings.climbSpeed
		b.riseOrigin = b.y
	else
		b.vy = math.min(settings.maxFallSpeed, b.vy + settings.gravity * dt)
	end
	b.vx = sx * (if b.climbing then settings.climbSpeed else settings.walkSpeed)
	b.path = {}
	local x, y, hit = Movement.sweepSide(grid, b.x, b.y, b.vx * dt, 0, size, b.drop > 0 or b.climbing)
	if x ~= b.x or y ~= b.y then
		table.insert(b.path, { x = x, y = y })
	end
	b.x, b.y = x, y
	if hit then
		b.vx = 0
	end
	x, y, hit = Movement.sweepSide(grid, b.x, b.y, 0, b.vy * dt, size, b.drop > 0 or b.climbing)
	if x ~= b.x or y ~= b.y then
		table.insert(b.path, { x = x, y = y })
	end
	b.x, b.y = x, y
	if hit then
		b.vy = 0
	end
	b.grounded = not b.climbing and Movement.grounded(grid, b.x, b.y, size)
	if b.grounded then
		b.riseOrigin = b.y
	end
	if sx ~= 0 then
		b.facing = if sx < 0 then "left" else "right"
	elseif b.facing ~= "left" then
		b.facing = "right"
	end
	b.motion = if b.climbing
		then "climb"
		elseif not b.grounded then (if b.vy < 0 then "jump" else "fall")
		elseif sx ~= 0 then "walk"
		else "idle"
	return b
end
local function path(report, previous)
	assert(U.finite(report.x) and U.finite(report.y), "Invalid movement endpoint")
	local points = report.path or { { x = report.x, y = report.y } }
	U.list(points, 0, 128, "Movement path")
	for _, p in ipairs(points) do
		U.fields(p, U.set("x y"), "Path endpoint")
		assert(U.finite(p.x) and U.finite(p.y), "Invalid path coordinate")
	end
	local last = points[#points] or previous
	assert(
		math.abs(last.x - report.x) < EPS and math.abs(last.y - report.y) < EPS,
		"Path must end at reported position"
	)
	return points
end
function Movement.checkTop(field, previous, report, budget, cell, radius)
	local points = path(report, previous)
	local total = 0
	local x, y = previous.x, previous.y
	for _, p in ipairs(points) do
		local dx, dy = p.x - x, p.y - y
		total += math.sqrt(dx * dx + dy * dy)
		assert(total <= budget.x + EPS, "Movement exceeded speed budget")
		assert(field:canMove(x * cell, y * cell, dx * cell, dy * cell, radius * cell), "Movement crossed a wall")
		x, y = p.x, p.y
	end
	local b = U.copy(previous)
	b.x, b.y = x, y
	return b, { x = total, y = 0 }
end
function Movement.checkSide(grid, previous, report, budget, size, settings)
	local points = path(report, previous)
	local dxTotal, dyTotal = 0, 0
	local x, y = previous.x, previous.y
	local origin = previous.riseOrigin or previous.y
	local upLimit = settings.jumpSpeed ^ 2 / (2 * settings.gravity) * 1.1 + 0.25
	for _, p in ipairs(points) do
		local dx, dy = p.x - x, p.y - y
		dxTotal += math.abs(dx)
		dyTotal += math.abs(dy)
		assert(dxTotal <= budget.x + EPS and dyTotal <= budget.y + EPS, "Side movement exceeded speed budget")
		local xx, yy, hit =
			Movement.sweepSide(grid, x, y, dx, dy, size, report.drop == true or Movement.ladder(grid, x, y, size))
		assert(not hit or (math.abs(xx - p.x) < EPS and math.abs(yy - p.y) < EPS), "Side movement crossed collision")
		if Movement.grounded(grid, p.x, p.y, size) or Movement.ladder(grid, p.x, p.y, size) then
			origin = p.y
		else
			assert(p.y >= origin - upLimit - EPS, "Side movement exceeded jump height")
		end
		x, y = p.x, p.y
	end
	local b = U.copy(previous)
	b.x, b.y = x, y
	b.riseOrigin = origin
	b.grounded = Movement.grounded(grid, x, y, size)
	return b, { x = dxTotal, y = dyTotal }
end
function Movement.arrival(doc, spawn)
	return spawn.u + 0.5, spawn.v + (if doc.map.view == "top" then 0.5 else 1)
end
return Movement
