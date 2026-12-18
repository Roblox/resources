local Tests = {}
function Tests.run(package, helpers)
	local now = 0
	local Editor = helpers.loadIsolated(package.Plugin.Editor, {
		os = {
			clock = function()
				return now
			end,
		},
		workspace = {
			GetServerTimeNow = function()
				return now
			end,
		},
	})
	local n, draws = 0, 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	check(type(Editor.drawFrame) == "function", "Editor has an input-aware idle frame scheduler")
	local point = Vector2.zero
	local e = setmetatable({
		canvas = { AbsoluteSize = Vector2.new(640, 480) },
		camera = { x = 0, y = 0, scale = 1 },
		pointer = function()
			return point
		end,
		draw = function()
			draws += 1
		end,
	}, Editor)
	e:drawFrame()
	e:drawFrame()
	check(draws == 1, "Unchanged static idle canvas is not redrawn every Heartbeat")
	point = Vector2.new(1, 0)
	e:drawFrame()
	check(draws == 2, "Pointer changes draw immediately")
	e.camera.x = 1
	e:drawFrame()
	check(draws == 3, "Camera changes draw immediately")
	e.canvas.AbsoluteSize = Vector2.new(800, 600)
	e:drawFrame()
	check(draws == 4, "Viewport resize draws immediately")
	now = 0.3
	e:drawFrame()
	check(draws == 5, "Idle image readiness and status still get a bounded poll")
	e.animated = true
	e:drawFrame()
	e:drawFrame()
	check(draws == 7, "Visible animation keeps drawing each frame")
	e.animated = false
	e.walk = true
	e:drawFrame()
	e:drawFrame()
	check(draws == 9, "Walk preview keeps drawing each frame")
	e.walk = false
	e.playCanvas = {}
	e:drawFrame()
	check(draws == 10, "Set Dress keeps drawing live state")
	e.playCanvas = nil
	e.c = { tool = "move", selection = { nodes = {} } }
	e.updateStatus = function() end
	e:drawFrame()
	local before = draws
	point = Vector2.new(100, 150)
	e:drawFrame()
	check(draws == before, "Moving the V pointer does not redraw unchanged map art")
	check(type(Editor.artChanged) == "function", "Selection-only refresh can reuse the existing artwork view")
	local library, doc = {}, {}
	check(e:artChanged(library, doc, 1), "First artwork view renders")
	check(not e:artChanged(library, doc, 1.01), "Unchanged art does not traverse the renderer again")
	e.c.selection = { nodes = { "object/prop" } }
	check(not e:artChanged(library, doc, 1.02), "Normal selection changes only overlays, not art")
	e.code = true
	check(e:artChanged(library, doc, 1.03), "Code opacity invalidates art")
	e.c.selection = { nodes = { "object/other" } }
	check(e:artChanged(library, doc, 1.04), "Code-mode selection still updates artwork opacity")
	e.camera.x += 1
	check(e:artChanged(library, doc, 1.05), "Camera changes redraw art")
	check(e:artChanged(library, doc, 1.4), "Image readiness retains its bounded poll")
	e.previewProject = {}
	check(e:artChanged(library, doc, 1.41), "Mutable gesture previews do not reuse stale artwork")
	-- Framing reads canonical, uncropped art, not the viewport's culled draw list.
	local M, Commands = require(package.Shared.Model), require(package.Shared.Commands)
	local function framingProject(width, height)
		local project = M.project()
		project.maps.room = M.newMap("room", "Room", "top", 32, 32, 16)
		project.startMapId = "room"
		project.library.pages.sheet = { name = "Sheet", width = 512, height = 512, image = "rbxassetid://0" }
		project.library.slices.lamp = {
			name = "Lamp",
			pivot = { x = 0, y = 0 },
			pixels = {
				kind = "crop",
				page = "sheet",
				rect = { x = 0, y = 0, w = width, h = height },
				size = { w = width, h = height },
				trim = { x = 0, y = 0 },
			},
		}
		return Commands.apply(project, {
			{
				kind = "createInstance",
				mapId = "room",
				id = "lamp",
				name = "Lamp",
				art = { kind = "slice", slice = "lamp" },
				x = 10,
				y = 20,
			},
		})
	end
	local frame = setmetatable({
		canvas = { AbsoluteSize = Vector2.new(1400, 1000) },
		camera = {},
		c = {
			project = framingProject(16, 48),
			selection = { nodes = { "object/lamp" } },
			doc = function(self)
				return self.project.maps.room
			end,
		},
		pointer = function()
			return Vector2.zero
		end,
		world = function()
			return -1000, -1000
		end,
		syncCamera = function() end,
		drawList = {},
	}, Editor)
	frame:focusSelection()
	check(
		math.abs(frame.camera.scale - 1000 * 0.5 / 48) < 0.001,
		"F frames a tall object within half the canvas instead of edge-to-edge"
	)
	check(
		math.abs((18 - frame.camera.x) * frame.camera.scale - 700) < 0.001
			and math.abs((44 - frame.camera.y) * frame.camera.scale - 500) < 0.001,
		"F centers its selection"
	)
	frame.c.project = framingProject(320, 16)
	frame:focusSelection()
	check(frame.camera.scale == 700 / 320, "F also leaves context around a wide object")
	return n
end
return Tests
