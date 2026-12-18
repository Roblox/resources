--# selene: allow(shadowing)
-- Layers and the options bar through GUI doubles. The doubles store properties, fire
-- signals and add up offsets; they do not prove layout, fonts, input or drawing in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local S, P = package.Shared, package.Plugin
	local U = require(S.Util)
	local M = require(S.Model)
	local Commands = require(S.Commands)
	local Tree = require(S.Tree)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function signal()
		local listeners = {}
		local s = {}
		function s:Connect(callback)
			local connection = { Connected = true }
			function connection:Disconnect()
				self.Connected = false
				listeners[self] = nil
			end
			listeners[connection] = callback
			return connection
		end
		function s:Fire(...)
			for connection, callback in pairs(table.clone(listeners)) do
				if connection.Connected then
					callback(...)
				end
			end
		end
		return s
	end
	local events = U.set(
		"Activated InputBegan InputChanged MouseEnter MouseLeave MouseButton2Click AncestryChanged DescendantAdded Focused FocusLost"
	)
	local pointer = Vector2.zero
	-- A GUI object double. Absolute geometry follows Position, Size and AnchorPoint through the
	-- parents, and a ScrollingFrame's children move with its CanvasPosition.
	local function make(class)
		local fields = { ClassName = class, Name = class, children = {} }
		local value
		local methods = {}
		function methods:GetChildren()
			local list = {}
			for _, child in ipairs(fields.children) do
				if child.Parent == value then
					table.insert(list, child)
				end
			end
			return list
		end
		function methods:GetDescendants()
			local list = {}
			for _, child in ipairs(self:GetChildren()) do
				table.insert(list, child)
				for _, item in ipairs(child:GetDescendants()) do
					table.insert(list, item)
				end
			end
			return list
		end
		function methods:FindFirstChild(name)
			for _, child in ipairs(self:GetChildren()) do
				if child.Name == name then
					return child
				end
			end
			return nil
		end
		function methods:Destroy()
			for _, child in ipairs(self:GetChildren()) do
				child:Destroy()
			end
			value.Parent = nil
			fields.destroyed = true
		end
		function methods:IsA(kind)
			return kind == class or kind == "GuiObject" and class ~= "UICorner" and class ~= "UIStroke"
		end
		local attributes = {}
		function methods:SetAttribute(key, item)
			attributes[key] = item
		end
		function methods:GetAttribute(key)
			return attributes[key]
		end
		function methods:GetPropertyChangedSignal()
			return signal()
		end
		function methods:GetRelativeMousePosition()
			return pointer
		end
		local function geometry()
			local parent = fields.Parent
			local origin, extent = Vector2.zero, Vector2.new(1240, 800)
			if parent then
				origin, extent = parent.AbsolutePosition, parent.AbsoluteSize
				if parent.ClassName == "ScrollingFrame" then
					origin -= parent.CanvasPosition or Vector2.zero
				end
			end
			local position, size = fields.Position or UDim2.new(), fields.Size or UDim2.new()
			local s = Vector2.new(size.X.Scale * extent.X + size.X.Offset, size.Y.Scale * extent.Y + size.Y.Offset)
			local anchor = fields.AnchorPoint or Vector2.zero
			local p = origin
				+ Vector2.new(
					position.X.Scale * extent.X + position.X.Offset,
					position.Y.Scale * extent.Y + position.Y.Offset
				)
				- Vector2.new(anchor.X * s.X, anchor.Y * s.Y)
			return p, s
		end
		value = setmetatable({}, {
			__index = function(_, key)
				if methods[key] then
					return methods[key]
				end
				if fields[key] == nil and events[key] then
					fields[key] = signal()
				end
				if fields[key] == nil and (key == "AbsolutePosition" or key == "AbsoluteSize") then
					local p, s = geometry()
					return if key == "AbsolutePosition" then p else s
				end
				return fields[key]
			end,
			__newindex = function(_, key, item)
				if key == "Parent" and item then
					table.insert(item.children, value)
				end
				fields[key] = item
			end,
		})
		return value
	end
	local guids = 0
	local loaded = {}
	local overrides
	-- Plugin modules share the GUI double; Shared modules keep the ordinary loader.
	local function fresh(module)
		if module == package.Runtime.Renderer then
			return {
				new = function()
					return { destroy = function() end }
				end,
			}
		end
		if module.Parent ~= P then
			return require(module)
		end
		if not loaded[module] then
			loaded[module] = helpers.loadIsolated(module, overrides)
		end
		return loaded[module]
	end
	overrides = {
		Instance = { new = make },
		require = fresh,
		game = helpers.game({
			HttpService = {
				GenerateGUID = function()
					guids += 1
					return "GUID-" .. guids
				end,
			},
		}),
	}
	local editor = fresh(P.Editor)

	-- A top-down room: Roof above World; inside World a Wall layer and a collapsed Objects folder
	-- with a crate and a hero; Grass and Ground below World.
	local serial = 0
	local function allocate(prefix)
		serial += 1
		return prefix .. serial
	end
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
	p.library.slices.blank = { name = "Blank", kind = "prop", pixels = { kind = "empty", size = { w = 16, h = 16 } } }
	p.library.characters.hero = {
		name = "Hero",
		size = { w = 32, h = 32 },
		pivot = { x = 16, y = 32 },
		clips = { idle = { loop = "loop", facings = { down = { { slice = "crate", ms = 100 } } } } },
	}
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.startMapId = "room"
	p = Commands.apply(p, {
		{ kind = "createLayer", mapId = "room", id = "grass", name = "Grass" },
		{ kind = "moveNodes", mapId = "room", keys = { "layer/grass" }, before = "folder/world" },
		{ kind = "createLayer", mapId = "room", id = "wall", name = "Wall", parent = "folder/world" },
		{ kind = "createLayer", mapId = "room", id = "roof", name = "Roof" },
		{ kind = "addFolder", mapId = "room", id = "objects", name = "Objects", parent = "folder/world" },
		{ kind = "setNode", mapId = "room", key = "folder/objects", patch = { collapsed = true } },
		{
			kind = "createInstance",
			mapId = "room",
			id = "crate",
			name = "Crate",
			art = { kind = "slice", slice = "crate" },
			x = 48,
			y = 64,
			parent = "folder/objects",
		},
		{
			kind = "createInstance",
			mapId = "room",
			id = "hero",
			name = "Hero",
			art = { kind = "character", sprite = "hero", clip = "idle" },
			x = 112,
			y = 64,
			parent = "folder/objects",
		},
		{
			kind = "paint",
			mapId = "room",
			layerId = "grass",
			cells = { { u = 1, v = 1, ref = { definitionId = "sheet.0.0" } } },
		},
	}, { allocate = allocate })
	local room = p.maps.room
	check(
		Tree.index(room).band["layer/roof"] == 2
			and Tree.index(room).band["layer/grass"] == 0
			and Tree.index(room).band["object/crate"] == 1,
		"The fixture has a Foreground, a World and a Ground layer"
	)

	-- An editor double around the real Editor, TreeView and EditorChrome code. Panels outside
	-- this contract are stubbed; the controller applies commands and reports selections.
	local function session(project, options)
		options = options or {}
		local executed = {}
		local e
		local c = {
			project = project,
			mapId = options.mapId or "room",
			tab = options.tab or "Objects",
			tool = options.tool or "move",
			snap = true,
			mode = "Edit",
			selection = { nodes = {} },
			message = "Ready",
			messageSerial = 0,
		}
		function c:doc()
			return self.project.maps[self.mapId]
		end
		function c:execute(operations, name)
			table.insert(executed, { operations = operations, name = name })
			local result, report = Commands.apply(self.project, operations, { allocate = allocate })
			self.project = result
			e:controllerChanged("document")
			return { report = report }
		end
		function c:select(selection)
			self.selection = selection
			e:controllerChanged("selection")
		end
		function c:status(message)
			self.message = message
		end
		function c:imageFailures()
			return {}
		end
		local root = make("Frame")
		root.AbsolutePosition, root.AbsoluteSize = Vector2.zero, Vector2.new(1240, 800)
		e = setmetatable({
			c = c,
			root = root,
			widget = make("DockWidgetPluginGui"),
			camera = { x = 0, y = 0, scale = 1 },
			keys = {},
			connections = {},
			seenInputs = {},
			placementFolders = {},
			revealed = {},
			browserPage = 1,
			brushSize = 1,
			grid = true,
			search = "",
			collisionMode = "select",
			collisionShape = "rect",
			sideKind = "solid",
			tooltips = {},
		}, editor)
		local right = make("Frame")
		right.Parent, right.Position, right.Size = root, UDim2.new(1, -278, 0, 0), UDim2.new(0, 278, 1, -24)
		e.right = right
		local function panel(class, name, position, size, parent)
			local item = make(class)
			item.Name, item.Position, item.Size, item.Parent = name, position, size, parent or right
			return item
		end
		e.treeTabs = panel("Frame", "TreeTabs", UDim2.new(), UDim2.new(1, 0, 0, 32))
		e.layers =
			panel("ScrollingFrame", "WorldTree", UDim2.fromOffset(0, 64), UDim2.new(1, 0, 0, options.height or 300))
		e.layers.CanvasPosition, e.layers.AbsoluteCanvasSize = Vector2.zero, Vector2.new(278, 2000)
		e.layerTitle = panel("TextLabel", "Title", UDim2.fromOffset(10, 32), UDim2.new(1, -20, 0, 32))
		e.layerActions = panel("Frame", "LayerActions", UDim2.new(0, 0, 0, 370), UDim2.new(1, 0, 0, 34))
		e.header = panel("Frame", "MapAndOptions", UDim2.fromOffset(270, 0), UDim2.new(1, -550, 0, 70), root)
		e.library = panel("Frame", "Library", UDim2.fromOffset(42, 0), UDim2.new(0, 226, 1, -24), root)
		e.columnWidth = 226
		e.canvas = panel("Frame", "Canvas", UDim2.fromOffset(270, 72), UDim2.new(1, -550, 1, -98), root)
		e.status = panel("TextLabel", "Status", UDim2.new(0, 10, 1, -24), UDim2.new(1, -20, 0, 24), root)
		local realTooltip = e.tooltip
		e.tooltip = function(self, button, caption)
			self.tooltips[button] = caption
			return realTooltip(self, button, caption)
		end
		for _, stub in ipairs({ "toolPanel", "libraryPanel", "properties", "contextBar", "updateStatus", "draw" }) do
			e[stub] = function() end
		end
		e.run = function(_, callback)
			callback()
		end
		return e, executed
	end
	-- Every Text in a panel with its absolute top, sorted from the top of the panel.
	local function texts(parent)
		local list = {}
		for _, item in ipairs(parent:GetDescendants()) do
			if type(item.Text) == "string" and item.Text ~= "" then
				table.insert(list, { text = item.Text, y = item.AbsolutePosition.Y, item = item })
			end
		end
		table.sort(list, function(a, b)
			return a.y < b.y
		end)
		return list
	end
	local function says(text, word)
		return text:lower():find("%f[%a]" .. word .. "%f[%A]") ~= nil
	end

	-- Every entry in Layers is a layer; no UI text or command message calls it a row.
	local e = session(p, { tab = "Terrain" })
	e:treePanel()
	for _, item in ipairs(texts(e.right)) do
		check(not says(item.text, "rows?"), "Layers text says layer, not row: " .. item.text)
	end
	local captions = 0
	for _, caption in pairs(e.tooltips) do
		captions += 1
		check(not says(caption, "rows?"), "A Layers tooltip says layer, not row: " .. caption)
	end
	check(captions > 0, "Layers tooltips were drawn")
	e:shortcuts()
	for _, item in ipairs(texts(e.modal)) do
		check(not says(item.text, "rows?"), "The shortcut sheet says layer, not row: " .. item.text)
	end
	e:closeDialog()
	local moved, history = session(p)
	moved.c.selection = { nodes = { "layer/wall" } }
	moved:reorder(1)
	moved:parentDialog()
	for _, item in ipairs(moved.modal:GetDescendants()) do
		if item.Text == "Top level" then
			item.Activated:Fire()
		end
	end
	check(#history == 2, "Reorder and Move to top level each ran one command")
	for _, step in ipairs(history) do
		check(not says(step.name, "rows?"), "Undo names say layer: " .. step.name)
	end
	local function refusal(operations)
		local ok, problem = pcall(Commands.apply, p, operations)
		return not ok and tostring(problem) or ""
	end
	local function reorderRefusal(doc, ...)
		local ok, problem = pcall(Tree.reorder, doc, ...)
		return not ok and tostring(problem) or ""
	end
	local locked = U.copy(room)
	locked.map.tree["layer/grass"].locked = true
	local messages = {
		refusal({ { kind = "groupNodes", mapId = "room", keys = {} } }),
		refusal({ { kind = "groupNodes", mapId = "room", keys = { "layer/roof", "folder/world" } } }),
		refusal({ { kind = "removeNodes", mapId = "room", keys = { "layer/missing" } } }),
		reorderRefusal(locked, { "layer/grass" }, nil, "folder/world"),
		reorderRefusal(U.copy(room), { "layer/grass" }, "layer/grass"),
		reorderRefusal(U.copy(room), { "layer/grass" }, nil, "layer/wall"),
	}
	for _, message in ipairs(messages) do
		check(message ~= "" and not says(message, "rows?"), "Command messages say layer: " .. message)
	end

	-- Layers shows the bands as three headings instead of a World entry and a Players line.
	local TreeView = fresh(P.TreeView)
	local function captions(view)
		local list = {}
		for _, item in ipairs(texts(view.layers)) do
			if utf8.len(item.text) > 2 then
				table.insert(list, item.text)
			end
		end
		return table.concat(list, " | ")
	end
	local function holder(parent, text)
		for _, item in ipairs(parent:GetDescendants()) do
			if item.Text == text then
				return item.Parent, item
			end
		end
		return nil
	end
	local function buttons(frame)
		local list = {}
		for _, item in ipairs(frame:GetDescendants()) do
			if item.ClassName == "TextButton" then
				table.insert(list, item)
			end
		end
		return list
	end
	e, history = session(p, { tab = "Terrain" })
	e:treePanel()
	check(
		captions(e)
			== "Foreground · over the player | Roof | World · sorted with the player | Objects | Wall | Ground · under the player | Grass | Ground",
		"Each band heading lists its own layers: " .. captions(e)
	)
	check(
		not captions(e):find("by base", 1, true) and not captions(e):find("Players", 1, true),
		"Layers has no World entry and no Players line"
	)
	local worldHeading = holder(e.layers, "World · sorted with the player")
	local groundHeading = holder(e.layers, "Ground · under the player")
	local foregroundHeading = holder(e.layers, "Foreground · over the player")
	check(
		#buttons(worldHeading) == 2 and #buttons(groundHeading) == 0 and #buttons(foregroundHeading) == 0,
		"Only the World heading has toggles, World's own Show and Lock"
	)
	local _, wall = holder(e.layers, "Wall")
	local _, grass = holder(e.layers, "Grass")
	local _, ground = holder(e.layers, "Ground")
	check(
		grass.AbsolutePosition.X == wall.AbsolutePosition.X and ground.AbsolutePosition.X == wall.AbsolutePosition.X,
		"Ground's layers sit at the same depth as World's layers, not inside World"
	)
	check(
		wall.AbsolutePosition.Y < groundHeading.AbsolutePosition.Y
			and groundHeading.AbsolutePosition.Y < grass.AbsolutePosition.Y,
		"Ground's layers are listed under the Ground heading, after World's layers"
	)
	for _, button in ipairs(buttons(worldHeading)) do
		if e.tooltips[button] == "Show artwork · collision is unchanged" then
			button.Activated:Fire()
		end
	end
	local hide = history[#history]
	check(
		hide and hide.operations[1].key == "folder/world" and hide.operations[1].patch.visible == false,
		"World's heading hides World itself"
	)
	local hidden = Tree.index(e.c:doc())
	check(
		hidden.visible["layer/wall"] == false and hidden.visible["layer/grass"] == true,
		"Hiding World hides the layers under its heading and leaves Ground's layers shown"
	)
	local side = U.copy(p)
	side.maps.room.map.view = "side"
	local sideView = session(side)
	sideView:treePanel()
	check(
		holder(sideView.layers, "World · instances, then the player") ~= nil,
		"A side-view World heading says that instances, then the player, draw there"
	)
	-- Dragging a layer onto a heading moves it to the top of that band, through moveNodes, and
	-- the status bar names the band before the drop.
	local function drag(project, key, onto, low)
		local view, steps = session(project, { tab = "Terrain" })
		view:treePanel()
		local doc = view.c:doc()
		local name = if doc.map.tree[key].kind == "layer" then doc.map.layers[doc.map.tree[key].id].name else key
		local _, caption = holder(view.layers, name)
		local frame = holder(view.layers, onto)
		local input = {
			UserInputType = Enum.UserInputType.MouseButton1,
			UserInputState = Enum.UserInputState.Begin,
			Changed = signal(),
		}
		pointer = caption.AbsolutePosition + Vector2.new(20, 10)
		caption.InputBegan:Fire(input)
		pointer = frame.AbsolutePosition + Vector2.new(30, if low then 26 else 12)
		TreeView.drag(view)
		local preview = view.status.Text
		input.UserInputState = Enum.UserInputState.End
		input.Changed:Fire()
		return view, steps, preview
	end
	local dropped, steps, preview = drag(p, "layer/grass", "Foreground · over the player")
	local after = Tree.index(dropped.c:doc())
	local roots = after.children[""]
	check(
		preview == "Drop to move to Foreground" and #steps == 1 and steps[1].operations[1].kind == "moveNodes",
		"A drag onto the Foreground heading names Foreground before the drop: " .. preview
	)
	check(
		after.band["layer/grass"] == 2 and roots[#roots] == "layer/grass",
		"A drop on the Foreground heading puts the layer at the top of Foreground"
	)
	dropped, steps, preview = drag(p, "layer/roof", "World · sorted with the player")
	after = Tree.index(dropped.c:doc())
	check(
		preview == "Drop to move to World"
			and after.band["layer/roof"] == 1
			and dropped.c:doc().map.tree["layer/roof"].parent == "folder/world",
		"A drop on the World heading moves a Foreground layer into World: " .. preview
	)
	dropped, steps, preview = drag(p, "layer/wall", "Ground · under the player")
	after = Tree.index(dropped.c:doc())
	roots = after.children[""]
	check(
		preview == "Drop to move to Ground"
			and after.band["layer/wall"] == 0
			and roots[table.find(roots, "folder/world") - 1] == "layer/wall",
		"A drop on the Ground heading puts the layer at the top of Ground, just under World: " .. preview
	)
	dropped, steps, preview = drag(p, "layer/roof", "Grass", true)
	check(
		preview == "Drop to move to Ground" and Tree.index(dropped.c:doc()).band["layer/roof"] == 0,
		"A drop beside a Ground layer moves the layer to Ground: " .. preview
	)
	-- The draw band chooser uses the headings' words, in the headings' order.
	e, history = session(p)
	e:bandDialog("layer/grass")
	local offered = {}
	for _, item in ipairs(texts(e.popup)) do
		if item.item.ClassName == "TextButton" and utf8.len(item.text) > 2 then
			table.insert(offered, item.text)
		end
	end
	check(
		table.concat(offered, " | ")
			== "Foreground · over the player | World · sorted with the player | Ground · under the player",
		"The draw band chooser offers the bands in the headings' words: " .. table.concat(offered, " | ")
	)
	local _, choice = holder(e.popup, "Foreground · over the player")
	choice.Activated:Fire()
	check(
		#history == 1 and Tree.index(e.c:doc()).band["layer/grass"] == 2,
		"Choosing Foreground moves the layer to Foreground"
	)

	-- Text uses only characters that the font draws. The fold control, Show, Lock, the menus
	-- and every button that opens a list draw their marks through Icons.luau.
	local Icons = fresh(P.Icons)
	local drawable = {}
	for _, code in utf8.codes(Icons.glyphs) do
		drawable[code] = true
	end
	local function fontDraws(text)
		for _, code in utf8.codes(text) do
			if code > 127 and not drawable[code] then
				return false
			end
		end
		return true
	end
	local function marked(button)
		return button ~= nil and button:FindFirstChild("Icon") ~= nil
	end
	e = session(p, { tab = "Objects", tool = "select" })
	e.libraryPanel = nil
	e:treePanel()
	e:options()
	e:libraryPanel()
	local form = make("Frame")
	form.Parent, form.Size = e.root, UDim2.fromOffset(278, 200)
	e:choice(form, "Initial state", "default", { "default" }, 0, function() end)
	e:toggle(form, "Code mode", false, 40, function() end)
	local drawnTexts = texts(e.root)
	check(#drawnTexts > 20, "The panels drew their text")
	for _, item in ipairs(drawnTexts) do
		check(fontDraws(item.text), "Source Sans Pro draws every character in: " .. item.text)
	end
	local toggled = 0
	for button, caption in pairs(e.tooltips) do
		if
			caption == "Show artwork · collision is unchanged"
			or caption == "Lock this layer and the layers inside it"
		then
			toggled += 1
			check(button.Text == "" and marked(button), "Show and Lock are drawn marks, not characters")
		end
	end
	check(toggled == 2 * (U.count(e.treeRows) + 1), "Every layer and the World heading drew Show and Lock")
	local fold = buttons(holder(e.layers, "Objects"))[1]
	check(fold.Text == "" and marked(fold), "A folder's fold control is a drawn chevron")
	local _, mapName = holder(e.header, "Room")
	check(marked(mapName), "The map name's list mark is drawn")
	local _, scope = holder(e.header, "This layer")
	check(marked(scope), "An options-bar chooser's list mark is drawn")
	local _, state = holder(form, "default")
	check(marked(state), "A Properties dropdown's list mark is drawn")
	local _, toggle = holder(form, "☐  Code mode")
	check(toggle ~= nil, "A toggle shows a ballot box that the font draws")
	-- Layers keeps its menu as a drawn mark; the painting column has no menu.
	for _, expected in ipairs({ { e.layerActions, 1 }, { e.library, 0 } }) do
		local panel, menus = expected[1], 0
		for _, button in ipairs(buttons(panel)) do
			if button.Text == "" and marked(button) then
				menus += 1
			end
		end
		check(menus == expected[2], "The " .. panel.Name .. " panel draws " .. expected[2] .. " menu mark(s)")
	end

	-- The Move tool has no auto-select setting. A click selects the instance under the pointer,
	-- even inside a folder; folders are selected in Layers.
	e = session(p, { tool = "move" })
	e:options()
	local options = {}
	for _, item in ipairs(texts(e.header)) do
		table.insert(options, item.text)
	end
	check(
		table.find(options, "Snap") and not table.concat(options, " "):find("Select ", 1, true),
		"The Move options bar keeps Snap and has no auto-select setting: " .. table.concat(options, " | ")
	)
	local Draw = require(S.DrawList)
	e.autoFolder = true
	e.drawList = Draw.build(p.library, room, 0, { editor = true })
	local crate
	for _, item in ipairs(e.drawList) do
		if item.nodeKey == "object/crate" then
			crate = item.bounds
		end
	end
	local click = {
		UserInputType = Enum.UserInputType.MouseButton1,
		UserInputState = Enum.UserInputState.Begin,
		Changed = signal(),
	}
	e:begin(Vector2.new((crate[1] + crate[3]) / 2, (crate[2] + crate[4]) / 2), click)
	check(
		table.concat(e.c.selection.nodes, " ") == "object/crate",
		"A Move click selects the crate, not its Objects folder: " .. table.concat(e.c.selection.nodes, " ")
	)
	e:finish(true)

	-- A selection switches both tabs to its kind, and Layers opens the folders that hold it,
	-- highlights it and scrolls it into view, without saving Collapsed or adding an Undo step.
	local active = Color3.fromRGB(43, 84, 125)
	e, history = session(p, { tab = "Terrain", height = 100 })
	e:refresh()
	check(e.treeRows["object/crate"] == nil, "The Terrain tab does not list the crate")
	e.browserPage = 3
	e.c:select({ nodes = { "object/crate" } })
	check(e.c.tab == "Objects" and e.browserPage == 1, "Selecting a crate in the Terrain tab switches to Objects")
	local row = e.treeRows["object/crate"]
	check(row ~= nil and row.BackgroundColor3 == active, "Layers opens the crate's folder and highlights the crate")
	check(
		#history == 0 and e.c:doc().map.tree["folder/objects"].collapsed == true,
		"Opening the folder for the selection saves nothing and adds no Undo step"
	)
	local top, at = row.Position.Y.Offset, e.layers.CanvasPosition.Y
	check(
		at > 0 and top >= at and top + 31 <= at + e.layers.AbsoluteSize.Y,
		"Layers scrolls the selected crate into view"
	)
	e.c:select({ nodes = { "object/hero" } })
	check(
		e.c.tab == "Characters" and e.treeRows["object/hero"] ~= nil,
		"Selecting a placed character switches to Characters"
	)
	e.c:select({ nodes = { "folder/objects" } })
	check(e.c.tab == "Characters", "Selecting a folder keeps the tab, because every tab lists folders")
	e.c:select({ nodes = { "layer/grass" } })
	check(
		e.c.tab == "Terrain" and e.treeRows["layer/grass"].BackgroundColor3 == active,
		"Selecting a tile layer switches to Terrain"
	)
	e.c.tab = "Objects"
	e.c:select({ nodes = {}, cells = { grass = { ["1:1"] = true } } })
	check(e.c.tab == "Terrain", "Selecting cells switches to Terrain")
	e.c:select({ nodes = { "object/crate", "object/hero" } })
	check(e.c.tab == "Characters", "Without a shown layer, the last selected layer picks the tab")
	e.c.tab = "Objects"
	e.c:select({ nodes = { "object/crate", "object/hero" } })
	check(e.c.tab == "Objects", "A mixed selection keeps a tab that already shows one of its layers")
	check(
		e.treeRows["object/crate"] and e.treeRows["object/crate"].BackgroundColor3 == active,
		"When the tab stays, Layers still draws and highlights the layer that it shows"
	)
	-- Folding a folder that is open only for the selection is session presentation too.
	e.c:select({ nodes = { "object/crate" } })
	buttons(holder(e.layers, "Objects"))[1].Activated:Fire()
	check(
		#history == 0 and e.treeRows["object/crate"] == nil and e.c:doc().map.tree["folder/objects"].collapsed == true,
		"Folding the opened folder hides the crate again without a command"
	)
	-- Choosing a tab clears the selection, so a tab never hides a selected layer.
	e.c:select({ nodes = { "object/crate" } })
	local _, terrainTab = holder(e.treeTabs, "Terrain")
	terrainTab.Activated:Fire()
	check(e.c.tab == "Terrain" and #e.c.selection.nodes == 0, "Choosing the Terrain tab clears the crate's selection")
	local _, addLayer = holder(e.layerActions, "+ Layer")
	e.c.tab = "Objects"
	addLayer.Activated:Fire()
	check(
		e.c.tab == "Terrain" and #e.c.selection.nodes == 1 and e.c.selection.nodes[1]:sub(1, 6) == "layer/",
		"A new tile layer is selected, and the selection brings the Terrain tab"
	)
	-- Large expanded trees retain every logical row but only materialize the viewport.
	local crowded = U.copy(p)
	local room = crowded.maps.room
	room.map.tree["folder/objects"].collapsed = nil
	for i = 1, 1000 do
		local id = "perf" .. i
		room.tileObjects[id] = U.copy(room.tileObjects.crate)
		room.tileObjects[id].id, room.tileObjects[id].name = id, id
		room.map.tree["object/" .. id] = { kind = "object", id = id, parent = "folder/objects", order = 100 + i }
	end
	local virtual = session(crowded, { height = 160 })
	virtual:treePanel()
	check(U.count(virtual.treeRows) < 16, "Expanded thousand-item tree materializes only nearby rows")
	check(U.count(virtual.treePositions) >= 1000, "Virtualized tree keeps all logical row positions")
	virtual.c:select({ nodes = { "object/perf1" } })
	check(
		virtual.treeRows["object/perf1"] and virtual.layers.CanvasPosition.Y > 1000,
		"Selecting an offscreen row scrolls, materializes and highlights it"
	)
	virtual.layers.CanvasPosition = Vector2.zero
	virtual:treePanel()
	check(
		not virtual.treeRows["object/perf1"] and virtual.c.selection.nodes[1] == "object/perf1",
		"Scrolling an item offscreen preserves its logical selection"
	)
	local libraryRefreshes = 0
	virtual.libraryPanel = function()
		libraryRefreshes += 1
	end
	virtual:refresh(nil, true)
	virtual:refresh("document", true)
	check(libraryRefreshes == 1, "Map-only controller refresh reuses the Library panel")
	virtual.c.project.libraryRevision += 1
	virtual:refresh("document", true)
	check(libraryRefreshes == 2, "A Library revision refreshes the Library panel")
	virtual:refresh("images", true)
	check(libraryRefreshes == 3, "Image readiness refreshes Library diagnostics")
	return n
end
return Tests
