-- The rules behind the canvas tools: how a pointer press, drag or release becomes a selection, a
-- placement, a move or a collision shape. The handles use the same world and pivot transforms as
-- drawing and collision, so what a person drags is what the game shows.
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local T = require(S.Transform)
local Tree = require(S.Tree)
local Library = require(S.Library)
local Draw = require(S.DrawList)
local InstanceCollision = require(script.Parent.InstanceCollision)
local Tools = {}
function Tools.dragCoordinates(kind, startX, startY, x, y, cell, snap)
	local dx, dy = x - startX, y - startY
	if snap then
		if kind == "newCollider" or kind == "drawShape" then
			startX = math.floor(startX / cell + 0.5) * cell
			startY = math.floor(startY / cell + 0.5) * cell
			x = math.floor(x / cell + 0.5) * cell
			y = math.floor(y / cell + 0.5) * cell
		elseif kind == "collision" then
			dx = math.floor(dx / cell + 0.5) * cell
			dy = math.floor(dy / cell + 0.5) * cell
		end
	end
	return x, y, dx, dy, startX, startY
end
-- A press that travels less than 3 canvas pixels before release is a click.
function Tools.isClick(start, last)
	return (last - start).Magnitude < 3
end
-- Select's box, which the Move tool shares: the kept keys, then each instance whose drawn bounds touch
-- the box, once, in draw order.
function Tools.boxNodes(items, left, top, right, bottom, kept)
	local keys, seen = table.clone(kept or {}), {}
	for _, key in ipairs(keys) do
		seen[key] = true
	end
	for _, item in ipairs(items) do
		local b = item.bounds
		if
			item.objectId
			and b[3] >= left
			and b[1] <= right
			and b[4] >= top
			and b[2] <= bottom
			and not seen[item.nodeKey]
		then
			table.insert(keys, item.nodeKey)
			seen[item.nodeKey] = true
		end
	end
	return keys
end
-- How a pointer becomes a placement. Bounds are the drawn bounds the canvas uses for the same art.
function Tools.drawnBounds(library, view, cell, object)
	local item = { art = Library.art(library, object, view, 0), transform = object }
	Draw.bounds(item, cell)
	return item.bounds
end
function Tools.footprint(library, view, cell, art)
	local object = { state = "placed", states = { placed = { art = art } } }
	T.position(object, 0, 0, cell)
	return Tools.drawnBounds(library, view, cell, object)
end
function Tools.alignBounds(cell, b)
	local span = math.max(1, math.ceil((b[3] - b[1]) / cell - 1e-6)) * cell
	local centre = (b[1] + b[3]) / 2
	local target = math.floor((centre - span / 2) / cell + 0.5) * cell + span / 2
	return target - centre, math.floor(b[4] / cell + 0.5) * cell - b[4]
end
function Tools.placeAnchor(view, cell, footprint, x, y, snap)
	local ax = x - (footprint[1] + footprint[3]) / 2
	local ay = y - (footprint[2] + footprint[4]) / 2
	if not snap then
		return ax, ay
	end
	if view == "side" then
		return (math.floor(ax / cell) + 0.5) * cell, math.floor(ay / cell + 0.5) * cell
	end
	local dx, dy =
		Tools.alignBounds(cell, { footprint[1] + ax, footprint[2] + ay, footprint[3] + ax, footprint[4] + ay })
	return ax + dx, ay + dy
end
function Tools.moveDelta(view, cell, origin, dx, dy)
	if view == "side" and origin.anchor then
		local x, y = origin.anchor.x + dx, origin.anchor.y + dy
		return (math.floor(x / cell) + 0.5) * cell - origin.anchor.x,
			math.floor(y / cell + 0.5) * cell - origin.anchor.y
	end
	if view ~= "side" and origin.bounds then
		local b = origin.bounds
		local sx, sy = Tools.alignBounds(cell, { b[1] + dx, b[2] + dy, b[3] + dx, b[4] + dy })
		return dx + sx, dy + sy
	end
	return math.floor(dx / cell + 0.5) * cell, math.floor(dy / cell + 0.5) * cell
