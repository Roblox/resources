-- A placed copy's collision: the shapes it resolves to, in the pivot pixels that its own override stores,
-- and the scope of an edit: this copy, or every copy that follows its Library definition.
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local Library = require(S.Library)
local T = require(S.Transform)
local InstanceCollision = {}
-- The copy's resolved collision written as an "on" override, and the resolver's result.
function InstanceCollision.choice(library, object, view)
	local hit = Library.collision(library, object, view)
	local shapes = U.copy(hit.shapes or {})
	for _, shape in ipairs(shapes) do
		shape.offset.x -= hit.pivot.x
		shape.offset.y -= hit.pivot.y
	end
	return { mode = "on", kind = if hit.kind == "none" then "solid" else hit.kind, shapes = shapes }, hit
end
-- A world-pixel canvas shape in a copy's pivot pixels, the frame its own override stores: the inverse of its transform.
function InstanceCollision.localShape(object, cell, world)
	local x, y = T.localPoint(object, cell, { x = 0, y = 0 }, world.x, world.y)
	local scale = object.scale or 1
	if world.shape == "circle" then
		return { shape = "circle", offset = { x = x, y = y }, radius = world.r / scale }
	end
	local rotation = {}
	T.decompose(rotation, T.multiply(T.inverse(T.matrix(object)), T.matrix({ rotation = world.rotation or 0 })))
	return {
		shape = "rect",
		offset = { x = x, y = y },
		size = { w = world.w / scale, h = world.h / scale },
		rotation = rotation.rotation,
	}
end
local function sets(choice)
	return choice ~= nil and choice.mode ~= "inherit"
end
-- Which level sets this copy's collision now: the instance, its current state, both, or neither.
function InstanceCollision.source(object)
	return { instance = sets(object.collision), state = sets(object.states[object.state].collision) }
end
-- The copy's definition: the slice or character that its current state shows.
function InstanceCollision.definition(object)
	local art = object.states[object.state].art
	return { kind = art.kind, id = art.slice or art.sprite }
end
-- How a placed copy relates to a definition: whether any of its states shows it, and whether the copy
-- follows it, which holds while neither the copy nor such a state sets collision.
function InstanceCollision.relation(object, definition)
	local shows, own = false, sets(object.collision)
	for _, state in pairs(object.states) do
		local art = state.art
		if art.kind == definition.kind and (art.slice or art.sprite) == definition.id then
			shows = true
			own = own or sets(state.collision)
		end
	end
	return { shows = shows, follows = shows and not own }
end
-- Placed copies of a definition on every map. A copy counts once when any of its states shows the definition.
function InstanceCollision.reach(project, definition)
	local reach = { copies = 0, follow = 0, own = 0, maps = 0 }
	for _, doc in pairs(project.maps) do
		local used = false
		for _, object in pairs(doc.tileObjects) do
			local relation = InstanceCollision.relation(object, definition)
			if relation.shows then
				used = true
				reach.copies += 1
				if relation.follows then
					reach.follow += 1
				else
					reach.own += 1
				end
			end
		end
		if used then
			reach.maps += 1
		end
	end
	return reach
end
-- In Set Dress the client holds only its live map, so the count covers that map and says so.
function InstanceCollision.uses(reach, live)
	if reach.copies == 0 then
		return if live then "No placed copies on this map" else "No placed copies"
	end
	local copies = reach.copies .. (if reach.copies == 1 then " copy on " else " copies on ")
	if live then
		return copies .. "this map (Set Dress sees only this map)"
	end
	return copies .. reach.maps .. (if reach.maps == 1 then " map" else " maps")
end
function InstanceCollision.follows(reach)
	if reach.own == 0 then
		return if reach.copies == 1 then "It follows the Library." else "All follow the Library."
	end
	return reach.follow
		.. (if reach.follow == 1 then " follows the Library, " else " follow the Library, ")
		.. reach.own
		.. (if reach.own == 1 then " has its own." else " have their own.")
end
-- Apply to all copies clears an override that covers every state, so each state must show this copy's
-- definition and set no collision; otherwise a state would not draw and block as before.
function InstanceCollision.canApply(object)
	if not sets(object.collision) then
		return false
	end
	local definition = InstanceCollision.definition(object)
	for _, state in pairs(object.states) do
		local art = state.art
		if sets(state.collision) or art.kind ~= definition.kind or (art.slice or art.sprite) ~= definition.id then
			return false
		end
	end
	return true
