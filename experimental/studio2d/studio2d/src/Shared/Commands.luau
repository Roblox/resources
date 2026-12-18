-- Every edit to a project is one of the commands in this module. The editor, the agent endpoint
-- and game scripts all use them. A command works on a copy of the project and never on saved
-- storage, so a failed edit changes nothing.
local U = require(script.Parent.Util)
local M = require(script.Parent.Model)
local T = require(script.Parent.Transform)
local Tree = require(script.Parent.Tree)
local Terrain = require(script.Parent:FindFirstChild("Terrain"))
local Library = require(script.Parent.Library)
local Hash = require(script.Parent.SHA256)
local Facts = require(script.Parent.Facts)
local Cells = require(script.Parent.CellEdits)
local Collision = require(script.Parent.Collision)
local Shapes = require(script.Parent.Shapes)
local MapChanges = require(script.Parent.MapChanges)
local Commands = {}
Commands.gameplayKinds = U.set("setObjectTransform setState setInstance setExit paint setCellCollision")
local operationFields = {
	createMap = "id name view width length cellSize start",
	removeMap = "mapId startMapId",
	setProject = "patch clear",
	setMap = "mapId patch clear",
	createTile = "id record",
	createSlice = "id record",
	createSource = "id record",
	createTerrainSet = "id record",
	createCharacterSprite = "id record",
	setPlayer = "record clear",
	setLibraryFacts = "ownerKind id edits",
	removeLibrary = "ownerKind id",
	activateImport = "planId digest",
	applyCutReview = "planId digest",
	createLayer = "mapId id name parent",
	setLayer = "mapId id patch clear",
	paint = "mapId layerId cells",
	fill = "mapId layerId u v ref keys",
	transformCells = "mapId layerId keys bounds dx dy turns flipX flipY copy toLayerId newLayerId newLayerName",
	pasteCells = "mapId layerId u v pattern",
	setCellCollision = "mapId layerId keys collision clear",
	createInstance = "mapId id name art record x y parent",
	setInstance = "mapId id patch clear",
	setState = "mapId id state",
	setObjectTransform = "mapId id x y rotation scale flipX flipY zOffset",
	setCollider = "mapId id record parent",
	setReferenceImage = "mapId id record parent",
	addFolder = "mapId id name parent",
	setNode = "mapId key patch clear",
	moveNodes = "mapId keys parent before",
	groupNodes = "mapId keys id name",
	ungroupFolder = "mapId key",
	removeNodes = "mapId keys children removeReferences",
	duplicateNodes = "mapId keys dx dy",
	setSpawn = "mapId id record remove",
	setExit = "mapId id record remove",
	bindBehavior = "mapId id record remove",
	replaceArtwork = "mapId from to scope keys cells",
	mergeTileLayers = "mapId ids",
}
local patches = {
	setProject = "startMapId camera",
	setMap = "name width length cellSize view defaultSpawn movement camera properties",
	setLayer = "name opacity parallax tags properties",
	setInstance = "name key states collision tags properties lockMove hidden facing",
	setNode = "visible locked name collapsed together",
}
function Commands.validateOperation(op)
	assert(type(op) == "table" and type(op.kind) == "string", "Each operation needs a kind")
	U.fields(
		op,
		U.set("kind " .. assert(operationFields[op.kind], "Unknown command: " .. op.kind)),
		"Command " .. op.kind
	)
	if op.mapId ~= nil then
		assert(U.id(op.mapId), "Invalid map ID")
	end
	if patches[op.kind] then
		local allowed = U.set(patches[op.kind])
		U.fields(op.patch, allowed, "Command patch")
		if op.clear then
			U.list(op.clear, 0, 32, "Cleared fields")
			local seen = {}
			for _, key in ipairs(op.clear) do
				assert(
					allowed[key] and not seen[key] and op.patch[key] == nil,
					"Invalid, duplicate or conflicting clear field"
				)
				seen[key] = true
			end
		end
	end
	if op.keys then
		U.list(op.keys, 1, 65536, "Selected layers")
		local seen = {}
		for _, key in ipairs(op.keys) do
			assert(type(key) == "string" and not seen[key], "Selected layers must be unique")
			seen[key] = true
		end
	end
	for _, key in ipairs({ "x", "y", "dx", "dy", "rotation", "scale", "zOffset" }) do
		if op[key] ~= nil then
			assert(U.finite(op[key]), "Command " .. key .. " must be finite")
		end
	end
	for _, key in ipairs({ "flipX", "flipY", "remove", "removeReferences", "start", "copy" }) do
		if op[key] ~= nil then
			assert(type(op[key]) == "boolean", "Command " .. key .. " must be boolean")
		end
	end
	if op.children ~= nil then
		assert(op.children == "cascade" or op.children == "detach", "Choose cascade or detach")
	end
	if op.kind == "replaceArtwork" then
		assert(({ selection = true, subtree = true, map = true, project = true })[op.scope], "Choose a Replace scope")
		U.fields(op.from, U.set("kind id"), "Replace source")
		U.fields(op.to, U.set("kind id"), "Replace destination")
		assert(
			op.scope ~= "project" or (not op.mapId and not op.keys and not op.cells),
			"Project Replace cannot mix scopes"
		)
		assert(op.scope ~= "subtree" or op.keys, "Subtree Replace requires layers")
		assert(op.scope ~= "selection" or op.keys or op.cells, "Selection Replace requires layers or cells")
		assert(op.scope ~= "map" or (not op.keys and not op.cells), "Map Replace cannot mix selection filters")
		assert(op.scope ~= "subtree" or not op.cells, "Subtree Replace cannot mix cell filters")
		if op.cells then
			assert(
				op.scope == "selection" and op.from.kind == "tile" and type(op.cells) == "table",
				"Cell filters require a tile selection"
			)
			for layerId, keys in pairs(op.cells) do
				assert(U.id(layerId), "Invalid selected layer")
				U.list(keys, 1, 65536, "Selected cell keys")
				local seen = {}
				for _, key in ipairs(keys) do
					assert(U.cell(key) and not seen[key], "Cell keys must be unique")
					seen[key] = true
				end
			end
		end
	end
	return op
