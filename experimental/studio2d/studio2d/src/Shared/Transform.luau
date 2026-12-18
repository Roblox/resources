-- The geometry of a placed copy: its position, turn, scale and flip as a matrix, and conversions
-- between world pixels and the copy's own pixels.
local U = require(script.Parent.Util)
local T = {}

function T.anchor(o, cell)
	return cell * (o.u + 0.5) + (o.dx or 0), cell * (o.v + 1) + (o.dy or 0)
end

function T.position(o, x, y, cell)
	x, y = U.round(x), U.round(y)
	o.u, o.v = math.floor(x / cell), math.floor(y / cell - 0.5)
	o.dx, o.dy = U.round(x - cell * (o.u + 0.5)), U.round(y - cell * (o.v + 1))
	if o.dx == 0 then
		o.dx = nil
	end
	if o.dy == 0 then
		o.dy = nil
	end
	return o
end

function T.matrix(o)
	local angle, scale = math.rad(o.rotation or 0), o.scale or 1
	local c, s = math.cos(angle) * scale, math.sin(angle) * scale
	local fx, fy = if o.flipX then -1 else 1, if o.flipY then -1 else 1
	return { c * fx, -s * fy, s * fx, c * fy }
end

function T.vector(m, x, y)
	return m[1] * x + m[2] * y, m[3] * x + m[4] * y
end
function T.inverse(m)
	local det = m[1] * m[4] - m[2] * m[3]
	assert(math.abs(det) > 1e-12, "Singular transform")
	return { m[4] / det, -m[2] / det, -m[3] / det, m[1] / det }
end
function T.multiply(a, b)
	return { a[1] * b[1] + a[2] * b[3], a[1] * b[2] + a[2] * b[4], a[3] * b[1] + a[4] * b[3], a[3] * b[2] + a[4] * b[4] }
end
function T.decompose(o, m)
	local scale = math.sqrt(m[1] ^ 2 + m[3] ^ 2)
	local flip = m[1] * m[4] - m[2] * m[3] < 0
	local sign = if flip then -1 else 1
	o.scale = scale
	o.rotation = U.rotation(math.deg(math.atan2(m[3] * sign, m[1] * sign)))
	o.flipX, o.flipY = if flip then true else nil, nil
end
function T.point(o, cell, pivot, x, y)
	local ax, ay = T.anchor(o, cell)
	local dx, dy = T.vector(T.matrix(o), x - pivot.x, y - pivot.y)
	return ax + dx, ay + dy
end
function T.localPoint(o, cell, pivot, x, y)
	local ax, ay = T.anchor(o, cell)
	local dx, dy = T.vector(T.inverse(T.matrix(o)), x - ax, y - ay)
	return pivot.x + dx, pivot.y + dy
end

function T.shape(shape, o, cell, pivot)
	local x, y = T.point(o, cell, pivot or { x = 0, y = 0 }, shape.offset.x, shape.offset.y)
	local scale = o.scale or 1
	if shape.shape == "circle" then
		return { shape = "circle", x = x, y = y, r = shape.radius * scale }
	end
	local localMatrix = T.matrix({ rotation = shape.rotation or 0 })
	local composed = {}
	T.decompose(composed, T.multiply(T.matrix(o), localMatrix))
	return {
		shape = "rect",
		x = x,
		y = y,
		w = shape.size.w * scale,
		h = shape.size.h * scale,
		rotation = composed.rotation,
	}
end

function T.followShape(shape, delta, oldX, oldY, newX, newY)
	local x, y = T.vector(delta, shape.offset.x - oldX, shape.offset.y - oldY)
	shape.offset = { x = U.round(newX + x), y = U.round(newY + y) }
	local scale = math.sqrt(delta[1] ^ 2 + delta[3] ^ 2)
	if shape.shape == "circle" then
		shape.radius *= scale
	else
		local composed = {}
		T.decompose(composed, T.multiply(delta, T.matrix({ rotation = shape.rotation or 0 })))
		shape.size = { w = shape.size.w * scale, h = shape.size.h * scale }
		shape.rotation = composed.rotation
	end
end

function T.bounds(o, cell, pivot, rect)
	local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
	for _, q in ipairs({
		{ rect.x, rect.y },
		{ rect.x + rect.w, rect.y },
		{ rect.x, rect.y + rect.h },
		{
			rect.x + rect.w,
			rect.y + rect.h,
		},
	}) do
		local x, y = T.point(o, cell, pivot, q[1], q[2])
		x1 = math.min(x1, x)
		y1 = math.min(y1, y)
		x2 = math.max(x2, x)
		y2 = math.max(y2, y)
	end
	return { x1, y1, x2, y2 }
end
return T
