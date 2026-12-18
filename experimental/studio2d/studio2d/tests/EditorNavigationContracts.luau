local Tests = {}
function Tests.run(package, helpers)
	local n = 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	local draws = { { nodeKey = "object/selected", bounds = { 100, 200, 300, 300 } } }
	local Editor = helpers.loadIsolated(package.Plugin.Editor, {
		workspace = {
			GetServerTimeNow = function()
				return 0
			end,
		},
		require = function(module)
			if module == package.Shared.DrawList then
				return {
					build = function()
						return draws
					end,
					pick = function()
						error("Do not repick a selected object")
					end,
				}
			end
			return require(module)
		end,
	})
	local doc = {
		map = {
			cellSize = 16,
			tree = {
				["folder/world"] = { kind = "folder", id = "world", world = true, order = 1 },
				["object/selected"] = { kind = "object", id = "selected", parent = "folder/world", order = 1 },
			},
		},
		tileObjects = { selected = {} },
	}
	local selection = { nodes = { "object/selected" } }
	local e = setmetatable({
		c = {
			selection = selection,
			project = { library = {} },
			doc = function()
				return doc
			end,
		},
		widget = { Enabled = true },
		canvas = { AbsoluteSize = Vector2.new(1000, 600) },
		camera = { x = 9999, y = 9999, scale = 1 },
		keys = {},
		drawList = {},
		syncCamera = function() end,
		draw = function() end,
		pointer = function()
			error("An existing selection does not depend on the pointer")
		end,
	}, Editor)
	e:focusSelection()
	check(e.c.selection == selection, "F keeps the canonical selection instead of picking under the pointer")
	check(e.camera.scale == 2.5, "F fits selected art inside half the viewport, including offscreen art")
	check(e.camera.x == 0 and e.camera.y == 130, "F centres the selected art")
	e.c.selection = { nodes = { "folder/world" } }
	e:focusSelection()
	check(e.camera.scale == 2.5, "F frames the artwork inside a selected folder")
	e.c.selection = { nodes = {}, cells = { ground = { ["2:3"] = true, ["3:3"] = true } } }
	e:focusSelection()
	check(e.camera.scale == 15.625, "F frames a cell selection using its grid bounds")
	check(type(Editor.stepPan) == "function", "The editor has held-key viewport panning")
	e.camera = { x = 0, y = 0, scale = 2 }
	e.keys = { W = true, D = true }
	e:stepPan(0.05)
	local x, y = e.camera.x, e.camera.y
	check(x > 0 and y == -x, "WASD pans diagonally with even axes")
	check(math.abs(math.sqrt(x * x + y * y) * 2 - 30) < 1e-6, "Pan speed is screen-space and diagonals normalize")
	for _, flag in ipairs({ "walk", "drag", "modal", "popup" }) do
		e[flag] = true
		e:stepPan(0.05)
		check(e.camera.x == x and e.camera.y == y, "Panning pauses during " .. flag)
		e[flag] = nil
	end
	e.typing = { Parent = {} }
	e:stepPan(0.05)
	check(e.camera.x == x, "Typing WASD into a field never moves the viewport")
	e.typing = nil
	e.keys.LeftSuper = true
	e:stepPan(0.05)
	check(e.camera.x == x, "Command shortcuts do not also pan the viewport")
	e.keys = { A = true, D = true }
	e:stepPan(0.05)
	check(e.camera.x == x, "Opposite pan keys cancel")
	return n
end
return Tests
