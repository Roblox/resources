-- The project model: the shape of every saved record, and the checks that each one must pass. Only
-- the current schema is read; an older saved format is not converted. Every caller checks a copy
-- of its change here before the change becomes the saved project.
local U = require(script.Parent.Util)
local Tree = require(script.Parent.Tree)
local T = require(script.Parent.Transform)
local Shapes = require(script.Parent.Shapes)
local Alpha = require(script.Parent.Alpha)
local Terrain = require(script.Parent:FindFirstChild("Terrain"))
local Facts = require(script.Parent.Facts)
local M = {}
local kinds = U.set("ground wall prop decor")
local collisions = U.set("none solid platform ladder")
local loops = U.set("loop once pingpong")
local facings = U.set("up down left right")
local function number(n, lo, hi, where)
	assert(U.finite(n) and n >= lo and n <= hi, where .. " is out of range")
end
local function optionalNumber(n, lo, hi, where)
	if n ~= nil then
		number(n, lo, hi, where)
	end
end
local function boolean(v, where)
	assert(v == nil or type(v) == "boolean", where .. " must be boolean")
end
local function flags(t, words)
	for key in words:gmatch("%S+") do
		boolean(t[key], key)
	end
end
local function dict(t, max, where)
	assert(type(t) == "table" and U.count(t) <= max, where .. " has too many entries")
	for k in pairs(t) do
		assert(U.id(k), where .. ": invalid key " .. tostring(k))
	end
end
local function point(p, limit, where)
	U.fields(p, U.set("x y"), where)
	number(p.x, -limit, limit, where .. " x")
	number(p.y, -limit, limit, where .. " y")
end
local function size(s, limit, whole, where)
	U.fields(s, U.set("w h"), where)
	number(s.w, if whole then 1 else 1e-9, limit, where .. " width")
	number(s.h, if whole then 1 else 1e-9, limit, where .. " height")
	if whole then
		assert(s.w % 1 == 0 and s.h % 1 == 0, where .. " must be whole pixels")
	end
end
local function rect(r, w, h, where)
	U.fields(r, U.set("x y w h"), where)
	assert(
		U.integer(r.x, 0, w - 1)
			and U.integer(r.y, 0, h - 1)
			and U.integer(r.w, 1, w - r.x)
			and U.integer(r.h, 1, h - r.y),
		where .. " is outside its image"
	)
