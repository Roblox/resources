-- The steps of a canvas gesture, through a stand-in for the editor that has no GUI. These checks
-- do not prove the order of input or the drawing in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local S, P = package.Shared, package.Plugin
	local U = require(S.Util)
	local M = require(S.Model)
	local Commands = require(S.Commands)
	local Tools = require(P.CanvasTools)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local editor = helpers.loadIsolated(P.Editor, {
		require = function(module)
			if module == package.Runtime.Renderer then
				return {}
			end
			return require(module)
		end,
	})
	local p = M.project()
	p.library.pages.sheet =
		{ name = "Synthetic", width = 32, height = 32, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet.0.0"] = { page = "sheet", col = 0, row = 0, name = "Grass" }
	p.library.tiles["sheet.1.0"] = { page = "sheet", col = 1, row = 0, name = "Stone" }
	local crop = {
		kind = "crop",
		page = "sheet",
		rect = { x = 0, y = 16, w = 16, h = 16 },
		size = { w = 16, h = 16 },
		trim = { x = 0, y = 0 },
	}
	-- A post whose pivot is its bottom-left corner, so one scale handle sits on the pivot.
	p.library.slices.post = { name = "Post", kind = "prop", pixels = crop, pivot = { x = 0, y = 16 } }
	p.library.slices.crate = { name = "Crate", kind = "prop", pixels = U.copy(crop) }
	p.maps.room = M.newMap("room", "Room", "top", 8, 8, 16)
	p.startMapId = "room"
	p = Commands.apply(p, {
		{
			kind = "paint",
			mapId = "room",
			layerId = "ground",
			cells = { { u = 0, v = 0, ref = { definitionId = "sheet.0.0" } } },
		},
		{
			kind = "createInstance",
			mapId = "room",
			id = "post",
			name = "Post",
			art = { kind = "slice", slice = "post" },
			x = 64,
			y = 64,
		},
	})
	local saved = U.encode(p)
	local function connection()
		local c = { Connected = true }
		function c:Disconnect()
			self.Connected = false
		end
		return c
	end
	local function press(kind)
		local listeners = {}
		local input = {
			UserInputType = kind or Enum.UserInputType.MouseButton1,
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
		function input.listening()
			for c in pairs(listeners) do
				if c.Connected then
					return true
				end
			end
			return false
		end
		return input
	end
	-- An editor double that records commits and status messages instead of drawing.
	local function session(options)
		options = options or {}
		local executed, messages = {}, {}
		local pointer = Vector2.new(0, 0)
		local c = { project = p, selection = { nodes = {} }, mode = "Edit", mapId = "room", tool = "move", snap = true }
		function c:doc()
			return self.project.maps[self.mapId]
		end
		function c:execute(operations)
			table.insert(executed, operations)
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
			status = {},
			keys = {},
			brushSize = 1,
			fillMode = options.fillMode,
			placementFolders = {},
			collisionMode = "select",
			collisionShape = "rect",
			gizmoHandles = {},
			drawList = {},
		}, editor)
		function e:pointer()
			return pointer
		end
		function e:draw() end
		function e:refresh() end
		function e:run(callback)
			self:attempt(callback)
		end
		local function move(x, y)
			pointer = Vector2.new(x, y)
		end
		return e, executed, messages, move
	end
	local function said(messages, text)
		local last = messages[#messages]
		return last ~= nil and last:find(text, 1, true) ~= nil
	end
	local function ended(e)
		return e.drag == nil and e.releaseConnection == nil and e.previewProject == nil
	end

	-- A scale handle on the pivot fails its frame step: the gesture ends, nothing is written, and the next press works.
	local e, executed, messages, move = session()
	local target = Tools.target(p, p.maps.room, { nodes = { "object/post" } }, false)
	e.gizmo = target
	e.gizmoHandles = Tools.handles(target, 1)
	local input = press()
	move(64, 64)
	e:begin(Vector2.new(64, 64), input)
	check(e.drag and e.drag.kind == "gizmo", "A press on the pivot corner starts a handle drag")
	move(56, 72)
	local frame = pcall(e.gestureFrame, e)
	check(
		frame and ended(e) and not input.listening(),
		"A failed frame step ends the gesture and releases its input listener"
	)
	check(
		said(messages, "This handle is at the pivot; use another corner") and #executed == 0 and U.encode(p) == saved,
		"The status bar says why, and nothing is written"
	)
	input.release()
	check(#executed == 0, "The release of an ended gesture does nothing")
	local pan = press(Enum.UserInputType.MouseButton3)
	e:begin(Vector2.new(100, 100), pan)
	check(e.drag and e.drag.kind == "pan", "The next press starts a new gesture")
	pan.release()
	check(ended(e), "That gesture ends on release")

	-- The same failure at the release ends the gesture instead of leaving it stuck.
	e, executed, messages, move = session()
	e.gizmo = target
	e.gizmoHandles = Tools.handles(target, 1)
	input = press()
	move(64, 64)
	e:begin(Vector2.new(64, 64), input)
	move(56, 72)
	local released = pcall(input.release)
	check(
		released and ended(e) and said(messages, "This handle is at the pivot") and #executed == 0,
		"A failed release step ends the gesture, says why and writes nothing"
	)
	pan = press(Enum.UserInputType.MouseButton3)
	e:begin(Vector2.new(100, 100), pan)
	check(e.drag and e.drag.kind == "pan", "After a failed release the next press starts a new gesture")

	-- A first step that runs at the press and fails leaves no gesture and no listener behind.
	e, executed, messages, move = session()
	e.c.tool = "paint"
	e.brush = { kind = "tile", id = "sheet.1.0" }
	function e:previewDrag()
		error("Injected preview failure")
	end
	input = press()
	move(20, 20)
	local pressed = pcall(e.begin, e, Vector2.new(20, 20), input)
	check(
		pressed and ended(e) and not input.listening() and said(messages, "Injected preview failure"),
		"A failed first step at the press ends the gesture and releases its listener"
	)

	-- Every canvas drag kind ends on a failed frame step and on a failed release step.
	local kinds = {
		pan = {},
		gizmo = {},
		place = { stamps = {}, taken = {} },
		sideCollision = { cells = {}, layerId = "ground" },
		newCollider = {},
		drawShape = {},
		collision = {},
		paint = { cells = {}, layerId = "ground" },
		erase = { cells = {}, layerId = "ground" },
		fill = { layerId = "ground" },
		select = {},
		cells = {},
		move = {},
	}
	for _, kind in ipairs(U.keys(kinds)) do
		for _, step in ipairs({ "frame", "release" }) do
			e, executed, messages, move = session()
			e.brush = if kind == "place" then { kind = "slice", id = "crate" } else { kind = "tile", id = "sheet.1.0" }
			e.c.tool = if kind == "place" then "place" else "move"
			function e:previewDrag()
				error("Injected " .. kind .. " failure")
			end
			local d = U.copy(kinds[kind])
			d.kind = kind
			d.start, d.last = Vector2.new(10, 10), Vector2.new(10, 10)
			d.x, d.y = 10, 10
			d.doc, d.project, d.keys = p.maps.room, p, {}
			local listener = connection()
			e.drag, e.releaseConnection, e.previewProject = d, listener, {}
			move(40, 40)
			local ok = pcall(if step == "frame" then e.gestureFrame else e.finish, e, false)
			check(
				ok
					and ended(e)
					and not listener.Connected
					and said(messages, "Injected " .. kind .. " failure")
					and #executed == 0,
				"A " .. kind .. " drag ends cleanly when its " .. step .. " step fails"
			)
		end
	end

	-- A layer drag whose frame step fails ends without dropping its layers.
	e, _, messages = session()
	local layerDrag = connection()
	e.widget = {
		GetRelativeMousePosition = function()
			return Vector2.new(50, 50)
		end,
	}
	e.root = { AbsolutePosition = Vector2.zero }
	e.layers = {
		AbsolutePosition = Vector2.zero,
		AbsoluteSize = Vector2.new(200, 400),
		CanvasPosition = Vector2.zero,
		AbsoluteCanvasSize = Vector2.new(200, 400),
	}
	-- The panel still shows a layer that the map no longer has.
	e.treeRows = { ["layer/removed"] = { AbsolutePosition = Vector2.new(0, 40), AbsoluteSize = Vector2.new(200, 24) } }
	e.treeDrag = { start = Vector2.zero, keys = { "layer/ground" }, doc = p.maps.room, connection = layerDrag }
	local layered = pcall(e.gestureFrame, e)
	check(
		layered and e.treeDrag == nil and not layerDrag.Connected and #messages == 1,
		"A layer drag whose frame step fails ends, releases its listener and says why"
	)

	-- A Fill click outside the map is a refusal: the gesture goes on, fills nothing and says why.
	for _, mode in ipairs({ "matching", "contiguous" }) do
		e, executed, messages, move = session({ fillMode = if mode == "matching" then "matching" else nil })
		e.c.tool = "fill"
		e.brush = { kind = "tile", id = "sheet.1.0" }
		input = press()
		move(-20, -20)
		e:begin(Vector2.new(-20, -20), input)
		move(-30, -24)
		local framed = pcall(e.gestureFrame, e)
		check(
			framed and e.drag ~= nil and #messages == 0 and e.drag.problem == nil,
			mode .. " Fill outside the map is not a failure while the button is held"
		)
		input.release()
		check(
			ended(e) and #executed == 0 and said(messages, "Click a cell inside the map to fill"),
			mode .. " Fill released outside the map fills nothing, and the status bar says why"
		)
		input = press()
		move(8, 8)
		e:begin(Vector2.new(8, 8), input)
		input.release()
		local filled = executed[1] and executed[1][1]
		check(
			filled and (filled.kind == "paint" or filled.kind == "fill") and filled.layerId == "ground",
			mode .. " Fill inside the map still fills"
		)
	end
	return n
end
return Tests