end
-- Without Snap, a stamp that clears the previous one sits flush against it on the drag's main axis.
function Tools.adjacent(last, footprint, x, y)
	local w, h = footprint[3] - footprint[1], footprint[4] - footprint[2]
	local dx, dy = x - last.x, y - last.y
	if math.abs(dx) < w and math.abs(dy) < h then
		return x, y
	end
	if math.abs(dx) / w >= math.abs(dy) / h then
		return last.x + (if dx > 0 then w else -w), y
	end
	return x, last.y + (if dy > 0 then h else -h)
end
-- A stamp overlaps neither the stroke's earlier stamps nor an existing copy of the same art.
function Tools.stamp(stamps, footprint, x, y, existing)
	if #stamps >= 256 then
		return false
	end
	local l, t, r, b = footprint[1] + x, footprint[2] + y, footprint[3] + x, footprint[4] + y
	local e = 1 / 1024
	for _, list in ipairs({ stamps, existing }) do
		for _, s in ipairs(list) do
			if l < s.r - e and s.l < r - e and t < s.b - e and s.t < b - e then
				return false
			end
		end
	end
	table.insert(stamps, { x = x, y = y, l = l, t = t, r = r, b = b })
	return true
end
-- A preview copy of the map with transient copies of the art where a placement would put them, under its parent.
function Tools.ghost(doc, art, points, parent)
	local copy = table.clone(doc)
	copy.tileObjects = table.clone(doc.tileObjects)
	copy.map = table.clone(doc.map)
	copy.map.tree = table.clone(doc.map.tree)
	local order = Tree.nextOrder(doc, parent)
	local ids = {}
	for i, point in ipairs(points) do
		local id = "placement-preview-" .. i
		local record = { id = id, key = id, name = id, state = "default", states = { default = { art = art } } }
		T.position(record, point.x, point.y, doc.map.cellSize)
		copy.tileObjects[id] = record
		copy.map.tree["object/" .. id] = { kind = "object", id = id, parent = parent, order = order + i - 1 }
		ids["object:" .. id] = true
	end
	return copy, ids
end
-- Which folder receives placed instances. World never does, and side-view instances stay inside World.
local function receives(doc, index, key)
	local n = key and doc.map.tree[key]
	return n ~= nil and n.kind == "folder" and not n.world and (doc.map.view ~= "side" or index.band[key] == 1)
end
-- Selecting a folder, or an instance inside one, makes that folder active.
function Tools.selectedFolder(doc, key)
	local n = key and doc.map.tree[key]
	while n and n.kind == "object" do
		key = n.parent
		n = key and doc.map.tree[key]
	end
	return if receives(doc, Tree.index(doc), key) then key else nil
end
local function holdsInstance(doc, index, key)
	for _, child in ipairs(index.children[key] or {}) do
		if doc.map.tree[child].kind == "object" or holdsInstance(doc, index, child) then
			return true
		end
	end
	return false
end
-- The active folder, else the topmost non-Together folder directly inside World that holds an instance at
-- any depth. Never match a folder's name: the author can rename it. Nil means create Objects.
function Tools.placementFolder(doc, active)
	local index = Tree.index(doc)
	if receives(doc, index, active) then
		return active
	end
	local children = index.children[index.world] or {}
	for i = #children, 1, -1 do
		local n = doc.map.tree[children[i]]
		if n.kind == "folder" and not n.together and holdsInstance(doc, index, children[i]) then
			return children[i]
		end
	end
	return nil
end
-- Why a placement into this folder is refused: it, or a folder around it, is locked or hidden.
function Tools.placementBlock(doc, key)
	while key do
		local n = doc.map.tree[key]
		if n.locked then
			return n.name .. " is locked; unlock it or select another folder"
		elseif n.visible == false then
			return n.name .. " is hidden; show it or select another folder"
		end
		key = n.parent
	end
	return nil
end
local function worldShape(g)
	return if g.shape == "circle"
		then { shape = "circle", x = g.offset.x, y = g.offset.y, r = g.radius }
		else {
			shape = "rect",
			x = g.offset.x,
			y = g.offset.y,
			w = g.size.w,
			h = g.size.h,
			rotation = g.rotation or 0,
		}
