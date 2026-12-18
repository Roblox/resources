-- A PNG decoder in Luau, so that the plugin can read the pixels of a picked file with no HTTP
-- request, file system or upload. A game never loads it. Limits on size and on work stop a damaged
-- or hostile file from holding Studio.
local PNG = { maxBytes = 8 * 1024 * 1024, maxDimension = 4096, maxPixels = 16 * 1024 * 1024 }
local band, bxor, rshift, lshift = bit32.band, bit32.bxor, bit32.rshift, bit32.lshift
local crcTable = {}
for i = 0, 255 do
	local c = i
	for _ = 1, 8 do
		c = bxor(rshift(c, 1), if band(c, 1) == 1 then 0xedb88320 else 0)
	end
	crcTable[i] = c
end
-- The two checksums yield to `step` after each MiB of a long input.
local function crc(bytes, step)
	local c, size = 0xffffffff, #bytes
	for first = 1, size, 1048576 do
		for i = first, math.min(first + 1048575, size) do
			c = bxor(rshift(c, 8), crcTable[band(bxor(c, bytes:byte(i)), 255)])
		end
		if step and first + 1048575 < size then
			step()
		end
	end
	return bxor(c, 0xffffffff)
end
local function u32(bytes, p)
	assert(p >= 1 and p + 3 <= #bytes, "Truncated PNG integer")
	local a, b, c, d = bytes:byte(p, p + 3)
	return ((a * 256 + b) * 256 + c) * 256 + d
end
local function adler(bytes, step)
	local a, b, size = 1, 0, #bytes
	for first = 1, size, 1048576 do
		for i = first, math.min(first + 1048575, size) do
			a = (a + bytes:byte(i)) % 65521
			b = (b + a) % 65521
		end
		if step and first + 1048575 < size then
			step()
		end
	end
	return b * 65536 + a
end
local function reverse(code, n)
	local result = 0
	for _ = 1, n do
		result = result * 2 + band(code, 1)
		code = rshift(code, 1)
	end
	return result
end
local function huffman(lengths)
	local count, nextCode, decode, max = {}, {}, {}, 0
	for _, n in ipairs(lengths) do
		assert(n >= 0 and n <= 15, "Invalid DEFLATE code length")
		if n > 0 then
			count[n] = (count[n] or 0) + 1
			max = math.max(max, n)
		end
	end
	local code, space = 0, 1
	for n = 1, 15 do
		space = space * 2 - (count[n] or 0)
		assert(space >= 0, "Oversubscribed DEFLATE tree")
		code = (code + (count[n - 1] or 0)) * 2
		nextCode[n] = code
	end
	for index, n in ipairs(lengths) do
		if n > 0 then
			local value = reverse(nextCode[n], n)
			nextCode[n] += 1
			decode[n] = decode[n] or {}
			decode[n][value] = index - 1
		end
	end
	return { decode = decode, max = max }
end
local fixedLengths, fixedDistances = {}, {}
for i = 0, 287 do
	fixedLengths[i + 1] = if i <= 143 then 8 elseif i <= 255 then 9 elseif i <= 279 then 7 else 8
end
for i = 1, 32 do
	fixedDistances[i] = 5
end
local fixed, fixedDistance = huffman(fixedLengths), huffman(fixedDistances)
local lengthBase = {
	3,
	4,
	5,
	6,
	7,
	8,
	9,
	10,
	11,
	13,
	15,
	17,
	19,
	23,
	27,
	31,
	35,
	43,
	51,
	59,
	67,
	83,
	99,
	115,
	131,
	163,
	195,
	227,
	258,
}
local lengthExtra = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local distanceBase = {
	1,
	2,
	3,
	4,
	5,
	7,
	9,
	13,
	17,
	25,
	33,
	49,
	65,
	97,
	129,
	193,
	257,
	385,
	513,
	769,
	1025,
	1537,
	2049,
	3073,
	4097,
	6145,
	8193,
	12289,
	16385,
	24577,
}
local distanceExtra =
	{ 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
local function inflate(bytes, expected, step, raw)
	assert(
		type(expected) == "number" and expected % 1 == 0 and expected >= 0 and expected <= PNG.maxPixels * 8,
		"DEFLATE output exceeds the byte budget"
	)
	assert(#bytes >= (if raw then 1 else 6), "Truncated zlib stream")
	if not raw then
		local cmf, flg = bytes:byte(1, 2)
		assert(
			band(cmf, 15) == 8 and rshift(cmf, 4) <= 7 and (cmf * 256 + flg) % 31 == 0 and band(flg, 32) == 0,
			"Unsupported zlib header"
		)
	end
	local lastByte = #bytes - (if raw then 0 else 4)
	local pos, acc, bits = if raw then 1 else 3, 0, 0
	local function read(n)
		while bits < n do
			assert(pos <= lastByte, "Truncated DEFLATE stream")
			acc += lshift(bytes:byte(pos), bits)
			bits += 8
			pos += 1
		end
		local value = band(acc, 2 ^ n - 1)
		acc = rshift(acc, n)
		bits -= n
		return value
	end
	local function symbol(tree)
		local value = 0
		for n = 1, tree.max do
			value += lshift(read(1), n - 1)
			local code = tree.decode[n] and tree.decode[n][value]
			if code ~= nil then
				return code
			end
		end
		error("Invalid DEFLATE symbol", 0)
	end
	local out = buffer.create(expected)
	-- Yield on input read as well as output made, so a stream of blocks that
	-- make no output cannot hold Studio.
	local size, nextYield, nextInput = 0, 32768, pos + 32768
	local function push(value)
		assert(size < expected, "PNG decompression exceeds declared dimensions")
		buffer.writeu8(out, size, value)
		size += 1
	end
	local final = 0
	repeat
		if pos >= nextInput then
			if step then
				step(size, expected)
			end
			nextYield, nextInput = size + 32768, pos + 32768
		end
		final = read(1)
		local kind = read(2)
		if kind == 0 then
			acc, bits = 0, 0
			local length = read(16)
			assert(read(16) == 65535 - length, "Invalid stored DEFLATE length")
			for _ = 1, length do
				push(read(8))
				if size >= nextYield then
					if step then
						step(size, expected)
					end
					nextYield, nextInput = size + 32768, pos + 32768
				end
			end
		else
			assert(kind ~= 3, "Reserved DEFLATE block")
			local literals, distances = fixed, fixedDistance
			if kind == 2 then
				local nl, nd, nc = read(5) + 257, read(5) + 1, read(4) + 4
				assert(nl <= 286, "Invalid DEFLATE literal count")
				local order = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }
				local lengths = table.create(19, 0)
				for i = 1, nc do
					lengths[order[i] + 1] = read(3)
				end
				local tree = huffman(lengths)
				lengths = {}
				while #lengths < nl + nd do
					local value = symbol(tree)
					if value <= 15 then
						table.insert(lengths, value)
					else
						assert(value <= 18 and (value ~= 16 or #lengths > 0), "Invalid repeated DEFLATE length")
						local n = if value == 16 then read(2) + 3 elseif value == 17 then read(3) + 3 else read(7) + 11
						local repeated = if value == 16 then lengths[#lengths] else 0
						assert(#lengths + n <= nl + nd, "DEFLATE lengths overflow")
						for _ = 1, n do
							table.insert(lengths, repeated)
						end
					end
				end
				local l, d = {}, {}
				for i = 1, nl do
					l[i] = lengths[i]
				end
				for i = 1, nd do
					d[i] = lengths[nl + i]
				end
				assert(l[257] > 0, "Missing DEFLATE end marker")
				literals, distances = huffman(l), huffman(d)
			end
			while true do
				local value = symbol(literals)
				if value == 256 then
					break
				elseif value < 256 then
					push(value)
				else
					assert(value <= 285, "Reserved DEFLATE length")
					local i = value - 256
					local n = lengthBase[i] + read(lengthExtra[i])
					local d = symbol(distances) + 1
					assert(d <= 30, "Reserved DEFLATE distance")
					d = distanceBase[d] + read(distanceExtra[d])
					assert(d <= size and size + n <= expected, "Invalid DEFLATE back reference")
					for _ = 1, n do
						push(buffer.readu8(out, size - d))
					end
				end
				if size >= nextYield then
					if step then
						step(size, expected)
					end
					nextYield, nextInput = size + 32768, pos + 32768
				end
			end
		end
	until final == 1
	assert(size == expected and pos == lastByte + 1, "PNG decompressed size or stream length differs")
	if not raw then
		assert(adler(buffer.tostring(out), step) == u32(bytes, #bytes - 3), "PNG zlib checksum mismatch")
	end
	return out
end
local function dimensions(w, h)
	assert(
		type(w) == "number"
			and type(h) == "number"
			and w % 1 == 0
			and h % 1 == 0
			and w >= 1
			and h >= 1
			and w <= PNG.maxDimension
			and h <= PNG.maxDimension
			and w * h <= PNG.maxPixels,
		"PNG exceeds the 4096-axis / 16 megapixel source budget"
	)
end
local function paeth(a, b, c)
	local p = a + b - c
	local x, y, z = math.abs(p - a), math.abs(p - b), math.abs(p - c)
	return if x <= y and x <= z then a elseif y <= z then b else c
end
-- ZIP entries use the same CRC-32 and raw DEFLATE streams as PNG chunks.
PNG.crc32, PNG.adler32 = crc, adler
function PNG.inflateRaw(bytes, expected, step)
	return inflate(bytes, expected, step, true)
end
-- The size from the signature and IHDR alone, without decoding pixels.
function PNG.header(bytes)
	assert(
		type(bytes) == "string" and #bytes <= PNG.maxBytes and bytes:sub(1, 8) == "\137PNG\13\10\26\10",
		"Not a PNG image, or larger than 8 MiB"
	)
	assert(#bytes >= 33 and bytes:sub(13, 16) == "IHDR" and u32(bytes, 9) == 13, "Invalid PNG header")
	assert(crc(bytes:sub(13, 29)) == u32(bytes, 30), "PNG header checksum mismatch")
	local width, height = u32(bytes, 17), u32(bytes, 21)
	dimensions(width, height)
	return { width = width, height = height, depth = bytes:byte(25), kind = bytes:byte(26) }
end
function PNG.decode(bytes, step)
	assert(
		type(bytes) == "string" and #bytes <= PNG.maxBytes and bytes:sub(1, 8) == "\137PNG\13\10\26\10",
		"Choose a PNG of at most 8 MiB"
	)
	local p, w, h, depth, kind, palette, alpha = 9, nil, nil, nil, nil, nil, nil
	local idat, ended, sawData, dataEnded, chunks = {}, false, false, false, 0
	while p <= #bytes do
		-- Empty chunks never reach the checksum's MiB yield.
		chunks += 1
		if step and chunks % 4096 == 0 then
			step()
		end
		local n = u32(bytes, p)
		assert(n <= PNG.maxBytes and p + n + 11 <= #bytes, "Truncated PNG chunk")
		local tag = bytes:sub(p + 4, p + 7)
		local body = bytes:sub(p + 8, p + 7 + n)
		assert(crc(tag .. body, step) == u32(bytes, p + 8 + n), "PNG chunk checksum mismatch: " .. tag)
		if tag == "IHDR" then
			assert(not w and p == 9 and n == 13, "Invalid PNG header")
			w, h, depth, kind = u32(body, 1), u32(body, 5), body:byte(9), body:byte(10)
			dimensions(w, h)
			assert(
				body:byte(11) == 0 and body:byte(12) == 0 and body:byte(13) == 0,
				"Interlaced PNGs are not supported; export a non-interlaced PNG"
			)
			assert(
				(depth == 8 and (kind == 0 or kind == 2 or kind == 3 or kind == 4 or kind == 6))
					or (kind == 3 and (depth == 1 or depth == 2 or depth == 4)),
				"Use an 8-bit RGB/RGBA/grayscale or indexed PNG"
			)
		elseif tag == "PLTE" then
			assert(w and not sawData and not palette and n > 0 and n % 3 == 0 and n <= 768, "Invalid PNG palette")
			palette = body
		elseif tag == "tRNS" then
			assert(w and not sawData and not alpha, "Invalid PNG transparency")
			alpha = body
		elseif tag == "IDAT" then
			assert(w and not dataEnded, "Invalid PNG data order")
			sawData = true
			table.insert(idat, body)
		elseif tag == "IEND" then
			assert(w and sawData and n == 0 and p + n + 11 == #bytes, "Invalid PNG end")
			ended = true
			break
		else
			assert(w and band(tag:byte(1), 32) ~= 0, "Unsupported critical PNG chunk: " .. tag)
			assert(tag ~= "acTL", "Animated PNG is not a sprite timeline; supply frame PNGs or a spritesheet")
		end
		if sawData and tag ~= "IDAT" then
			dataEnded = true
		end
		p += n + 12
	end
	assert(ended, "PNG has no end marker")
	local channels = ({ [0] = 1, [2] = 3, [3] = 1, [4] = 2, [6] = 4 })[kind]
	if kind == 3 then
		assert(palette and (not alpha or #alpha <= #palette / 3), "Indexed PNG needs a valid palette")
	end
	if alpha and kind ~= 3 then
		assert((kind == 0 and #alpha == 2) or (kind == 2 and #alpha == 6), "Invalid PNG transparency")
	end
	local stride = math.ceil(w * channels * depth / 8)
	local bpp = math.max(1, math.ceil(channels * depth / 8))
	local raw = inflate(table.concat(idat), (stride + 1) * h, step)
	local rgba = buffer.create(w * h * 4)
	local previous = buffer.create(stride)
	for y = 0, h - 1 do
		local base = y * (stride + 1)
		local filter = buffer.readu8(raw, base)
		assert(filter <= 4, "Invalid PNG filter")
		local row = buffer.create(stride)
		for x = 0, stride - 1 do
			local a = if x >= bpp then buffer.readu8(row, x - bpp) else 0
			local b = buffer.readu8(previous, x)
			local c = if x >= bpp then buffer.readu8(previous, x - bpp) else 0
			local delta = if filter == 0
				then 0
				elseif filter == 1 then a
				elseif filter == 2 then b
				elseif filter == 3 then math.floor((a + b) / 2)
				else paeth(a, b, c)
			buffer.writeu8(row, x, (buffer.readu8(raw, base + 1 + x) + delta) % 256)
		end
		for x = 0, w - 1 do
			local r, g, b, a = 0, 0, 0, 255
			local offset = x * channels
			if kind == 3 then
				local index = band(
					rshift(buffer.readu8(row, math.floor(x * depth / 8)), 8 - depth - (x * depth) % 8),
					2 ^ depth - 1
				)
				assert(index * 3 + 3 <= #palette, "PNG palette index out of range")
				r, g, b = palette:byte(index * 3 + 1, index * 3 + 3)
				a = if alpha and index < #alpha then alpha:byte(index + 1) else 255
			elseif kind == 0 or kind == 4 then
				r = buffer.readu8(row, offset)
				g, b = r, r
				if kind == 4 then
					a = buffer.readu8(row, offset + 1)
				elseif alpha and r == alpha:byte(1) * 256 + alpha:byte(2) then
					a = 0
				end
			else
				r, g, b = buffer.readu8(row, offset), buffer.readu8(row, offset + 1), buffer.readu8(row, offset + 2)
				if kind == 6 then
					a = buffer.readu8(row, offset + 3)
				elseif
					alpha
					and r == alpha:byte(1) * 256 + alpha:byte(2)
					and g == alpha:byte(3) * 256 + alpha:byte(4)
					and b == alpha:byte(5) * 256 + alpha:byte(6)
				then
					a = 0
				end
			end
			local o = (y * w + x) * 4
			buffer.writeu8(rgba, o, r)
			buffer.writeu8(rgba, o + 1, g)
			buffer.writeu8(rgba, o + 2, b)
			buffer.writeu8(rgba, o + 3, a)
		end
		previous = row
		if step and y % 32 == 0 then
			step(y, h)
		end
	end
	return { width = w, height = h, pixels = rgba }
end
return PNG
