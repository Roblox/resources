--# selene: allow(shadowing)
-- Placement, through a stand-in for the editor that has no GUI. These checks do not prove input,
-- drawing or focus in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local S, P = package.Shared, package.Plugin
	local U = require(S.Util)
	local M = require(S.Model)
	local T = require(S.Transform)
	local Draw = require(S.DrawList)
	local Commands = require(S.Commands)
	local Tools = require(P.CanvasTools)
	local Tree = require(S.Tree)
	local Codec = require(S.Codec)
	local Dress = require(S.Dress)
	local Transactions = require(S.Transactions)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local guids = 0
	local editor = helpers.loadIsolated(P.Editor, {
		require = function(module)
			if module == package.Runtime.Renderer then
				return {}
			end
			return require(module)
		end,
		game = helpers.game({
			HttpService = {
				GenerateGUID = function()
					guids += 1
					return "GUID-" .. guids
				end,
			},
		}),
	})
	local p = M.project()
	p.library.pages.sheet =
		{ name = "Synthetic", width = 32, height = 32, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	-- A two-by-two-cell crate with the default bottom-centre pivot.
	p.library.slices.crate = {
		name = "Crate",
		kind = "prop",
		pixels = {
			kind = "crop",
			page = "sheet",
			rect = { x = 0, y = 0, w = 32, h = 32 },
			size = { w = 32, h = 32 },
			trim = { x = 0, y = 0 },
		},
	}
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.startMapId = "room"
	local bare = U.copy(p)
	-- The placement checks place into an existing folder of instances, so they see only createInstance
	-- operations. Its crate sits clear of every spot those checks place.
	p.maps.room.map.tree["folder/objects"] =
		{ kind = "folder", id = "objects", name = "Objects", parent = "folder/world", order = 1 }
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "kept",
			name = "Crate",
			art = { kind = "slice", slice = "crate" },
			x = 200,
			y = 200,
			parent = "folder/objects",
		},
	})
	local serial = 0
	local function allocate(prefix)
		serial += 1
		return prefix .. serial
	end
	local function session(project, options)
		options = options or {}
		local executed = {}
		local e = setmetatable({
			c = {
				tool = "place",
				project = project,
				selection = { nodes = {} },
				snap = options.snap,
				doc = function()
					return project.maps.room
				end,
				execute = function(_, operations)
					table.insert(executed, operations)
					return { report = { created = {} } }
				end,
				select = function() end,
				status = function() end,
			},
			camera = { x = 0, y = 0, scale = 1 },
			canvas = { AbsoluteSize = Vector2.new(512, 512) },
			brush = { kind = "slice", id = "crate" },
			placementFolders = {},
			revealed = {},
			status = {},
			widget = { SetAttribute = function() end },
			run = function(_, callback)
				callback()
			end,
			draw = function() end,
		}, editor)
		return e, executed
	end
	-- A press, optional drag and release through the canvas gesture path.
	local function stroke(e, points)
		local first = Vector2.new(points[1][1], points[1][2])
		e.drag = {
			kind = "place",
			start = first,
			last = first,
			x = points[1][1],
			y = points[1][2],
			doc = e.c.project.maps.room,
			project = e.c.project,
			keys = {},
			stamps = {},
			taken = e:placementTaken(e.c.project.maps.room),
		}
		for _, point in ipairs(points) do
			local v = Vector2.new(point[1], point[2])
			e.pointer = function()
				return v
			end
			e:dragTo(v)
		end
		e:finish(false)
	end
	local function drawn(project, id)
		for _, item in ipairs(Draw.build(project.library, project.maps.room, 0, { editor = true })) do
			if item.id == "object:" .. id then
				return item
			end
		end
		return nil
	end
	local function onGrid(b)
		for _, value in ipairs(b) do
			if value % 16 ~= 0 then
				return false
			end
		end
		return true
	end
	-- The pointer marks the art's centre and Snap aligns its drawn bounds.
	local e, executed = session(p, { snap = true })
	e:dropBrush(40, 50)
	check(
		#executed == 1 and executed[1][1].x == 48 and executed[1][1].y == 64,
		"A snapped drop puts the crate's drawn bounds on grid lines"
	)
	local placed = Commands.apply(p, executed[1], { allocate = allocate })
	local item = drawn(placed, "obj-" .. serial)
	check(
		item and onGrid(item.bounds) and item.bounds[3] - item.bounds[1] == 32,
		"The committed crate fills two whole cells instead of sitting half a cell off"
	)
	check(
		placed.maps.room.map.tree["object/obj-" .. serial].parent == "folder/objects",
		"A dropped crate lands in the Objects folder, not at the top of World"
	)
	e, executed = session(p, { snap = false })
	e:dropBrush(40, 50)
	check(executed[1][1].x == 40 and executed[1][1].y == 66, "Without Snap the drop point is the art's centre")
	e, executed = session(p, { snap = true })
	stroke(e, { { 40, 50 } })
	check(
		#executed == 1 and #executed[1] == 1 and executed[1][1].x == 48 and executed[1][1].y == 64,
		"A click places one crate where a drop does"
	)
	e, executed = session(p, { snap = true })
	stroke(e, { { 40, 50 }, { 120, 50 } })
	local xs = {}
	for _, op in ipairs(executed[1] or {}) do
		check(op.kind == "createInstance" and op.y == 64, "Stroke stamps share one row")
		table.insert(xs, op.x)
	end
	check(
		#executed == 1 and table.concat(xs, " ") == "48 80 112",
		"A drag stamps adjacent crates two cells apart in one transaction"
	)
	placed = Commands.apply(p, { executed[1][1] }, { allocate = allocate })
	e, executed = session(placed, { snap = true })
	stroke(e, { { 40, 50 } })
	check(#executed == 0, "A click over an existing copy of the same art places nothing")
	e, executed = session(placed, { snap = true })
	stroke(e, { { 40, 50 }, { 120, 50 } })
	check(
		#executed == 1 and #executed[1] == 2 and executed[1][1].x == 80 and executed[1][2].x == 112,
		"A stroke never overlaps an existing copy and keeps the free slots"
	)
	e, executed = session(p, { snap = false })
	stroke(e, { { 40, 50 }, { 52, 50 }, { 80, 50 } })
	check(
		#executed == 1 and #executed[1] == 2 and executed[1][2].x - executed[1][1].x == 32,
		"Without Snap, stamps wait until they no longer overlap"
	)
	-- The preview shows the art where the click would put it, at half opacity, without changing the map.
	local before = U.encode(p)
	local art = { kind = "slice", slice = "crate" }
	local ghostDoc, ids = Tools.ghost(p.maps.room, art, { { x = 48, y = 64 } }, "folder/world")
	check(U.encode(p) == before, "Building the preview leaves the map unchanged")
	local preview
	for _, candidate in ipairs(Draw.build(p.library, ghostDoc, 0, { editor = true })) do
		if ids[candidate.id] then
			preview = candidate
		end
	end
	placed = Commands.apply(p, {
		{ kind = "createInstance", mapId = "room", id = "committed", name = "Crate", art = art, x = 48, y = 64 },
	})
	check(
		preview and U.equal(preview.bounds, drawn(placed, "committed").bounds),
		"The preview's drawn bounds equal the committed instance's"
	)
	check(
		ghostDoc.map.tree["object/placement-preview-1"].order == placed.maps.room.map.tree["object/committed"].order,
		"The preview takes the tree order the new instance will take"
	)
	local function fake(class)
		return {
			ClassName = class,
			AbsoluteSize = Vector2.new(512, 512),
			IsLoaded = true,
			Destroy = function() end,
		}
	end
	local Renderer = helpers.loadIsolated(package.Runtime.Renderer, { Instance = { new = fake } })
	local renderer = Renderer.new(fake("Frame"))
	local both = Tools.ghost(placed.maps.room, art, { { x = 112, y = 64 } }, "folder/world")
	renderer:draw(placed.library, both, { x = 0, y = 0, scale = 1 }, 0, { editor = true, ghost = ids })
	check(
		renderer.items["object:placement-preview-1"].ImageTransparency == 0.5
			and renderer.items["object:committed"].ImageTransparency == 0,
		"The renderer draws only the preview at half opacity"
	)
	e = session(p, { snap = true })
	e.pointer = function()
		return Vector2.new(40, 50)
	end
	local ghost = e:placementGhost(p, p.maps.room)
	local record = ghost and ghost.doc.tileObjects["placement-preview-1"]
	check(record and U.equal({ T.anchor(record, 16) }, { 48, 64 }), "Hovering previews the click position")
	check(e:placementGhost(p, p.maps.room) == ghost, "An unchanged hover reuses its preview")
	e.pointer = function()
		return Vector2.new(-5, 50)
	end
	check(e:placementGhost(p, p.maps.room) == nil, "No preview while the pointer is off the canvas")
	e = session(placed, { snap = true })
	e.pointer = function()
		return Vector2.new(40, 50)
	end
	check(e:placementGhost(placed, placed.maps.room) == nil, "No preview where a click would place nothing")
	e.c.tool = "move"
	check(e:placementGhost(p, p.maps.room) == nil, "No preview unless art is chosen for placing")
	-- Move with Snap aligns the moved art once the pointer travels; a click moves nothing.
	local offGrid = Commands.apply(p, {
		{ kind = "createInstance", mapId = "room", id = "loose", name = "Crate", art = art, x = 53, y = 73 },
	})
	e = session(offGrid, { snap = true })
	e.drawList = Draw.build(offGrid.library, offGrid.maps.room, 0, { editor = true })
	local origin = e:moveOrigin(offGrid.maps.room, { "object/loose" })
	check(
		U.equal(origin.bounds, drawn(offGrid, "loose").bounds) and origin.anchor.x == 53,
		"Move remembers the drawn bounds and anchor it starts from"
	)
	local d = {
		kind = "move",
		x = 0,
		y = 0,
		currentX = 20.5,
		currentY = 26.625,
		start = Vector2.new(0, 0),
		last = Vector2.new(20.5, 26.625),
		doc = offGrid.maps.room,
		origin = origin,
	}
	local _, _, dx, dy = e:gesture(d)
	local b = origin.bounds
	check(onGrid({ b[1] + dx, b[2] + dy, b[3] + dx, b[4] + dy }), "A snapped Move puts an off-grid crate on the grid")
	d.currentX, d.currentY, d.last = 1, 1, Vector2.new(1, 1)
	_, _, dx, dy = e:gesture(d)
	check(dx == 0 and dy == 0, "A click does not pull an off-grid crate onto the grid")
	e.c.snap = false
	d.currentX, d.currentY, d.last = 20.5, 26.625, Vector2.new(20.5, 26.625)
	_, _, dx, dy = e:gesture(d)
	check(dx == 20.5 and dy == 26.625, "Without Snap, Move follows the pointer")
	-- New copies go into one placement folder, and each copy stays its own instance.
	local function kinds(operations)
		local out = {}
		for _, op in ipairs(operations or {}) do
			table.insert(out, op.kind)
		end
		return table.concat(out, " ")
	end
	e, executed = session(bare, { snap = true })
	e:dropBrush(40, 50)
	local firstOps = executed[1] or {}
	local objects = "folder/" .. tostring(firstOps[1] and firstOps[1].id)
	check(
		#executed == 1
			and kinds(firstOps) == "addFolder setNode createInstance"
			and firstOps[1].id:match("^fld%-")
			and firstOps[1].name == "Objects"
			and firstOps[1].parent == "folder/world"
			and firstOps[2].key == objects
			and firstOps[2].patch.collapsed == true
			and firstOps[3].parent == objects,
		"The first placement creates a collapsed Objects folder in World, in the same transaction"
	)
	check(e.placementFolders.room == objects, "The new folder becomes the active placement folder")
	local withObjects = Commands.apply(bare, firstOps, { allocate = allocate })
	local created = withObjects.maps.room.map.tree[objects]
	check(
		created.parent == "folder/world"
			and created.collapsed == true
			and created.together == nil
			and withObjects.maps.room.map.tree["object/obj-" .. serial].parent == objects,
		"The crate lands in an ordinary folder, so it keeps sorting by its own base"
	)
	e, executed = session(bare, { snap = true })
	stroke(e, { { 40, 50 }, { 120, 50 } })
	local row = executed[1] or {}
	check(
		kinds(row) == "addFolder setNode createInstance createInstance createInstance"
			and row[3].parent == "folder/" .. row[1].id
			and row[4].parent == row[3].parent
			and row[5].parent == row[3].parent,
		"A drag row creates one folder and lands entirely in it"
	)
	e, executed = session(withObjects, { snap = true })
	e:dropBrush(200, 50)
	check(
		kinds(executed[1]) == "createInstance" and executed[1][1].parent == objects,
		"A new session, such as Set Dress, reuses Objects instead of adding a second folder"
	)
	-- A new session finds the folder by its contents, never by its name.
	local renamed = Commands.apply(withObjects, {
		{ kind = "setNode", mapId = "room", key = objects, patch = { name = "Crates" } },
	})
	e, executed = session(renamed, { snap = true })
	e.pointer = function()
		return Vector2.new(-5, -5)
	end
	e:updateStatus()
	local hint = e.status.Text
	e:dropBrush(200, 50)
	check(
		kinds(executed[1]) == "createInstance"
			and executed[1][1].parent == objects
			and e.placementFolders.room == objects
			and hint:find("place independent copies in Crates", 1, true),
		"After a rename, a new session places into the renamed folder, names it first and keeps it active"
	)
	local decoy = Commands.apply(renamed, {
		{ kind = "addFolder", mapId = "room", id = "decoy", name = "Objects", parent = "folder/world" },
		{ kind = "addFolder", mapId = "room", id = "wall", name = "Wall", parent = "folder/world" },
		{ kind = "setNode", mapId = "room", key = "folder/wall", patch = { together = {} } },
		{
			kind = "createInstance",
			mapId = "room",
			id = "brick",
			name = "Brick",
			art = { kind = "slice", slice = "crate" },
			x = 112,
			y = 160,
			parent = "folder/wall",
		},
	})
	local index = Tree.index(decoy.maps.room)
	local top = index.children[index.world]
	e, executed = session(decoy, { snap = true })
	e:dropBrush(200, 50)
	check(
		top[#top] == "folder/wall"
			and top[#top - 1] == "folder/decoy"
			and kinds(executed[1]) == "createInstance"
			and executed[1][1].parent == objects,
		"An empty folder named Objects and a Together folder above the crates receive nothing"
	)
	local crate = "object/" .. next(withObjects.maps.room.tileObjects)
	local grouped = Commands.apply(renamed, {
		{ kind = "groupNodes", mapId = "room", id = "stack", keys = { crate } },
	})
	e, executed = session(grouped, { snap = true })
	e:dropBrush(200, 50)
	check(
		grouped.maps.room.map.tree[crate].parent == "folder/stack"
			and kinds(executed[1]) == "createInstance"
			and executed[1][1].parent == objects,
		"After Group moves every crate into a subfolder, the folder still receives placements"
	)
	local rich = Commands.apply(bare, {
		{ kind = "addFolder", mapId = "room", id = "houses", name = "Houses", parent = "folder/world" },
		{ kind = "addFolder", mapId = "room", id = "roofs", name = "Roofs" },
		{
			kind = "createInstance",
			mapId = "room",
			id = "door",
			name = "Door",
			art = art,
			x = 240,
			y = 64,
			parent = "folder/houses",
		},
		{
			kind = "createInstance",
			mapId = "room",
			id = "knob",
			name = "Knob",
			art = art,
			x = 240,
			y = 128,
			parent = "object/door",
		},
		{ kind = "createInstance", mapId = "room", id = "loose", name = "Loose", art = art, x = 112, y = 64 },
	})
	e = session(rich, { snap = true })
	local function chosen(key)
		e.c.selection = { nodes = { key } }
		e:followSelection()
		return e.placementFolders.room
	end
	check(chosen("folder/houses") == "folder/houses", "Selecting a folder makes it the placement folder")
	e.placementFolders.room = nil
	check(
		chosen("object/knob") == "folder/houses",
		"Selecting an instance inside a folder, even a follower, picks that folder"
	)
	check(
		chosen("folder/world") == "folder/houses"
			and chosen("object/loose") == "folder/houses"
			and chosen("layer/ground") == "folder/houses",
		"Selecting World, an instance directly in World or a tile layer keeps the active folder"
	)
	e, executed = session(rich, { snap = true })
	e.placementFolders.room = "folder/houses"
	e:dropBrush(170, 50)
	stroke(e, { { 40, 180 }, { 120, 180 } })
	local targets = {}
	for _, operations in ipairs(executed) do
		for _, op in ipairs(operations) do
			targets[op.kind .. " " .. tostring(op.parent)] = true
		end
	end
	check(
		#executed == 2 and #executed[2] == 3 and U.equal(U.keys(targets), { "createInstance folder/houses" }),
		"A drop and a drag row both land in the active folder"
	)
	e.pointer = function()
		return Vector2.new(170, 230)
	end
	local inFolder = e:placementGhost(rich, rich.maps.room)
	local previewNode = inFolder and inFolder.doc.map.tree["object/placement-preview-1"]
	check(
		previewNode
			and previewNode.parent == "folder/houses"
			and previewNode.order == Tree.nextOrder(rich.maps.room, "folder/houses"),
		"The preview shows the copy where the placement will put it in the tree"
	)
	-- Without Houses, World holds no folder of instances, so the next placement creates Objects.
	local removed = Commands.apply(rich, {
		{ kind = "removeNodes", mapId = "room", keys = { "folder/houses" }, children = "cascade" },
	})
	e = session(removed, { snap = true })
	e.pointer = function()
		return Vector2.new(170, 50)
	end
	local beforeFolder = e:placementGhost(removed, removed.maps.room)
	e, executed = session(removed, { snap = true })
	e:dropBrush(170, 50)
	local committed = Commands.apply(removed, executed[1], { allocate = allocate })
	local function position(list, id)
		for i, item in ipairs(list) do
			if item.id == id then
				return i
			end
		end
		return nil
	end
	check(
		beforeFolder
			and kinds(executed[1]) == "addFolder setNode createInstance"
			and position(
					Draw.build(removed.library, beforeFolder.doc, 0, { editor = true }),
					"object:placement-preview-1"
				)
				== position(
					Draw.build(committed.library, committed.maps.room, 0, { editor = true }),
					"object:obj-" .. serial
				),
		"Before Objects exists, the preview draws in the order the placed copy will"
	)
	check(
		committed.maps.room.map.tree["object/loose"].parent == "folder/world",
		"Existing instances stay where they are"
	)
	e, executed = session(rich, { snap = true })
	e.c.selection = { nodes = { "folder/roofs" } }
	e:followSelection()
	e:dropBrush(170, 50)
	local roofed = Commands.apply(rich, executed[1], { allocate = allocate })
	check(
		kinds(executed[1]) == "createInstance"
			and executed[1][1].parent == "folder/roofs"
			and Tree.index(roofed.maps.room).band["object/obj-" .. serial] == 2,
		"A selected Foreground folder receives the copy, which then draws over players"
	)
	local side = U.copy(removed)
	side.maps.room.map.view = "side"
	e, executed = session(side, { snap = true })
	e.c.selection = { nodes = { "folder/roofs" } }
	e:followSelection()
	check(
		e.placementFolders.room == nil,
		"On a side-view map a folder outside World cannot become the placement folder"
	)
	e.placementFolders.room = "folder/roofs"
	e:dropBrush(170, 50)
	local sided = Commands.apply(side, executed[1], { allocate = allocate })
	check(
		kinds(executed[1]) == "addFolder setNode createInstance"
			and Tree.index(sided.maps.room).band["object/obj-" .. serial] == 1,
		"A side-view placement skips a folder outside World and creates Objects inside World"
	)
	e, executed = session(removed, { snap = true })
	e.placementFolders.room = "folder/houses"
	e:dropBrush(170, 50)
	check(
		kinds(executed[1]) == "addFolder setNode createInstance",
		"Once the active folder is deleted, the next placement creates Objects"
	)
	for _, case in ipairs({
		{ key = "folder/houses", patch = { locked = true }, active = "folder/houses", message = "Houses is locked" },
		{ key = "folder/houses", patch = { visible = false }, active = "folder/houses", message = "Houses is hidden" },
		{ key = "folder/world", patch = { locked = true }, message = "World is locked" },
	}) do
		local blocked =
			Commands.apply(rich, { { kind = "setNode", mapId = "room", key = case.key, patch = case.patch } })
		e, executed = session(blocked, { snap = true })
		e.placementFolders.room = case.active
		e.pointer = function()
			return Vector2.new(170, 50)
		end
		local ok, problem = pcall(e.dropBrush, e, 170, 50)
		e:updateStatus()
		check(
			not ok
				and tostring(problem):find(case.message, 1, true)
				and #executed == 0
				and e:placementGhost(blocked, blocked.maps.room) == nil
				and e.status.Text:find(case.message, 1, true),
			case.message .. ": nothing is placed, no preview shows and the status bar says why"
		)
	end
	e = session(withObjects, { snap = true })
	e.pointer = function()
		return Vector2.new(-5, -5)
	end
	e:updateStatus()
	local named = e.status.Text
	e = session(bare, { snap = true })
	e.pointer = function()
		return Vector2.new(-5, -5)
	end
	e:updateStatus()
	check(
		named:find("place independent copies in Objects", 1, true)
			and e.status.Text:find("in a new Objects folder", 1, true),
		"The status bar names the folder that the next click fills"
	)
	local two = U.copy(rich)
	two.maps.hall = M.newMap("hall", "Hall", "top", 16, 16, 16)
	two = Commands.apply(two, {
		{ kind = "addFolder", mapId = "hall", id = "houses", name = "Hall houses", parent = "folder/world" },
	})
	e, executed = session(two, { snap = true })
	e.c.selection = { nodes = { "folder/houses" } }
	e:followSelection()
	e.c.doc = function()
		return two.maps.hall
	end
	e:dropBrush(170, 50)
	check(
		e.placementFolders.room == "folder/houses"
			and executed[1][1].mapId == "hall"
			and kinds(executed[1]) == "addFolder setNode createInstance",
		"A folder chosen on one map is never used on another, even one with the same folder ID"
	)
	local entries = Codec.pack(bare)
	local adapter = Transactions.memory(entries)
	local tx = Transactions.new(adapter, { decode = helpers.decode })
	local plan = tx:prepare(firstOps, "Place Crate")
	tx:commit(plan.id, plan.digest)
	check(
		tx:read().maps.room.map.tree[objects] ~= nil and #adapter.undoStack == 1,
		"The folder and the first crate commit as one history step"
	)
	adapter:undo()
	tx:invalidate()
	check(U.equal(adapter.entries, entries), "One Undo removes the new Objects folder together with the first crate")
	local dress = Dress.new(bare, "dress", 1)
	local live = dress:apply(bare, firstOps, 1, "dress", 1)
	check(
		live.maps.room.map.tree[objects] ~= nil and U.count(live.maps.room.tileObjects) == 1,
		"Set Dress places the folder and the first crate as one gesture"
	)
	live = dress:undo(live, 1, "dress", 2)
	check(
		live.maps.room.map.tree[objects] == nil and next(live.maps.room.tileObjects) == nil,
		"One Set Dress Undo removes the folder together with the first crate"
	)
	return n
end
return Tests
