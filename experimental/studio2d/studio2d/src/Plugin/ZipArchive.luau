-- Reads PNG/JSON source members of a ZIP pack, with no filesystem or
-- HTTP. Only stored and DEFLATE entries open, and budgets bound a hostile
-- archive. A damaged or unsupported entry is skipped with its reason; it does
-- not stop the rest of the pack.
local PNG = require(script.Parent.PixelPNG)
local Zip = {
	maxBytes = 64 * 1024 * 1024,
	maxEntries = 2048,
	maxEntryBytes = PNG.maxBytes,
	maxTotalBytes = 128 * 1024 * 1024,
}

-- IBM code page 437, bytes 128 to 255: the ZIP name encoding when an entry
-- does not set the UTF-8 flag (APPNOTE 4.4.4, appendix D).
local CP437 = {}
for _, code in
	utf8.codes(
		"ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐"
			.. "└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\194\160"
	)
do
	table.insert(CP437, code)
end
assert(#CP437 == 128, "Code page 437 table is incomplete")

local function u16(bytes, p)
	assert(p >= 1 and p + 1 <= #bytes, "The ZIP file is truncated")
	local a, b = bytes:byte(p, p + 1)
	return a + b * 256
end

local function u32(bytes, p)
	assert(p >= 1 and p + 3 <= #bytes, "The ZIP file is truncated")
	local a, b, c, d = bytes:byte(p, p + 3)
	return a + b * 256 + c * 65536 + d * 16777216
end

-- Many tools write UTF-8 names without the flag, so valid UTF-8 wins over
-- CP437 even when the flag is clear.
function Zip.decodeName(raw)
	if utf8.len(raw) then
		return raw
	end
	local out = table.create(#raw)
	for i = 1, #raw do
		local byte = raw:byte(i)
		out[i] = if byte < 128 then string.char(byte) else utf8.char(CP437[byte - 127])
	end
	return table.concat(out)
end

local function normalize(path)
	path = path:gsub("\\", "/")
	assert(
		utf8.len(path) and not path:find("[%c]") and not path:match("^/") and not path:match("^%a:"),
		"Archive member name must be relative UTF-8 without controls"
	)
	while path:sub(1, 2) == "./" do
		path = path:sub(3)
	end
	local parts = {}
	for part in path:gmatch("[^/]+") do
		assert(part ~= "..", "Archive member cannot contain ..")
		if part ~= "." then
			table.insert(parts, part)
		end
	end
	return table.concat(parts, "/") .. (if path:sub(-1) == "/" then "/" else "")
end

-- Folders and operating-system metadata are not pages and are not reported.
local function ignored(path)
	local base = path:match("[^/]*$")
	return path == ""
		or path:sub(-1) == "/"
		or path:sub(1, 9) == "__MACOSX/"
		or base:sub(1, 2) == "._"
		or base == ".DS_Store"
		or base == "Icon\r"
		or base == "Thumbs.db"
end

function Zip.isZip(bytes)
	return type(bytes) == "string" and (bytes:sub(1, 4) == "PK\3\4" or bytes:sub(1, 4) == "PK\5\6")
end

local function findDirectory(bytes)
	for p = #bytes - 21, math.max(1, #bytes - 21 - 65535), -1 do
		if bytes:byte(p) == 0x50 and bytes:sub(p, p + 3) == "PK\5\6" then
			return p
		end
	end
	error("The ZIP file has no central directory; it may be truncated", 0)
end

local function extract(bytes, entry, step)
	if bit32.band(entry.flags, 1) ~= 0 then
		return nil, "encrypted; export the pack without a password"
	end
	if entry.method ~= 0 and entry.method ~= 8 then
		return nil, "compression method " .. entry.method .. "; save the ZIP with standard compression"
	end
	if entry.size == 0 then
		return nil, "empty file"
	end
	if entry.size > Zip.maxEntryBytes then
		return nil, "larger than 8 MiB"
	end
	local header = entry.offset + 1
	if bytes:sub(header, header + 3) ~= "PK\3\4" then
		return nil, "damaged: its local header is missing"
	end
	if header + 29 > #bytes then
		return nil, "damaged: the ZIP ends inside its local header"
	end
	local start = header + 30 + u16(bytes, header + 26) + u16(bytes, header + 28)
	if start + entry.compressed - 1 > #bytes then
		return nil, "damaged: the ZIP ends inside this file"
	end
	local data = bytes:sub(start, start + entry.compressed - 1)
	if entry.method == 0 then
		if entry.compressed ~= entry.size then
			return nil, "damaged: stored sizes differ"
		end
	else
		local ok, result = pcall(PNG.inflateRaw, data, entry.size, step)
		if not ok then
			return nil, "damaged: " .. tostring(result)
		end
		data = buffer.tostring(result)
	end
	if PNG.crc32(data, step) ~= entry.crc then
		return nil, "damaged: its checksum differs"
	end
	return data
end

-- Returns { files = { { name, bytes } }, skipped = { { name, reason } } } in
-- central-directory order. PNG and JSON are data; no archive code is executed.
function Zip.read(bytes, step)
	assert(Zip.isZip(bytes), "Not a ZIP file")
	assert(#bytes <= Zip.maxBytes, "Choose a ZIP of at most 64 MiB")
	local directory = findDirectory(bytes)
	assert(
		u16(bytes, directory + 4) == 0 and u16(bytes, directory + 6) == 0,
		"Split ZIP archives are not supported; save the pack as one ZIP"
	)
	local count, size, offset = u16(bytes, directory + 10), u32(bytes, directory + 12), u32(bytes, directory + 16)
	assert(
		count ~= 0xFFFF and size ~= 0xFFFFFFFF and offset ~= 0xFFFFFFFF,
		"ZIP64 archives are not supported; save the ZIP without ZIP64"
	)
	assert(u16(bytes, directory + 8) == count, "Split ZIP archives are not supported; save the pack as one ZIP")
	assert(count <= Zip.maxEntries, "The ZIP has more than 2,048 entries")
	assert(offset + size <= directory - 1, "The ZIP central directory is damaged")
	local result, seen, total = { files = {}, skipped = {} }, {}, 0
	local p = offset + 1
	for _ = 1, count do
		assert(bytes:sub(p, p + 3) == "PK\1\2", "The ZIP central directory is damaged")
		local flags = u16(bytes, p + 8)
		local nameLength = u16(bytes, p + 28)
		local entry = {
			flags = flags,
			method = u16(bytes, p + 10),
			crc = u32(bytes, p + 16),
			compressed = u32(bytes, p + 20),
			size = u32(bytes, p + 24),
			offset = u32(bytes, p + 42),
		}
		assert(p + 45 + nameLength <= offset + size, "The ZIP central directory is damaged")
		local path = normalize(Zip.decodeName(bytes:sub(p + 46, p + 45 + nameLength)))
		p += 46 + nameLength + u16(bytes, p + 30) + u16(bytes, p + 32)
		if ignored(path) then
			continue
		end
		local reason
		assert(not seen[path], "Duplicate normalized archive member: " .. path)
		seen[path] = true
		if not path:lower():match("%.png$") and not path:lower():match("%.json$") then
			reason = "unsupported source member; choose PNG, kit.json or Aseprite JSON"
		else
			total += entry.size
			assert(total <= Zip.maxTotalBytes, "The ZIP holds more than 128 MiB of selected data; import it in parts")
			local data, failure = extract(bytes, entry, step)
			if data then
				table.insert(result.files, { name = path, bytes = data })
			end
			assert(not failure, "Cannot read " .. path .. ": " .. tostring(failure))
		end
		if reason then
			table.insert(result.skipped, { name = path, reason = reason })
		end
		if step then
			step()
		end
	end
	return result
end

return Zip
