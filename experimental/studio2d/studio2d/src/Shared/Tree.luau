-- A map's layer tree: lookup by key, parents and children, and the order of siblings.
local U = require(script.Parent.Util)
local Tree = {}
local cache = setmetatable({}, { __mode = "k" })
local structures = setmetatable({}, { __mode = "k" })
function Tree.key(kind, id)
	return kind .. "/" .. id
end

function Tree.index(doc)
	local immutable = table.isfrozen(doc)
		and table.isfrozen(doc.map)
		and table.isfrozen(doc.map.tree)
		and table.isfrozen(doc.tileObjects)
	if immutable and cache[doc] then
		return cache[doc]
	end
	local hidden
	if immutable then
		for _, node in pairs(doc.map.tree) do
			if not table.isfrozen(node) then
				immutable = false
				break
			end
		end
		hidden = {}
		for id, object in pairs(doc.tileObjects) do
			if not table.isfrozen(object) then
				immutable = false
				break
			end
			hidden[id] = object.hidden == true
		end
		local previous = structures[doc.map]
		if immutable and previous and U.equal(previous.hidden, hidden) then
			cache[doc] = previous.index
			return previous.index
		end
	end
	local nodes, children, world = doc.map.tree, {}, nil
	for key, node in pairs(nodes) do
		assert(key == Tree.key(node.kind, node.id), "Tree key disagrees with node")
		local parent = node.parent or ""
		children[parent] = children[parent] or {}
		table.insert(children[parent], key)
		if node.world then
			assert(not world and node.kind == "folder" and not node.parent, "Exactly one root World is required")
			world = key
		end
	end
	assert(world, "Map needs one root World")
	for _, list in pairs(children) do
		table.sort(list, function(a, b)
			return nodes[a].order < nodes[b].order
		end)
	end
	local out = {
		children = children,
		world = world,
		order = {},
		rank = {},
		band = {},
		visible = {},
		locked = {},
		shown = {},
		together = {},
	}
	local seen, count = {}, 0
	local function walk(key, depth, band, visible, locked, shown, together)
		assert(depth <= 32 and not seen[key], "Tree is cyclic or deeper than 32")
		seen[key] = true
		count += 1
		local n = nodes[key]
		if n.world then
			band = 1
		elseif depth == 1 then
			band = if n.order < nodes[world].order then 0 else 2
		end
		visible = visible and n.visible ~= false
		locked = locked or n.locked == true
		if n.kind == "object" then
			shown = shown and not doc.tileObjects[n.id].hidden
		end
		if n.together then
			assert(
				doc.map.view == "top" and band == 1 and not together and not n.world and n.kind == "folder",
				"Together requires a nonnested folder inside top-down World"
			)
			together = key
		end
		out.rank[key] = count
		table.insert(out.order, key)
		out.band[key], out.visible[key], out.locked[key], out.shown[key], out.together[key] =
			band, visible, locked, shown, together
		local previous = 0
		for _, child in ipairs(children[key] or {}) do
			assert(nodes[child].order > previous, "Sibling orders must be distinct")
			previous = nodes[child].order
			assert(
				n.kind == "folder"
					or (n.kind == "object" and (nodes[child].kind == "object" or nodes[child].kind == "collider")),
				"Invalid tree parent"
			)
			walk(child, depth + 1, band, visible, locked, shown, together)
		end
	end
	local previous = 0
	for _, key in ipairs(children[""] or {}) do
		assert(nodes[key].order > previous, "Root orders must be distinct")
		previous = nodes[key].order
		walk(key, 1, 0, true, false, true, nil)
	end
	assert(count == U.count(nodes) and count <= 65536, "Orphan/cyclic/oversized tree")
	if immutable then
		U.freeze(out)
		cache[doc] = out
		structures[doc.map] = { hidden = hidden, index = out }
	end
	return out
end

function Tree.descendants(doc, keys, includeRoots, capturedIndex)
	local index = capturedIndex or Tree.index(doc)
	local found = {}
	local function visit(key)
		assert(doc.map.tree[key], "Missing tree node " .. key)
		if found[key] then
			return
		end
		found[key] = true
		for _, child in ipairs(index.children[key] or {}) do
			visit(child)
		end
	end
	for _, key in ipairs(keys) do
		visit(key)
	end
	if includeRoots == false then
		for _, key in ipairs(keys) do
			found[key] = nil
		end
	end
	local result = {}
	for key in pairs(found) do
		table.insert(result, key)
	end
	table.sort(result, function(a, b)
		return index.rank[a] < index.rank[b]
	end)
	return result, index
end

function Tree.nextOrder(doc, parent)
	local value = 0
	for _, n in pairs(doc.map.tree) do
		if n.parent == parent then
			value = math.max(value, n.order)
		end
	end
	return value + 1
end

function Tree.reorder(doc, keys, parent, before)
	local index = Tree.index(doc)
	local moving = {}
	assert(not parent or doc.map.tree[parent] and not index.locked[parent], "Cannot move into a missing/locked parent")
	for _, key in ipairs(keys) do
		assert(doc.map.tree[key] and not index.locked[key], "Cannot move a missing/locked layer")
		assert(key ~= parent, "Cannot parent a layer to itself")
		moving[key] = true
		if doc.map.tree[key].world then
			assert(parent == nil, "World must remain a root")
		end
	end
	local ordered = {}
	for _, key in ipairs(index.children[parent or ""] or {}) do
		if not moving[key] then
			table.insert(ordered, key)
		end
	end
	local at = if before then table.find(ordered, before) else #ordered + 1
	assert(at, "The layer to insert before must be a sibling")
	for i = #keys, 1, -1 do
		table.insert(ordered, at, keys[i])
	end
	for i, key in ipairs(ordered) do
		doc.map.tree[key].parent = parent
		doc.map.tree[key].order = i
	end
	Tree.index(doc)
end
return Tree
