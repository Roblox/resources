--# selene: allow(shadowing)
-- Drawing collision shapes, through a stand-in for the GUI. These checks do not prove pointer
-- input, handles or drawing in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local S, P = package.Shared, package.Plugin
	local U = require(S.Util)
	local M = require(S.Model)
	local T = require(S.Transform)
	local Library = require(S.Library)
	local Commands = require(S.Commands)
	local Draw = require(S.DrawList)
	local Codec = require(S.Codec)
	local Transactions = require(S.Transactions)
	local Tools = require(P.CanvasTools)
	local Scope = require(P.InstanceCollision)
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
	local editor = helpers.loadIsolated(P.Editor, {
		Instance = { new = make },
		require = function(module)
			if module == package.Runtime.Renderer then
				return {}
			end
			return require(module)
		end,
	})
	local function slice(name, x, extra)
		local record = {
			name = name,
			kind = "prop",
			pixels = {
				kind = "crop",
				page = "sheet",
				rect = { x = x, y = 0, w = 32, h = 32 },
				size = { w = 32, h = 32 },
				trim = { x = 0, y = 0 },
			},
		}
		for key, value in pairs(extra or {}) do
			record[key] = value
		end
		return record
	end
	local base = { shape = "rect", offset = { x = 16, y = 28 }, size = { w = 32, h = 8 } }
	local p = M.project()
	p.library.pages.sheet = { name = "Synthetic", width = 128, height = 32, image = "rbxassetid://0" }
	p.library.slices.crate = slice("Crate", 0, { hit = { U.copy(base) } })
	p.library.slices.rug = slice("Rug", 32, { kind = "decor" })
	local four = {}
	for i = 1, 4 do
		table.insert(four, { shape = "rect", offset = { x = i * 6, y = 28 }, size = { w = 4, h = 4 } })
	end
	p.library.slices.fence = slice("Fence", 64, { hit = four })
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.startMapId = "room"
	local crate, rug, fence =
		{ kind = "slice", slice = "crate" }, { kind = "slice", slice = "rug" }, { kind = "slice", slice = "fence" }
	local circle = { { shape = "circle", offset = { x = 0, y = -4 }, radius = 4 } }
	p = Commands.apply(p, {
		{ kind = "createInstance", mapId = "room", id = "a", name = "Crate A", art = crate, x = 48, y = 64 },
		{ kind = "createInstance", mapId = "room", id = "b", name = "Crate B", art = crate, x = 112, y = 64 },
		{ kind = "createInstance", mapId = "room", id = "c", name = "Crate C", art = crate, x = 176, y = 64 },
		{ kind = "setInstance", mapId = "room", id = "c", patch = { collision = { mode = "on", shapes = circle } } },
		{ kind = "createInstance", mapId = "room", id = "d", name = "Crate D", art = crate, x = 176, y = 176 },
		{ kind = "setObjectTransform", mapId = "room", id = "d", x = 176, y = 176, rotation = 90, scale = 2 },
		{ kind = "createInstance", mapId = "room", id = "r", name = "Rug", art = rug, x = 48, y = 200 },
		{ kind = "createInstance", mapId = "room", id = "f", name = "Fence", art = fence, x = 48, y = 136 },
	})
	local function connection()
		local c = { Connected = true }
		function c:Disconnect()
			self.Connected = false
		end
		return c
	end
	local function press()
		local listeners = {}
		local input = {
			UserInputType = Enum.UserInputType.MouseButton1,
			UserInputState = Enum.UserInputState.Begin,
			Changed = {},
		}
		function input.Changed:Connect(callback)
			local c = connection()
			listeners[c] = callback
			return c
		end
		function input.release()
			input.UserInputState = Enum.UserInputState.End
			for c, callback in pairs(listeners) do
				if c.Connected then
					callback()
				end
			end
		end
		return input
	end
	-- An editor double in Collision mode that records commits, status messages and option buttons.
	local function session(project, options)
		options = options or {}
		local executed, messages, buttons = {}, {}, {}
		local pointer = Vector2.zero
		local c = {
			project = project,
			selection = options.selection or { nodes = {} },
			mode = options.mode or "Edit",
			mapId = "room",
			tool = "collision",
			snap = options.snap == true,
		}
		function c:doc()
			return self.project.maps[self.mapId]
		end
		function c:imageFailures()
			return {}
		end
		function c:execute(operations, label)
			table.insert(executed, { operations = operations, label = label })
			return { report = { created = {} } }
		end
		function c:select(selection)
			self.selection = selection
		end
		function c:status(message)
			table.insert(messages, message)
		end
		local e = setmetatable({
			c = c,
			camera = { x = 0, y = 0, scale = 1 },
			canvas = { AbsoluteSize = Vector2.new(512, 512) },
			header = make("Frame"),
			props = make("ScrollingFrame"),
			status = {},
			keys = {},
			brushSize = 1,
			placementFolders = {},
			collisionMode = options.collisionMode or "shape",
			collisionShape = "rect",
			sideKind = "solid",
			gizmoHandles = {},
			drawList = Draw.build(project.library, project.maps[options.mapId or "room"], 0, { editor = true }),
		}, editor)
		function e:pointer()
			return pointer
		end
		function e:draw() end
		function e:refresh() end
		function e:run(callback)
			self:attempt(callback)
		end
		function e:button(_, label, _, _, callback, active)
			table.insert(buttons, { label = label, callback = callback, active = active })
			return make("TextButton")
		end
		function e:markedButton(_, label, _, _, _, callback)
			table.insert(buttons, { label = label, callback = callback })
			return make("TextButton")
		end
		-- A press at one world point, a drag to another, and the release.
		local function drag(from, to)
			local input = press()
			pointer = Vector2.new(from[1], from[2])
			e:begin(pointer, input)
			local started = e.drag and e.drag.kind
			pointer = Vector2.new(to[1], to[2])
			e:gestureFrame()
			input.release()
			return started
		end
		return e, executed, messages, buttons, drag
	end
	local function find(list, label)
		for _, item in ipairs(list) do
			if item.label == label then
				return item
			end
		end
		return nil
	end
	-- Each resolved shape of a placed copy in world pixels, relative to the copy's anchor.
	local function shapes(project, id)
		local object = project.maps.room.tileObjects[id]
		local hit = Library.collision(project.library, object, "top")
		local ax, ay = T.anchor(object, 16)
		local out = {}
		for _, g in ipairs(hit.shapes or {}) do
			local s = T.shape(g, object, 16, hit.pivot)
			local turn = (s.rotation or 0) % 180
			table.insert(
				out,
				string.format(
					"%s %.3f %.3f %.3f %.3f %s",
					s.shape,
					s.x - ax,
					s.y - ay,
					s.w or s.r,
					s.h or s.r,
					if math.min(turn, 180 - turn) < 1e-6 then "level" else "turned"
				)
			)
		end
		return out, hit.enabled
	end
	-- The world rectangle a drag from one point to another draws, relative to a copy's anchor.
	local function expected(project, id, from, to)
		local s = Tools.dragShape("rect", from[1], from[2], to[1], to[2])
		local ax, ay = T.anchor(project.maps.room.tileObjects[id], 16)
		return string.format("rect %.3f %.3f %.3f %.3f level", s.x - ax, s.y - ay, s.w, s.h)
	end

	-- The options bar: four modes, and the fourth names its target from the selection.
	local e, executed, messages, buttons, drag = session(p, { collisionMode = "select" })
	local function modes()
		table.clear(buttons)
		e:options()
		local chooser = find(buttons, "Select shape")
			or find(buttons, "Draw on this copy")
			or find(buttons, "Draw on all copies")
			or find(buttons, "Draw on a copy")
		local listed
		function e:choose(_, values)
			listed = {}
			for _, item in ipairs(values) do
				table.insert(listed, item.label)
			end
		end
		chooser.callback()
		return table.concat(listed, ", "), chooser.label
	end
	check(
		(modes()) == "Select shape, Draw Block, Draw Open, Draw on a copy",
		"The Collision tool offers Select shape, Draw Block, Draw Open and drawing on a selected copy"
	)
	e.c.selection = { nodes = { "object/a" } }
	e.collisionMode = "shape"
	local listed, shown = modes()
	check(
		listed:find("Draw on this copy", 1, true) and shown == "Draw on this copy",
		"With a placed copy selected the fourth mode is Draw on this copy, and the bar shows it"
	)
	e.c.selection = { nodes = {}, library = { kind = "slice", id = "crate" } }
	listed, shown = modes()
	check(
		listed:find("Draw on all copies", 1, true) and shown == "Draw on all copies",
		"With a Library item selected the fourth mode is Draw on all copies"
	)
	e.c.mode = "Play"
	check(
		(modes()):find("Draw on a copy", 1, true),
		"During Play a Library item is not a draw target, because definitions change after Stop"
	)

	-- Draw on this copy: the shape joins the copy as its own collision, and is selected.
	e, executed, messages, _, drag = session(p, { selection = { nodes = { "object/a" } } })
	local before = shapes(p, "a")
	check(drag({ 36, 40 }, { 52, 50 }) == "drawShape", "A press over the selected copy starts a shape drag")
	local drawn = executed[1] and executed[1].operations[1]
	check(
		#executed == 1
			and drawn.kind == "setInstance"
			and drawn.id == "a"
			and drawn.patch.collision.mode == "on"
			and #drawn.patch.collision.shapes == 2,
		"The release writes the copy's own collision: its current shape and the new one"
	)
	local after = Commands.apply(p, { drawn })
	local aShapes = shapes(after, "a")
	check(
		aShapes[1] == before[1] and aShapes[2] == expected(after, "a", { 36, 40 }, { 52, 50 }),
		"The copy keeps its base, and the new shape sits where the drag drew it"
	)
	check(
		U.equal(shapes(after, "b"), shapes(p, "b")) and Scope.source(after.maps.room.tileObjects.a).instance,
		"Only that copy changes; it now has its own collision, so Properties offers Apply to all copies (D219)"
	)
	check(
		e.c.selection.collision and e.c.selection.collision.objectId == "a" and e.c.selection.collision.index == 2,
		"The new shape is selected"
	)
	e = session(after, { selection = { nodes = {}, collision = { objectId = "a", index = 2 } } })
	executed = {}
	function e.c:execute(operations)
		table.insert(executed, operations)
		return { report = { created = {} } }
	end
	e:delete()
	check(
		executed[1] and executed[1][1].kind == "setInstance" and #executed[1][1].patch.collision.shapes == 1,
		"Delete removes the drawn shape again"
	)

	-- Snap puts a drawn shape's edges on grid lines, and a circle keeps its centre and radius.
	e, executed, _, _, drag = session(p, { selection = { nodes = { "object/a" } }, snap = true })
	drag({ 36, 40 }, { 60, 60 })
	local snapped = Commands.apply(p, { executed[1].operations[1] })
	local grid = snapped.maps.room.tileObjects.a
	local hitShapes = Library.collision(snapped.library, grid, "top")
	local edge = T.shape(hitShapes.shapes[2], grid, 16, hitShapes.pivot)
	check(
		(edge.x - edge.w / 2) % 16 == 0
			and (edge.x + edge.w / 2) % 16 == 0
			and (edge.y - edge.h / 2) % 16 == 0
			and (edge.y + edge.h / 2) % 16 == 0,
		"With Snap on, the drawn shape's edges sit on grid lines"
	)
	e, executed, _, _, drag = session(p, { selection = { nodes = { "object/d" } } })
	e.collisionShape = "circle"
	drag({ 186, 156 }, { 206, 172 })
	local rounded = Commands.apply(p, { executed[1].operations[1] })
	local want = Tools.dragShape("circle", 186, 156, 206, 172)
	local dx, dy = T.anchor(rounded.maps.room.tileObjects.d, 16)
	check(
		shapes(rounded, "d")[2]
			== string.format("circle %.3f %.3f %.3f %.3f level", want.x - dx, want.y - dy, want.r, want.r),
		"A drawn circle on a turned, scaled copy keeps its centre and radius"
	)

	-- The press decides nothing by where it starts: off the copy it is refused; Draw Block always makes a collider.
	e, executed, messages, _, drag = session(p, { selection = { nodes = { "object/a" } } })
	check(
		drag({ 120, 120 }, { 140, 140 }) == nil
			and #executed == 0
			and messages[#messages] == "Start the drag over Crate A",
		"A press for this copy that starts off the copy draws nothing and says why"
	)
	e, executed, messages, _, drag = session(p, { selection = { nodes = { "object/a" } }, collisionMode = "block" })
	drag({ 36, 40 }, { 52, 50 })
	check(
		#executed == 1
			and executed[1].operations[1].kind == "setCollider"
			and executed[1].operations[1].record.kind == "block",
		"Draw Block over a selected copy still makes a Block map collider, never a copy shape"
	)

	-- Draw modes ignore handles, so a press on one draws.
	local target = Tools.target(p, p.maps.room, { nodes = {}, collision = { objectId = "a", index = 1 } }, true)
	local handles = Tools.handles(target, 1)
	local corner = handles[1]
	for _, mode in ipairs({ "select", "shape" }) do
		e = session(p, { selection = { nodes = {}, collision = { objectId = "a", index = 1 } }, collisionMode = mode })
		e.gizmo, e.gizmoHandles = target, handles
		e:begin(Vector2.new(corner.x, corner.y), press())
		check(
			e.drag and e.drag.kind == (if mode == "select" then "gizmo" else "drawShape"),
			if mode == "select"
				then "Select shape resizes from a handle"
				else "Draw on this copy draws from the same spot instead of resizing"
		)
	end

	-- Draw on all copies: the shape joins the definition, and every copy that follows it gets it.
	e, executed, messages, _, drag =
		session(p, { selection = { nodes = {}, library = { kind = "slice", id = "crate" } } })
	check(drag({ 100, 40 }, { 116, 50 }) == "drawShape", "A press over any placed copy of the definition starts a drag")
	local definitionEdit = executed[1] and executed[1].operations[1]
	check(
		definitionEdit
			and definitionEdit.kind == "setLibraryFacts"
			and definitionEdit.ownerKind == "slice"
			and definitionEdit.id == "crate"
			and #definitionEdit.edits == 1
			and definitionEdit.edits[1].path[1] == "hit"
			and definitionEdit.edits[1].ownership == "studio"
			and #definitionEdit.edits[1].value.value == 2,
		"The release writes the definition's shapes with Studio ownership: its base and the new one"
	)
	local everyCopy = Commands.apply(p, { definitionEdit })
	local new = expected(everyCopy, "b", { 100, 40 }, { 116, 50 })
	check(
		shapes(everyCopy, "b")[2] == new and shapes(everyCopy, "a")[2] == new,
		"The copy drawn over and every other following copy get the new shape at the same spot"
	)
	check(U.equal(shapes(everyCopy, "c"), shapes(p, "c")), "A copy with its own collision keeps it")
	local entries = Codec.pack(p)
	local adapter = Transactions.memory(entries)
	local tx = Transactions.new(adapter, { decode = helpers.decode })
	local plan = tx:prepare({ definitionEdit }, "Draw collision shape on all copies")
	tx:commit(plan.id, plan.digest)
	adapter:undo()
	tx:invalidate()
	check(#adapter.undoStack == 0 and U.equal(adapter.entries, entries), "One Undo removes the shape from every copy")
	e, executed, messages, _, drag =
		session(p, { selection = { nodes = {}, library = { kind = "slice", id = "crate" } }, mode = "Play" })
	check(
		drag({ 100, 40 }, { 116, 50 }) == nil
			and #executed == 0
			and messages[#messages] == "Select one placed copy to draw a shape on it",
		"During Play a drag cannot draw on a definition"
	)
	check(
		Commands.dress.setCollider and Commands.dress.setInstance and not Commands.dress.setLibraryFacts,
		"Set Dress allows map colliders and copy shapes, not definition edits"
	)

	-- A turned and scaled copy converts the drawn shape exactly, for itself and for its definition.
	e, executed, _, _, drag = session(p, { selection = { nodes = { "object/d" } } })
	drag({ 186, 156 }, { 206, 176 })
	local turned = Commands.apply(p, { executed[1].operations[1] })
	check(
		shapes(turned, "d")[2] == expected(turned, "d", { 186, 156 }, { 206, 176 }),
		"On a turned, scaled copy the new shape lands where the drag drew it"
	)
	e, executed, _, _, drag = session(p, { selection = { nodes = {}, library = { kind = "slice", id = "crate" } } })
	drag({ 186, 156 }, { 206, 176 })
	turned = Commands.apply(p, { executed[1].operations[1] })
	check(
		shapes(turned, "d")[2] == expected(turned, "d", { 186, 156 }, { 206, 176 }),
		"Drawing on the definition over a turned, scaled copy puts the shape where the drag drew it on that copy"
	)

	-- A definition that blocks nothing becomes solid when a shape is drawn on it.
	e, executed, _, _, drag = session(p, { selection = { nodes = {}, library = { kind = "slice", id = "rug" } } })
	drag({ 36, 176 }, { 60, 192 })
	local rugEdit = executed[1] and executed[1].operations[1]
	local _, blocks = shapes(Commands.apply(p, { rugEdit }), "r")
	check(
		rugEdit and #rugEdit.edits == 2 and rugEdit.edits[2].path[1] == "collision" and blocks,
		"A decor definition with no collision becomes solid, so the drawn shape blocks"
	)

	-- The four-shape limit and locks refuse the press before anything is drawn.
	e, executed, messages, _, drag =
		session(p, { selection = { nodes = {}, library = { kind = "slice", id = "fence" } } })
	check(
		drag({ 40, 112 }, { 50, 120 }) == nil
			and #executed == 0
			and messages[#messages]:find("four collision shapes", 1, true),
		"A definition with four shapes refuses another"
	)
	local full = Commands.apply(p, {
		{
			kind = "setInstance",
			mapId = "room",
			id = "b",
			patch = { collision = { mode = "on", shapes = U.copy(four) } },
		},
	})
	e, executed, messages, _, drag = session(full, { selection = { nodes = { "object/b" } } })
	check(
		drag({ 100, 40 }, { 116, 50 }) == nil
			and #executed == 0
			and messages[#messages]:find("four collision shapes", 1, true),
		"A copy with four shapes refuses another"
	)
	local locked =
		Commands.apply(p, { { kind = "setNode", mapId = "room", key = "object/a", patch = { locked = true } } })
	e, executed, messages, _, drag = session(locked, { selection = { nodes = { "object/a" } } })
	check(
		drag({ 36, 40 }, { 52, 50 }) == nil and #executed == 0 and messages[#messages]:find("is locked", 1, true),
		"A locked copy refuses a drawn shape"
	)

	-- A drag for a definition draws only over a copy that follows it, and a guessed shape refuses the press.
	e, executed, messages, _, drag =
		session(p, { selection = { nodes = {}, library = { kind = "slice", id = "crate" } } })
	check(
		drag({ 164, 40 }, { 180, 50 }) == nil
			and #executed == 0
			and messages[#messages] == "Crate C does not follow the Library; start the drag over a Crate that does",
		"A drag for a definition over a copy with its own collision draws nothing and says why"
	)
	local stated = U.copy(p)
	stated.maps.room.tileObjects.b.states.default.collision = { mode = "off" }
	e, executed, messages, _, drag =
		session(stated, { selection = { nodes = {}, library = { kind = "slice", id = "crate" } } })
	check(
		drag({ 100, 40 }, { 116, 50 }) == nil
			and #executed == 0
			and messages[#messages] == "Crate B does not follow the Library; start the drag over a Crate that does",
		"A drag for a definition over a copy whose state sets collision draws nothing and says why"
	)
	local unknown = U.copy(p)
	unknown.library.slices.box = slice("Box", 96)
	local guessed = Commands.apply(unknown, {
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
	check(
		Library.collision(guessed.library, guessed.maps.room.tileObjects.x, "top").needsReview,
		"A prop whose pixels are unknown has collision that needs review (D170)"
	)
	local review = "collision needs review. Its shape is a guess from its bounds, so a drawn shape would save the guess"
	e, executed, messages, _, drag = session(guessed, { selection = { nodes = { "object/x" } } })
	check(
		drag({ 228, 40 }, { 244, 50 }) == nil
			and #executed == 0
			and messages[#messages]
				== "This copy's " .. review .. ". Set its shapes in “Collision details…”, under More",
		"A copy whose shapes need review refuses a drawn shape, says why and names Collision details… (D236)"
	)
	e, executed, messages, _, drag =
		session(guessed, { selection = { nodes = {}, library = { kind = "slice", id = "box" } } })
	check(
		drag({ 228, 40 }, { 244, 50 }) == nil
			and #executed == 0
			and messages[#messages] == "Box's " .. review .. ". Set its shapes in “Shapes”",
		"A definition whose shapes need review refuses a drawn shape, says why and names Shapes (D236)"
	)

	-- A side-view map has no shapes: the Collision tool paints cell kinds whatever the mode.
	local side = U.copy(p)
	side.maps.room.map.view = "side"
	e = session(side, { selection = { nodes = { "object/a" } } })
	e:begin(Vector2.new(40, 40), press())
	check(e.drag and e.drag.kind == "sideCollision", "On a side-view map a press paints cell collision, not a shape")

	-- Properties: the Library item's Draw on all copies, and Edit returning to Select shape.
	e = session(p, { selection = { nodes = {}, library = { kind = "slice", id = "crate" } }, collisionMode = "select" })
	e.c.tool = "move"
	local rows = {}
	function e:rows()
		local recorder = {}
		local function add(label, callback)
			table.insert(rows, { label = label, callback = callback })
		end
		function recorder:label(text)
			add(text)
			return {}
		end
		function recorder:heading(text)
			add(text)
		end
		function recorder:field(name)
			add(name)
		end
		function recorder:numeric(name)
			add(name)
		end
		function recorder:choice(name)
			add(name)
		end
		function recorder:button(name, callback)
			add(name, callback)
		end
		function recorder:toggle(name)
			add(name)
		end
		function recorder:value(name, _, callback)
			add(name, callback)
		end
		return recorder
	end
	e:properties()
	local drawAll = find(rows, "Draw on all copies")
	check(drawAll and drawAll.callback, "The Library item's Collision group offers Draw on all copies")
	drawAll.callback()
	check(
		e.c.tool == "collision" and e.collisionMode == "shape" and e.c.selection.library.id == "crate",
		"The Library item's Draw on all copies turns on drawing for its definition"
	)
	e:editCollision(p.maps.room.tileObjects.a)
	check(e.collisionMode == "select", "Edit on a copy's Collision line returns to Select shape, where handles work")
	return n
end
return Tests
