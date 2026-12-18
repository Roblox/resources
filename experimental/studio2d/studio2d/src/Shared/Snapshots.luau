-- Builds what the server sends a client for one map: the map and only the Library records that it
-- uses. Data that only the editor needs is left out unless the editor asks for it.
local U = require(script.Parent.Util)
local Library = require(script.Parent.Library)
local Codec = require(script.Parent.Codec)
local Snapshots = {}
function Snapshots.project(project, mapId, editor)
	local doc = U.copy(assert(project.maps[mapId], "Missing snapshot map"))
	local library = Library.closure(project, mapId, true, editor)
	if not editor then
		doc.map.bindings = {}
		doc.map.referenceImages = {}
		for key, n in pairs(doc.map.tree) do
			if n.kind == "reference" then
				doc.map.tree[key] = nil
			end
		end
	end
	return {
		schemaVersion = 4,
		revision = project.revision,
		libraryRevision = project.libraryRevision,
		startMapId = mapId,
		camera = U.copy(project.camera),
		library = library,
		maps = { [mapId] = doc },
	}
end
function Snapshots.prepare(project, mapId, session, editor, previous, changes)
	local ids, incremental = {}, previous ~= nil and changes ~= nil
	if incremental then
		local old = previous.project
		incremental = previous.mapId == mapId
			and previous.editor == editor
			and old.library == project.library
			and old.libraryRevision == project.libraryRevision
			and old.revision == project.revision
			and U.equal(old.camera, project.camera)
		for _, change in ipairs(changes) do
			local path = change.path
			if path[1] == "maps" and path[2] == mapId then
				if path[3] == "revision" then
					continue
				elseif path[3] == "tileObjects" and #path >= 5 and path[5] ~= "states" then
					ids[path[4]] = true
				else
					incremental = false
				end
			elseif path[1] ~= "maps" then
				incremental = false
			end
		end
	end
	local entries
	if incremental then
		local doc = table.clone(project.maps[mapId])
		doc.map = table.clone(doc.map)
		if not editor then
			doc.map.bindings = {}
		end
		entries = Codec.updateObjects(previous.entries, previous.project.maps[mapId], doc, ids)
	else
		entries = Codec.pack(Snapshots.project(project, mapId, editor), true)
	end
	local wire = Codec.prepareWire(
		entries,
		session,
		project.maps[mapId].revision,
		project.libraryRevision,
		previous and previous.wire
	)
	return {
		project = project,
		mapId = mapId,
		editor = editor,
		entries = wire.entries,
		wire = wire,
		incremental = incremental,
	}
end
function Snapshots.pages(project, mapId, session, editor)
	local prepared = Snapshots.prepare(project, mapId, session, editor)
	return Codec.renderWire(prepared.wire), prepared.wire.manifest, prepared.entries
end
return Snapshots
