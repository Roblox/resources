-- UI text uses only characters that the editor's font draws. Studio draws a box for any
-- other character; a fallback font that happens to draw one is not part of this contract.
local Tests = {}
function Tests.run(package)
	local Icons = require(package.Plugin.Icons)
	local Zip = require(package.Plugin.ZipArchive)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local allowed = {}
	for _, code in utf8.codes(Icons.glyphs) do
		check(code > 127 and not allowed[code], "Icons.glyphs lists each non-ASCII character once")
		allowed[code] = true
	end
	for _, code in utf8.codes("▾▸◇●○≡") do
		check(not allowed[code], "Icons.glyphs leaves out " .. utf8.char(code) .. ", which Source Sans Pro lacks")
	end
	-- ZipArchive's code page 437 table decodes ZIP names; it is never shown as its own text.
	local high = {}
	for byte = 128, 255 do
		table.insert(high, string.char(byte))
	end
	local cp437 = {}
	for _, code in utf8.codes(Zip.decodeName(table.concat(high))) do
		cp437[code] = true
	end
	-- Every non-ASCII character outside comments, with its line. Luau allows them only in strings.
	local function literals(source)
		local found = {}
		local i, line, size = 1, 1, #source
		local function newlines(from, to)
			local _, count = source:sub(from, to):gsub("\n", "")
			return count
		end
		local function collect(from, to)
			local at = line
			for _, code in utf8.codes(source:sub(from, to)) do
				if code == 10 then
					at += 1
				elseif code > 127 then
					table.insert(found, { code = code, line = at })
				end
			end
		end
		while i <= size do
			local c = source:sub(i, i)
			local stop
			if c == "-" and source:sub(i + 1, i + 1) == "-" then
				local level = source:match("^%-%-%[(=*)%[", i)
				stop = if level
					then select(2, source:find("]" .. level .. "]", i, true))
					else (source:find("\n", i, true) or size + 1) - 1
			elseif c == '"' or c == "'" or c == "`" then
				stop = i + 1
				while stop <= size and source:sub(stop, stop) ~= c do
					stop += if source:sub(stop, stop) == "\\" then 2 else 1
				end
				collect(i, stop)
			elseif c == "[" and source:match("^%[=*%[", i) then
				local level = source:match("^%[(=*)%[", i)
				stop = select(2, source:find("]" .. level .. "]", i, true))
				collect(i, stop or size)
			end
			if stop then
				stop = math.min(stop, size)
				line += newlines(i, stop)
				i = stop + 1
			else
				line += if c == "\n" then 1 else 0
				i += 1
			end
		end
		return found
	end
	local sample =
		'local a = "▾" -- ▸\nlocal b = [[◇]] --[[ ● ]] local c = `○{x}`\n-- "≡"\nlocal d = "-- ·" .. \'×\''
	local seen = {}
	for _, item in ipairs(literals(sample)) do
		table.insert(seen, utf8.char(item.code) .. item.line)
	end
	check(
		table.concat(seen, " ") == "▾1 ◇2 ○2 ·4 ×4",
		"The scanner reads strings and skips comments: " .. table.concat(seen, " ")
	)
	local function children(node)
		if typeof(node) == "Instance" then
			return node:GetChildren()
		end
		local list = {}
		for key, child in pairs(node) do
			if type(child) == "table" and child.Parent == node and child.Name == key then
				table.insert(list, child)
			end
		end
		return list
	end
	local function source(node)
		if typeof(node) == "Instance" then
			return if node:IsA("LuaSourceContainer") then node.Source else nil
		end
		return node.Source
	end
	local problems, modules = {}, 0
	local function scan(node, path)
		for _, child in ipairs(children(node)) do
			local where = path .. child.Name
			local text = source(child)
			if text then
				modules += 1
				for _, item in ipairs(literals(text)) do
					if not allowed[item.code] and not (child == package.Plugin.ZipArchive and cp437[item.code]) then
						table.insert(
							problems,
							string.format("%s:%d U+%04X %s", where, item.line, item.code, utf8.char(item.code))
						)
					end
				end
			end
			scan(child, where .. "/")
		end
	end
	scan(package, "")
	check(modules >= 60, "The glyph check read every module: " .. modules)
	check(
		#problems == 0,
		"UI text uses characters outside Icons.glyphs, the list checked in Source Sans Pro. Draw the "
			.. "mark through Icons.luau, or check that the font has the character and add it:\n"
			.. table.concat(problems, "\n")
	)
	return n
end
return Tests
