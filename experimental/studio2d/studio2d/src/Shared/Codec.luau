-- Turns a project into the named text entries that are saved in the place, and back. Each entry
-- has a size limit. The same entries carry a map from the server to a client.
local U = require(script.Parent.Util)
local M = require(script.Parent.Model)
local Hash = require(script.Parent.SHA256)
local Codec = { entryBytes = 28000, pageBytes = 32768, maxWirePages = 512 }
local manifests = setmetatable({}, { __mode = "k" })
local packedOwners = setmetatable({}, { __mode = "k" })
local importStores = { members = "Members", pages = "Pages", names = "Names", base = "Base", readers = "Readers" }
local function without(value, fields)
	local out = table.clone(value)
	for _, key in ipairs(fields) do
		out[key] = nil
	end
	return out
end
local function mapMetadata(doc, id)
	return {
		format = 11,
		id = id,
		revision = doc.revision,
		map = without(doc.map, { "layers", "tree", "collision", "referenceImages" }),
	}
end
local function objectPath(mapId, id, object)
	return "Maps/" .. mapId .. "/Objects/" .. math.floor(object.u / 16) .. "_" .. math.floor(object.v / 16) .. "/" .. id
end
-- Internal, validated object-only snapshot updates use the same canonical paths
-- and header encoder as a full pack. No alternate movement store is introduced.
function Codec.updateObjects(entries, before, after, ids)
	local result = table.clone(entries)
	local function put(path, value)
		local bytes = U.encode(value)
		assert(#bytes <= Codec.entryBytes, "Entry exceeds 28000 bytes: " .. path)
		result[path] = bytes
	end
	put("Maps/" .. after.id .. "/Metadata", mapMetadata(after, after.id))
	for id in pairs(ids) do
		result[objectPath(before.id, id, assert(before.tileObjects[id], "before.tileObjects[id]"))] = nil
		put(objectPath(after.id, id, assert(after.tileObjects[id], "after.tileObjects[id]")), after.tileObjects[id])
	end
	return result
end
function Codec.pack(project, validated)
	if not validated then
		M.validate(project)
	end
	local entries = {}
	local function owner(value, write)
		local reusable = U.immutable(value)
		local packed = reusable and packedOwners[value]
		if not packed then
			local outer = entries
			entries = {}
			write()
			packed, entries = entries, outer
			local bytes = 0
			for path, data in pairs(packed) do
				bytes += #path + #data
			end
			if reusable and bytes <= 8 * 1024 * 1024 then
				packedOwners[value] = table.freeze(packed)
			end
		end
		for path, data in pairs(packed) do
			assert(not entries[path], "Duplicate storage entry")
			entries[path] = data
		end
	end
	local function put(path, value)
		local bytes = U.encode(value)
		assert(#bytes <= Codec.entryBytes, "Entry exceeds 28000 bytes: " .. path)
		assert(not entries[path], "Duplicate storage entry")
		entries[path] = bytes
	end
	local function pages(prefix, values)
		local page, n, index, size = {}, 0, 1, 2
		local function flush()
			if n > 0 then
				put(prefix .. string.format("/Page%04d", index), page)
				index += 1
				page = {}
				n = 0
				size = 2
			end
		end
		for _, key in ipairs(U.keys(values)) do
			-- Count each escaped member once, keeping the object/depth validation.
			local contribution = #U.encode({ [key] = values[key] }) - 2
			assert(contribution + 2 <= Codec.entryBytes, "Single dictionary entry is too large: " .. prefix)
			if n >= 64 or size + contribution + (if n > 0 then 1 else 0) > Codec.entryBytes then
				flush()
			end
			page[key] = values[key]
			size += contribution + (if n > 0 then 1 else 0)
			n += 1
		end
		flush()
	end
	put("Format", 9)
	put("Project", without(project, { "library", "maps" }))
	local lib = project.library
	owner(lib, function()
		for id, page in pairs(lib.pages) do
			put("Tilesets/" .. id .. "/Metadata", { format = 2, page = page })
			local definitions = {}
			for tileId, tile in pairs(lib.tiles) do
				if tile.page == id then
					definitions[tileId] = tile
				end
			end
			pages("Tilesets/" .. id .. "/Definitions", definitions)
		end
		for id, slice in pairs(lib.slices) do
			put("Slices/" .. id, slice)
		end
		for id, source in pairs(lib.sources) do
			put("Sources/" .. id .. "/Metadata", without(source, { "cells" }))
			pages("Sources/" .. id .. "/Cells", source.cells)
		end
		for id, rules in pairs(lib.terrainSets) do
			put("TerrainSets/" .. id, rules)
		end
		for id, sprite in pairs(lib.characters) do
			local path = "Characters/" .. id
			put(path .. "/Metadata", without(sprite, { "clips" }))
			for key, clip in pairs(sprite.clips) do
				local cp = path .. "/Clips/" .. key
				put(cp .. "/Metadata", without(clip, { "facings" }))
				for facing, frames in pairs(clip.facings) do
					put(cp .. "/Facings/" .. facing .. "/Page0001", frames)
				end
			end
		end
		if lib.player then
			put("Player", lib.player)
		end
		pages("Overrides", lib.overrides)
		for fingerprint, blocks in pairs(lib.alpha) do
			for block, hex in pairs(blocks) do
				put("Alpha/" .. fingerprint .. "/" .. block, hex)
			end
		end
		for id, record in pairs(lib.imports) do
			local path = "Imports/" .. id
			put(path .. "/Metadata", without(record, { "members", "pages", "names", "base", "readers" }))
			for _, key in ipairs({ "members", "pages", "names", "base", "readers" }) do
				pages(path .. "/" .. importStores[key], record[key])
			end
		end
	end)
	for id, doc in pairs(project.maps) do
		assert(id == doc.id, "Map ID mismatch")
		owner(doc, function()
			local path = "Maps/" .. id
			local m = doc.map
			put(path .. "/Metadata", mapMetadata(doc, id))
			for layerId, layer in pairs(m.layers) do
				local lp = path .. "/Layers/" .. layerId
				put(lp .. "/Metadata", without(layer, { "tiles" }))
				local chunks = {}
				for key, ref in pairs(layer.tiles) do
					local u, v = U.cell(key)
					local chunk = math.floor(u / 16) .. "_" .. math.floor(v / 16)
					chunks[chunk] = chunks[chunk] or {}
					chunks[chunk][key] = ref
				end
				for chunk, cells in pairs(chunks) do
					pages(lp .. "/Chunks/" .. chunk, cells)
				end
			end
			for _, node in pairs(m.tree) do
				put(path .. "/Tree/" .. node.kind .. "_" .. node.id, node)
			end
			for objectId, o in pairs(doc.tileObjects) do
				put(objectPath(id, objectId, o), o)
			end
			for colId, col in pairs(m.collision) do
				put(path .. "/Colliders/" .. colId, col)
			end
			for refId, ref in pairs(m.referenceImages) do
				put(path .. "/ReferenceImages/" .. refId, ref)
			end
		end)
	end
	return entries
end

-- Each owner stores one Metadata header; every entry below "<owner>/" requires it.
local owners = {
	{ kind = "page", pattern = "^(Tilesets/[^/]+)/" },
	{ kind = "source", pattern = "^(Sources/[^/]+)/" },
	{ kind = "character", pattern = "^(Characters/[^/]+)/" },
	{ kind = "clip", pattern = "^(Characters/[^/]+/Clips/[^/]+)/" },
	{ kind = "import", pattern = "^(Imports/[^/]+)/" },
	{ kind = "map", pattern = "^(Maps/[^/]+)/" },
	{ kind = "layer", pattern = "^(Maps/[^/]+/Layers/[^/]+)/" },
}
function Codec.orphans(entries)
	local found = {}
	for path in pairs(entries) do
		for _, owner in ipairs(owners) do
			local prefix = path:match(owner.pattern)
			if prefix and path ~= prefix .. "/Metadata" and entries[prefix .. "/Metadata"] == nil then
				found[prefix] = found[prefix] or { kind = owner.kind, path = prefix, entries = 0 }
				found[prefix].entries += 1
			end
		end
	end
	local result = {}
	for _, prefix in ipairs(U.keys(found)) do
		table.insert(result, found[prefix])
	end
	return result
end

function Codec.unpack(entries, decode, remote, previous, freeze)
	assert(entries.Format == "9", "Unsupported project format; create a fresh Studio2D 2.0 project")
	local missing = Codec.orphans(entries)
	if missing[1] then
		local first = missing[1]
		error(
			string.format(
				"Missing storage header: %s %s has %d entries but no %s/Metadata",
				first.kind,
				first.path,
				first.entries,
				first.path
			) .. (if #missing > 1 then string.format("; %d owners lack headers", #missing) else "")
		)
	end
	local used = {}
	local function read(path)
		local bytes = assert(entries[path], "Missing storage entry: " .. path)
		assert(type(bytes) == "string" and #bytes <= Codec.entryBytes, "Oversized storage entry: " .. path)
		used[path] = true
		return decode(bytes)
	end
	-- Owner discovery was a whole-store scan for every page/map/layer/import.
	-- Build the same direct-child/suffix lookup once, without relaxing layout checks.
	local direct, suffixes = {}, {}
	for path in pairs(entries) do
		local prefix, name = path:match("^(.*)/([^/]+)$")
		if prefix then
			direct[prefix] = direct[prefix] or {}
			direct[prefix][name] = true
			local parent, id = prefix:match("^(.*)/([^/]+)$")
			parent, id = parent or "", id or prefix
			suffixes[parent] = suffixes[parent] or {}
			suffixes[parent][name] = suffixes[parent][name] or {}
			suffixes[parent][name][id] = true
		end
	end
	local function children(prefix, suffix)
		local found = if suffix then suffixes[prefix] and suffixes[prefix][suffix] else direct[prefix]
		return U.keys(found or {})
	end
	local function pages(prefix)
		local result = {}
		local names = children(prefix, nil)
		for index, name in ipairs(names) do
			assert(name == string.format("Page%04d", index), "Missing/reordered dictionary page: " .. prefix)
			local values = read(prefix .. "/" .. name)
			assert(type(values) == "table" and U.count(values) <= 64, "Oversized dictionary page")
			for key, value in pairs(values) do
				assert(result[key] == nil, "Duplicate dictionary key")
				result[key] = value
			end
		end
		return result
	end
	used.Format = true
	local p = read("Project")
	U.fields(p, U.set("schemaVersion revision libraryRevision startMapId camera"), "Stored project header")
	p.maps = {}
	p.library = M.project().library
	local lib = p.library
	for _, id in ipairs(children("Tilesets", "Metadata")) do
		local path = "Tilesets/" .. id
		local metadata = read(path .. "/Metadata")
		assert(metadata.format == 2, "Unsupported page format")
		U.fields(metadata, U.set("format page"), "Page envelope")
		lib.pages[id] = metadata.page
		for key, value in pairs(pages(path .. "/Definitions")) do
			assert(not lib.tiles[key], "Duplicate tile")
			lib.tiles[key] = value
		end
	end
	for _, id in ipairs(children("Slices")) do
		lib.slices[id] = read("Slices/" .. id)
	end
	for _, id in ipairs(children("Sources", "Metadata")) do
		local path = "Sources/" .. id
		local s = read(path .. "/Metadata")
		U.fields(s, U.set("name width length"), "Stored source header")
		s.cells = pages(path .. "/Cells")
		lib.sources[id] = s
	end
	for _, id in ipairs(children("TerrainSets")) do
		lib.terrainSets[id] = read("TerrainSets/" .. id)
	end
	for _, id in ipairs(children("Characters", "Metadata")) do
		local path = "Characters/" .. id
		local s = read(path .. "/Metadata")
		U.fields(s, U.set("name size pivot collision hit tags properties removed"), "Stored character header")
		s.clips = {}
		lib.characters[id] = s
		for _, key in ipairs(children(path .. "/Clips", "Metadata")) do
			local cp = path .. "/Clips/" .. key
			local clip = read(cp .. "/Metadata")
			U.fields(clip, U.set("loop removed"), "Stored clip header")
			clip.facings = {}
			s.clips[key] = clip
			for _, facing in ipairs(children(cp .. "/Facings", "Page0001")) do
				clip.facings[facing] = read(cp .. "/Facings/" .. facing .. "/Page0001")
			end
		end
	end
	if entries.Player then
		lib.player = read("Player")
	end
	lib.overrides = pages("Overrides")
	for path in pairs(entries) do
		local fingerprint, block = path:match("^Alpha/([^/]+)/([^/]+)$")
		if fingerprint then
			lib.alpha[fingerprint] = lib.alpha[fingerprint] or {}
			lib.alpha[fingerprint][block] = read(path)
		end
	end
	for _, id in ipairs(children("Imports", "Metadata")) do
		local path = "Imports/" .. id
		local r = read(path .. "/Metadata")
		assert(r.format == 2, "Unsupported import format")
		U.fields(r, U.set("format fileName fingerprint profile settings"), "Stored import header")
		lib.imports[id] = r
		for _, key in ipairs({ "members", "pages", "names", "base", "readers" }) do
			r[key] = pages(path .. "/" .. importStores[key])
		end
	end
	for _, id in ipairs(children("Maps", "Metadata")) do
		local path = "Maps/" .. id
		local header = read(path .. "/Metadata")
		assert(header.format == 11, "Unsupported map format")
		U.fields(header, U.set("format id revision map"), "Map envelope")
		local doc = { id = header.id, revision = header.revision, map = header.map, tileObjects = {} }
		p.maps[id] = doc
		local m = doc.map
		U.fields(
			m,
			U.set("name width length cellSize view spawns exits bindings defaultSpawn movement camera properties"),
			"Stored map header"
		)
		m.layers = {}
		m.tree = {}
		m.collision = {}
		m.referenceImages = {}
		for _, layerId in ipairs(children(path .. "/Layers", "Metadata")) do
			local lp = path .. "/Layers/" .. layerId
			local layer = read(lp .. "/Metadata")
			U.fields(layer, U.set("name opacity parallax tags properties"), "Stored layer header")
			layer.tiles = {}
			m.layers[layerId] = layer
			local chunks = {}
			for ep in pairs(entries) do
				if ep:sub(1, #lp + 8) == lp .. "/Chunks/" then
					local name = ep:sub(#lp + 9):match("^([^/]+)/")
					if name then
						chunks[name] = true
					end
				end
			end
			for chunk in pairs(chunks) do
				for key, ref in pairs(pages(lp .. "/Chunks/" .. chunk)) do
					local u, v = U.cell(key)
					assert(u and chunk == math.floor(u / 16) .. "_" .. math.floor(v / 16), "Cell in wrong chunk")
					assert(not layer.tiles[key], "Duplicate cell")
					layer.tiles[key] = ref
				end
			end
		end
		for _, name in ipairs(children(path .. "/Tree")) do
			local n = read(path .. "/Tree/" .. name)
			assert(name == n.kind .. "_" .. n.id and not m.tree[n.kind .. "/" .. n.id], "Duplicate/misnamed tree node")
			m.tree[n.kind .. "/" .. n.id] = n
		end
		local op = path .. "/Objects/"
		for ep in pairs(entries) do
			if ep:sub(1, #op) == op then
				local chunk, objectId = ep:sub(#op + 1):match("^([^/]+)/([^/]+)$")
				assert(chunk, "Invalid object storage path")
				local o = read(ep)
				assert(
					o.id == objectId
						and chunk == math.floor(o.u / 16) .. "_" .. math.floor(o.v / 16)
						and not doc.tileObjects[objectId],
					"Object in wrong chunk/duplicate"
				)
				doc.tileObjects[objectId] = o
			end
		end
		for _, colId in ipairs(children(path .. "/Colliders")) do
			m.collision[colId] = read(path .. "/Colliders/" .. colId)
		end
		for _, refId in ipairs(children(path .. "/ReferenceImages")) do
			m.referenceImages[refId] = read(path .. "/ReferenceImages/" .. refId)
		end
	end
	for path in pairs(entries) do
		assert(used[path], "Unknown storage entry: " .. path)
	end
	if previous and U.immutable(previous) then
		if U.equal(p.library, previous.library) then
			p.library = previous.library
		end
		for id, doc in pairs(p.maps) do
			if U.equal(doc, previous.maps[id]) then
				p.maps[id] = previous.maps[id]
			end
		end
	end
	if freeze then
		U.freeze(p)
	end
	M.validate(p, remote)
	return p
end
-- Internal client path: the baseline project/entries were decoded together and
-- frozen after validation. Network.apply checks patch framing/manifests first.
-- Only existing objects and the map revision may change; all other bytes must
-- match. Structural changes retain the complete reader and its ownership checks.
function Codec.readPatch(project, before, after, decode)
	local function full()
		return Codec.unpack(after, decode, true), false
	end
	if not table.isfrozen(project) or U.count(project.maps) ~= 1 then
		return full()
	end
	local mapId, old = next(project.maps)
	local revision, objects = old.revision, {}
	for _, change in ipairs(Codec.difference(before, after)) do
		if change.path == "Maps/" .. mapId .. "/Metadata" and change.after then
			assert(#change.after <= Codec.entryBytes, "Oversized map metadata")
			local header = decode(change.after)
			U.fields(header, U.set("format id revision map"), "Map envelope")
			if header.format ~= 11 or header.id ~= mapId or not U.equal(header.map, mapMetadata(old, mapId).map) then
				return full()
			end
			revision = header.revision
		else
			local owner, _, id = change.path:match("^Maps/([^/]+)/Objects/([^/]+)/([^/]+)$")
			if owner ~= mapId or not old.tileObjects[id] then
				return full()
			end
			objects[id] = objects[id] or {}
			if change.after then
				assert(not objects[id].path, "Object in wrong chunk/duplicate")
				objects[id].path = change.path
			end
		end
	end
	local candidate, doc = table.clone(project), table.clone(old)
	candidate.maps = { [mapId] = doc }
	doc.revision, doc.tileObjects = revision, table.clone(old.tileObjects)
	for id, change in pairs(objects) do
		if not change.path then
			return full()
		end
		local bytes = after[change.path]
		assert(#bytes <= Codec.entryBytes, "Oversized object entry")
		local object = decode(bytes)
		local oldPath = objectPath(mapId, id, old.tileObjects[id])
		assert(
			object.id == id
				and objectPath(mapId, id, object) == change.path
				and (oldPath == change.path or after[oldPath] == nil),
			"Object in wrong chunk/duplicate"
		)
		doc.tileObjects[id] = object
	end
	if not M.objectDelta(project, doc, candidate) then
		M.map(doc, candidate, true)
	end
	return candidate, true
end
local function manifestEntries(entries, previous)
	local cached = table.isfrozen(entries) and manifests[entries]
	if cached then
		return cached.hash, cached.hashes
	end
	local parts, hashes = {}, {}
	for _, path in ipairs(U.keys(entries)) do
		local hash = if previous and previous.entries[path] == entries[path] then previous.hashes[path] else nil
		hashes[path] = hash or Hash.hex(entries[path])
		table.insert(parts, #path .. ":" .. path .. ":" .. hashes[path])
	end
	local hash = Hash.hex(table.concat(parts, "\n"))
	table.freeze(hashes)
	if table.isfrozen(entries) then
		manifests[entries] = { hash = hash, hashes = hashes }
	end
	return hash, hashes
end
function Codec.manifest(entries)
	-- Keep the public one-result API; storage readers can return a second Instance.
	local hash = manifestEntries(entries)
	return hash
end
function Codec.updatedManifest(entries, before)
	local cached = table.isfrozen(before) and manifests[before]
	local hash = manifestEntries(entries, if cached then { entries = before, hashes = cached.hashes } else nil)
	return hash
end
function Codec.difference(before, after)
	local result = {}
	local keys = {}
	for k in pairs(before) do
		keys[k] = true
	end
	for k in pairs(after) do
		keys[k] = true
	end
	for _, k in ipairs(U.keys(keys)) do
		if before[k] ~= after[k] then
			table.insert(result, { path = k, before = before[k], after = after[k] })
		end
	end
	return result
end
local function wireEnvelope(plan, index, count)
	return {
		wire = 10,
		session = plan.session,
		revision = plan.revision,
		libraryRevision = plan.libraryRevision,
		manifest = plan.manifest,
		index = index,
		count = count,
		entries = {},
	}
end
function Codec.prepareWire(entries, session, mapRevision, libraryRevision, previous)
	entries = table.freeze(table.clone(entries))
	local hash, hashes = manifestEntries(entries, previous)
	local plan = {
		session = session,
		revision = mapRevision,
		libraryRevision = libraryRevision,
		manifest = hash,
		hashes = hashes,
		entries = entries,
		encoded = {},
	}
	local payloads, items = {}, {}
	-- Empty object and nonempty array delimiters both occupy two bytes.
	-- Keep the original conservative three-digit index/count allowance.
	local overhead = #U.encode(wireEnvelope(plan, 512, 512))
	local size = overhead
	for _, path in ipairs(U.keys(entries)) do
		assert(type(entries[path]) == "string" and #entries[path] <= Codec.entryBytes, "Oversized wire entry")
		local item = if previous and previous.entries[path] == entries[path] then previous.encoded[path] else nil
		item = item or U.encode({ path = path, bytes = entries[path] })
		plan.encoded[path] = item
		local contribution = #item
		assert(overhead + contribution <= Codec.pageBytes, "Wire entry too large after escaping")
		if size + contribution + (if #items > 0 then 1 else 0) > Codec.pageBytes then
			table.insert(payloads, items)
			items, size = {}, overhead
		end
		size += contribution + (if #items > 0 then 1 else 0)
		table.insert(items, item)
	end
	if #items > 0 then
		table.insert(payloads, items)
	end
	assert(#payloads <= 512, "Map snapshot exceeds 512 wire pages")
	plan.payloads = payloads
	return U.freeze(plan)
end
function Codec.renderWire(plan)
	local result = {}
	for i, list in ipairs(plan.payloads) do
		local envelope = U.encode(wireEnvelope(plan, i, #plan.payloads))
		-- Substitute already canonical members, never encode the entire map a
		-- second time. The frozen reference encoder tests require identical bytes.
		result[i] = (
			envelope:gsub('"entries":{}', function()
				return '"entries":[' .. table.concat(list, ",") .. "]"
			end, 1)
		)
	end
	return result
end
function Codec.wire(entries, session, mapRevision, libraryRevision)
	local plan = Codec.prepareWire(entries, session, mapRevision, libraryRevision)
	return Codec.renderWire(plan), plan.manifest
end
function Codec.assemble(pages, decode)
	U.list(pages, 1, 512, "Wire pages")
	local entries, first = {}, nil
	for i, bytes in ipairs(pages) do
		assert(type(bytes) == "string" and #bytes <= Codec.pageBytes, "Oversized wire page")
		local p = decode(bytes)
		assert(p.wire == 10 and p.index == i and p.count == #pages, "Missing/reordered wire page")
		if first then
			assert(
				p.session == first.session
					and p.revision == first.revision
					and p.libraryRevision == first.libraryRevision
					and p.manifest == first.manifest,
				"Mixed snapshot revisions"
			)
		else
			first = p
		end
		U.list(p.entries, 1, 65536, "Wire entries")
		for _, entry in ipairs(p.entries) do
			assert(
				type(entry.path) == "string"
					and not entries[entry.path]
					and type(entry.bytes) == "string"
					and #entry.bytes <= Codec.entryBytes,
				"Invalid/duplicate wire entry"
			)
			entries[entry.path] = entry.bytes
		end
	end
	table.freeze(entries)
	assert(Codec.manifest(entries) == first.manifest, "Wire fingerprint mismatch")
	return entries, first
end
return Codec
