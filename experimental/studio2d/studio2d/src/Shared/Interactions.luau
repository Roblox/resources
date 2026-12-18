-- Chooses the one target that a press of the interact key acts on, from the objects and exits in
-- reach. The choice depends only on its inputs, so the server and the tests get the same answer.
local U = require(script.Parent.Util)
local T = require(script.Parent.Transform)
local Tree = require(script.Parent.Tree)
local Interactions = {}
function Interactions.enabled(doc, exit, index)
	if exit.enabled == false then
		return false
	end
	if exit.objectId and not index.shown["object/" .. exit.objectId] then
		return false
	end
	if exit.requires then
		local object = doc.tileObjects[exit.requires.objectId]
		if not object or object.state ~= exit.requires.state then
			return false
		end
	end
	return true
end
function Interactions.atExit(exit, x, y, interaction)
	local margin = if interaction then 1 else 0
	return x >= exit.u - margin
		and y >= exit.v - margin
		and x < exit.u + exit.w + margin
		and y < exit.v + exit.h + margin
end
function Interactions.choose(doc, body, callbacks, once, requested, bodyHeight)
	assert(requested == nil or U.id(requested), "Invalid requested instance")
	local index = Tree.index(doc)
	local targets = {}
	local c = doc.map.cellSize
	local function objectTarget(id, radius)
		local object = doc.tileObjects[id]
		if not object or not index.shown["object/" .. id] or requested and requested ~= id then
			return nil
		end
		local x, y = T.anchor(object, c)
		local distance = ((x / c - body.x) ^ 2 + (y / c - body.y) ^ 2) ^ 0.5
		if distance > radius then
			return nil
		end
		local key = "object/" .. id
		targets[key] = targets[key] or { kind = "object", id = id, distance = distance }
		return targets[key]
	end
	for _, id in ipairs(U.keys(doc.map.bindings)) do
		local binding = doc.map.bindings[id]
		local object = doc.tileObjects[binding.objectId]
		if (not binding.requiresState or object.state == binding.requiresState) and not (binding.once and once[id]) then
			local target = objectTarget(object.id, binding.radius or 1.5)
			if target and not target.bindingId then
				target.bindingId = id
			end
		end
	end
	for id, list in pairs(callbacks) do
		if next(list) then
			objectTarget(id, 1.5)
		end
	end
	local x, y = body.x, body.y - (bodyHeight or 0) / 2
	for _, id in ipairs(U.keys(doc.map.exits)) do
		local exit = doc.map.exits[id]
		if
			exit.mode == "interact"
			and Interactions.enabled(doc, exit, index)
			and Interactions.atExit(exit, x, y, true)
		then
			if exit.objectId then
				-- Exits use their authored trigger region, independent of the artwork's pivot.
				local target = objectTarget(exit.objectId, math.huge)
				if target and not target.exitId then
					target.exitId = id
				end
			elseif not requested then
				local dx = x - math.clamp(x, exit.u, exit.u + exit.w)
				local dy = y - math.clamp(y, exit.v, exit.v + exit.h)
				targets["exit/" .. id] = { kind = "exit", id = id, exitId = id, distance = (dx * dx + dy * dy) ^ 0.5 }
			end
		end
	end
	local list = {}
	for _, target in pairs(targets) do
		table.insert(list, target)
	end
	table.sort(list, function(a, b)
		if a.distance ~= b.distance then
			return a.distance < b.distance
		end
		if a.kind ~= b.kind then
			return a.kind < b.kind
		end
		return a.id < b.id
	end)
	return list[1]
end
function Interactions.operations(doc, binding)
	local operations = {}
	for _, action in ipairs(binding.actions) do
		local op = { mapId = doc.id, id = action.objectId }
		if action.kind == "state" then
			op.kind = "setState"
			op.state = action.state
		elseif action.kind == "move" then
			op.kind = "setObjectTransform"
			op.x = action.x
			op.y = action.y
		elseif action.kind == "show" then
			op.kind = "setInstance"
			op.patch = { hidden = not action.visible }
		else
			op.kind = "setExit"
			op.id = action.exitId
			op.record = U.copy(doc.map.exits[action.exitId])
			op.record.enabled = action.enabled
		end
		table.insert(operations, op)
	end
	return operations
end
return Interactions