end
local function recordShape(g)
	return if g.shape == "circle"
		then { shape = "circle", offset = { x = g.x, y = g.y }, radius = g.r }
		else {
			shape = "rect",
			offset = { x = g.x, y = g.y },
			size = { w = g.w, h = g.h },
			rotation = U.rotation(g.rotation or 0),
		}
end
-- The world-pixel shape that a Collision drag draws between its start and its current point.
function Tools.dragShape(kind, startX, startY, x, y)
	local w, h = math.abs(x - startX), math.abs(y - startY)
	if kind == "circle" then
		return { shape = "circle", x = (startX + x) / 2, y = (startY + y) / 2, r = math.max(w, h) / 2 }
	end
	return { shape = "rect", x = (startX + x) / 2, y = (startY + y) / 2, w = w, h = h }
end
-- What Draw on this copy or Draw on all copies adds a shape to, from the selection. A definition is Edit-only.
function Tools.drawTarget(doc, selection, mode)
	local definition = selection.library
	if definition and (definition.kind == "slice" or definition.kind == "character") then
		return if mode == "Edit" then { kind = "definition", definition = definition } else nil
	end
	local id = selection.collision and selection.collision.objectId
	if not id and #(selection.nodes or {}) == 1 then
		local n = doc and doc.map.tree[selection.nodes[1]]
		id = if n and n.kind == "object" then n.id else nil
	end
	local object = id and doc and doc.tileObjects[id]
	return if object then { kind = "copy", object = object } else nil
end
local function definitionName(project, definition)
	local record = project.library[if definition.kind == "character" then "characters" else "slices"][definition.id]
	return record and record.name or definition.id
end
-- The status bar's hint for the Draw on this copy or Draw on all copies mode.
function Tools.drawHint(project, doc, selection, mode)
	local target = Tools.drawTarget(doc, selection, mode)
	if not target then
		return if mode == "Edit"
			then "Select one placed copy, or a Library item, to draw a shape on it"
			else "Select one placed copy to draw a shape on it"
	elseif target.kind == "copy" then
		return "Drag over " .. target.object.name .. " to draw another shape for this copy"
	end
	return "Drag over a placed "
		.. definitionName(project, target.definition)
		.. " to draw a shape for every copy that follows it"
end
-- The target of a draw press at a world point, with the copy under the point that converts the shape.
-- Items are the canvas draw list; the topmost copy wins. For a definition, that copy must follow the definition.
-- Returns nil and the reason when the press must draw nothing.
function Tools.drawInto(project, doc, selection, mode, items, x, y)
	local target = Tools.drawTarget(doc, selection, mode)
	if not target then
		return nil, Tools.drawHint(project, doc, selection, mode)
	end
	local copy, other
	for i = #items, 1, -1 do
		local item, b = items[i], items[i].bounds
		local object = item.objectId and doc.tileObjects[item.objectId]
		if object and x >= b[1] and x <= b[3] and y >= b[2] and y <= b[4] then
			if target.kind == "copy" then
				if object.id == target.object.id then
					copy = object
					break
				end
			elseif U.equal(InstanceCollision.definition(object), target.definition) then
				if InstanceCollision.relation(object, target.definition).follows then
					copy = object
					break
				end
				other = other or object
			end
		end
	end
	if not copy then
		if other then
			local name = definitionName(project, target.definition)
			return nil, other.name .. " does not follow the Library; start the drag over a " .. name .. " that does"
		end
		return nil,
			"Start the drag over " .. (if target.kind == "copy"
				then target.object.name
				else "a placed " .. definitionName(project, target.definition))
	end
	if target.kind == "copy" then
		if Tree.index(doc).locked["object/" .. copy.id] then
			return nil, copy.name .. " is locked; unlock its layer to draw on it"
		end
		local choice, hit = InstanceCollision.choice(project.library, copy, "top")
		local refused = InstanceCollision.reviewReason(hit, "This copy", "copy")
		if refused then
			return nil, refused
		end
		if #choice.shapes >= 4 then
			return nil, "This copy already has four collision shapes; delete one first"
		end
	else
		local current = InstanceCollision.definitionCollision(project.library, copy)
		local name = definitionName(project, target.definition)
		local refused = InstanceCollision.reviewReason(current, name, "definition")
		if refused then
			return nil, refused
		end
		if #(current.shapes or {}) >= 4 then
			return nil, name .. " already has four collision shapes; remove one in its Shapes first"
		end
	end
	return { kind = target.kind, copy = copy, definition = target.definition }