end
local libraryKinds = {
	page = "pages",
	tile = "tiles",
	slice = "slices",
	source = "sources",
	terrainSet = "terrainSets",
	character = "characters",
}
local recordStores = { object = "tileObjects", layer = "layers", collider = "collision", reference = "referenceImages" }
local function normalizeChoices(record)
	if record.collision and record.collision.mode == "inherit" then
		record.collision = nil
	end
	for _, state in pairs(record.states or {}) do
		if state.collision and state.collision.mode == "inherit" then
			state.collision = nil
		end
	end
end
local function merge(target, patch, clear)
	assert(type(patch) == "table", "Patch must be a record")
	for key, value in pairs(patch) do
		target[key] = U.copy(value)
	end
	for _, key in ipairs(clear or {}) do
		target[key] = nil
	end
end
local function selectedRoots(doc, keys)
	local marked = {}
	for _, key in ipairs(keys) do
		marked[key] = true
	end
	local out = {}
	for _, key in ipairs(keys) do
		local n = assert(doc.map.tree[key], "Missing selected layer")
		local parent = n.parent
		local skip = false
		while parent do
			if marked[parent] then
				skip = true
				break
			end
			parent = doc.map.tree[parent].parent
		end
		if not skip then
			table.insert(out, key)
		end
	end
	return out
end
local function findRecord(doc, node)
	if node.kind == "folder" then
		return node
	end
	return (if node.kind == "object" then doc.tileObjects else doc.map[recordStores[node.kind]])[node.id]
end
local function addNode(doc, kind, id, parent)
	assert(not doc.map.tree[kind .. "/" .. id], "Node already exists")
	if parent == nil and (kind == "object" or kind == "collider") then
		parent = Tree.index(doc).world
	end
	if parent then
		assert(doc.map.tree[parent] and not Tree.index(doc).locked[parent], "Cannot add inside a missing/locked parent")
	end
	doc.map.tree[kind .. "/" .. id] = { kind = kind, id = id, parent = parent, order = Tree.nextOrder(doc, parent) }
end
local function outside(physics, map)
	for _, shape in ipairs(physics.shapes or {}) do
		local l, t, r, b = Shapes.bounds(shape)
		if l < 0 or t < 0 or r > map.width * map.cellSize or b > map.length * map.cellSize then
			return true
		end
	end
	return false
end
local function tileFacts(library, doc, ref, key)
	local tile = library.tiles[ref.definitionId]
	local u, v = U.cell(key)
	local physics = Collision.tile(library, ref, doc.map.view, u, v, doc.map.cellSize)
	return {
		physics = physics,
		transform = { rotation = ref.rotation or 0, flipX = ref.flipX == true, flipY = ref.flipY == true },
		sortY = if doc.map.view == "top" then Library.tileSortY(library, ref, u, v, doc.map.cellSize) else nil,
		pixels = M.tileRect(library, tile),
		removed = tile.removed == true,
		animation = { clip = tile.clip, playback = tile.playback or "always" },
		outsideMap = outside(physics, doc.map),
	}
end
local function objectFacts(library, doc, object, stateName)
	local sampled = table.clone(object)
	sampled.state = stateName
	local owner, pivot, size = Library.owner(library, sampled)
	local physics = Collision.object(library, sampled, doc.map.view, doc.map.cellSize, doc.map.width, doc.map.length)
	return {
		physics = physics,
		pixels = owner.pixels,
		pivot = pivot,
		size = size,
		removed = owner.removed == true,
		sortY = if doc.map.view == "top" then Library.sortY(library, sampled, doc.map.cellSize) else nil,
		animation = { clip = owner.clip, playback = owner.playback or "always" },
		outsideMap = outside(physics, doc.map),
	}
end
local function factChanges(before, after)
	return {
		before = before,
		after = after,
		collisionChanged = not U.equal(before.physics, after.physics),
		deckChanged = before.physics.deck ~= after.physics.deck,
		sortChanged = before.sortY ~= after.sortY,
		transformChanged = not U.equal(before.transform, after.transform),
		animationChanged = not U.equal(before.animation, after.animation),
	}
end
local function transform(doc, id, op, options, capturedIndex)
	local object = assert(doc.tileObjects[id], "Missing instance")
	local descendants, index = Tree.descendants(doc, { "object/" .. id }, true, capturedIndex)
	for _, key in ipairs(descendants) do
		assert(options.gameplay or not index.locked[key], "A transformed descendant is locked")
		local n = doc.map.tree[key]
		if n.kind == "object" then
			assert(options.gameplay or not doc.tileObjects[n.id].lockMove, "A descendant has Lock movement")
		end
	end
	local c = doc.map.cellSize
	local ax, ay = T.anchor(object, c)
	local previous = T.matrix(object)
	T.position(object, op.x or ax, op.y or ay, c)
	for _, key in ipairs({ "rotation", "scale", "flipX", "flipY", "zOffset" }) do
		if op[key] ~= nil then
			object[key] = op[key]
		end
	end
	if object.rotation then
		object.rotation = U.rotation(object.rotation)
	end
	if object.flipX == false then
		object.flipX = nil
	end
	if object.flipY == false then
		object.flipY = nil
	end
	local nx, ny = T.anchor(object, c)
	local delta = T.multiply(T.matrix(object), T.inverse(previous))
	for _, key in ipairs(descendants) do
		if key ~= "object/" .. id then
			local node = doc.map.tree[key]
			if node.kind == "object" then
				local child = doc.tileObjects[node.id]
				local x, y = T.anchor(child, c)
				local dx, dy = T.vector(delta, x - ax, y - ay)
				T.position(child, nx + dx, ny + dy, c)
				T.decompose(child, T.multiply(delta, T.matrix(child)))
			elseif node.kind == "collider" then
				T.followShape(doc.map.collision[node.id].geometry, delta, ax, ay, nx, ny)
			end
		end
	end
