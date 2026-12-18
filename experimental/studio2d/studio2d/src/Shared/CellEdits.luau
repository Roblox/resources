-- Captures a selection of cells and places it again, moved, turned or flipped.
local U = require(script.Parent.Util)
local T = require(script.Parent.Transform)
local M = require(script.Parent.Model)
local Cells = {}
function Cells.capture(layer, keys, bounds)
	U.list(keys, 1, 65536, "Selected cells")
	local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
	local seen = {}
	for _, key in ipairs(keys) do
		local u, v = U.cell(key)
		assert(u and not seen[key], "Select unique cells")
		seen[key] = true
		left = math.min(left, u)
		top = math.min(top, v)
		right = math.max(right, u)
		bottom = math.max(bottom, v)
	end
	if bounds then
		U.fields(bounds, U.set("u v width length"), "Cell selection bounds")
		assert(
			U.integer(bounds.u, 0, 511)
				and U.integer(bounds.v, 0, 511)
				and U.integer(bounds.width, 1, 512)
				and U.integer(bounds.length, 1, 512),
			"Invalid cell selection bounds"
		)
		assert(
			left >= bounds.u
				and top >= bounds.v
				and right < bounds.u + bounds.width
				and bottom < bounds.v + bounds.length,
			"Selection bounds must contain every selected cell"
		)
		left, top, right, bottom = bounds.u, bounds.v, bounds.u + bounds.width - 1, bounds.v + bounds.length - 1
	end
	local pattern = { width = right - left + 1, length = bottom - top + 1, cells = {} }
	for _, key in ipairs(keys) do
		local u, v = U.cell(key)
		if layer.tiles[key] then
			pattern.cells[U.key(u - left, v - top)] = U.copy(layer.tiles[key])
		end
	end
	return pattern, left, top
end
function Cells.point(x, y, width, length, turns, flipX, flipY)
	turns = (turns or 0) % 4
	if flipX then
		x = width - 1 - x
	end
	if flipY then
		y = length - 1 - y
	end
	if turns == 1 then
		return length - 1 - y, x
	elseif turns == 2 then
		return width - 1 - x, length - 1 - y
	elseif turns == 3 then
		return y, width - 1 - x
	end
	return x, y
end
function Cells.membership(keys, left, top, width, length, turns, flipX, flipY, dx, dy)
	local out = {}
	for _, key in ipairs(keys) do
		local u, v = U.cell(key)
		local x, y = Cells.point(u - left, v - top, width, length, turns, flipX, flipY)
		out[U.key(left + x + (dx or 0), top + y + (dy or 0))] = true
	end
	return out
end
function Cells.validate(pattern, library)
	U.fields(pattern, U.set("width length cells"), "Cell pattern")
	assert(
		U.integer(pattern.width, 1, 512)
			and U.integer(pattern.length, 1, 512)
			and type(pattern.cells) == "table"
			and U.count(pattern.cells) <= 65536,
		"Invalid cell pattern size"
	)
	for key, ref in pairs(pattern.cells) do
		local u, v = U.cell(key)
		assert(u and u >= 0 and v >= 0 and u < pattern.width and v < pattern.length, "Pattern cell outside bounds")
		M.cell(ref, library)
	end
end
function Cells.transformed(pattern, turns, flipX, flipY)
	turns = turns or 0
	assert(U.integer(turns, -4, 4), "Use whole quarter turns")
	turns = turns % 4
	local out = {
		width = if turns % 2 == 0 then pattern.width else pattern.length,
		length = if turns % 2 == 0 then pattern.length else pattern.width,
		cells = {},
	}
	local change = T.matrix({ rotation = turns * 90, flipX = flipX, flipY = flipY })
	for key, ref in pairs(pattern.cells) do
		local x, y = U.cell(key)
		x, y = Cells.point(x, y, pattern.width, pattern.length, turns, flipX, flipY)
		local result = U.copy(ref)
		local decomposed = {}
		T.decompose(decomposed, T.multiply(change, T.matrix(ref)))
		local angle = (math.floor((decomposed.rotation or 0) / 90 + 0.5) * 90) % 360
		result.rotation = if angle == 0 then nil else angle
		result.flipX = decomposed.flipX
		result.flipY = nil
		out.cells[U.key(x, y)] = result
	end
	return out
end
function Cells.place(layer, pattern, u, v, map)
	assert(
		U.integer(u, 0, map.width - 1)
			and U.integer(v, 0, map.length - 1)
			and u + pattern.width <= map.width
			and v + pattern.length <= map.length,
		"Cell edit would leave the map"
	)
	local changed = {}
	for key, ref in pairs(pattern.cells) do
		local x, y = U.cell(key)
		key = U.key(u + x, v + y)
		layer.tiles[key] = U.copy(ref)
		changed[key] = true
	end
	return changed
end
return Cells
