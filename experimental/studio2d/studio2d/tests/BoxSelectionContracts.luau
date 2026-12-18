-- Select's box and the Move tool's box, through a stand-in for the editor that has no GUI. These
-- checks do not prove pointer input or drawing in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local S, P = package.Shared, package.Plugin
	local M = require(S.Model)
	local Draw = require(S.DrawList)
	local Commands = require(S.Commands)
	local TreeView = require(P.TreeView)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	-- Overlay frames for Editor:draw; a child is found by its name, as in Roblox.
	local function make(class)
		local fields = { ClassName = class, Name = class, children = {} }
		local value
		value = setmetatable({}, {
			__index = function(_, key)
				if fields[key] ~= nil then
					return fields[key]
				end
				for _, child in ipairs(fields.children) do
					if child.Name == key then
						return child
					end
				end
				return nil
			end,
			__newindex = function(_, key, item)
				fields[key] = item
				if key == "Parent" and item then
					table.insert(item.children, value)
				end
			end,
		})
		function fields:Destroy()
			fields.Parent = nil
		end
		return value
	end
	local editor = helpers.loadIsolated(P.Editor, {
		Instance = { new = make },
		workspace = {
			GetServerTimeNow = function()
				return 0
			end,
		},
		require = function(module)
			if module == package.Runtime.Renderer then
				-- No renderer is built; overlays still round through the real pixel rules.
				return setmetatable({}, { __index = require(module) })
			end
			return require(module)
		end,
	})
	local p = M.project()
	p.library.pages.sheet =
		{ name = "Synthetic", width = 32, height = 32, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet.0.0"] = { page = "sheet", col = 0, row = 0 }
	-- A two-by-two-cell crate with the default bottom-centre pivot: its drawn bounds end at its anchor's y.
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
	local art = { kind = "slice", slice = "crate" }
	-- Ground is painted on cells u 0-7, v 0-4 (pixels 0-128, 0-80); below it the canvas is empty.
	local ground = {}
	for v = 0, 4 do
		for u = 0, 7 do
			table.insert(ground, { u = u, v = v, ref = { definitionId = "sheet.0.0" } })
		end
	end
	p = Commands.apply(p, {
		{ kind = "paint", mapId = "room", layerId = "ground", cells = ground },
		{ kind = "createInstance", mapId = "room", id = "a", name = "A", art = art, x = 48, y = 64 },
		{ kind = "createInstance", mapId = "room", id = "b", name = "B", art = art, x = 112, y = 64 },
		{ kind = "createInstance", mapId = "room", id = "far", name = "Far", art = art, x = 208, y = 240 },
		{ kind = "createInstance", mapId = "room", id = "hidden", name = "Hidden", art = art, x = 48, y = 128 },
		{ kind = "addFolder", mapId = "room", id = "vault", name = "Vault", parent = "folder/world" },
		{
			kind = "createInstance",
			mapId = "room",
			id = "locked",
			name = "Locked",
			art = art,
			x = 112,
			y = 128,
			parent = "folder/vault",
		},
		{ kind = "setInstance", mapId = "room", id = "hidden", patch = { hidden = true } },
		{ kind = "setNode", mapId = "room", key = "folder/vault", patch = { locked = true } },
		{ kind = "setReferenceImage", mapId = "room", id = "trace", record = { slice = "crate", x = 80, y = 176 } },
		{
			kind = "setCollider",
			mapId = "room",
			id = "wall",
			record = {
				kind = "block",
				geometry = { shape = "rect", offset = { x = 80, y = 140 }, size = { w = 16, h = 16 } },
			},
		},
	})
	local function signal()
		local listeners = {}
		return {
			Connect = function(_, callback)
				local connection = {}
				function connection:Disconnect()
					listeners[connection] = nil
				end
				listeners[connection] = callback
				return connection
			end,
			Fire = function()
				for _, callback in pairs(table.clone(listeners)) do
					callback()
				end
			end,
		}
	end
	local function session(tool, options)
		options = options or {}
		local executed = {}
		local e = setmetatable({
			c = {
				project = p,
				mapId = "room",
				tool = tool,
				tab = options.tab or "Objects",
				selection = options.selection or { nodes = {} },
				snap = false,
				doc = function()
					return p.maps.room
				end,
				select = function(c, selection)
					c.selection = selection
				end,
				execute = function(_, operations)
					table.insert(executed, operations)
					return { report = { created = {} } }
				end,
				status = function() end,
			},
			keys = {},
			camera = { x = 0, y = 0, scale = 1 },
			canvas = { AbsoluteSize = Vector2.new(512, 512) },
			status = {},
			widget = { Enabled = true, SetAttribute = function() end },
			collisionMode = "select",
			run = function(_, callback)
				callback()
			end,
			draw = function() end,
		}, editor)
		e.drawList = Draw.build(p.library, p.maps.room, 0, { editor = true })
		return e, executed
	end
	-- A press and one pointer move through the canvas input path; release() ends the gesture.
	local function press(e, from, to, shift)
		local input = {
			UserInputType = Enum.UserInputType.MouseButton1,
			UserInputState = Enum.UserInputState.Begin,
			Changed = signal(),
		}
		local at = Vector2.new(from[1], from[2])
		e.pointer = function()
			return at
		end
		e.keys.LeftShift = shift
		e:begin(at, input)
		at = Vector2.new(to[1], to[2])
		e:dragTo(at)
		return function()
			input.UserInputState = Enum.UserInputState.End
			input.Changed:Fire()
			e.keys.LeftShift = nil
			return e.c.selection
		end
	end
	local function drag(e, from, to, shift)
		return press(e, from, to, shift)()
	end
	local function sorted(keys)
		local copy = table.clone(keys or {})
		table.sort(copy)
		return table.concat(copy, " ")
	end
	local selectBox = drag(session("select"), { 20, 200 }, { 150, 40 })
	check(
		sorted(selectBox.nodes) == "object/a object/b object/locked" and selectBox.cells == nil,
		"Select's box selects each drawn instance whose bounds touch it, including a locked one"
	)
	local skipped = drag(session("select"), { 30, 90 }, { 100, 180 })
	check(
		sorted(skipped.nodes) == "object/locked",
		"Select's box skips a hidden instance, a reference image and a collider that it touches"
	)
	local cells = drag(session("select", { tab = "Terrain" }), { 8, 8 }, { 40, 40 })
	local count = 0
	for _ in pairs(cells.cells and cells.cells.ground or {}) do
		count += 1
	end
	check(#cells.nodes == 0 and count == 9, "On the Terrain tab, Select's box selects the cells it covers")
	check(
		sorted(drag(session("select"), { 48, 48 }, { 48, 48 }).nodes) == "object/a",
		"A click with Select selects the instance whose bounds hold the point"
	)
	-- A Move drag that starts on nothing the Move tool can move draws Select's box and selects by its rule.
	local moveBox = drag(session("move", { selection = { nodes = { "object/far" } } }), { 20, 200 }, { 150, 40 })
	check(
		table.concat(moveBox.nodes, " ") == table.concat(selectBox.nodes, " ") and moveBox.cells == nil,
		"A Move drag from empty canvas selects what Select's box selects"
	)
	check(
		sorted(drag(session("move"), { 8, 8 }, { 70, 70 }).nodes) == "object/a",
		"A Move drag from painted cells selects instances, not the tile layer"
	)
	check(
		sorted(drag(session("move", { selection = { nodes = { "object/b" } } }), { 30, 90 }, { 100, 180 }).nodes)
			== "object/locked",
		"The Move tool's box skips a hidden instance, a reference image and a collider, as Select's does"
	)
	check(
		sorted(
			drag(session("move", { selection = { nodes = { "object/far" } } }), { 20, 200 }, { 150, 40 }, true).nodes
		) == "object/a object/b object/far object/locked",
		"Shift adds the Move tool's box to the selection"
	)
	local terrain = drag(session("move", { tab = "Terrain" }), { 20, 200 }, { 150, 40 })
	check(
		sorted(terrain.nodes) == "object/a object/b object/locked" and terrain.cells == nil,
		"On the Terrain tab the Move tool's box still selects instances, never cells"
	)
	-- The box Editor:draw outlines mid-drag is the only filled overlay while collision is hidden.
	local function boxLook(tool)
		local e = session(tool)
		e.draw = nil
		e.overlayRoot = make("Frame")
		e.overlays, e.handles = {}, {}
		e.renderer = {
			draw = function(_, library, doc, _, time, options)
				return Draw.build(library, doc, time, options)
			end,
		}
		e.positionContext = function() end
		e.updateStatus = function() end
		press(e, { 20, 200 }, { 150, 40 })
		e:draw()
		local look
		for _, f in ipairs(e.overlays) do
			if f.Visible and f.BackgroundTransparency < 1 then
				look = table.concat({
					tostring(f.Position),
					tostring(f.Size),
					tostring(f.AnchorPoint),
					tostring(f.BackgroundColor3),
					tostring(f.BackgroundTransparency),
					tostring(f.Rotation),
					tostring(f.ZIndex),
					tostring(f.UIStroke.Color),
					tostring(f.UICorner.CornerRadius),
				}, " | ")
			end
		end
		e:finish(true)
		return look
	end
	local selectLook, moveLook = boxLook("select"), boxLook("move")
	check(selectLook ~= nil and moveLook == selectLook, "A Move drag from empty canvas draws Select's box, unchanged")
	-- A Move click selects movable art; a click on anything else clears the selection, so the tab stays.
	check(
		#drag(session("move", { selection = { nodes = { "object/b" } } }), { 20, 200 }, { 20, 200 }).nodes == 0,
		"A Move click on empty canvas clears the selection"
	)
	local floor = drag(session("move", { selection = { nodes = { "object/b" } } }), { 8, 8 }, { 8, 8 })
	check(
		#floor.nodes == 0 and floor.cells == nil,
		"A Move click on painted floor clears the selection instead of selecting its tile layer"
	)
	check(
		TreeView.selectionTab(p.maps.room, floor, "Objects") == "Objects",
		"A Move click on painted floor leaves the tab where it was"
	)
	check(
		#drag(session("move", { selection = { nodes = { "object/b" } } }), { 8, 8 }, { 8, 8 }, true).nodes == 0,
		"A Move Shift-click on painted floor selects no tile layer"
	)
	check(
		#drag(session("move"), { 30, 40 }, { 32, 40 }).nodes == 0,
		"A press that moves less than 3 pixels stays a click, even when its tiny box would touch an instance"
	)
	check(
		sorted(drag(session("move"), { 48, 48 }, { 48, 48 }).nodes) == "object/a"
			and sorted(drag(session("move"), { 80, 160 }, { 80, 160 }).nodes) == "reference/trace",
		"A Move click still selects the instance or the reference image under the pointer"
	)
	local e, executed = session("move")
	local moved = drag(e, { 48, 48 }, { 64, 48 })
	check(
		sorted(moved.nodes) == "object/a"
			and #executed == 1
			and executed[1][1].kind == "setObjectTransform"
			and executed[1][1].id == "a"
			and executed[1][1].x == 64,
		"A Move drag from an instance still selects and moves it"
	)
	e, executed = session("move")
	drag(e, { 80, 160 }, { 96, 160 })
	check(
		#executed == 1 and executed[1][1].kind == "setReferenceImage" and executed[1][1].record.x == 96,
		"A Move drag from a reference image still moves it"
	)
	e, executed = session("move", { selection = { nodes = {}, cells = { ground = { ["0:0"] = true } } } })
	drag(e, { 8, 8 }, { 24, 8 })
	check(
		#executed == 1 and executed[1][1].kind == "transformCells",
		"A Move drag inside the cell selection still moves the cells"
	)
	e = session("collision", { selection = { nodes = { "object/b" } } })
	press(e, { 20, 200 }, { 150, 40 })
	check(
		e.drag == nil and #e.c.selection.nodes == 0,
		"While the Collision tool is active, its own press rules apply and no box starts"
	)
	e = session("move")
	e.pointer = function()
		return Vector2.new(20, 200)
	end
	e:updateStatus()
	check(
		e.status.Text:find("drag elsewhere to select instances", 1, true) ~= nil,
		"The status bar says that a Move drag away from art selects instances"
	)
	return n
end
return Tests