end
-- For display only. Never pass this mutable, detached view to a transaction.
-- Both preview and commit use transform() above, including follower decomposition and locks.
function Commands.movePreview(project, mapId, keys)
	local source = assert(project.maps[mapId], "Missing Move map")
	local members, index = Tree.descendants(source, keys, true)
	local selected, roots = {}, {}
	for _, key in ipairs(members) do
		selected[key] = true
	end
	for _, key in ipairs(members) do
		local node = source.map.tree[key]
		local parent, follows = node.parent, false
		while parent do
			if selected[parent] and source.map.tree[parent].kind == "object" then
				follows = true
				break
			end
			parent = source.map.tree[parent].parent
		end
		if not follows and (node.kind == "object" or node.kind == "collider" or node.kind == "reference") then
			table.insert(roots, key)
		end
	end
	local p, doc = table.clone(project), table.clone(source)
	p.maps = table.clone(project.maps)
	p.maps[mapId] = doc
	doc.map = table.clone(source.map)
	doc.tileObjects = table.clone(source.tileObjects)
	doc.map.collision = table.clone(source.map.collision)
	doc.map.referenceImages = table.clone(source.map.referenceImages)
	local preview = { project = p, keys = members, index = index }
	function preview:operations(dx, dy)
		assert(U.finite(dx) and U.finite(dy), "Move delta must be finite")
		local ops = {}
		for _, key in ipairs(roots) do
			local node = source.map.tree[key]
			if node.kind == "object" then
				local x, y = T.anchor(source.tileObjects[node.id], source.map.cellSize)
				table.insert(ops, { kind = "setObjectTransform", mapId = mapId, id = node.id, x = x + dx, y = y + dy })
			elseif node.kind == "collider" then
				local record = U.copy(source.map.collision[node.id])
				record.geometry.offset.x += dx
				record.geometry.offset.y += dy
				table.insert(ops, { kind = "setCollider", mapId = mapId, id = node.id, record = record })
			else
				local record = U.copy(source.map.referenceImages[node.id])
				record.x += dx
				record.y += dy
				table.insert(ops, { kind = "setReferenceImage", mapId = mapId, id = node.id, record = record })
			end
		end
		return ops
	end
	function preview:update(dx, dy)
		local ops = self:operations(dx, dy)
		for _, key in ipairs(members) do
			local node = source.map.tree[key]
			if node.kind == "object" then
				doc.tileObjects[node.id] = table.clone(source.tileObjects[node.id])
			elseif node.kind == "collider" then
				doc.map.collision[node.id] = U.copy(source.map.collision[node.id])
			end
		end
		for _, op in ipairs(ops) do
			if op.kind == "setObjectTransform" then
				transform(doc, op.id, op, {}, index)
			else
				local kind = if op.kind == "setCollider" then "collider" else "reference"
				assert(not index.locked[kind .. "/" .. op.id], "Target is locked")
				doc.map[recordStores[kind]][op.id] = op.record
			end
		end
		return p, ops
	end
	return preview
end
local function removeNodes(project, doc, keys, op, options, report)
	keys = selectedRoots(doc, keys)
	local descendants, index = Tree.descendants(doc, keys, true)
	local removing = {}
	local objectIds = {}
	for _, key in ipairs(descendants) do
		removing[key] = true
	end
	if op.children == "detach" then
		removing = {}
		for _, key in ipairs(keys) do
			removing[key] = true
			local parent = doc.map.tree[key].parent
			for _, child in ipairs(index.children[key] or {}) do
				assert(options.gameplay or not index.locked[child], "Cannot detach a locked child")
				doc.map.tree[child].parent = parent
				doc.map.tree[child].order = Tree.nextOrder(doc, parent)
			end
		end
	else
		for _, key in ipairs(keys) do
			assert(not index.children[key] or op.children == "cascade", "Choose cascade or detach for children")
		end
	end
	for key in pairs(removing) do
		assert(key ~= index.world, "World cannot be deleted")
		assert(options.gameplay or not index.locked[key], "Cannot delete a locked layer")
		local n = doc.map.tree[key]
		if n.kind == "object" then
			objectIds[n.id] = true
		end
	end
	local dependentBindings, dependentExits = {}, {}
	for id, b in pairs(doc.map.bindings) do
		if objectIds[b.objectId] then
			dependentBindings[id] = true
		end
		for _, action in ipairs(b.actions) do
			if action.objectId and objectIds[action.objectId] then
				dependentBindings[id] = true
			end
		end
	end
	for id, e in pairs(doc.map.exits) do
		if objectIds[e.objectId] or (e.requires and objectIds[e.requires.objectId]) then
			dependentExits[id] = true
		end
	end
	-- Include the entire removal closure before reporting or changing anything.
	for id, b in pairs(doc.map.bindings) do
		for _, action in ipairs(b.actions) do
			if action.exitId and dependentExits[action.exitId] then
				dependentBindings[id] = true
			end
		end
	end
	assert(
		op.removeReferences or (not next(dependentBindings) and not next(dependentExits)),
		"Deletion has bindings/exits; review removal explicitly"
	)
	for _, key in ipairs(U.keys(removing)) do
		local node = doc.map.tree[key]
		local record = findRecord(doc, node)
		table.insert(report.removed, { kind = node.kind, id = node.id, mapId = doc.id, name = record.name or node.id })
	end
	if op.removeReferences then
		for _, id in ipairs(U.keys(dependentExits)) do
			local exit = doc.map.exits[id]
			local target = project.maps[exit.targetMap]
			table.insert(report.removed, {
				kind = "exit",
				id = id,
				mapId = doc.id,
				name = exit.name or id,
				targetMap = exit.targetMap,
				targetSpawn = exit.targetSpawn,
				targetName = target and target.map.name or exit.targetMap,
			})
			doc.map.exits[id] = nil
		end
		for _, id in ipairs(U.keys(dependentBindings)) do
			local binding = doc.map.bindings[id]
			table.insert(report.removed, {
				kind = "binding",
				id = id,
				mapId = doc.id,
				name = doc.tileObjects[binding.objectId].name .. " (" .. id .. ")",
			})
			doc.map.bindings[id] = nil
		end
	end
	for key in pairs(removing) do
		local n = doc.map.tree[key]
		if n.kind ~= "folder" then
			(if n.kind == "object" then doc.tileObjects else doc.map[recordStores[n.kind]])[n.id] = nil
		end
		doc.map.tree[key] = nil
	end
	return next(dependentExits) ~= nil or next(dependentBindings) ~= nil
