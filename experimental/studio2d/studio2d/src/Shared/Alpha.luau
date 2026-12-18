-- A record of which pixels of an image are opaque, kept as bits in blocks of 128 by 128 pixels with
-- a fingerprint, and the rectangles that cover the opaque pixels.
local U = require(script.Parent.Util)
local Hash = require(script.Parent.SHA256)
local Alpha = {}
local digits = "0123456789abcdef"

function Alpha.fingerprint(size, any, full, blocks)
	return Hash.hex(U.encode({ w = size.w, h = size.h, any = any, full = full, blocks = blocks }))
end

function Alpha.build(size, sample)
	local any, full, blocks = false, true, {}
	for by = 0, math.floor((size.h - 1) / 128) do
		for bx = 0, math.floor((size.w - 1) / 128) do
			local w, h = math.min(128, size.w - bx * 128), math.min(128, size.h - by * 128)
			local bytes = table.create(math.ceil(w * h / 8), 0)
			local occupied = false
			for y = 0, h - 1 do
				for x = 0, w - 1 do
					local a = sample(bx * 128 + x, by * 128 + y)
					full = full and a == 255
					if a > 0 then
						any, occupied = true, true
						local bit = y * w + x
						local at = math.floor(bit / 8) + 1
						bytes[at] += 2 ^ (bit % 8)
					end
				end
			end
			if occupied then
				local chars = {}
				for _, b in ipairs(bytes) do
					table.insert(
						chars,
						string.sub(digits, math.floor(b / 16) + 1, math.floor(b / 16) + 1)
							.. string.sub(digits, b % 16 + 1, b % 16 + 1)
					)
				end
				blocks[bx .. "_" .. by] = table.concat(chars)
			end
		end
	end
	if full or not any then
		blocks = {}
	end
	return { fingerprint = Alpha.fingerprint(size, any, full, blocks), any = any, full = full },
		if next(blocks) then blocks else nil
end

function Alpha.at(library, descriptor, size, x, y)
	if x < 0 or y < 0 or x >= size.w or y >= size.h then
		return false
	end
	if not descriptor then
		return nil
	end
	if not descriptor.any then
		return false
	end
	if descriptor.full then
		return true
	end
	x, y = math.floor(x), math.floor(y)
	local bx, by = math.floor(x / 128), math.floor(y / 128)
	local blocks = library.alpha[descriptor.fingerprint]
	assert(blocks, "Missing exact alpha blocks")
	local hex = blocks[bx .. "_" .. by]
	if not hex then
		return false
	end
	local w = math.min(128, size.w - bx * 128)
	local bit = (y - by * 128) * w + x - bx * 128
	local i = math.floor(bit / 8) * 2 + 1
	return bit32.band(tonumber(hex:sub(i, i + 1), 16), 2 ^ (bit % 8)) ~= 0
end

-- Exact nonoverlapping run cover; never silently approximates an opening.
function Alpha.rectangles(w, h, sample)
	local result, previous = {}, {}
	for y = 0, h - 1 do
		local current = {}
		local x = 0
		while x < w do
			if not sample(x, y) then
				x += 1
				continue
			end
			local first = x
			repeat
				x += 1
			until x == w or not sample(x, y)
			local key = first .. ":" .. x
			local rectangle = previous[key]
			if rectangle then
				rectangle.h += 1
			else
				rectangle = { x = first, y = y, w = x - first, h = 1 }
				table.insert(result, rectangle)
			end
			current[key] = rectangle
		end
		previous = current
	end
	table.sort(result, function(a, b)
		if a.y ~= b.y then
			return a.y < b.y
		elseif a.x ~= b.x then
			return a.x < b.x
		elseif a.w ~= b.w then
			return a.w < b.w
		else
			return a.h < b.h
		end
	end)
	return result
end

function Alpha.validate(library, descriptor, size)
	U.fields(descriptor, U.set("fingerprint any full"), "Alpha")
	assert(
		type(descriptor.any) == "boolean"
			and type(descriptor.full) == "boolean"
			and (not descriptor.full or descriptor.any),
		"Invalid alpha flags"
	)
	assert(
		type(descriptor.fingerprint) == "string"
			and #descriptor.fingerprint == 64
			and not descriptor.fingerprint:find("[^0-9a-f]"),
		"Invalid alpha fingerprint"
	)
	local blocks = library.alpha[descriptor.fingerprint] or (if descriptor.full or not descriptor.any then {} else nil)
	assert(type(blocks) == "table", "Missing alpha store")
	for key, hex in pairs(blocks) do
		local a, b = key:match("^(%d+)_(%d+)$")
		local bx, by = tonumber(a), tonumber(b)
		assert(
			bx and by and bx * 128 < size.w and by * 128 < size.h and key == bx .. "_" .. by,
			"Invalid alpha block key"
		)
		local bits = math.min(128, size.w - bx * 128) * math.min(128, size.h - by * 128)
		assert(
			type(hex) == "string" and #hex == math.ceil(bits / 8) * 2 and not hex:find("[^0-9a-f]"),
			"Invalid alpha block"
		)
		assert(hex:find("[1-9a-f]"), "Zero alpha blocks must be omitted")
		if bits % 8 ~= 0 then
			assert(tonumber(hex:sub(-2), 16) < 2 ^ (bits % 8), "Nonzero alpha padding")
		end
	end
	assert((not descriptor.full and descriptor.any) or next(blocks) == nil, "Constant alpha must omit blocks")
	assert(
		Alpha.fingerprint(size, descriptor.any, descriptor.full, blocks) == descriptor.fingerprint,
		"Alpha fingerprint mismatch"
	)
end
return Alpha
