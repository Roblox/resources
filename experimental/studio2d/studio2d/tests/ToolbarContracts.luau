-- The toolbar's tools through the real editor, Library and command code, with stand-ins for the
-- GUI and for input. These checks do not prove the toolbar in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local S, P = package.Shared, package.Plugin
	local U, M = require(S.Util), require(S.Model)
	local Commands, Draw, T = require(S.Commands), require(S.DrawList), require(S.Transform)
	local Browser = require(P.LibraryView)
	local n, failures = 0, {}
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function case(name, callback)
		local ok, problem = pcall(callback)
		if not ok then
			print("FAIL " .. name .. ": " .. tostring(problem))
			table.insert(failures, name .. ": " .. tostring(problem))
		end
	end
	local function signal()
		local listeners = {}
		return {
			Connect = function(_, fn)
				listeners[fn] = true
				return {
					Disconnect = function()
						listeners[fn] = nil
					end,
				}
			end,
			Fire = function()
				for fn in pairs(table.clone(listeners)) do
					fn()
				end
			end,
		}
	end
	local serial = 0
	local function allocate(prefix)
		serial += 1
		return prefix .. serial
	end
	local editor = helpers.loadIsolated(P.Editor, {
		require = function(module)
			if module == package.Runtime.Renderer then
				return {}
			end
			if module == P.Icons then
				return {
					draw = function()
						return {}
					end,
				}
			end
			return require(module)
		end,
		game = helpers.game({
			HttpService = {
				GenerateGUID = function()
					return allocate("test-")
				end,
			},
		}),
	})
	local p = M.project()
	p.library.pages.sheet =
		{ name = "Synthetic", width = 32, height = 32, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet.0.0"] = { page = "sheet", col = 0, row = 0 }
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
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "crate",
			name = "Crate",
			art = { kind = "slice", slice = "crate" },
			x = 48,
			y = 64,
		},
	})
	local function session(mode, tab)
		local executed, buttons = {}, {}
		local c = {
			project = U.copy(p),
			mapId = "room",
			mode = mode or "Edit",
			tab = tab or "Objects",
			tool = "move",
			selection = { nodes = {} },
			snap = false,
			selectionGeneration = 0,
		}
		function c:doc()
			return self.project.maps.room
		end
		function c:select(selection)
			self.selection = selection
			self.selectionGeneration += 1
		end
		function c:execute(operations)
			local result, report = Commands.apply(self.project, operations, { allocate = allocate })
			self.project = result
			table.insert(executed, operations)
			return { report = report }
		end
		function c:status(message)
			self.message = message
		end
		local e = setmetatable({
			c = c,
			keys = {},
			camera = { x = 0, y = 0, scale = 1 },
			canvas = { AbsoluteSize = Vector2.new(512, 512) },
			widget = { SetAttribute = function() end },
			status = {},
			placementFolders = {},
			revealed = {},
			collisionMode = "select",
			brushSize = 1,
			tools = {
				GetChildren = function()
					return {}
				end,
			},
		}, editor)
		function e:button(_, _, _, _, callback, active)
			local b = { callback = callback, active = active }
			table.insert(buttons, b)
			return b
		end
		function e:tooltip(button, caption)
			button.caption = caption
		end
		function e:options() end
		function e:refresh()
			table.clear(buttons)
			self:toolPanel()
		end
		function e:run(callback)
			callback()
		end
		function e:draw() end
		function e:pointer()
			return self.point or Vector2.new(48, 50)
		end
		e.drawList = Draw.build(c.project.library, c:doc(), 0, { editor = true })
		e:refresh()
		return e, executed, buttons
	end
	local function button(buttons, name)
		for _, b in ipairs(buttons) do
			if b.caption:match("^" .. name .. "[ (]") or b.caption == name then
				return b
			end
		end
		return nil
	end
	local function press(e, alt, x, y)
		local input = {
			UserInputType = Enum.UserInputType.MouseButton1,
			UserInputState = Enum.UserInputState.Begin,
			Changed = signal(),
		}
		function input:IsModifierKeyDown(modifier)
			return modifier == Enum.ModifierKey.Alt and alt == true
		end
		e.point = Vector2.new(x or 48, y or 50)
		e:begin(e.point, input)
		return input
	end
	local function release(e, input, x, y)
		e.point = Vector2.new(x, y)
		e:dragTo(e.point)
		input.UserInputState = Enum.UserInputState.End
		input.Changed:Fire()
	end
	for _, mode in ipairs({ "Edit", "Play" }) do
		case(mode .. " Library chooses Place", function()
			local e, _, buttons = session(mode)
			function e.c:loadLibraryItem() end
			Browser.select(e, { kind = "slice", id = "crate" })
			e:refresh()
			check(e.c.tool == "place", "A Library prop selects Place, not Move")
			check(button(buttons, "Place").active and not button(buttons, "Move").active, "Only Place is highlighted")
		end)
		case(mode .. " stale Alt cannot duplicate", function()
			local e, executed = session(mode)
			e.keys.LeftAlt = true -- a missed key release, not the current pointer modifiers
			local input = press(e, false)
			release(e, input, 80, 50)
			check(
				#executed == 1 and executed[1][1].kind == "setObjectTransform",
				"Plain Move transforms instead of duplicating"
			)
			check(#U.keys(e.c:doc().tileObjects) == 1, "A plain move preserves object count")
			check(T.anchor(e.c:doc().tileObjects.crate, 16) == 80, "The existing stable ID moved")
		end)
		case(mode .. " actual Alt still duplicates", function()
			local e, executed = session(mode)
			local input = press(e, true)
			release(e, input, 80, 50)
			check(
				#executed == 1 and executed[1][1].kind == "duplicateNodes",
				"Actual pointer Alt explicitly duplicates"
			)
			check(
				#U.keys(e.c:doc().tileObjects) == 2 and T.anchor(e.c:doc().tileObjects.crate, 16) == 48,
				"Explicit duplicate leaves the original in place"
			)
		end)
	end
	case("Move after choosing Library art", function()
		local e, executed, buttons = session()
		Browser.select(e, { kind = "slice", id = "crate" })
		e:refresh()
		button(buttons, "Move").callback()
		check(
			e.c.tool == "move" and e:placementGhost(e.c.project, e.c:doc()) == nil,
			"Move removes the placement ghost"
		)
		local input = press(e, false)
		release(e, input, 80, 50)
		check(
			#executed == 1 and executed[1][1].kind == "setObjectTransform" and #U.keys(e.c:doc().tileObjects) == 1,
			"Toolbar Move after a Library choice moves one existing instance"
		)
	end)
	case("Tool change cancels a pending stroke", function()
		local e, executed, buttons = session()
		Browser.select(e, { kind = "slice", id = "crate" })
		local input = press(e, false, 144, 48)
		e:refresh()
		button(buttons, "Move").callback()
		check(e.drag == nil and #executed == 0, "Switching to Move cancels the uncommitted placement stroke")
		input.UserInputState = Enum.UserInputState.End
		input.Changed:Fire()
		check(#executed == 0, "The old release cannot commit copies after switching tools")
	end)
	case("Late Library response cannot override Move", function()
		local e, _, buttons = session("Play")
		function e.c:loadLibraryItem()
			button(buttons, "Move").callback()
		end
		check(
			not Browser.select(e, { kind = "slice", id = "crate" }) and e.c.tool == "move",
			"Move invalidates an in-flight Library selection"
		)
	end)
	case("Object toolbar omits cell-only tools", function()
		for _, tab in ipairs({ "Objects", "Characters" }) do
			local _, _, buttons = session("Edit", tab)
			check(#buttons == 6, tab .. " shows six useful tools")
			check(
				button(buttons, "Move") and button(buttons, "Place") and button(buttons, "Collision"),
				"Move, Place and Collision stay discoverable"
			)
			check(
				not button(buttons, "Select")
					and not button(buttons, "Paint")
					and not button(buttons, "Erase")
					and not button(buttons, "Fill"),
				"No redundant instance selection or floor-paint tools"
			)
		end
	end)
	case("Terrain tools remain reachable", function()
		local _, _, buttons = session("Edit", "Terrain")
		check(
			#buttons == 10
				and button(buttons, "Select")
				and button(buttons, "Paint")
				and button(buttons, "Erase")
				and button(buttons, "Fill"),
			"Terrain retains cell selection and editing"
		)
	end)
	case("Eyedropper picks the correct explicit tool", function()
		local e = session()
		e.c.tool = "sample"
		e:sample(48, 50)
		check(e.c.tool == "place" and e.brush.id == "crate", "Sampling a prop highlights Place")
	end)
	case("Selecting a map item exits Place", function()
		local e = session()
		Browser.select(e, { kind = "slice", id = "crate" })
		e.c:select({ nodes = { "object/crate" } })
		e:controllerChanged("selection")
		check(e.c.tool == "move", "A map selection returns to Move, including newly placed copies")
	end)
	case("Cell tool shortcuts expose Terrain", function()
		local e = session()
		e:setTool("fill")
		check(e.c.tab == "Terrain" and e.c.tool == "fill", "A cell tool opens its Terrain context")
		e.c.tab = "Objects"
		e:setTool("select")
		check(e.c.tool == "move", "M uses Move's instance selection outside Terrain")
	end)
	case("Place without suitable art refuses safely", function()
		local e, executed = session()
		e:setTool("place")
		press(e, false)
		check(
			e.drag == nil and #executed == 0 and e.c.message:find("Choose an object", 1, true),
			"Place without a brush asks for art"
		)
	end)
	case("Keyboard exits Place through the same action", function()
		for _, key in ipairs({ Enum.KeyCode.V, Enum.KeyCode.Escape }) do
			local e, executed = session()
			Browser.select(e, { kind = "slice", id = "crate" })
			e:key({
				UserInputType = Enum.UserInputType.Keyboard,
				KeyCode = key,
				UserInputState = Enum.UserInputState.Begin,
				Changed = signal(),
			})
			check(e.c.tool == "move" and #executed == 0, key.Name .. " exits Place without placing")
		end
	end)
	case("Placement completes in Move with new copies selected", function()
		local e, executed = session()
		local selectMapItems = e.c.select
		function e.c:select(selection)
			selectMapItems(self, selection)
			e:controllerChanged("selection")
		end
		Browser.select(e, { kind = "slice", id = "crate" })
		local input = press(e, false, 144, 48)
		release(e, input, 176, 48)
		check(
			#executed == 1 and #U.keys(e.c:doc().tileObjects) == 3,
			"An explicit Place stroke creates two copies in one transaction"
		)
		check(
			e.c.tool == "move" and #e.c.selection.nodes == 2,
			"New copies are selected for moving; the brush stays reusable"
		)
	end)
	case("Move still respects a locked instance", function()
		local e, executed = session()
		e.c:doc().tileObjects.crate.lockMove = true
		local input = press(e, false)
		pcall(release, e, input, 80, 50)
		check(
			#executed == 0 and #U.keys(e.c:doc().tileObjects) == 1 and T.anchor(e.c:doc().tileObjects.crate, 16) == 48,
			"A refused move never falls back to making a copy"
		)
	end)
	assert(#failures == 0, table.concat(failures, "\n"))
	return n
end
return Tests