end
-- Apply to all copies: the copy's collision becomes its definition's, and the copy follows the
-- definition again, in one transaction. Off becomes kind none; on keeps its resolved kind and moves
-- its shapes from pivot pixels to owner pixels, so the copy draws and blocks as before.
function InstanceCollision.applyToAll(project, doc, object)
	assert(
		InstanceCollision.canApply(object),
		"Apply to all copies needs this copy's own collision, and every state showing this artwork with no collision"
	)
	local library = project.library
	local _, pivot = Library.owner(library, object)
	local following = table.clone(object)
	following.collision = nil
	local before = Library.collision(library, following, doc.map.view)
	local edits = {}
	local function edit(field, value)
		table.insert(edits, { path = { field }, ownership = "studio", value = U.presence(value) })
	end
	if object.collision.mode == "off" then
		edit("collision", "none")
	else
		local after = Library.collision(library, object, doc.map.view)
		if after.kind ~= before.kind then
			edit("collision", after.kind)
		end
		if object.collision.shapes then
			local shapes = U.copy(object.collision.shapes)
			for _, shape in ipairs(shapes) do
				shape.offset.x += pivot.x
				shape.offset.y += pivot.y
			end
			edit("hit", shapes)
		end
	end
	local operations = {}
	if #edits > 0 then
		local definition = InstanceCollision.definition(object)
		table.insert(
			operations,
			{ kind = "setLibraryFacts", ownerKind = definition.kind, id = definition.id, edits = edits }
		)
	end
	table.insert(operations, InstanceCollision.useLibrary(doc, object))
	return operations
end
-- Use Library collision: the copy drops its own override and follows its state or definition again.
function InstanceCollision.useLibrary(doc, object)
	return { kind = "setInstance", mapId = doc.id, id = object.id, patch = {}, clear = { "collision" } }
end
-- A definition's own resolved collision, in owner pixels, without any copy's or state's choice.
function InstanceCollision.definitionCollision(library, copy)
	local art = copy.states[copy.state].art
	return Library.collision(library, { state = "probe", states = { probe = { art = art } } }, "top")
end
-- Where a person sets the shapes that replace a guess, for a copy and for its definition.
local places = { copy = "“Collision details…”, under More", definition = "“Shapes”" }
-- The Properties label for resolved shapes that are a guess from the logical bounds.
function InstanceCollision.reviewLabel(scope)
	return "Collision needs review: its shape is a guess from its bounds. Set its shapes in " .. places[scope] .. "."
end
-- Why a drawn shape cannot join a target's resolved collision, or nil. The shape joins every resolved shape
-- and they are written together, so shapes guessed from the logical bounds would become authored shapes.
-- The reason names where to set shapes.
function InstanceCollision.reviewReason(hit, name, scope)
	return if hit.needsReview
		then name
			.. "'s collision needs review. Its shape is a guess from its bounds, so a drawn shape would save the guess. Set its shapes in "
			.. places[scope]
		else nil
end
-- A drawn shape added to a placed copy as its own collision. The edit changes only this copy.
function InstanceCollision.drawOnCopy(library, doc, object, world)
	local choice, hit = InstanceCollision.choice(library, object, "top")
	local refused = InstanceCollision.reviewReason(hit, "This copy", "copy")
	assert(not refused, refused)
	assert(#choice.shapes < 4, "This copy already has four collision shapes; delete one first")
	table.insert(choice.shapes, InstanceCollision.localShape(object, doc.map.cellSize, world))
	return { kind = "setInstance", mapId = doc.id, id = object.id, patch = { collision = choice } }, #choice.shapes
end
-- A shape drawn over a placed copy, added to the copy's Library definition so every following copy gets it.
function InstanceCollision.drawOnDefinition(library, doc, copy, world)
	local current = InstanceCollision.definitionCollision(library, copy)
	local refused = InstanceCollision.reviewReason(current, "This definition", "definition")
	assert(not refused, refused)
	local shapes = U.copy(current.shapes or {})
	assert(#shapes < 4, "This definition already has four collision shapes; remove one in its Shapes first")
	local shape = InstanceCollision.localShape(copy, doc.map.cellSize, world)
	shape.offset.x += current.ownerPivot.x
	shape.offset.y += current.ownerPivot.y
	table.insert(shapes, shape)
	local edits = { { path = { "hit" }, ownership = "studio", value = U.presence(shapes) } }
	if current.kind == "none" then
		table.insert(edits, { path = { "collision" }, ownership = "studio", value = U.presence("solid") })
	end
	local definition = InstanceCollision.definition(copy)
	return { kind = "setLibraryFacts", ownerKind = definition.kind, id = definition.id, edits = edits }
end
return InstanceCollision
