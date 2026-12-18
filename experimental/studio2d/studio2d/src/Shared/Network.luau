-- The messages between the runtime's server and its clients: a snapshot of a map, sent in pages,
-- and patches to it, each with a size limit. This format is separate from the saved format in
-- Codec.luau.
local U = require(script.Parent.Util)
local Codec = require(script.Parent.Codec)
local Framing = require(script.Parent.Framing)
local Playback = require(script.Parent.Playback)
local Hash = require(script.Parent.SHA256)
local Network = {}
function Network.clockPages(activations, playbacks, removed)
	local result, items = {}, {}
	local size = 2
	local function flush()
		if #items > 0 then
			table.insert(result, U.encode(items))
			items = {}
			size = 2
		end
	end
	for _, kind in ipairs({ "activations", "playbacks", "removed" }) do
		local source = if kind == "activations"
			then activations
			else if kind == "playbacks" then playbacks else removed or {}
		for _, id in ipairs(U.keys(source)) do
			local item = { kind = kind, id = id, value = if kind == "removed" then nil else source[id] }
			local contribution = #U.encode(item)
			assert(contribution + 2 <= 16000, "Oversized runtime clock entry")
			if #items >= 64 or size + contribution + (if #items > 0 then 1 else 0) > 16000 then
				flush()
			end
			size += contribution + (if #items > 0 then 1 else 0)
			table.insert(items, item)
		end
	end
	flush()
	assert(#result <= 256, "Runtime clocks exceed 256 pages")
	return result
end
function Network.readClocks(pages, decode)
	U.list(pages, 0, 256, "Runtime clock pages")
	local result = { activations = {}, playbacks = {}, removed = {} }
	for _, bytes in ipairs(pages) do
		assert(type(bytes) == "string" and #bytes <= 16000, "Oversized runtime clock page")
		local items = decode(bytes)
		U.list(items, 0, 64, "Runtime clock entries")
		for _, item in ipairs(items) do
			U.fields(item, U.set("kind id value"), "Runtime clock")
			assert(
				result[item.kind]
					and type(item.id) == "string"
					and #item.id >= 1
					and #item.id <= 260
					and result[item.kind][item.id] == nil,
				"Invalid or duplicate runtime clock"
			)
			if item.kind == "activations" then
				assert(U.finite(item.value), "Invalid activation time")
			elseif item.kind == "playbacks" then
				Playback.validate(item.value)
			else
				assert(item.value == nil, "Clock removal has no value")
			end
			result[item.kind][item.id] = if item.kind == "removed" then true else U.copy(item.value)
		end
	end
	for id in pairs(result.removed) do
		assert(not result.playbacks[id] and not result.activations[id], "Clock is both set and removed")
	end
	return result
end
function Network.patch(before, after, session, mapId, revision, libraryRevision, clocks, clockSequence)
	local changes = {}
	for _, change in ipairs(Codec.difference(before, after)) do
		table.insert(changes, { path = change.path, bytes = change.after })
	end
	local payload = {
		format = "studio2d.patch.v1",
		session = session,
		mapId = mapId,
		revision = revision,
		libraryRevision = libraryRevision,
		before = Codec.manifest(before),
		after = Codec.manifest(after),
		changes = changes,
		clocks = clocks,
		clockSequence = clockSequence or 0,
	}
	local bytes = U.encode(payload)
	if #bytes > 4 * 1024 * 1024 then
		return nil
	end
	return Framing.split(bytes, Hash.hex(session .. ":" .. mapId .. ":" .. revision))
end
function Network.apply(entries, payload, session, mapId)
	U.fields(
		payload,
		U.set("format session mapId revision libraryRevision before after changes clocks clockSequence"),
		"Map patch"
	)
	assert(
		payload.format == "studio2d.patch.v1" and payload.session == session and payload.mapId == mapId,
		"Map patch belongs to another session or map"
	)
	assert(
		U.integer(payload.revision, 0, 2 ^ 53 - 1)
			and U.integer(payload.libraryRevision, 0, 2 ^ 53 - 1)
			and U.integer(payload.clockSequence, 0, 2 ^ 53 - 1),
		"Invalid map patch revision"
	)
	assert(Codec.manifest(entries) == payload.before, "Map patch has a revision gap; reload the snapshot")
	U.list(payload.changes, 0, 65536, "Map patch changes")
	local candidate = table.clone(entries)
	local seen = {}
	for _, change in ipairs(payload.changes) do
		U.fields(change, U.set("path bytes"), "Map patch entry")
		assert(
			type(change.path) == "string" and #change.path <= 1024 and not seen[change.path],
			"Duplicate or invalid map patch entry"
		)
		seen[change.path] = true
		assert(
			change.bytes == nil or type(change.bytes) == "string" and #change.bytes <= Codec.entryBytes,
			"Map patch entry is too large"
		)
		candidate[change.path] = change.bytes
	end
	table.freeze(candidate)
	assert(Codec.updatedManifest(candidate, entries) == payload.after, "Map patch fingerprint differs")
	return candidate
end

function Network.snapshot(pages, header, clockPages, decode)
	assert(
		type(header) == "table"
			and type(header.session) == "string"
			and type(header.token) == "string"
			and U.integer(header.epoch, 1, 2 ^ 31 - 1),
		"Invalid snapshot lease"
	)
	local entries, wire = Codec.assemble(pages, decode)
	assert(
		wire.session == header.session and wire.manifest == header.manifest and #pages == header.count,
		"Snapshot differs from its lease"
	)
	assert(
		U.integer(header.clockSequence, 0, 2 ^ 53 - 1) and #clockPages == header.clockCount,
		"Incomplete snapshot clocks"
	)
	local project = Codec.unpack(entries, decode, true)
	local doc = assert(project.maps[header.mapId], "Snapshot map missing")
	assert(
		U.count(project.maps) == 1 and doc.revision == wire.revision and project.libraryRevision == wire.libraryRevision,
		"Snapshot revision differs from its contents"
	)
	local clocks = Network.readClocks(clockPages, decode)
	assert(not next(clocks.removed), "Snapshot clocks cannot contain removals")
	return { entries = entries, project = project, doc = doc, clocks = clocks }
end
return Network
