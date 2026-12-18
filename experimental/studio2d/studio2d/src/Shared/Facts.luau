-- The facts of a Library record: which fields each kind of record has, which of them a person can
-- edit, and how to read and set one by its path. Import compares a fact's values by these paths.
local U = require(script.Parent.Util)
local Facts = {
	stores = {
		page = "pages",
		tile = "tiles",
		slice = "slices",
		character = "characters",
		source = "sources",
		terrainSet = "terrainSets",
	},
}
Facts.editable = {
	page = U.set("name image parts grid"),
	tile = U.set("name kind collision shapes sortOrigin clip playback tags properties"),
	slice = U.set("name pivot sortOrigin center kind collision hit clip playback tags properties"),
	character = U.set("name size pivot clips collision hit tags properties"),
	source = U.set("name cells width length"),
	terrainSet = U.set("name mode variants"),
}
local fields = {
	page = "name width height image parts grid",
	tile = "page col row name kind collision shapes sortOrigin clip playback alpha removed tags properties",
	slice = "name pixels pivot sortOrigin center kind collision hit alpha clip playback tags properties removed",
	character = "name size pivot clips collision hit tags properties removed",
	source = "name width length cells",
	terrainSet = "name mode variants",
}
function Facts.path(kind, path, editable)
	U.list(path, 1, 4, "Fact path")
	for _, part in ipairs(path) do
		assert(type(part) == "string" and #part > 0 and #part <= 128, "Invalid fact component")
	end
	local first = path[1]
	assert(fields[kind] and U.set(fields[kind])[first], "Unknown Library fact")
	if editable then
		assert(Facts.editable[kind][first], "Fact is not editable")
	end
	if #path == 1 then
		return
	end
	if first == "clip" and (kind == "slice" or kind == "tile") then
		assert(#path == 2 and U.set("frames loop removed")[path[2]], "Edit clip frames or loop as a whole")
	elseif first == "clips" and kind == "character" then
		assert(U.id(path[2]) and #path[2] <= 64 and not path[2]:find("[^A-Za-z0-9_-]"), "Invalid clip key")
		if #path >= 3 then
			assert(U.set("facings loop removed")[path[3]], "Unknown character clip fact")
		end
		if #path == 4 then
			assert(path[3] == "facings" and U.set("up down left right")[path[4]], "Edit a whole facing track")
		end
	elseif first == "cells" and kind == "source" then
		assert(#path == 2 and U.cell(path[2]), "Edit a whole source cell")
	else
		error("This structured fact is edited as a whole")
	end
	assert(not editable or path[#path] ~= "removed", "Removed status is owned by intake")
end
function Facts.key(kind, id, path)
	local parts = { kind, id }
	for _, part in ipairs(path or {}) do
		table.insert(parts, part)
	end
	return U.encode(parts)
end
function Facts.importGeometry(kind, path)
	local field = path[1]
	if kind == "page" then
		return U.set("width height image parts grid")[field] == true
	end
	if kind == "tile" then
		return U.set("page col row alpha")[field] == true
	end
	if kind == "slice" then
		return U.set("pixels alpha pivot")[field] == true
	end
	if kind == "character" then
		return field == "size" or field == "pivot" or field == "clips" and (#path <= 2 or path[3] == "facings")
	end
	return false
end
function Facts.parse(key)
	assert(type(key) == "string" and #key <= 2048 and key:sub(1, 1) == "[", "Invalid qualified key")
	local parts = {}
	local i = 2
	while i <= #key do
		if key:sub(i, i) == "]" then
			assert(i == #key, "Trailing qualified key data")
			break
		end
		assert(key:sub(i, i) == '"', "Qualified keys contain strings")
		i += 1
		local chars = {}
		local closed = false
		while i <= #key do
			local c = key:sub(i, i)
			i += 1
			if c == '"' then
				closed = true
				break
			end
			if c == "\\" then
				c = key:sub(i, i)
				i += 1
				local replacements =
					{ ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
				assert(replacements[c], "Qualified key uses a noncanonical escape")
				c = replacements[c]
			end
			table.insert(chars, c)
		end
		assert(closed, "Unterminated qualified key")
		table.insert(parts, table.concat(chars))
		assert(#parts <= 12, "Qualified key too deep")
		if key:sub(i, i) == "," then
			i += 1
		else
			assert(key:sub(i, i) == "]", "Invalid qualified key delimiter")
		end
	end
	assert(#parts >= 2 and U.encode(parts) == key, "Qualified key is not canonical")
	return parts
end
function Facts.owner(library, key)
	local parts = Facts.parse(key)
	local store = assert(Facts.stores[parts[1]], "Unknown fact owner")
	local record = assert(library[store][parts[2]], "Missing fact owner " .. parts[2])
	local path = {}
	for i = 3, #parts do
		table.insert(path, parts[i])
	end
	return record, path, parts
end
function Facts.get(library, key)
	local record, path = Facts.owner(library, key)
	return U.presence(U.get(record, path))
end
function Facts.validate(library, key, allowOwner)
	local record, path, parts = Facts.owner(library, key)
	assert(U.id(parts[2]), "Invalid fact owner ID")
	if #path > 0 then
		Facts.path(parts[1], path, false)
	else
		assert(allowOwner, "Fact path is required")
	end
	return record, path, parts
end
function Facts.set(library, key, value)
	local record, path = Facts.owner(library, key)
	assert(#path > 0, "A fact cannot replace its owner")
	local target = record
	for i = 1, #path - 1 do
		if target[path[i]] == nil then
			if not value.present then
				return
			end
			target[path[i]] = {}
		end
		assert(type(target[path[i]]) == "table", "Fact parent is not a record")
		target = target[path[i]]
	end
	target[path[#path]] = if value.present then U.copy(value.value) else nil
	if record.clip and not next(record.clip) then
		record.clip = nil
	end
end
function Facts.prefix(parent, key)
	return parent == key or key:sub(1, #parent - 1) == parent:sub(1, -2) and key:sub(#parent, #parent) == ","
end
function Facts.pins(library, key)
	local result = {}
	for pin in pairs(library.overrides) do
		if Facts.prefix(pin, key) then
			table.insert(result, pin)
		end
	end
	table.sort(result)
	return result
end
function Facts.checkReferences(library, key, presence)
	if not presence.present then
		return
	end
	local parts = Facts.parse(key)
	local kind, field = parts[1], parts[3]
	local value = presence.value
	local function exists(store, id)
		assert(
			type(id) == "string" and library[store][id],
			"Source history references missing " .. store .. " " .. tostring(id)
		)
	end
	local function frames(list, refKind)
		for _, frame in pairs(list) do
			exists(if refKind == "tile" then "tiles" else "slices", frame[refKind])
		end
	end
	local function clip(c, refKind)
		if c.frames then
			frames(c.frames, refKind)
		end
	end
	local function characterClip(c)
		for _, track in pairs(c.facings or {}) do
			frames(track, "slice")
		end
	end
	local function cell(ref)
		exists("tiles", ref.definitionId)
		if ref.terrainId then
			exists("terrainSets", ref.terrainId)
		end
	end
	if kind == "tile" and field == "page" then
		exists("pages", value)
	elseif kind == "slice" and field == "pixels" then
		if value.kind == "crop" then
			exists("pages", value.page)
		end
	elseif (kind == "slice" or kind == "tile") and field == "clip" then
		if #parts == 3 then
			clip(value, kind)
		elseif parts[4] == "frames" then
			frames(value, kind)
		end
	elseif kind == "character" and field == "clips" then
		if #parts == 3 then
			for _, c in pairs(value) do
				characterClip(c)
			end
		elseif #parts == 4 then
			characterClip(value)
		elseif parts[5] == "facings" then
			if #parts == 5 then
				for _, track in pairs(value) do
					frames(track, "slice")
				end
			else
				frames(value, "slice")
			end
		end
	elseif kind == "source" and field == "cells" then
		if #parts == 3 then
			for _, ref in pairs(value) do
				cell(ref)
			end
		else
			cell(value)
		end
	elseif kind == "terrainSet" and field == "variants" then
		for _, id in pairs(value) do
			exists("tiles", id)
		end
	end
end
function Facts.flatten(kind, id, record)
	local facts = {}
	local function fact(path, value)
		facts[Facts.key(kind, id, path)] = U.presence(value)
	end
	for field, value in pairs(record) do
		if field == "clips" and kind == "character" then
			for clipKey, clip in pairs(value) do
				fact({ "clips", clipKey, "loop" }, clip.loop)
				if clip.removed then
					fact({ "clips", clipKey, "removed" }, true)
				end
				for facing, frames in pairs(clip.facings) do
					fact({ "clips", clipKey, "facings", facing }, frames)
				end
			end
		elseif field == "clip" then
			for name, part in pairs(value) do
				fact({ "clip", name }, part)
			end
		elseif field == "cells" and kind == "source" then
			for cell, ref in pairs(value) do
				fact({ "cells", cell }, ref)
			end
		else
			fact({ field }, value)
		end
	end
	return facts
end
function Facts.baseAt(library, key)
	for _, source in pairs(library.imports) do
		if source.base[key] then
			return source.base[key]
		end
	end
	local result, known = {}, false
	local root = Facts.parse(key)
	for _, source in pairs(library.imports) do
		for child, value in pairs(source.base) do
			if Facts.prefix(key, child) then
				local parts = Facts.parse(child)
				local path = {}
				for i = #root + 1, #parts do
					table.insert(path, parts[i])
				end
				if #path > 0 and value.present then
					local owner = result
					for i = 1, #path - 1 do
						owner[path[i]] = owner[path[i]] or {}
						owner = owner[path[i]]
					end
					owner[path[#path]] = U.copy(value.value)
				end
				known = true
			end
		end
	end
	return if known and next(result) then U.presence(result) else { present = false }
end
return Facts
