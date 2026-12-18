--# selene: allow(shadowing)
-- Properties, Collision mode and edit scope, through stand-ins for the GUI. These checks do not
-- prove layout, input, legibility or Undo history in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local S, P = package.Shared, package.Plugin
	local M = require(S.Model)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function make(class)
		local fields = { ClassName = class, children = {} }
		local value
		function fields:GetChildren()
			local children = {}
			for _, child in ipairs(self.children) do
				if child.Parent == value then
					table.insert(children, child)
				end
			end
			return children
		end
		function fields:Destroy()
			self.Parent = nil
		end
		value = setmetatable({}, {
			__index = fields,
			__newindex = function(_, key, item)
				fields[key] = item
				if key == "Parent" and item then
					table.insert(item.children, value)
				end
			end,
		})
		return value
	end
	-- Drawn marks are parented to the recorded buttons, so Icons shares the GUI double.
	local icons = helpers.loadIsolated(P.Icons, { Instance = { new = make } })
	local editor = helpers.loadIsolated(P.Editor, {
		Instance = { new = make },
		require = function(module)
			if module == package.Runtime.Renderer then
				return {}
			elseif module == P.Icons then
				return icons
			end
			return require(module)
		end,
	})
	-- A two-cell crate with an explicit base, placed three times on one map and once on another.
	local p = M.project()
	p.library.pages.sheet =
		{ name = "Synthetic", width = 64, height = 32, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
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
		hit = { { shape = "rect", offset = { x = 16, y = 28 }, size = { w = 32, h = 8 } } },
	}
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.maps.hall = M.newMap("hall", "Hall", "top", 16, 16, 16)
	p.startMapId = "room"
	local Commands = require(S.Commands)
	local art = { kind = "slice", slice = "crate" }
	p = Commands.apply(p, {
		{ kind = "createInstance", mapId = "room", id = "a", name = "Crate A", art = art, x = 48, y = 64 },
		{ kind = "createInstance", mapId = "room", id = "b", name = "Crate B", art = art, x = 112, y = 64 },
		{ kind = "createInstance", mapId = "room", id = "c", name = "Crate C", art = art, x = 176, y = 64 },
		{ kind = "createInstance", mapId = "hall", id = "d", name = "Crate D", art = art, x = 48, y = 64 },
	})
	-- An editor double whose Properties rows and buttons are recorded instead of drawn.
	local function session(project, options)
		options = options or {}
		local executed, rows, buttons = {}, {}, {}
		local c = {
			project = project,
			selection = options.selection or { nodes = {} },
			mode = options.mode or "Edit",
			mapId = options.mapId or "room",
			tool = options.tool or "move",
			snap = true,
			selectionGeneration = 0,
			tab = "Objects",
		}
		function c:doc()
			return self.project.maps[self.mapId]
		end
		function c:imageFailures()
			return options.failures or {}
		end
		function c:execute(operations, label)
			table.insert(executed, { operations = operations, label = label })
			return { report = { created = {} } }
		end
		function c:select(selection)
			self.selection = selection
		end
		function c:status() end
		local e = setmetatable({
			c = c,
			props = make("ScrollingFrame"),
			header = make("Frame"),
			placementFolders = {},
			collisionMode = "select",
			collisionShape = "rect",
			brushSize = 1,
			grid = true,
			refreshes = 0,
		}, editor)
		function e:refresh()
			self.refreshes += 1
		end
		function e:button(_, label, _, _, callback, active)
			table.insert(buttons, { label = label, callback = callback, active = active })
			return make("TextButton")
		end
		function e:rows()
			table.clear(rows)
			local recorder = { y = 0 }
			local function add(kind, label, row)
				row = row or {}
				row.kind, row.label = kind, label
				table.insert(rows, row)
			end
			function recorder:label(text)
				local row = {}
				add("label", text, row)
				return row
			end
			function recorder:heading(text)
				add("heading", text)
			end
			function recorder:field(name, value, callback)
				add("field", name, { value = value, callback = callback })
			end
			function recorder:numeric(name, value, callback)
				add("field", name, { value = value, callback = callback })
			end
			function recorder:choice(name, value, values, callback)
				add("choice", name, { value = value, values = values, callback = callback })
			end
			function recorder:button(name, callback, active, icon)
				add("button", name, { callback = callback, active = active, icon = icon })
			end
			function recorder:toggle(name, value, callback)
				add("toggle", name, { value = value, callback = callback })
			end
			function recorder:value(name, caption, callback, action, icon)
				add("value", name, { caption = caption, callback = callback, action = action, icon = icon })
			end
			return recorder
		end
		return e, rows, executed, buttons
	end
	local function find(list, label, kind)
		for i, row in ipairs(list) do
			if row.label == label and (kind == nil or row.kind == kind) then
				return row, i
			end
		end
		return nil
	end

	-- The options bar's Collision switch is the Collision tool's mode, not a view of its own.
	local e, _, _, buttons = session(p)
	e:options()
	local switch = find(buttons, "Collision")
	check(switch and not switch.active, "The options bar shows a Collision switch, off while another tool is active")
	switch.callback()
	check(
		e.c.tool == "collision" and e.showCollision == nil and e.refreshes == 1,
		"Turning Collision on chooses the Collision tool, so shapes can be selected, moved and drawn"
	)
	table.clear(buttons)
	e:options()
	switch = find(buttons, "Collision")
	check(
		switch.active and find(buttons, "Select shape"),
		"While Collision is on, the switch shows on and the bar offers Select shape, Draw Block and Draw Open"
	)
	switch.callback()
	check(e.c.tool == "move" and e.showCollision == nil, "Turning Collision off returns to Move and hides collision")

	-- A placed copy's Properties in task order, with rare facts behind More.
	local rows, executed
	e, rows, executed = session(p, { selection = { nodes = { "object/a" } } })
	e:properties()
	local function at(label, kind)
		local _, i = find(rows, label, kind)
		return i
	end
	local nameAt, transformAt, collisionAt, gameplayAt, hookupAt =
		at("Name", "field"),
		at("Transform", "heading"),
		at("Collision", "heading"),
		at("Gameplay", "heading"),
		at("Code hookup…", "button")
	check(
		nameAt
			and transformAt
			and collisionAt
			and gameplayAt
			and hookupAt
			and nameAt < transformAt
			and transformAt < collisionAt
			and collisionAt < gameplayAt
			and gameplayAt < hookupAt,
		"A copy's Properties run Name, then Transform, Collision and Gameplay"
	)
	local between = {}
	for i = nameAt + 1, transformAt - 1 do
		table.insert(between, rows[i].label)
	end
	check(
		table.concat(between, ", ") == "Artwork, Replace artwork…",
		"Only the Artwork line and Replace artwork… sit between Name and Transform"
	)
	local inline = true
	for _, label in ipairs({ "X (pixels)", "Y (pixels)", "Rotation", "Scale", "Depth offset" }) do
		local row, i = find(rows, label)
		inline = inline and row ~= nil and row.kind == "field" and i > transformAt and i < collisionAt
	end
	check(inline, "Position, turn, scale and depth are inline fields under Transform")
	check(
		not find(rows, "Select collision (C)")
			and not find(rows, "Edit collision override…")
			and not find(rows, "Lock movement")
			and not find(rows, "Hidden at game start"),
		"Rare facts and the old collision buttons are not in the first view"
	)
	local codeAt, moreAt = at("Code mode", "toggle"), at("More", "button")
	check(
		codeAt and moreAt and hookupAt < codeAt and codeAt < moreAt and moreAt == #rows and rows[moreAt].icon == "right",
		"Code mode closes Gameplay, and the closed More group is last"
	)
	local artwork = find(rows, "Artwork", "value")
	check(artwork and artwork.caption == "Crate ›", "The Artwork line names the copy's Library definition")
	rows[moreAt].callback()
	check(
		(find(rows, "More", "button") or {}).icon == "down"
			and find(rows, "Lock movement", "toggle")
			and find(rows, "Hidden at game start", "toggle")
			and find(rows, "Collision details…", "button"),
		"More opens Lock movement, Hidden at game start and Collision details…"
	)
	artwork.callback()
	check(
		e.c.selection.library and e.c.selection.library.kind == "slice" and e.c.selection.library.id == "crate",
		"Artwork selects the definition in Properties"
	)
	e, rows, executed = session(p, { selection = { nodes = { "object/a" } } })
	e:properties()
	local line = find(rows, "Collision", "value")
	check(
		line and line.caption == "Library" and line.icon == "down" and line.action and line.action[1] == "Edit",
		"The Collision line shows where collision comes from, with Edit"
	)
	function e:choose(_, _, _, callback)
		callback("off")
	end
	line.callback()
	local wrote = executed[#executed] and executed[#executed].operations[1]
	check(
		wrote and wrote.kind == "setInstance" and wrote.id == "a" and wrote.patch.collision.mode == "off",
		"Choosing Off writes this copy's override only"
	)
	line.action[2]()
	check(
		e.c.tool == "collision"
			and e.c.selection.collision
			and e.c.selection.collision.objectId == "a"
			and e.c.selection.collision.index == 1,
		"Edit turns on Collision mode with the copy's first shape selected"
	)

	-- An edit from a copy stays on that copy; Apply to all copies moves it to the definition.
	local U = require(S.Util)
	local T = require(S.Transform)
	local Library = require(S.Library)
	local Codec = require(S.Codec)
	local Transactions = require(S.Transactions)
	local Tools = require(P.CanvasTools)
	local Scope = require(P.InstanceCollision)
	local circle = { { shape = "circle", offset = { x = 0, y = -4 }, radius = 4 } }
	local q = Commands.apply(p, {
		{ kind = "setInstance", mapId = "room", id = "c", patch = { collision = { mode = "on", shapes = circle } } },
	})
	-- Each copy's shapes relative to its own anchor, and whether it blocks.
	local function relative(project, mapId, id)
		local object = project.maps[mapId].tileObjects[id]
		local hit = Library.collision(project.library, object, "top")
		local ax, ay = T.anchor(object, 16)
		local out = {}
		for _, g in ipairs(hit.shapes or {}) do
			local s = T.shape(g, object, 16, hit.pivot)
			table.insert(
				out,
				string.format("%s %.3f %.3f %.3f %.3f", s.shape, s.x - ax, s.y - ay, s.w or s.r, s.h or s.r)
			)
		end
		return (if hit.enabled then "blocks " else "open ") .. table.concat(out, "; ")
	end
	e, rows = session(q, { selection = { nodes = {}, collision = { objectId = "b", index = 1 } } })
	e:properties()
	check(
		find(rows, "Collision · Crate B", "heading")
			and find(
				rows,
				"Edits change this copy only. Apply to all copies then changes every copy that follows the Library.",
				"label"
			)
			and find(
				rows,
				"This copy follows the Library. 4 copies on 2 maps: 3 follow the Library, 1 has its own.",
				"label"
			)
			and not find(rows, "Apply to all copies"),
		"A following copy's shape says that edits stay on this copy and counts the copies on every map"
	)
	local target = Tools.target(q, q.maps.room, { nodes = {}, collision = { objectId = "a", index = 1 } }, true)
	local edge
	for _, handle in ipairs(Tools.handles(target, 1)) do
		if handle.axisX == 1 and handle.axisY == 0 then
			edge = handle
		end
	end
	local resize = Tools.change(target, edge, edge.x + 8, edge.y, false)
	check(resize.kind == "setInstance" and resize.id == "a", "A canvas resize writes the copy's own override")
	local resized = Commands.apply(q, { resize })
	check(
		relative(resized, "room", "a") ~= relative(resized, "room", "b")
			and relative(resized, "room", "b") == relative(q, "room", "b"),
		"The resize changes only that copy"
	)
	e, rows, executed = session(resized, { selection = { nodes = {}, collision = { objectId = "a", index = 1 } } })
	e:properties()
	local apply = find(rows, "Apply to all copies", "button")
	check(
		apply
			and find(rows, "Use Library collision", "button")
			and find(
				rows,
				"This copy has its own collision. 4 copies on 2 maps: 2 follow the Library, 2 have their own.",
				"label"
			),
		"A copy with its own collision offers Apply to all copies and Use Library collision"
	)
	apply.callback()
	local applied = executed[#executed].operations
	check(
		#applied == 2
			and applied[1].kind == "setLibraryFacts"
			and applied[1].ownerKind == "slice"
			and applied[1].id == "crate"
			and #applied[1].edits == 1
			and applied[1].edits[1].path[1] == "hit"
			and applied[1].edits[1].ownership == "studio"
			and applied[2].kind == "setInstance"
			and applied[2].id == "a"
			and applied[2].clear[1] == "collision",
		"Apply writes the definition's shapes with Studio ownership and clears the copy's override"
	)
	local everywhere = Commands.apply(resized, applied)
	check(
		everywhere.maps.room.tileObjects.a.collision == nil
			and relative(everywhere, "room", "a") == relative(resized, "room", "a"),
		"The applied copy follows the definition again and draws and blocks as before"
	)
	check(
		relative(everywhere, "room", "b") == relative(resized, "room", "a")
			and relative(everywhere, "hall", "d") == relative(resized, "room", "a"),
		"Every following copy changes, on this map and on another"
	)
	check(relative(everywhere, "room", "c") == relative(resized, "room", "c"), "A copy with its own collision keeps it")
	local entries = Codec.pack(resized)
	local adapter = Transactions.memory(entries)
	local tx = Transactions.new(adapter, { decode = helpers.decode })
	local plan = tx:prepare(applied, "Apply collision to all copies")
	tx:commit(plan.id, plan.digest)
	check(
		#adapter.undoStack == 1 and tx:read().maps.room.tileObjects.a.collision == nil,
		"Apply commits the definition and the copy as one history step"
	)
	adapter:undo()
	tx:invalidate()
	check(U.equal(adapter.entries, entries), "One Undo returns the definition and the copy")
	local off = Commands.apply(q, {
		{ kind = "setInstance", mapId = "room", id = "b", patch = { collision = { mode = "off" } } },
	})
	local offOps = Scope.applyToAll(off, off.maps.room, off.maps.room.tileObjects.b)
	local allOff = Commands.apply(off, offOps)
	check(
		offOps[1].edits[1].path[1] == "collision"
			and offOps[1].edits[1].value.value == "none"
			and relative(allOff, "room", "a"):sub(1, 5) == "open "
			and relative(allOff, "hall", "d"):sub(1, 5) == "open "
			and relative(allOff, "room", "c"):sub(1, 7) == "blocks ",
		"Applying Off sets the definition's kind to none; a copy with its own collision still blocks"
	)
	e, rows, executed = session(resized, { selection = { nodes = {}, collision = { objectId = "a", index = 1 } } })
	e:properties()
	find(rows, "Use Library collision", "button").callback()
	check(
		U.equal(
			executed[#executed].operations,
			{ Scope.useLibrary(resized.maps.room, resized.maps.room.tileObjects.a) }
		) and executed[#executed].operations[1].clear[1] == "collision",
		"Use Library collision clears only the copy's override"
	)
	check(
		e.c.selection.collision == nil and e.c.selection.nodes[1] == "object/a",
		"After Use Library collision the copy stays selected, since its own shapes are gone"
	)
	local doorway = U.copy(resized)
	doorway.maps.room.tileObjects.a.states.default.collision = { mode = "off" }
	e, rows = session(doorway, { selection = { nodes = { "object/a" } } })
	e:properties()
	check(
		not Scope.canApply(doorway.maps.room.tileObjects.a)
			and not find(rows, "Apply to all copies")
			and find(rows, "Use state collision", "button"),
		"When the state sets collision, Apply is not offered, because the state decides that copy"
	)
	-- Apply clears an override that covers every state, so every state must show this definition and set none.
	local door = U.copy(resized)
	door.library.slices.lid = U.copy(door.library.slices.crate)
	door.library.slices.lid.name = "Lid"
	door.maps.room.tileObjects.a.states.open = { art = { kind = "slice", slice = "lid" } }
	e, rows = session(door, { selection = { nodes = { "object/a" } } })
	e:properties()
	check(
		not Scope.canApply(door.maps.room.tileObjects.a)
			and not find(rows, "Apply to all copies")
			and find(
				rows,
				"Apply to all copies needs every state of this copy to show this artwork and set no collision.",
				"label"
			)
			and find(rows, "Use Library collision", "button"),
		"A copy whose other state shows other art is not offered Apply, and Properties says why"
	)
	local guarded = U.copy(resized)
	guarded.maps.room.tileObjects.a.states.open =
		{ art = { kind = "slice", slice = "crate" }, collision = { mode = "off" } }
	check(
		not Scope.canApply(guarded.maps.room.tileObjects.a),
		"A copy whose other state sets collision is not offered Apply"
	)
	local twin = U.copy(resized)
	twin.maps.room.tileObjects.a.states.open = { art = { kind = "slice", slice = "crate" } }
	check(
		Scope.canApply(twin.maps.room.tileObjects.a),
		"A copy whose states all show this definition and set none can Apply"
	)
	e, rows, executed = session(q, { selection = { nodes = {}, collision = { objectId = "b", index = 1 } } })
	e:properties()
	check(not find(rows, "Add shape"), "The stopgap Add shape button is gone (D228)")
	find(rows, "Draw on this copy", "button").callback()
	check(
		e.c.tool == "collision"
			and e.collisionMode == "shape"
			and e.c.selection.collision.objectId == "b"
			and #executed == 0,
		"Draw on this copy turns on drawing for the selected copy and writes nothing yet"
	)
	e, rows = session(resized, { selection = { nodes = { "object/a" } }, mode = "Play" })
	e:properties()
	check(
		not find(rows, "Apply to all copies")
			and find(rows, "Apply to all copies after Stop.", "label")
			and find(rows, "Use Library collision", "button"),
		"During Play the copy keeps its own edits; Apply waits until after Stop"
	)
	-- In Set Dress the client holds only its live map, so the count covers that map and says so.
	local live = U.copy(resized)
	live.maps.hall = nil
	e, rows = session(live, { selection = { nodes = { "object/a" } }, mode = "Play" })
	e:properties()
	check(
		find(
			rows,
			"This copy has its own collision. 3 copies on this map (Set Dress sees only this map): 1 follows the Library, 2 have their own.",
			"label"
		),
		"During Play the count says that it covers only the live map"
	)

	-- Paint this pattern changes tools through the editor's one tool change, which makes a pending
	-- Library choice stale.
	local patterned = require(S.Util).copy(q)
	patterned.library.sources.path =
		{ name = "Path", width = 1, length = 1, cells = { ["0:0"] = { definitionId = "sheet.0.0" } } }
	e, rows = session(patterned, { selection = { nodes = {}, library = { kind = "source", id = "path" } } })
	e.c.tab = "Terrain"
	e.librarySelectionGeneration = 4
	e:properties()
	find(rows, "Paint this pattern", "button").callback()
	check(
		e.c.tool == "paint" and e.brush.id == "path" and e.librarySelectionGeneration == 5,
		"Paint this pattern chooses Paint through the shared tool change, so a pending Library choice is stale"
	)

	-- Clicking a Library item keeps the brush and shows its definition, with its copies.
	local Browser = require(P.LibraryView)
	e, rows, executed = session(q)
	check(
		Browser.select(e, { kind = "slice", id = "crate" })
			and e.brush.kind == "slice"
			and e.brush.id == "crate"
			and e.c.tool == "place"
			and e.c.selection.library.id == "crate",
		"Clicking a Library item keeps it as the brush and selects its definition"
	)
	e:properties()
	check(
		rows[1].kind == "heading"
			and rows[1].label == "Crate"
			and find(rows, "Library slice · 4 copies on 2 maps", "label"),
		"The definition's name is the heading, with its kind and how many placed copies use it"
	)
	local kindAt, collisionHead = at("Kind", "choice"), at("Collision", "heading")
	local collisionChoice, shapes = find(rows, "Collision", "choice"), find(rows, "Shapes", "value")
	check(
		kindAt
			and collisionHead
			and kindAt < collisionHead
			and collisionChoice.values[1].label == "Default (solid)"
			and shapes.caption == "1 shape ›"
			and find(rows, "3 follow the Library, 1 has its own.", "label"),
		"Its Collision group shows the kind, the shapes and how many copies follow them"
	)
	check(
		at("Placement", "heading")
			and find(rows, "Pivot X", "field")
			and find(rows, "Sort origin X", "field")
			and at("Animation", "heading")
			and find(rows, "Tags and properties…", "button")
			and not find(rows, "Artwork actions…")
			and rows[#rows].label == "More"
			and rows[#rows].icon == "right",
		"Placement, Animation and Tags follow, and Artwork actions… waits behind More"
	)
	collisionChoice.callback("none")
	local definitionEdit = executed[#executed].operations[1]
	check(
		definitionEdit.kind == "setLibraryFacts"
			and definitionEdit.ownerKind == "slice"
			and definitionEdit.id == "crate"
			and definitionEdit.edits[1].path[1] == "collision"
			and definitionEdit.edits[1].value.value == "none"
			and definitionEdit.edits[1].ownership == "studio",
		"An edit on the definition writes it with setLibraryFacts"
	)
	local opened
	function e:shapeDialog(owner)
		opened = owner
	end
	shapes.callback()
	check(opened and opened.kind == "slice" and opened.id == "crate", "Shapes opens the definition's shape editor")
	-- The Library column's former commands live in the Properties of the art they act on.
	local seeded = {}
	function e:characterDialog(...)
		table.insert(seeded, { "character", ... })
	end
	check(
		find(rows, "Organize artwork…", "button")
			and find(rows, "Edit cuts…", "button")
			and find(rows, "Select page", "button")
			and find(rows, "New character…", "button")
			and not find(rows, "New terrain set…", "button"),
		"A slice's Properties holds Organize artwork…, Edit cuts…, Select page and New character…"
	)
	find(rows, "New character…", "button").callback()
	check(
		seeded[1] and seeded[1][1] == "character" and seeded[1][2] == nil and seeded[1][3] == "crate",
		"New character… starts a new character whose first frame is this slice"
	)
	local tiled = require(S.Util).copy(q)
	tiled.library.tiles["sheet.1.1"] = { page = "sheet", col = 1, row = 1, name = "Floor" }
	e, rows = session(tiled, { selection = { nodes = {}, library = { kind = "tile", id = "sheet.1.1" } } })
	function e:terrainDialog(...)
		table.insert(seeded, { "terrain", ... })
	end
	e:properties()
	check(
		find(rows, "Organize artwork…", "button")
			and find(rows, "Edit cuts…", "button")
			and not find(rows, "New character…", "button"),
		"A tile's Properties holds Organize artwork… and Edit cuts…"
	)
	find(rows, "New terrain set…", "button").callback()
	check(
		seeded[2] and seeded[2][1] == "terrain" and seeded[2][2] == nil and seeded[2][3] == "sheet.1.1",
		"New terrain set… starts a new set seeded with this tile"
	)
	local sheetFailed = "Synthetic: the sheet's image did not load."
	e, rows = session(tiled, {
		selection = { nodes = {}, library = { kind = "tile", id = "sheet.1.1" } },
		failures = { { pageId = "sheet", message = sheetFailed } },
	})
	local bound
	function e:pageDialog(id)
		bound = id
	end
	e.options = function() end
	e:properties()
	check(find(rows, sheetFailed, "label"), "A tile cut from a page whose image did not load names the failure")
	find(rows, "Select page", "button").callback()
	e:properties()
	check(
		e.c.selection.library.kind == "page"
			and e.c.selection.library.id == "sheet"
			and find(rows, "Create a slice…", "button")
			and find(rows, "Create tiles from grid…", "button"),
		"Select page on a tile reaches the page's Create a slice… and Create tiles from grid…"
	)
	find(rows, "Binding and grid…", "button").callback()
	check(bound == "sheet", "From a tile, Select page reaches the page's Binding and grid… to rebind it")
	local failed = "Synthetic: image rbxassetid://0 did not load."
	e, rows = session(tiled, {
		selection = { nodes = {}, library = { kind = "page", id = "sheet" } },
		failures = { { pageId = "sheet", message = failed } },
	})
	e:properties()
	check(
		find(rows, "Edit cuts…", "button") and find(rows, failed, "label"),
		"A page's Properties holds Edit cuts… and names an image that did not load"
	)
	e, rows = session(q, { selection = { nodes = { "object/a" } } })
	e:properties()
	check(
		find(rows, "Organize artwork…", "button"),
		"A placed copy's Properties organizes its source art without opening the Library"
	)
	e, rows = session(q, { selection = { nodes = { "object/a", "object/b" } } })
	e:properties()
	check(
		find(rows, "Organize artwork…", "button"),
		"Several placed copies organize their source art from Properties, as the old Groups menu did"
	)
	e, rows = session(q, { selection = { nodes = { "object/a" } }, mode = "Play" })
	e:properties()
	check(not find(rows, "Organize artwork…", "button"), "Set Dress offers no Library organizing")
	e, rows = session(q, { selection = { nodes = {}, library = { kind = "slice", id = "crate" } }, mode = "Play" })
	e:properties()
	check(
		rows[1].label == "Crate"
			and find(rows, "Library definitions are shared by every map. Edit them after Stop.", "label")
			and not find(rows, "Collision", "choice"),
		"During Play the definition is shown read-only"
	)
	-- Properties shows "collision needs review" and where to set shapes, for a copy and for its definition.
	local unknown = U.copy(p)
	unknown.library.slices.box = U.copy(unknown.library.slices.crate)
	unknown.library.slices.box.name = "Box"
	unknown.library.slices.box.hit = nil
	unknown = Commands.apply(unknown, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "x",
			name = "Box X",
			art = { kind = "slice", slice = "box" },
			x = 240,
			y = 64,
		},
	})
	local guessed = "Collision needs review: its shape is a guess from its bounds. Set its shapes in "
	local reviewed, reviewRows = session(unknown, { selection = { nodes = { "object/x" } } })
	reviewed:properties()
	check(
		find(reviewRows, guessed .. "“Collision details…”, under More.", "label"),
		"A copy whose shapes are a guess says so in Properties and names Collision details…"
	)
	reviewed, reviewRows = session(unknown, { selection = { nodes = {}, library = { kind = "slice", id = "box" } } })
	reviewed:properties()
	check(
		find(reviewRows, guessed .. "“Shapes”.", "label"),
		"A definition whose shapes are a guess says so in Properties and names Shapes"
	)
	reviewed, reviewRows = session(unknown, { selection = { nodes = { "object/a" } } })
	reviewed:properties()
	check(
		not find(reviewRows, guessed .. "“Collision details…”, under More.", "label"),
		"A copy whose definition has set shapes shows no review label"
	)
	return n
end
return Tests
