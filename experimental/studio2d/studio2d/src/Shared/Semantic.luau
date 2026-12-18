-- For Undo and Redo of one edit: records which fields the edit read and changed. Before an Undo or
-- a Redo the fields are compared again, and a field that something else changed since then refuses
-- the step. The records are kept for the session only.
local U = require(script.Parent.Util)
local Tree = require(script.Parent.Tree)
local Semantic = {}
function Semantic.paths(project, operations, delta)
	local paths = {}
	local function add(path)
		paths[U.encode(path)] = path
	end
	local function object(mapId, id)
		local doc = project.maps[mapId]
		if not doc or not doc.tileObjects[id] then
			return
		end
		for _, field in ipairs({
			"id",
			"key",
			"state",
			"states",
			"facing",
			"collision",
			"u",
			"v",
			"dx",
			"dy",
			"scale",
			"rotation",
			"flipX",
			"flipY",
			"zOffset",
		}) do
			add({ "maps", mapId, "tileObjects", id, field })
		end
	end
	local function node(mapId, key, shallow)
		local doc = project.maps[mapId]
		if not doc then
			return
		end
		if not doc.map.tree[key] then
			add({ "maps", mapId, "map", "tree", key })
			return
		end
		for _, descendant in ipairs(if shallow then { key } else Tree.descendants(doc, { key }, true)) do
			local n = doc.map.tree[descendant]
			add({ "maps", mapId, "map", "tree", descendant })
			if n.kind == "object" then
				object(mapId, n.id)
			end
		end
		local current = doc.map.tree[key].parent
		while current do
			add({ "maps", mapId, "map", "tree", current })
			local n = doc.map.tree[current]
			if n.kind == "object" then
				object(mapId, n.id)
			end
			current = n.parent
		end
	end
	local function cell(mapId, layerId, key)
		add({ "maps", mapId, "map", "layers", layerId, "tiles", key })
		local u, v = U.cell(key)
		if u then
			-- Terrain resolution reads the eight neighbours even when their values do not change.
			for dv = -1, 1 do
				for du = -1, 1 do
					add({ "maps", mapId, "map", "layers", layerId, "tiles", U.key(u + du, v + dv) })
				end
			end
		end
	end
	for _, op in ipairs(operations) do
		if op.mapId then
			local mapId = op.mapId
			for _, field in ipairs({ "view", "cellSize", "width", "length" }) do
				add({ "maps", mapId, "map", field })
			end
			if op.kind == "setObjectTransform" or op.kind == "setState" or op.kind == "setInstance" then
				node(mapId, "object/" .. op.id)
			elseif op.kind == "setCollider" and op.id then
				node(mapId, "collider/" .. op.id)
			elseif op.kind == "setReferenceImage" and op.id then
				node(mapId, "reference/" .. op.id)
			elseif op.layerId then
				node(mapId, "layer/" .. op.layerId)
			end
			if op.key then
				node(mapId, op.key)
			end
			if op.kind == "transformCells" or op.kind == "setCellCollision" then
				for _, key in ipairs(op.keys or {}) do
					cell(mapId, op.layerId, key)
				end
			elseif op.kind ~= "fill" then
				-- Fill keys are cells, already guarded by the whole-layer path below.
				for _, key in ipairs(op.keys or {}) do
					node(mapId, key)
				end
			end
			if op.kind == "paint" then
				for _, entry in ipairs(op.cells or {}) do
					cell(mapId, op.layerId, U.key(entry.u, entry.v))
				end
			end
			if op.kind == "fill" then
				add({ "maps", mapId, "map", "layers", op.layerId, "tiles" })
			end
			if op.toLayerId then
				node(mapId, "layer/" .. op.toLayerId)
			end
			for _, id in ipairs(op.ids or {}) do
				node(mapId, "layer/" .. id)
			end
			if op.parent then
				node(mapId, op.parent, true)
			end
		end
	end
	for _, change in ipairs(delta or {}) do
		add(change.path)
		local p = change.path
		if p[1] == "maps" and p[3] == "map" and p[4] == "layers" and p[6] == "tiles" and p[7] then
			cell(p[2], p[5], p[7])
		end
	end
	local result = {}
	for _, key in ipairs(U.keys(paths)) do
		table.insert(result, paths[key])
	end
	return result
end
function Semantic.capture(project, paths)
	local result = {}
	for _, path in ipairs(paths) do
		table.insert(result, { path = U.copy(path), value = U.presence(U.get(project, path)) })
	end
	return result
end
function Semantic.check(project, guards)
	for _, guard in ipairs(guards) do
		assert(
			U.equal(U.presence(U.get(project, guard.path)), guard.value),
			"Conflict at " .. table.concat(guard.path, "/")
		)
	end
	return true
end
return Semantic