end
function Tools.target(project, doc, selection, collision)
	if not doc then
		return nil
	end
	local index = Tree.index(doc)
	local selected = selection.collision
	if selected then
		local object = doc.tileObjects[selected.objectId]
		if not object or index.locked["object/" .. object.id] then
			return nil
		end
		local choice, hit = InstanceCollision.choice(project.library, object, "top")
		local g = hit.shapes and hit.shapes[selected.index]
		if not g then
			return nil
		end
		return {
			kind = "hit",
			mapId = doc.id,
			object = object,
			index = selected.index,
			cell = doc.map.cellSize,
			choice = choice,
			shape = T.shape(g, object, doc.map.cellSize, hit.pivot),
		}
	end
	if #(selection.nodes or {}) ~= 1 then
		return nil
	end
	local key = selection.nodes[1]
	local n = doc.map.tree[key]
	if not n or index.locked[key] then
		return nil
	end
	if n.kind == "collider" then
		return {
			kind = "collider",
			mapId = doc.id,
			collider = doc.map.collision[n.id],
			shape = worldShape(doc.map.collision[n.id].geometry),
		}
	end
	if n.kind == "object" and not collision then
		local object = doc.tileObjects[n.id]
		if object.lockMove then
			return nil
		end
		local _, pivot, size = Library.owner(project.library, object)
		local x, y = T.point(object, doc.map.cellSize, pivot, size.w / 2, size.h / 2)
		local ax, ay = T.anchor(object, doc.map.cellSize)
		return {
			kind = "object",
			mapId = doc.id,
			object = object,
			cell = doc.map.cellSize,
			anchor = { x = ax, y = ay },
			sortY = if doc.map.view == "top" then Library.sortY(project.library, object, doc.map.cellSize) else nil,
			shape = {
				shape = "rect",
				x = x,
				y = y,
				w = size.w * (object.scale or 1),
				h = size.h * (object.scale or 1),
				rotation = object.rotation or 0,
			},
		}
	end
	if n.kind == "reference" and not collision then
		local r = doc.map.referenceImages[n.id]
		local slice = project.library.slices[r.slice]
		local pivot = Library.pivot(slice)
		local object = { scale = r.scale, rotation = r.rotation }
		T.position(object, r.x, r.y, doc.map.cellSize)
		local x, y = T.point(object, doc.map.cellSize, pivot, slice.pixels.size.w / 2, slice.pixels.size.h / 2)
		return {
			kind = "reference",
			mapId = doc.id,
			reference = r,
			object = object,
			cell = doc.map.cellSize,
			anchor = { x = r.x, y = r.y },
			shape = {
				shape = "rect",
				x = x,
				y = y,
				w = slice.pixels.size.w * (r.scale or 1),
				h = slice.pixels.size.h * (r.scale or 1),
				rotation = r.rotation or 0,
			},
		}
	end
	return nil
end
function Tools.handles(target, zoom)
	local s = target.shape
	local matrix = T.matrix({ rotation = s.rotation or 0 })
	local result = {}
	local w, h = if s.shape == "circle" then s.r * 2 else s.w, if s.shape == "circle" then s.r * 2 else s.h
	local points = if target.kind == "object" or target.kind == "reference"
		then { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }
		else { { -1, -1 }, { 0, -1 }, { 1, -1 }, { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 } }
	for _, p in ipairs(points) do
		local x, y = T.vector(matrix, w * p[1] / 2, h * p[2] / 2)
		table.insert(result, { kind = "scale", axisX = p[1], axisY = p[2], x = s.x + x, y = s.y + y })
	end
	if s.shape ~= "circle" then
		local x, y = T.vector(matrix, 0, -h / 2 - 24 / zoom)
		table.insert(result, { kind = "rotate", x = s.x + x, y = s.y + y })
	end
	if target.sortY then
		table.insert(result, { kind = "depth", x = target.anchor.x + 24 / zoom, y = target.sortY })
	end
	return result