end
function M.properties(t)
	if t == nil then
		return
	end
	dict(t, 32, "Properties")
	for k, v in pairs(t) do
		assert(#k <= 64, "Property key exceeds 64 bytes")
		assert(
			type(v) == "boolean" or U.finite(v) or (type(v) == "string" and #v <= 512 and utf8.len(v)),
			"Property values must be short flat JSON scalars"
		)
	end
	assert(t.deck == nil or type(t.deck) == "boolean", "Deck must be a boolean")
end
local function tags(t, max)
	if t == nil then
		return
	end
	U.list(t, 0, max, "Tags")
	local seen = {}
	for _, tag in ipairs(t) do
		assert(U.label(tag) and not seen[tag], "Tags must be unique labels")
		seen[tag] = true
	end
end
local function common(t, max)
	if t.name ~= nil then
		assert(U.label(t.name), "Invalid display name")
	end
	tags(t.tags, max or 32)
	M.properties(t.properties)
	if t.collision ~= nil and type(t.collision) == "string" then
		assert(collisions[t.collision], "Unknown collision kind")
	end
	if t.kind ~= nil then
		assert(kinds[t.kind], "Unknown art kind")
	end
	assert(t.removed == nil or t.removed == true, "Removed is true or unset")
	if t.playback ~= nil then
		assert(t.playback == "always" or t.playback == "near" or t.playback == "hold", "Unknown playback mode")
	end
	if t.sortOrigin then
		point(t.sortOrigin, 4096, "Sort origin")
	end
end
function M.shape(s, limit)
	assert(type(s) == "table", "Shape must be a record")
	limit = limit or 1048576
	point(s.offset, limit, "Shape offset")
	if s.shape == "rect" then
		U.fields(s, U.set("shape offset size rotation"), "Rectangle")
		size(s.size, limit * 2, false, "Rectangle")
		optionalNumber(s.rotation, -180, 180 - 1e-10, "Shape rotation")
	elseif s.shape == "circle" then
		U.fields(s, U.set("shape offset radius"), "Circle")
		number(s.radius, 1e-9, limit, "Radius")
	else
		error("Unknown shape")
	end
end
local function shapes(list)
	if list == nil then
		return
	end
	U.list(list, 1, 4, "Collision shapes")
	for _, s in ipairs(list) do
		M.shape(s, 4096)
	end
end
function M.choice(choice)
	if choice == nil then
		return
	end
	if choice.mode == "inherit" or choice.mode == "off" then
		U.fields(choice, U.set("mode"), "Collision choice")
	else
		U.fields(choice, U.set("mode shapes kind"), "Collision choice")
		assert(choice.mode == "on", "Unknown collision mode")
		if choice.kind ~= nil then
			assert(
				choice.kind == "solid" or choice.kind == "platform" or choice.kind == "ladder",
				"On needs an active collision kind"
			)
		end
		shapes(choice.shapes)
	end
end
local function frames(list, library, kind)
	U.list(list, 1, 128, "Clip frames")
	for _, frame in ipairs(list) do
		U.fields(frame, U.set(kind .. " ms"), "Frame")
		assert(U.integer(frame.ms, 1, 60000), "Frame duration must be 1–60000 ms")
		assert((if kind == "slice" then library.slices else library.tiles)[frame[kind]], "Missing frame art")
	end
end
local function clip(c, library, kind)
	U.fields(c, U.set("frames loop removed"), "Clip")
	assert(loops[c.loop], "Unknown clip loop")
	assert(c.removed == nil or c.removed == true, "Removed clip flag must be true")
	frames(c.frames, library, kind)
end
function M.crop(page, r)
	if page.image then
		return page.image, r.x, r.y
	end
	for _, part in pairs(page.parts or {}) do
		local a = part.rect
		if r.x >= a.x and r.y >= a.y and r.x + r.w <= a.x + a.w and r.y + r.h <= a.y + a.h then
			return part.image, r.x - a.x, r.y - a.y
		end
	end
	return nil
end
function M.tileRect(library, tile)
	local p = assert(library.pages[tile.page], "Missing tile page")
	local g = assert(p.grid, "Tile requires a page grid")
	return {
		x = (g.marginX or 0) + tile.col * (g.w + (g.spacingX or 0)),
		y = (g.marginY or 0) + tile.row * (g.h + (g.spacingY or 0)),
		w = g.w,
		h = g.h,
	}
end
local function image(uri)
	assert(type(uri) == "string" and uri:match("^rbxassetid://%d+$"), "Bind an rbxassetid image URI")
end
local function page(p)
	U.fields(p, U.set("name width height image parts grid"), "Page")
	assert(U.label(p.name), "Page needs a name")
	assert(U.integer(p.width, 1, 8192) and U.integer(p.height, 1, 8192), "Invalid page dimensions")
	assert(not (p.image and p.parts), "Page image and parts are exclusive")
	if p.image then
		image(p.image)
		assert(p.width <= 1024 and p.height <= 1024, "Split pages larger than 1024 pixels into parts")
	end
	if p.parts then
		dict(p.parts, 64, "Page parts")
		assert(next(p.parts), "Page parts cannot be empty")
		local previous = {}
		for _, part in pairs(p.parts) do
			U.fields(part, U.set("image rect"), "Part")
			image(part.image)
			rect(part.rect, p.width, p.height, "Part")
			local r = part.rect
			assert(r.w <= 1024 and r.h <= 1024, "Part exceeds 1024 pixels")
			for _, a in ipairs(previous) do
				assert(
					r.x + r.w <= a.x or a.x + a.w <= r.x or r.y + r.h <= a.y or a.y + a.h <= r.y,
					"Page parts overlap"
				)
			end
			table.insert(previous, r)
		end
	end
	if p.grid then
		local g = p.grid
		U.fields(g, U.set("w h marginX marginY spacingX spacingY"), "Grid")
		assert(U.integer(g.w, 1, 1024) and U.integer(g.h, 1, 1024), "Invalid grid size")
		for _, key in ipairs({ "marginX", "marginY", "spacingX", "spacingY" }) do
			assert(g[key] == nil or U.integer(g[key], 0, 8192), "Invalid grid " .. key)
		end
		local cols = math.floor((p.width - (g.marginX or 0) + (g.spacingX or 0)) / (g.w + (g.spacingX or 0)))
		local rows = math.floor((p.height - (g.marginY or 0) + (g.spacingY or 0)) / (g.h + (g.spacingY or 0)))
		assert(cols > 0 and rows > 0 and cols * rows <= 4096, "Grid exceeds 4096 positions")
	end
end
local function pixels(p, library, removed)
	assert(type(p) == "table", "Slice needs pixels")
	size(p.size, 1024, true, "Logical canvas")
	if p.kind == "empty" then
		U.fields(p, U.set("kind size"), "Empty pixels")
	else
		U.fields(p, U.set("kind page rect size trim"), "Crop pixels")
		assert(p.kind == "crop", "Unknown pixels variant")
		local owner = assert(library.pages[p.page], "Missing crop page")
		point(p.trim, 1024, "Trim")
		assert(p.trim.x >= 0 and p.trim.y >= 0 and p.trim.x % 1 == 0 and p.trim.y % 1 == 0, "Invalid trim")
		-- Tombstones keep the old crop and geometry even after their page repacks.
		if not removed then
			rect(p.rect, owner.width, owner.height, "Crop")
		else
			U.fields(p.rect, U.set("x y w h"), "Removed crop")
			assert(
				U.integer(p.rect.x, 0, 8192)
					and U.integer(p.rect.y, 0, 8192)
					and U.integer(p.rect.w, 1, 1024)
					and U.integer(p.rect.h, 1, 1024),
				"Invalid removed crop"
			)
		end
		assert(p.trim.x + p.rect.w <= p.size.w and p.trim.y + p.rect.h <= p.size.h, "Crop exceeds logical canvas")
		if owner.parts and not removed then
			assert(M.crop(owner, p.rect), "A slice must fit one bound part")
		end
	end
end
local function cell(reference, library)
	U.fields(reference, U.set("definitionId rotation flipX flipY terrainId collision"), "Cell")
	assert(
		library.tiles[reference.definitionId],
		"Cell references missing sparse tile " .. tostring(reference.definitionId)
	)
	assert(
		reference.rotation == nil
			or reference.rotation == 0
			or reference.rotation == 90
			or reference.rotation == 180
			or reference.rotation == 270,
		"Cells use quarter turns"
	)
	flags(reference, "flipX flipY")
	if reference.terrainId then
		assert(library.terrainSets[reference.terrainId], "Missing cell terrain set")
	end
	if reference.collision ~= nil then
		assert(collisions[reference.collision], "Unknown cell collision kind")
	end
end
M.cell = cell
local function character(c, library)
	U.fields(c, U.set("name size pivot clips collision hit tags properties removed"), "Character")
	assert(U.label(c.name), "Character needs a name")
	size(c.size, 1024, true, "Character canvas")
	point(c.pivot, 4096, "Character pivot")
	common(c)
	shapes(c.hit)
	dict(c.clips, 64, "Character clips")
	assert(next(c.clips), "Character needs a clip")
	for key, cclip in pairs(c.clips) do
		assert(#key <= 64 and not key:find("[^A-Za-z0-9_-]"), "Invalid clip key")
		U.fields(cclip, U.set("facings loop removed"), "Character clip")
		assert(loops[cclip.loop], "Invalid character clip loop")
		assert(cclip.removed == nil or cclip.removed == true, "Invalid removed clip")
		dict(cclip.facings, 4, "Facings")
		assert(next(cclip.facings), "Clip needs a facing")
		for facing, list in pairs(cclip.facings) do
			assert(facings[facing], "Unknown facing")
			frames(list, library, "slice")
			for _, frame in ipairs(list) do
				local s = library.slices[frame.slice]
				local pivot = s.pivot or { x = s.pixels.size.w / 2, y = s.pixels.size.h }
				assert(
					U.equal(s.pixels.size, c.size) and U.equal(pivot, c.pivot),
					"Character frames must share canvas and pivot"
				)
			end
		end
	end
end
local function player(p, library)
	U.fields(p, U.set("sprite clips body"), "Player")
	local c = assert(library.characters[p.sprite], "Player sprite is missing")
	assert(not c.removed, "Player sprite is removed")
	U.fields(p.clips, U.set("top side"), "Player clips")
	U.fields(p.body, U.set("top side"), "Player body")
	for view, required in pairs({ top = { "idle", "walk" }, side = { "idle", "walk", "jump", "fall", "climb" } }) do
		U.fields(p.clips[view], U.set(table.concat(required, " ")), "Player mappings")
		for _, name in ipairs(required) do
			local cc = assert(c.clips[p.clips[view][name]], "Missing player " .. view .. " " .. name .. " clip")
			for _, facing in ipairs(if view == "top" then { "up", "down", "left", "right" } else { "left", "right" }) do
				assert(cc.facings[facing], "Player clip lacks " .. facing)
			end
		end
	end
	U.fields(p.body.top, U.set("radius"), "Top body")
	number(p.body.top.radius, 0.05, 2, "Body radius")
	U.fields(p.body.side, U.set("w h"), "Side body")
	number(p.body.side.w, 0.1, 2, "Body width")
	number(p.body.side.h, 0.1, 4, "Body height")
end
local libraryCache = setmetatable({}, { __mode = "k" })
local mapCache = setmetatable({}, { __mode = "k" })
function M.library(library)
	if libraryCache[library] then
		return
	end
	U.fields(
		library,
		U.set("pages tiles slices sources terrainSets characters player alpha imports overrides"),
		"Library"
	)
	for _, key in ipairs({
		"pages",
		"tiles",
		"slices",
		"sources",
		"terrainSets",
		"characters",
		"alpha",
		"imports",
		"overrides",
	}) do
		assert(type(library[key]) == "table", "Library missing " .. key)
	end
	dict(library.pages, 4096, "Pages")
	dict(library.slices, 65536, "Slices")
	dict(library.characters, 4096, "Characters")
	dict(library.sources, 4096, "Sources")
	dict(library.terrainSets, 1024, "Terrain sets")
	for _, p in pairs(library.pages) do
		page(p)
	end
	local counts = {}
	for id, tile in pairs(library.tiles) do
		U.fields(
			tile,
			U.set("page col row name kind collision shapes sortOrigin clip playback alpha removed tags properties"),
			"Tile"
		)
		assert(
			U.integer(tile.col, 0, 4095)
				and U.integer(tile.row, 0, 4095)
				and id == tile.page .. "." .. tile.col .. "." .. tile.row,
			"Tile ID disagrees with coordinates"
		)
		counts[tile.page] = (counts[tile.page] or 0) + 1
		assert(counts[tile.page] <= 4096, "Too many explicit tiles")
		local r = M.tileRect(library, tile)
		if not tile.removed then
			rect(r, library.pages[tile.page].width, library.pages[tile.page].height, "Tile crop")
		end
		common(tile)
		if tile.shapes then
			U.list(tile.shapes, 1, 4, "Tile shapes")
			for _, shape in ipairs(tile.shapes) do
				rect(shape, r.w, r.h, "Tile shape")
			end
		end
		if tile.clip then
			clip(tile.clip, library, "tile")
			assert(
				not (tile.playback and tile.playback ~= "always" and tile.clip.loop == "pingpong"),
				"Near/hold requires a forward track"
			)
		end
		if tile.alpha then
			Alpha.validate(library, tile.alpha, { w = r.w, h = r.h })
		end
	end
	for _, slice in pairs(library.slices) do
		U.fields(
			slice,
			U.set("name pixels pivot sortOrigin center kind collision hit alpha clip playback tags properties removed"),
			"Slice"
		)
		assert(U.label(slice.name), "Slice needs a name")
		pixels(slice.pixels, library, slice.removed)
		common(slice)
		shapes(slice.hit)
		if slice.pivot then
			point(slice.pivot, 4096, "Pivot")
		end
		if slice.center then
			rect(slice.center, slice.pixels.size.w, slice.pixels.size.h, "9-slice center")
		end
		if slice.clip then
			clip(slice.clip, library, "slice")
			assert(
				not (slice.playback and slice.playback ~= "always" and slice.clip.loop == "pingpong"),
				"Near/hold requires a forward track"
			)
		end
		if slice.alpha then
			Alpha.validate(library, slice.alpha, slice.pixels.size)
		end
	end
	for _, c in pairs(library.characters) do
		character(c, library)
	end
	if library.player then
		player(library.player, library)
	end
	for _, source in pairs(library.sources) do
		U.fields(source, U.set("name width length cells"), "Source")
		assert(U.label(source.name), "Source needs a name")
		assert(U.integer(source.width, 1, 512) and U.integer(source.length, 1, 512), "Invalid source dimensions")
		assert(type(source.cells) == "table", "Source needs cells")
		for key, ref in pairs(source.cells) do
			local u, v = U.cell(key)
			assert(u and u >= 0 and v >= 0 and u < source.width and v < source.length, "Source cell outside bounds")
			cell(ref, library)
		end
	end
	for _, rules in pairs(library.terrainSets) do
		U.fields(rules, U.set("name mode variants"), "Terrain set")
		assert(U.label(rules.name) and (rules.mode == "edge" or rules.mode == "blob"), "Invalid terrain set")
		local required = Terrain.masks(rules.mode)
		assert(
			type(rules.variants) == "table" and U.count(rules.variants) == #required,
			"Terrain set must define every mask"
		)
		for _, mask in ipairs(required) do
			assert(library.tiles[rules.variants[tostring(mask)]], "Missing terrain mask tile " .. mask)
		end
	end
	for key, pin in pairs(library.overrides) do
		assert(pin == true, "Invalid override intent")
		local _, path, parts = Facts.validate(library, key, false)
		if Facts.importGeometry(parts[1], path) then
			local known = false
			for _, source in pairs(library.imports) do
				if source.base[key] then
					known = true
					break
				end
			end
			assert(known or Facts.editable[parts[1]][path[1]], "Import geometry override has no source history")
		elseif parts[1] == "slice" and path[1] == "removed" and #path == 1 then
			-- A reviewed removal of a slice is recorded as the person's choice, so a reimport keeps
			-- it. Only true or false is accepted here, not an edit of any other fact.
			assert(type(library.slices[parts[2]].removed) == "boolean", "Retirement override needs a boolean")
		else
			Facts.path(parts[1], path, true)
		end
	end
	dict(library.imports, 1024, "Imports")
	local owned = {}
	local function claim(importId, key)
		local _, _, parts = Facts.validate(library, key, true)
		local root = Facts.key(parts[1], parts[2])
		assert(not owned[root] or owned[root] == importId, "A definition cannot have two source owners")
		owned[root] = importId
	end
	for importId, record in pairs(library.imports) do
		U.fields(
			record,
			U.set("format fileName fingerprint profile settings members pages names base readers"),
			"Import"
		)
		assert(
			record.format == 2
				and U.label(record.fileName)
				and type(record.fingerprint) == "string"
				and #record.fingerprint == 64
				and not record.fingerprint:find("[^a-f0-9]"),
			"Invalid import identity"
		)
		assert(type(record.profile) == "string" and #record.profile <= 128, "Invalid import profile")
		for _, key in ipairs({ "settings", "members", "pages", "names", "base", "readers" }) do
			assert(type(record[key]) == "table", "Import missing " .. key)
		end
		for key, presence in pairs(record.base) do
			Facts.validate(library, key, false)
			claim(importId, key)
			U.fields(presence, U.set("present value"), "Source base")
			assert(
				type(presence.present) == "boolean" and (presence.present == (presence.value ~= nil)),
				"Invalid source presence"
			)
			Facts.checkReferences(library, key, presence)
		end
		for name, member in pairs(record.members) do
			assert(
				type(name) == "string"
					and #name > 0
					and #name <= 1024
					and utf8.len(name)
					and not name:find("[%c\\]")
					and not name:match("^/")
					and not name:match("^%a:"),
				"Invalid source member"
			)
			for component in name:gmatch("[^/]+") do
				assert(component ~= ".." and component ~= ".", "Source member must be normalized")
			end
			U.fields(member, U.set("fingerprint role bytes"), "Source member")
			assert(
				type(member.fingerprint) == "string"
					and #member.fingerprint == 64
					and not member.fingerprint:find("[^a-f0-9]")
					and U.integer(member.bytes, 0, 8 * 1024 * 1024),
				"Invalid source member fingerprint/size"
			)
			assert(U.label(member.role), "Invalid source role")
		end
		for key, target in pairs(record.names) do
			local parts = Facts.parse(key)
			assert(#parts == 5 and parts[1] == importId, "Source key belongs to another import")
			claim(importId, target)
		end
		for key, pageId in pairs(record.pages) do
			local parts = Facts.parse(key)
			assert(
				#parts == 5 and parts[1] == importId and parts[3] == "page" and library.pages[pageId],
				"Import references missing page"
			)
			claim(importId, Facts.key("page", pageId))
		end
		for key, reader in pairs(record.readers) do
			assert(
				record.base[key] and record.base[key].present and U.label(reader),
				"Reader needs a present source fact"
			)
		end
	end
	if U.immutable(library) then
		libraryCache[library] = true
	end
end
local function camera(c)
	if not c then
		return
	end
	U.fields(c, U.set("cellsHigh"), "Camera")
	optionalNumber(c.cellsHigh, 4, 128, "Camera height")
end
local function shapeBounds(shape, map)
	local left, top, right, bottom = Shapes.bounds(shape)
	assert(
		left >= -4096
			and top >= -4096
			and right <= map.width * map.cellSize + 4096
			and bottom <= map.length * map.cellSize + 4096,
		"Collision extends beyond the map's art margin"
	)
end
function M.object(object, doc, library)
	U.fields(
		object,
		U.set(
			"id key name u v dx dy rotation scale flipX flipY zOffset lockMove hidden facing state states collision tags properties"
		),
		"Instance"
	)
	assert(U.id(object.id) and U.id(object.key) and U.label(object.name), "Invalid instance identity")
	assert(U.integer(object.u, -8192, 524288) and U.integer(object.v, -8192, 524288), "Invalid instance grid anchor")
	local c = doc.map.cellSize
	optionalNumber(object.dx, -c / 2, c / 2 - 1e-10, "Offset X")
	optionalNumber(object.dy, -c / 2, c / 2 - 1e-10, "Offset Y")
	optionalNumber(object.rotation, -180, 180 - 1e-10, "Rotation")
	optionalNumber(object.scale, 0.05, 20, "Scale")
	optionalNumber(object.zOffset, -4096, 4096, "Depth offset")
	flags(object, "flipX flipY lockMove hidden")
	if object.facing then
		assert(facings[object.facing], "Unknown instance facing")
	end
	local x, y = T.anchor(object, c)
	number(x, -4096, doc.map.width * c + 4096, "World X")
	number(y, -4096, doc.map.length * c + 4096, "World Y")
	dict(object.states, 16, "States")
	assert(object.states[object.state], "Missing initial state")
	for _, state in pairs(object.states) do
		U.fields(state, U.set("art collision"), "State")
		M.choice(state.collision)
		local a = state.art
		assert(type(a) == "table", "State needs art")
		if a.kind == "slice" then
			U.fields(a, U.set("kind slice"), "Slice art")
			assert(library.slices[a.slice], "Missing state slice")
		else
			U.fields(a, U.set("kind sprite clip"), "Character art")
			assert(a.kind == "character", "Unknown state art")
			local sprite = assert(library.characters[a.sprite], "Missing state character")
			local cc = assert(sprite.clips[a.clip], "Missing character clip")
			assert(
				cc.facings[object.facing or (if doc.map.view == "top" then "down" else "right")],
				"Missing selected facing"
			)
		end
		local owner = if a.kind == "slice" then library.slices[a.slice] else library.characters[a.sprite]
		local ownerSize = owner.size or owner.pixels.size
		local pivot = owner.pivot or { x = ownerSize.w / 2, y = ownerSize.h }
		local deck = object.properties and object.properties.deck
		if deck == nil then
			deck = owner.properties and owner.properties.deck
		end
		assert(
			doc.map.view == "top" or deck ~= true,
			"Inherited decks require top-down view; clear the deck fact or set this instance's deck to false"
		)
		local anchor = if doc.map.view == "side" then { u = object.u, v = object.v } else object
		local function bounds(list, origin)
			for _, shape in ipairs(list or {}) do
				shapeBounds(T.shape(shape, anchor, c, origin), doc.map)
			end
		end
		bounds(owner.hit, pivot)
		if state.collision then
			bounds(state.collision.shapes, { x = 0, y = 0 })
		end
		if object.collision then
			bounds(object.collision.shapes, { x = 0, y = 0 })
		end
		local kind = owner.collision
			or (
				if a.kind == "character"
						or (owner.kind or "prop") == "prop"
						or owner.kind == "wall"
					then "solid"
					else "none"
			)
		local enabled = kind ~= "none"
		local geometry = owner.hit
		for _, choice in ipairs({ state.collision or {}, object.collision or {} }) do
			if choice.mode == "off" then
				enabled = false
			elseif choice.mode == "on" then
				enabled = true
			end
			geometry = choice.shapes or geometry
		end
		if not geometry and (deck == true or enabled) then
			shapeBounds(
				T.shape(
					{ shape = "rect", offset = { x = ownerSize.w / 2, y = ownerSize.h / 2 }, size = ownerSize },
					anchor,
					c,
					pivot
				),
				doc.map
			)
		end
	end
	M.choice(object.collision)
	tags(object.tags, 16)
	M.properties(object.properties)
end
-- Only callers with a validated immutable baseline may use this proof. Changed
-- state definitions/keys/membership/structure fall back to the complete validator.
function M.objectDelta(baseline, doc, project)
	if not table.isfrozen(baseline) or baseline.library ~= project.library then
		return false
	end
	local before = baseline.maps[doc.id]
	if not before then
		return false
	end
	local ids = require(script.Parent.MapChanges).objects(before, doc)
	if not ids then
		return false
	end
	U.fields(doc, U.set("id revision map tileObjects"), "Map document")
	assert(U.id(doc.id) and U.integer(doc.revision, 0, 2 ^ 53 - 1), "Invalid map identity/revision")
	for id in pairs(ids) do
		M.object(doc.tileObjects[id], doc, project.library)
	end
	-- Membership and keys are unchanged, but moves can overflow a storage chunk.
	local chunks = {}
	for _, object in pairs(doc.tileObjects) do
		local chunk = math.floor(object.u / 16) .. "_" .. math.floor(object.v / 16)
		chunks[chunk] = (chunks[chunk] or 0) + 1
		assert(chunks[chunk] <= 256, "Instance chunk exceeds 256")
	end
	return true
end

function M.map(doc, project, remote)
	local cacheable = U.immutable(doc) and U.immutable(project.library)
	local cached = cacheable and mapCache[doc]
	if cached and cached.library == project.library and cached.remote == not not remote then
		-- Other maps are not part of this document's identity. Recheck the only
		-- cross-map dependency even when all local facts are unchanged.
		if not remote then
			for _, exit in pairs(doc.map.exits) do
				local target = assert(project.maps[exit.targetMap], "Exit target map missing")
				assert(target.map.spawns[exit.targetSpawn], "Exit target spawn missing")
			end
		end
		return cached.index
	end
	U.fields(doc, U.set("id revision map tileObjects"), "Map document")
	assert(U.id(doc.id) and U.integer(doc.revision, 0, 2 ^ 53 - 1), "Invalid map identity/revision")
	local m = doc.map
	local library = project.library
	U.fields(
		m,
		U.set(
			"name width length cellSize view layers tree collision referenceImages spawns exits bindings defaultSpawn movement camera properties"
		),
		"Map"
	)
	assert(
		U.label(m.name)
			and U.integer(m.width, 1, 512)
			and U.integer(m.length, 1, 512)
			and U.integer(m.cellSize, 1, 1024),
		"Invalid map name/size"
	)
	assert(m.view == "top" or m.view == "side", "Choose top-down or side view")
	dict(m.layers, 32, "Layers")
	assert(next(m.layers), "A map needs a tile layer")
	dict(doc.tileObjects, 65536, "Instances")
	dict(m.collision, 4096, "Colliders")
	dict(m.referenceImages, 4096, "Reference images")
	dict(m.spawns, 128, "Spawns")
	dict(m.exits, 128, "Exits")
	dict(m.bindings, 256, "Bindings")
	M.properties(m.properties)
	camera(m.camera)
	if m.movement then
		assert(m.view == "side", "Movement settings apply only to side view")
		U.fields(m.movement, U.set("walkSpeed jumpSpeed gravity maxFallSpeed climbSpeed"), "Movement")
		for k, v in pairs(m.movement) do
			number(v, 0.01, if k == "gravity" then 256 else 64, "Movement " .. k)
		end
	end
	local required = {}
	local function node(kind, id)
		required[kind .. "/" .. id] = true
	end
	for id, layer in pairs(m.layers) do
		U.fields(layer, U.set("name tiles opacity parallax tags properties"), "Layer")
		assert(U.label(layer.name), "Layer needs a name")
		assert(type(layer.tiles) == "table", "Layer needs cells")
		tags(layer.tags, 16)
		M.properties(layer.properties)
		optionalNumber(layer.opacity, 0, 1, "Layer opacity")
		optionalNumber(layer.parallax, -4, 4, "Parallax")
		for key, ref in pairs(layer.tiles) do
			local u, v = U.cell(key)
			assert(u and u >= 0 and v >= 0 and u < m.width and v < m.length, "Painted cell outside map")
			cell(ref, library)
			assert(m.view == "side" or ref.collision == nil, "Cell collision overrides are side-view only")
			local tile = library.tiles[ref.definitionId]
			assert(
				m.view == "top" or not (tile.properties and tile.properties.deck == true),
				"Deck tiles require top-down view"
			)
		end
		node("layer", id)
	end
	local keys, chunks = {}, {}
	for id, object in pairs(doc.tileObjects) do
		M.object(object, doc, library)
		assert(id == object.id, "Instance ID differs from dictionary key")
		assert(
			not keys[object.key] and (object.key == id or not doc.tileObjects[object.key]),
			"Instance keys must be unique and cannot shadow an ID"
		)
		keys[object.key] = true
		local chunk = math.floor(object.u / 16) .. "_" .. math.floor(object.v / 16)
		chunks[chunk] = (chunks[chunk] or 0) + 1
		assert(chunks[chunk] <= 256, "Instance chunk exceeds 256")
		node("object", id)
	end
	for id, c in pairs(m.collision) do
		assert(m.view == "top", "Side-view maps cannot contain Block/Open colliders")
		U.fields(c, U.set("id name kind geometry enabled"), "Collider")
		assert(c.id == id and (c.kind == "block" or c.kind == "open"), "Invalid collider")
		if c.name then
			assert(U.label(c.name), "Invalid collider name")
		end
		boolean(c.enabled, "Collider enabled")
		M.shape(c.geometry, math.max(m.width, m.length) * m.cellSize + 4096)
		local g = c.geometry
		shapeBounds(
			if g.shape == "circle"
				then { shape = "circle", x = g.offset.x, y = g.offset.y, r = g.radius }
				else {
					shape = "rect",
					x = g.offset.x,
					y = g.offset.y,
					w = g.size.w,
					h = g.size.h,
					rotation = g.rotation,
				},
			m
		)
		node("collider", id)
	end
	for id, r in pairs(m.referenceImages) do
		U.fields(r, U.set("id slice x y scale rotation opacity"), "Reference image")
		assert(r.id == id and library.slices[r.slice], "Missing reference slice")
		number(r.x, -4096, m.width * m.cellSize + 4096, "Reference X")
		number(r.y, -4096, m.length * m.cellSize + 4096, "Reference Y")
		optionalNumber(r.scale, 0.05, 20, "Reference scale")
		optionalNumber(r.rotation, -180, 180 - 1e-10, "Reference rotation")
		optionalNumber(r.opacity, 0, 1, "Reference opacity")
		node("reference", id)
	end
	assert(type(m.tree) == "table", "Map needs a World tree")
	for key, n in pairs(m.tree) do
		U.fields(n, U.set("kind id parent order visible locked name collapsed world together"), "Tree node")
		assert(U.id(n.id) and key == n.kind .. "/" .. n.id and U.integer(n.order, 1, 2 ^ 31 - 1), "Invalid tree node")
		flags(n, "visible locked collapsed world")
		if n.kind == "folder" then
			assert(U.label(n.name), "Folder needs a name")
		else
			assert(required[key], "Tree points to a missing record")
			required[key] = nil
			assert(
				n.name == nil and n.world == nil and n.together == nil and n.collapsed == nil,
				"Folder fields on a nonfolder node"
			)
		end
		if n.together then
			U.fields(n.together, U.set("anchorV"), "Together")
			optionalNumber(n.together.anchorV, -4096 / m.cellSize, m.length + 4096 / m.cellSize, "Together anchor")
		end
		assert(#U.encode(n) <= 2048, "Tree entry exceeds 2048 bytes")
	end
	assert(not next(required), "A record has no tree node")
	local index = Tree.index(doc)
	if m.view == "side" then
		for id, o in pairs(doc.tileObjects) do
			assert(index.band["object/" .. id] == 1, "Side-view instances belong inside World")
			assert(not (o.properties and o.properties.deck), "Decks require top-down view")
		end
	end
	for _, spawn in pairs(m.spawns) do
		U.fields(spawn, U.set("u v"), "Spawn")
		assert(U.integer(spawn.u, 0, m.width - 1) and U.integer(spawn.v, 0, m.length - 1), "Spawn outside map")
	end
	if m.defaultSpawn then
		assert(m.spawns[m.defaultSpawn], "Missing default spawn")
	end
	for _, exit in pairs(m.exits) do
		U.fields(exit, U.set("name u v w h targetMap targetSpawn mode enabled objectId requires"), "Exit")
		if exit.name then
			assert(U.label(exit.name), "Invalid exit name")
		end
		assert(
			U.integer(exit.u, 0, m.width - 1)
				and U.integer(exit.v, 0, m.length - 1)
				and U.integer(exit.w, 1, m.width - exit.u)
				and U.integer(exit.h, 1, m.length - exit.v),
			"Exit outside map"
		)
		assert(exit.mode == "walk" or exit.mode == "interact", "Unknown exit mode")
		boolean(exit.enabled, "Exit enabled")
		assert(U.id(exit.targetMap) and U.id(exit.targetSpawn), "Invalid exit target")
		if not remote then
			local target = assert(project.maps[exit.targetMap], "Exit target map missing")
			assert(target.map.spawns[exit.targetSpawn], "Exit target spawn missing")
		end
		if exit.objectId then
			assert(doc.tileObjects[exit.objectId], "Exit object missing")
		end
		if exit.requires then
			U.fields(exit.requires, U.set("objectId state"), "Exit requirement")
			local o = assert(doc.tileObjects[exit.requires.objectId], "Exit requirement object missing")
			assert(o.states[exit.requires.state], "Exit requirement state missing")
		end
	end
	for _, binding in pairs(m.bindings) do
		U.fields(binding, U.set("objectId trigger radius requiresState once actions"), "Binding")
		local object = assert(doc.tileObjects[binding.objectId], "Binding object missing")
		assert(binding.trigger == "interact", "Unknown binding trigger")
		optionalNumber(binding.radius, 0.1, 16, "Interaction radius")
		boolean(binding.once, "Binding once")
		if binding.requiresState then
			assert(object.states[binding.requiresState], "Binding required state missing")
		end
		U.list(binding.actions, 1, 16, "Actions")
		for _, action in ipairs(binding.actions) do
			if action.kind == "exit" then
				U.fields(action, U.set("kind exitId enabled"), "Exit action")
				assert(m.exits[action.exitId] and type(action.enabled) == "boolean", "Invalid exit action")
			else
				local o = assert(doc.tileObjects[action.objectId], "Action object missing")
				if action.kind == "state" then
					U.fields(action, U.set("kind objectId state"), "State action")
					assert(o.states[action.state], "Action state missing")
				elseif action.kind == "move" then
					U.fields(action, U.set("kind objectId x y"), "Move action")
					number(action.x, -4096, m.width * m.cellSize + 4096, "Action X")
					number(action.y, -4096, m.length * m.cellSize + 4096, "Action Y")
				elseif action.kind == "show" then
					U.fields(action, U.set("kind objectId visible"), "Show action")
					assert(type(action.visible) == "boolean", "Show needs visible")
				else
					error("Unknown action")
				end
			end
		end
	end
	if cacheable then
		mapCache[doc] = { library = project.library, remote = not not remote, index = index }
	end
	return index
end
function M.validate(project, remote)
	U.fields(project, U.set("schemaVersion revision libraryRevision startMapId camera library maps"), "Project")
	assert(project.schemaVersion == 4, "Unsupported project schema; fresh projects only")
	assert(
		U.integer(project.revision, 0, 2 ^ 53 - 1) and U.integer(project.libraryRevision, 0, 2 ^ 53 - 1),
		"Invalid project revisions"
	)
	dict(project.maps, 64, "Maps")
	camera(project.camera)
	M.library(project.library)
	if project.startMapId then
		assert(project.maps[project.startMapId], "Start map is missing")
	end
	for id, doc in pairs(project.maps) do
		assert(id == doc.id, "Map ID mismatch")
		M.map(doc, project, remote)
	end
	return project
end
function M.project()
	return {
		schemaVersion = 4,
		revision = 0,
		libraryRevision = 0,
		library = {
			pages = {},
			tiles = {},
			slices = {},
			sources = {},
			terrainSets = {},
			characters = {},
			alpha = {},
			imports = {},
			overrides = {},
		},
		maps = {},
	}
end
function M.newMap(id, name, view, width, length, cellSize)
	return {
		id = id,
		revision = 0,
		tileObjects = {},
		map = {
			name = name,
			width = width or 32,
			length = length or 24,
			cellSize = cellSize or 16,
			view = view or "top",
			layers = { ground = { name = "Ground", tiles = {} } },
			tree = {
				["layer/ground"] = { kind = "layer", id = "ground", order = 1 },
				["folder/world"] = { kind = "folder", id = "world", name = "World", world = true, order = 2 },
			},
			collision = {},
			referenceImages = {},
			spawns = {},
			exits = {},
			bindings = {},
		},
	}
end
return M
