-- Tells whether a change to a map only moves, shows, hides or changes the state of objects, and
-- which objects it affects. The runtime then updates only those objects. Any other change, and any
-- change that this module is not sure about, takes the full path.
local U = require(script.Parent.Util)
local Changes = {}
local fields = U.set("u v dx dy rotation scale flipX flipY zOffset state hidden facing")

function Changes.operation(op)
	if op.kind == "setObjectTransform" or op.kind == "setState" then
		return true
	elseif op.kind == "setInstance" then
		for key in pairs(op.patch) do
			if key ~= "hidden" and key ~= "facing" then
				return false
			end
		end
		for _, key in ipairs(op.clear or {}) do
			if key ~= "hidden" and key ~= "facing" then
				return false
			end
		end
		return true
	end
	return false
end

function Changes.objects(before, after)
	if not table.isfrozen(before) or before.id ~= after.id or before.map ~= after.map then
		return nil
	end
	if U.count(before.tileObjects) ~= U.count(after.tileObjects) then
		return nil
	end
	local ids = {}
	for id, a in pairs(before.tileObjects) do
		local b = after.tileObjects[id]
		if not b then
			return nil
		end
		if a ~= b then
			for key, value in pairs(a) do
				if not fields[key] and not U.equal(value, b[key]) then
					return nil
				end
			end
			for key in pairs(b) do
				if not fields[key] and a[key] == nil then
					return nil
				end
			end
			if not U.equal(a, b) then
				ids[id] = true
			end
		end
	end
	return ids
end

function Changes.affected(before, after, index)
	local ids = Changes.objects(before, after)
	if not ids then
		return nil
	end
	local Tree = require(script.Parent.Tree)
	index = index or Tree.index(after)
	local colliders = {}
	for id in pairs(table.clone(ids)) do
		if before.tileObjects[id].hidden ~= after.tileObjects[id].hidden then
			for _, key in ipairs(Tree.descendants(after, { "object/" .. id }, true, index)) do
				local node = after.map.tree[key]
				if node.kind == "object" then
					ids[node.id] = true
				elseif node.kind == "collider" then
					colliders[node.id] = true
				end
			end
		end
	end
	return ids, colliders, index
end
return Changes