end
function Commands.apply(project, operations, options)
	options = options or {}
	U.list(operations, 1, 4096, "Operations")
	local p
	local gameplayMaps
	local capturedIndexes, objectMaps = {}, {}
	if options.validated then
		-- Only the runtime supplies this flag, after full startup/Set Dress
		-- validation. Its frozen baseline cannot acquire unvalidated edits.
		assert(
			options.gameplay and not options.previewMap and table.isfrozen(project),
			"Validated gameplay needs a frozen baseline"
		)
		gameplayMaps = {}
		p = table.clone(project)
		p.maps = table.clone(project.maps)
		for _, op in ipairs(operations) do
			Commands.validateOperation(op)
			assert(Commands.gameplayKinds[op.kind], "Gameplay cannot run this authoring command")
			local doc = assert(project.maps[op.mapId], "Map does not exist")
			gameplayMaps[op.mapId] = true
			if objectMaps[op.mapId] ~= false then
				local ids = objectMaps[op.mapId] or {}
				objectMaps[op.mapId] = ids
				if not MapChanges.operation(op) then
					objectMaps[op.mapId] = false
				elseif op.kind == "setObjectTransform" then
					local index = capturedIndexes[op.mapId] or Tree.index(doc)
					capturedIndexes[op.mapId] = index
					for _, key in ipairs(Tree.descendants(doc, { "object/" .. op.id }, true, index)) do
						local node = doc.map.tree[key]
						if node.kind ~= "object" then
							objectMaps[op.mapId] = false
							break
						end
						ids[node.id] = true
					end
				else
					ids[op.id] = true
				end
			end
		end
		for id in pairs(gameplayMaps) do
			local doc, ids = project.maps[id], objectMaps[id]
			if ids then
				local copy = table.clone(doc)
				copy.tileObjects = table.clone(doc.tileObjects)
				for objectId in pairs(ids) do
					copy.tileObjects[objectId] = U.copy(assert(doc.tileObjects[objectId], "Missing instance"))
				end
				p.maps[id] = copy
			else
				p.maps[id] = U.copy(doc)
				capturedIndexes[id] = nil
			end
		end
	elseif options.previewMap then
		p = table.clone(project)
		p.maps = table.clone(project.maps)
		p.maps[options.previewMap] = U.copy(assert(project.maps[options.previewMap], "Preview map missing"))
		for _, op in ipairs(operations) do
			assert(op.mapId == options.previewMap and ({
				paint = true,
				setObjectTransform = true,
				setCollider = true,
				setReferenceImage = true,
				setInstance = true,
				setCellCollision = true,
				fill = true,
				transformCells = true,
			})[op.kind], "This command is not a canvas preview")
		end
	else
		-- Ordinary map-local authoring must not deep-copy the shared Library or
		-- unrelated maps. Unknown/project/Library commands retain the full path.
		local localMaps = {}
		local scoped = U.immutable(project)
		for _, op in ipairs(operations) do
			if not Commands.dress[op.kind] or op.kind == "replaceArtwork" or not project.maps[op.mapId] then
				scoped = false
				break
			end
			localMaps[op.mapId] = true
		end
		if scoped then
			p = table.clone(project)
			p.maps = table.clone(project.maps)
			for id in pairs(localMaps) do
				p.maps[id] = U.copy(project.maps[id])
			end
		else
			p = U.copy(project)
		end
	end
	local report = { created = {}, removed = {}, replaced = 0, discarded = {}, excluded = {}, notes = {} }
	local review = false
	local deletionOnly = true
	local function selectedCells(id, keys)
		if not next(keys) then
			return
		end
		report.selection = report.selection or { nodes = {}, cells = {} }
		report.selection.cells[id] = report.selection.cells[id] or {}
		for key in pairs(keys) do
			report.selection.cells[id][key] = true
		end
	end
	local allocate = options.allocate or function(prefix)
		error("ID allocator required for " .. prefix)
	end
	local function newId(prefix, given)
		local id = given or allocate(prefix)
		assert(U.id(id), "Invalid allocated ID")
		return id
	end
	for _, op in ipairs(operations) do
		Commands.validateOperation(op)
		local kind = op.kind
		deletionOnly = deletionOnly and kind == "removeNodes"
		local doc = if op.mapId then assert(p.maps[op.mapId], "Map does not exist") else nil
		local function unlocked(key)
			assert(doc and doc.map.tree[key], "Missing target node")
			assert(options.gameplay or not Tree.index(doc).locked[key], "Target is locked")
		end
		if kind == "createMap" then
			local id = newId("map-", op.id)
			assert(not p.maps[id], "Map ID already exists")
			p.maps[id] = M.newMap(id, op.name or "Untitled map", op.view, op.width, op.length, op.cellSize)
			if not p.startMapId or op.start then
				p.startMapId = id
			end
			table.insert(report.created, { kind = "map", id = id })
		elseif kind == "removeMap" then
			assert(doc, "Map ID required")
			p.maps[doc.id] = nil
			if p.startMapId == doc.id then
				p.startMapId = op.startMapId
			end
		elseif kind == "setProject" then
			U.fields(op.patch, U.set("startMapId camera"), "Project patch")
			merge(p, op.patch, op.clear)
		elseif kind == "setMap" then
			assert(doc, "Map ID required")
			U.fields(
				op.patch,
				U.set("name width length cellSize view defaultSpawn movement camera properties"),
				"Map patch"
			)
			merge(doc.map, op.patch, op.clear)
		elseif
			kind == "createTile"
			or kind == "createSlice"
			or kind == "createSource"
			or kind == "createTerrainSet"
			or kind == "createCharacterSprite"
		then
			local types = {
				createTile = { "tiles", "tile-" },
				createSlice = { "slices", "slc-" },
				createSource = { "sources", "src-" },
				createTerrainSet = { "terrainSets", "terrain-" },
				createCharacterSprite = { "characters", "chr-" },
			}
			local spec = types[kind]
			local given = op.id
			if kind == "createTile" and not given then
				local r = assert(op.record, "Tile needs a record")
				given = r.page .. "." .. tostring(r.col) .. "." .. tostring(r.row)
			end
			if kind == "createSlice" and not given then
				given = U.unique("slc-", op.record.name, p.library.slices)
			end
			local id = newId(spec[2], given)
			assert(not p.library[spec[1]][id], "Library ID already exists")
			p.library[spec[1]][id] = U.copy(op.record)
			table.insert(report.created, { kind = spec[1], id = id })
		elseif kind == "setPlayer" then
			p.library.player = if op.clear then nil else U.copy(op.record)
		elseif kind == "setLibraryFacts" then
			local store = assert(libraryKinds[op.ownerKind], "Unknown Library owner")
			assert(p.library[store][op.id], "Missing Library owner")
			U.list(op.edits, 1, 128, "Fact edits")
			for _, edit in ipairs(op.edits) do
				U.fields(edit, U.set("path ownership value"), "Fact edit")
				Facts.path(op.ownerKind, edit.path, true)
				local key = Facts.key(op.ownerKind, op.id, edit.path)
				local presence
				if edit.ownership == "file" then
					assert(edit.value == nil, "Use file does not take a Studio value")
					for pin in pairs(p.library.overrides) do
						if Facts.prefix(key, pin) then
							p.library.overrides[pin] = nil
						end
					end
					assert(#Facts.pins(p.library, key) == 0, "Use file for the whole pinned structured field")
					presence = Facts.baseAt(p.library, key)
				else
					assert(edit.ownership == "studio", "Choose Studio or file ownership")
					presence = assert(edit.value, "Fact edit needs Presence")
					U.fields(presence, U.set("present value"), "Fact Presence")
					assert(
						type(presence.present) == "boolean" and (presence.present == (presence.value ~= nil)),
						"Invalid fact presence"
					)
					p.library.overrides[key] = true
				end
				Facts.set(p.library, key, presence)
			end
		elseif kind == "removeLibrary" then
			local store = assert(libraryKinds[op.ownerKind], "Unknown Library owner")
			assert(p.library[store][op.id], "Missing Library owner")
			p.library[store][op.id] = nil
		elseif kind == "activateImport" or kind == "applyCutReview" then
			assert(
				options.importPlans and options.importPlans[op.planId],
				"Import activation requires a reviewed reader plan"
			)
			local plan = options.importPlans[op.planId]
			assert(
				(plan.cutReview == true) == (kind == "applyCutReview"),
				"Use the matching reviewed activation command"
			)
			assert(plan.ready == true, "Resolve blocking import review issues before Apply")
			assert(
				U.finite(plan.created) and os.clock() - plan.created >= 0 and os.clock() - plan.created <= 300,
				"Import review expired; prepare again"
			)
			assert(
				plan.digest == op.digest
					and plan.libraryRevision == project.libraryRevision
					and Hash.hex(U.encode(p)) == plan.projectHash,
				"Stale import plan"
			)
			assert(
				plan.digest
					== Hash.hex(
						U.encode({ library = plan.library, report = plan.report, projectHash = plan.projectHash })
					),
				"Import proposal changed after review"
			)
			p.library = U.copy(plan.library)
		elseif kind == "createLayer" then
			assert(doc, "Map ID required")
			local id = newId("layer-", op.id)
			assert(not doc.map.layers[id], "Layer exists")
			doc.map.layers[id] = { name = op.name or "Tile layer", tiles = {} }
			addNode(doc, "layer", id, op.parent)
			table.insert(report.created, { kind = "layer", id = id, mapId = doc.id })
		elseif kind == "setLayer" then
			unlocked("layer/" .. op.id)
			U.fields(op.patch, U.set("name opacity parallax tags properties"), "Layer patch")
			merge(doc.map.layers[op.id], op.patch, op.clear)
		elseif kind == "transformCells" then
			unlocked("layer/" .. op.layerId)
			local source = doc.map.layers[op.layerId]
			local pattern, left, top = Cells.capture(source, op.keys, op.bounds)
			Cells.validate(pattern, p.library)
			assert(
				left >= 0
					and top >= 0
					and left + pattern.width <= doc.map.width
					and top + pattern.length <= doc.map.length,
				"Selection bounds leave the map"
			)
			local membership = Cells.membership(
				op.keys,
				left,
				top,
				pattern.width,
				pattern.length,
				op.turns,
				op.flipX,
				op.flipY,
				op.dx,
				op.dy
			)
			pattern = Cells.transformed(pattern, op.turns, op.flipX, op.flipY)
			local targetId = op.toLayerId or op.layerId
			assert(
				not (op.toLayerId and (op.newLayerId or op.newLayerName)),
				"Choose an existing or new destination layer"
			)
			if op.newLayerId or op.newLayerName then
				targetId = newId("layer-", op.newLayerId)
				assert(not doc.map.layers[targetId], "Extract layer already exists")
				local parent = doc.map.tree["layer/" .. op.layerId].parent
				doc.map.layers[targetId] = {
					name = op.newLayerName or "Selection",
					tiles = {},
					opacity = source.opacity,
					parallax = source.parallax,
				}
				addNode(doc, "layer", targetId, parent)
				local siblings = Tree.index(doc).children[parent or ""]
				local nextKey = siblings[table.find(siblings, "layer/" .. op.layerId) + 1]
				if nextKey ~= "layer/" .. targetId then
					Tree.reorder(doc, { "layer/" .. targetId }, parent, nextKey)
				end
				table.insert(report.created, { kind = "layer", id = targetId, mapId = doc.id })
			end
			unlocked("layer/" .. targetId)
			local target = doc.map.layers[targetId]
			local changed = {}
			if not op.copy then
				for _, key in ipairs(op.keys) do
					source.tiles[key] = nil
					changed[key] = true
				end
			end
			local destination = Cells.place(target, pattern, left + (op.dx or 0), top + (op.dy or 0), doc.map)
			Terrain.resolve(p, doc, source, changed)
			Terrain.resolve(p, doc, target, destination)
			selectedCells(targetId, membership)
		elseif kind == "setCellCollision" then
			unlocked("layer/" .. op.layerId)
			assert(doc.map.view == "side", "Cell collision edits require side view")
			assert(
				(op.clear == true and op.collision == nil)
					or (
						op.clear == nil
						and ({ none = true, solid = true, platform = true, ladder = true })[op.collision]
					),
				"Choose a collision kind or clear to inherit"
			)
			U.list(op.keys, 1, 65536, "Collision cells")
			for _, key in ipairs(op.keys) do
				local ref =
					assert(doc.map.layers[op.layerId].tiles[key], "Cell collision requires painted art at " .. key)
				ref.collision = if op.clear then nil else op.collision
			end
		elseif kind == "pasteCells" then
			unlocked("layer/" .. op.layerId)
			Cells.validate(op.pattern, p.library)
			local layer = doc.map.layers[op.layerId]
			local changed = Cells.place(layer, op.pattern, op.u, op.v, doc.map)
			Terrain.resolve(p, doc, layer, changed)
			selectedCells(op.layerId, changed)
		elseif kind == "paint" or kind == "fill" then
			unlocked("layer/" .. op.layerId)
			local layer = doc.map.layers[op.layerId]
			local changed = {}
			local cells = op.cells
			if kind == "fill" then
				assert(
					U.integer(op.u, 0, doc.map.width - 1) and U.integer(op.v, 0, doc.map.length - 1),
					"Fill outside map"
				)
				local within
				if op.keys then
					within = {}
					for _, key in ipairs(op.keys) do
						local u, v = U.cell(key)
						assert(
							u and u >= 0 and v >= 0 and u < doc.map.width and v < doc.map.length,
							"Fill keys must be cells inside the map"
						)
						within[U.key(u, v)] = true
					end
					assert(within[U.key(op.u, op.v)], "Fill starts outside its keys")
				end
				local old = layer.tiles[U.key(op.u, op.v)]
				local queue = { { u = op.u, v = op.v } }
				local seen = {}
				local i = 1
				cells = {}
				while i <= #queue do
					local q = queue[i]
					i += 1
					local key = U.key(q.u, q.v)
					if
						seen[key]
						or q.u < 0
						or q.v < 0
						or q.u >= doc.map.width
						or q.v >= doc.map.length
						or within and not within[key]
					then
						continue
					end
					seen[key] = true
					if not U.equal(layer.tiles[key], old) then
						continue
					end
					table.insert(cells, { u = q.u, v = q.v, ref = op.ref })
					for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
						table.insert(queue, { u = q.u + d[1], v = q.v + d[2] })
					end
				end
			end
			U.list(cells, 1, 262144, "Painted cells")
			for _, item in ipairs(cells) do
				U.fields(item, U.set("u v ref"), "Painted cell")
				assert(
					U.integer(item.u, 0, doc.map.width - 1) and U.integer(item.v, 0, doc.map.length - 1),
					"Paint outside map"
				)
				local key = U.key(item.u, item.v)
				layer.tiles[key] = U.copy(item.ref)
				changed[key] = true
			end
			Terrain.resolve(p, doc, layer, changed)
		elseif kind == "createInstance" then
			assert(doc, "Map ID required")
			local id = newId("obj-", op.id)
			assert(not doc.tileObjects[id], "Instance exists")
			local record = U.copy(op.record or {
				name = op.name or "Object",
				key = id,
				state = "default",
				states = { default = { art = op.art } },
				u = 0,
				v = 0,
			})
			record.id = id
			record.key = record.key or id
			if op.x and op.y then
				T.position(record, op.x, op.y, doc.map.cellSize)
			end
			normalizeChoices(record)
			doc.tileObjects[id] = record
			addNode(doc, "object", id, op.parent)
			table.insert(report.created, { kind = "object", id = id, mapId = doc.id })
		elseif kind == "setInstance" then
			unlocked("object/" .. op.id)
			U.fields(
				op.patch,
				U.set("name key states collision tags properties lockMove hidden facing"),
				"Instance patch"
			)
			merge(doc.tileObjects[op.id], op.patch, op.clear)
			if op.patch.collision and op.patch.collision.mode == "inherit" then
				doc.tileObjects[op.id].collision = nil
			end
			if op.patch.states then
				for _, state in pairs(doc.tileObjects[op.id].states) do
					if state.collision and state.collision.mode == "inherit" then
						state.collision = nil
					end
				end
			end
		elseif kind == "setState" then
			unlocked("object/" .. op.id)
			doc.tileObjects[op.id].state = op.state
		elseif kind == "setObjectTransform" then
			assert(doc, "Map ID required")
			transform(doc, op.id, op, options, capturedIndexes[op.mapId])
		elseif kind == "setCollider" or kind == "setReferenceImage" then
			assert(doc, "Map ID required")
			local typ = if kind == "setCollider" then "collider" else "reference"
			local records = doc.map[recordStores[typ]]
			local id = newId(if typ == "collider" then "col-" else "ref-", op.id)
			if records[id] then
				unlocked(typ .. "/" .. id)
			else
				addNode(doc, typ, id, op.parent)
				table.insert(report.created, { kind = typ, id = id, mapId = doc.id })
			end
			local record = U.copy(op.record)
			record.id = id
			records[id] = record
		elseif kind == "addFolder" then
			assert(doc, "Map ID required")
			local id = newId("fld-", op.id)
			addNode(doc, "folder", id, op.parent)
			doc.map.tree["folder/" .. id].name = op.name or "Folder"
			table.insert(report.created, { kind = "folder", id = id, mapId = doc.id })
		elseif kind == "setNode" then
			assert(doc and doc.map.tree[op.key], "Missing node")
			local index = Tree.index(doc)
			local n = doc.map.tree[op.key]
			assert(options.gameplay or not n.parent or not index.locked[n.parent], "Ancestor is locked")
			U.fields(op.patch, U.set("visible locked name collapsed together"), "Node patch")
			merge(n, op.patch, op.clear)
		elseif kind == "moveNodes" then
			assert(doc, "Map ID required")
			Tree.reorder(doc, selectedRoots(doc, op.keys), op.parent, op.before)
		elseif kind == "groupNodes" then
			assert(doc, "Map ID required")
			local keys = selectedRoots(doc, op.keys)
			assert(#keys > 0, "Select layers to group")
			local index = Tree.index(doc)
			local parent = doc.map.tree[keys[1]].parent
			for _, key in ipairs(keys) do
				assert(doc.map.tree[key].parent == parent and key ~= index.world, "Group sibling layers in one band")
				unlocked(key)
			end
			local id = newId("fld-", op.id)
			local key = "folder/" .. id
			addNode(doc, "folder", id, parent)
			doc.map.tree[key].name = op.name or "Group"
			Tree.reorder(doc, { key }, parent, keys[1])
			Tree.reorder(doc, keys, key, nil)
			table.insert(report.created, { kind = "folder", id = id, mapId = doc.id })
		elseif kind == "ungroupFolder" then
			unlocked(op.key)
			local n = doc.map.tree[op.key]
			assert(n.kind == "folder" and not n.world, "Cannot ungroup World")
			local index = Tree.index(doc)
			local children = index.children[op.key] or {}
			if #children > 0 then
				Tree.reorder(doc, children, n.parent, op.key)
			end
			doc.map.tree[op.key] = nil
		elseif kind == "removeNodes" then
			assert(doc, "Map ID required")
			review = removeNodes(p, doc, op.keys, op, options, report) or review
		elseif kind == "duplicateNodes" then
			assert(doc, "Map ID required")
			local roots = selectedRoots(doc, op.keys)
			local descendants, index = Tree.descendants(doc, roots, true)
			local mapping = {}
			for _, key in ipairs(descendants) do
				assert(key ~= index.world, "World cannot be duplicated")
				unlocked(key)
				mapping[key] = newId(
					({ folder = "fld-", layer = "layer-", object = "obj-", collider = "col-", reference = "ref-" })[doc.map.tree[key].kind]
				)
			end
			for _, key in ipairs(descendants) do
				local old = doc.map.tree[key]
				local id = mapping[key]
				local node = U.copy(old)
				local parent = if old.parent and mapping[old.parent]
					then doc.map.tree[old.parent].kind .. "/" .. mapping[old.parent]
					else old.parent
				node.id = id
				node.parent = parent
				node.order = Tree.nextOrder(doc, parent)
				doc.map.tree[node.kind .. "/" .. id] = node
				if node.kind ~= "folder" then
					local record = U.copy(findRecord(doc, old))
					if record.id then
						record.id = id
					end
					if node.kind == "object" then
						record.key = id
						record.name = record.name .. " copy"
						local x, y = T.anchor(record, doc.map.cellSize)
						T.position(record, x + (op.dx or 0), y + (op.dy or 0), doc.map.cellSize)
					elseif node.kind == "collider" then
						record.geometry.offset.x += (op.dx or 0)
						record.geometry.offset.y += (op.dy or 0)
					elseif node.kind == "reference" then
						record.x += (op.dx or 0)
						record.y += (op.dy or 0)
					end
					(if node.kind == "object" then doc.tileObjects else doc.map[recordStores[node.kind]])[id] = record
				end
				table.insert(report.created, { kind = node.kind, id = id, mapId = doc.id })
			end
		elseif kind == "setSpawn" or kind == "setExit" or kind == "bindBehavior" then
			assert(doc, "Map ID required")
			local store = ({ setSpawn = "spawns", setExit = "exits", bindBehavior = "bindings" })[kind]
			assert(U.id(op.id), "Play record needs a stable ID")
			doc.map[store][op.id] = if op.remove then nil else U.copy(op.record)
		elseif kind == "replaceArtwork" then
			assert(
				op.from.kind == op.to.kind and (op.from.kind == "tile" or op.from.kind == "slice"),
				"Replace requires matching artwork kinds"
			)
			local store = if op.to.kind == "tile" then "tiles" else "slices"
			local dest = assert(p.library[store][op.to.id], "Replacement art missing")
			assert(p.library[store][op.from.id] and not dest.removed, "Replacement art must be active")
			local crop = if store == "tiles" then M.tileRect(p.library, dest) else dest.pixels.rect
			local pageId = if store == "tiles" then dest.page else dest.pixels.page
			assert(crop and M.crop(p.library.pages[pageId], crop), "Replacement art must be bound")
			assert(op.scope == "project" or op.mapId, "Map scope requires map ID")
			local maps = if op.scope == "project" then U.keys(p.maps) else { op.mapId }
			for _, mapId in ipairs(maps) do
				local d = p.maps[mapId]
				local index = Tree.index(d)
				local included
				if op.keys then
					included = {}
					for _, key in ipairs(Tree.descendants(d, op.keys, true)) do
						included[key] = true
					end
				end
				if store == "slices" then
					for id, o in pairs(d.tileObjects) do
						if not included or included["object/" .. id] then
							for stateName, state in pairs(o.states) do
								if state.art.kind == "slice" and state.art.slice == op.from.id then
									assert(not index.locked["object/" .. id], "Replace includes a locked instance")
									local before = objectFacts(p.library, d, o, stateName)
									state.art.slice = op.to.id
									report.replaced += 1
									local note = factChanges(before, objectFacts(p.library, d, o, stateName))
									note.mapId = mapId
									note.objectId = id
									note.state = stateName
									note.inactive = stateName ~= o.state
									note.shown = index.shown["object/" .. id]
									table.insert(report.notes, note)
								end
							end
						end
					end
				else
					for id, layer in pairs(d.map.layers) do
						if not included or included["layer/" .. id] then
							for cellKey, ref in pairs(layer.tiles) do
								if
									ref.definitionId == op.from.id
									and (not op.cells or op.cells[id] and table.find(op.cells[id], cellKey))
								then
									assert(not index.locked["layer/" .. id], "Replace includes a locked layer")
									assert(
										not ref.terrainId,
										"Replace a terrain set variant in the Library, or detach this cell from terrain first"
									)
									local before = tileFacts(p.library, d, ref, cellKey)
									ref.definitionId = op.to.id
									report.replaced += 1
									local note = factChanges(before, tileFacts(p.library, d, ref, cellKey))
									note.mapId = mapId
									note.layerId = id
									note.cell = cellKey
									table.insert(report.notes, note)
								end
							end
						end
					end
				end
			end
			if store == "slices" then
				for id, slice in pairs(p.library.slices) do
					for _, frame in ipairs(slice.clip and slice.clip.frames or {}) do
						if frame.slice == op.from.id then
							table.insert(report.excluded, { kind = "sliceClip", id = id })
							break
						end
					end
				end
				for id, sprite in pairs(p.library.characters) do
					for clipKey, cc in pairs(sprite.clips) do
						for facing, track in pairs(cc.facings) do
							for _, frame in ipairs(track) do
								if frame.slice == op.from.id then
									table.insert(
										report.excluded,
										{ kind = "characterClip", id = id, clip = clipKey, facing = facing }
									)
									break
								end
							end
						end
					end
				end
			else
				for id, tile in pairs(p.library.tiles) do
					for _, frame in ipairs(tile.clip and tile.clip.frames or {}) do
						if frame.tile == op.from.id then
							table.insert(report.excluded, { kind = "tileClip", id = id })
							break
						end
					end
				end
				for id, terrain in pairs(p.library.terrainSets) do
					for mask, tileId in pairs(terrain.variants) do
						if tileId == op.from.id then
							table.insert(report.excluded, { kind = "terrainSet", id = id, mask = mask })
						end
					end
				end
				for id, source in pairs(p.library.sources) do
					for key, ref in pairs(source.cells) do
						if ref.definitionId == op.from.id then
							table.insert(report.excluded, { kind = "source", id = id, cell = key })
						end
					end
				end
			end
			review = true
			table.insert(
				report.notes,
				"Shared clips, terrain variants and patterns are excluded; edit their Library owner to change them."
			)
		elseif kind == "mergeTileLayers" then
			assert(doc, "Map ID required")
			U.list(op.ids, 2, 32, "Merge layers")
			local index = Tree.index(doc)
			local bottom = assert(doc.map.layers[op.ids[1]], "Missing merge layer")
			local bottomNode = doc.map.tree["layer/" .. op.ids[1]]
			local siblings = index.children[bottomNode.parent or ""]
			local first = table.find(siblings, "layer/" .. op.ids[1])
			local owners = {}
			for cellKey in pairs(bottom.tiles) do
				owners[cellKey] = op.ids[1]
			end
			for i, id in ipairs(op.ids) do
				local key = "layer/" .. id
				unlocked(key)
				assert(siblings[first + i - 1] == key, "Merge adjacent sibling tile layers, bottom to top")
				local layer = assert(doc.map.layers[id], "Missing merge layer")
				assert(
					(layer.opacity or 1) == (bottom.opacity or 1)
						and (layer.parallax or 1) == (bottom.parallax or 1)
						and index.visible[key] == index.visible["layer/" .. op.ids[1]],
					"Merge settings differ"
				)
				if i > 1 then
					for cellKey, ref in pairs(layer.tiles) do
						if bottom.tiles[cellKey] then
							local old = bottom.tiles[cellKey]

							local topTile = p.library.tiles[ref.definitionId]
							local full = topTile.alpha
								and topTile.alpha.full
								and not topTile.clip
								and not topTile.removed
								and (layer.opacity or 1) == 1
							local discarded = factChanges(
								tileFacts(p.library, doc, old, cellKey),
								tileFacts(p.library, doc, ref, cellKey)
							)
							discarded.mapId = doc.id
							discarded.layerId = owners[cellKey]
							discarded.coveredByLayerId = id
							discarded.cell = cellKey
							discarded.reference = U.copy(old)
							discarded.replacement = U.copy(ref)
							discarded.pixelLoss = not full
							table.insert(report.discarded, discarded)
						end
						bottom.tiles[cellKey] = U.copy(ref)
						owners[cellKey] = id
					end
					table.insert(report.removed, {
						kind = "layer",
						id = id,
						name = layer.name,
						tags = layer.tags,
						properties = layer.properties,
						opacity = layer.opacity,
						parallax = layer.parallax,
						node = U.copy(doc.map.tree[key]),
					})
					doc.map.layers[id] = nil
					doc.map.tree[key] = nil
				end
			end
			report.selection = { nodes = { "layer/" .. op.ids[1] } }
			review = true
		else
			error("Unknown command: " .. kind)
		end
	end
	if gameplayMaps then
		for id in pairs(gameplayMaps) do
			if not objectMaps[id] or not M.objectDelta(project, p.maps[id], p) then
				M.map(p.maps[id], p)
			end
		end
	elseif options.previewMap then
		M.map(p.maps[options.previewMap], p, true)
	else
		M.validate(p)
	end
	report.reviewRequired = review
	if deletionOnly then
		report.deletion = true
	end
	report.digest = Hash.hex(U.encode(report))
	return p, report
end
Commands.names = {
	"createMap",
	"removeMap",
	"setProject",
	"setMap",
	"createTile",
	"createSlice",
	"createSource",
	"createTerrainSet",
	"createCharacterSprite",
	"setPlayer",
	"setLibraryFacts",
	"removeLibrary",
	"activateImport",
	"applyCutReview",
	"createLayer",
	"setLayer",
	"paint",
	"fill",
	"createInstance",
	"setInstance",
	"setState",
	"setObjectTransform",
	"setCollider",
	"setReferenceImage",
	"addFolder",
	"setNode",
	"moveNodes",
	"groupNodes",
	"ungroupFolder",
	"removeNodes",
	"duplicateNodes",
	"setSpawn",
	"setExit",
	"bindBehavior",
	"replaceArtwork",
	"mergeTileLayers",
}
Commands.dress = {
	paint = true,
	fill = true,
	createLayer = true,
	setLayer = true,
	createInstance = true,
	setInstance = true,
	setState = true,
	setObjectTransform = true,
	setCollider = true,
	setReferenceImage = true,
	addFolder = true,
	setNode = true,
	moveNodes = true,
	groupNodes = true,
	ungroupFolder = true,
	removeNodes = true,
	duplicateNodes = true,
	setSpawn = true,
	setExit = true,
	bindBehavior = true,
	replaceArtwork = true,
	mergeTileLayers = true,
	setMap = true,
}
table.insert(Commands.names, "transformCells")
table.insert(Commands.names, "pasteCells")
Commands.dress.transformCells = true
Commands.dress.pasteCells = true
table.insert(Commands.names, "setCellCollision")
Commands.dress.setCellCollision = true
return Commands