end
function Tools.shapeCommand(target, shape)
	if target.kind == "collider" then
		local record = U.copy(target.collider)
		record.geometry = recordShape(shape)
		return { kind = "setCollider", mapId = target.mapId, id = record.id, record = record }
	end
	assert(target.kind == "hit", "Select a collision shape")
	local object = target.object
	local choice = U.copy(target.choice)
	choice.shapes[target.index] = InstanceCollision.localShape(object, target.cell, shape)
	return { kind = "setInstance", mapId = target.mapId, id = object.id, patch = { collision = choice } }
end
function Tools.change(target, handle, x, y, snap)
	local s = target.shape
	if target.kind == "object" or target.kind == "reference" then
		local anchor = target.anchor
		local object = target.object
		local values = {}
		if handle.kind == "depth" then
			values.zOffset = math.clamp((object.zOffset or 0) + y - handle.y, -4096, 4096)
			if snap then
				values.zOffset = math.floor(values.zOffset / target.cell + 0.5) * target.cell
			end
		elseif handle.kind == "rotate" then
			local old = math.atan2(handle.y - anchor.y, handle.x - anchor.x)
			local angle = math.atan2(y - anchor.y, x - anchor.x)
			values.rotation = U.rotation((object.rotation or 0) + math.deg(angle - old))
			if snap then
				values.rotation = U.rotation(math.floor(values.rotation / 15 + 0.5) * 15)
			end
		else
			local before = math.sqrt((handle.x - anchor.x) ^ 2 + (handle.y - anchor.y) ^ 2)
			assert(before > 0.001, "This handle is at the pivot; use another corner")
			values.scale =
				math.clamp((object.scale or 1) * math.sqrt((x - anchor.x) ^ 2 + (y - anchor.y) ^ 2) / before, 0.05, 20)
		end
		if target.kind == "reference" then
			local record = U.copy(target.reference)
			for k, v in pairs(values) do
				record[k] = v
			end
			return { kind = "setReferenceImage", mapId = target.mapId, id = record.id, record = record }
		end
		values.kind = "setObjectTransform"
		values.mapId = target.mapId
		values.id = object.id
		return values
	end
	local shape = U.copy(s)
	if handle.kind == "rotate" then
		shape.rotation = U.rotation(
			(s.rotation or 0) + math.deg(math.atan2(y - s.y, x - s.x) - math.atan2(handle.y - s.y, handle.x - s.x))
		)
		if snap then
			shape.rotation = U.rotation(math.floor(shape.rotation / 15 + 0.5) * 15)
		end
	elseif s.shape == "circle" then
		local before = math.sqrt((handle.x - s.x) ^ 2 + (handle.y - s.y) ^ 2)
		shape.r = math.max(0.05, s.r * math.sqrt((x - s.x) ^ 2 + (y - s.y) ^ 2) / before)
	else
		local matrix = T.matrix({ rotation = s.rotation or 0 })
		local lx, ly = T.vector(T.inverse(matrix), x - s.x, y - s.y)
		local cx, cy = 0, 0
		if handle.axisX ~= 0 then
			local opposite = -handle.axisX * s.w / 2
			lx = opposite + handle.axisX * math.max(0.05, (lx - opposite) * handle.axisX)
			shape.w = math.abs(lx - opposite)
			cx = (lx + opposite) / 2
		end
		if handle.axisY ~= 0 then
			local opposite = -handle.axisY * s.h / 2
			ly = opposite + handle.axisY * math.max(0.05, (ly - opposite) * handle.axisY)
			shape.h = math.abs(ly - opposite)
			cy = (ly + opposite) / 2
		end
		local dx, dy = T.vector(matrix, cx, cy)
		shape.x = s.x + dx
		shape.y = s.y + dy
	end
	return Tools.shapeCommand(target, shape)
end
return Tools
