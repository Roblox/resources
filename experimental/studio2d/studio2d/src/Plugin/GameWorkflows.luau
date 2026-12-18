-- The editor's dialogs for a map's game data: new map, map properties, view, bands, spawns, exits,
-- movement and play data, and the starter script that connects a game to the runtime.
local HttpService = game:GetService("HttpService")

local S = script.Parent.Parent.Shared
local U = require(S.Util)
local T = require(S.Transform)
local Tree = require(S.Tree)
local TreeView = require(script.Parent.TreeView)

local GameWorkflows = {}
function GameWorkflows.script(mapId, objectId)
	return 'local ReplicatedStorage = game:GetService("ReplicatedStorage")\n\n'
		.. "local TileMap = require(ReplicatedStorage.Studio2D.TileMap)\nlocal map = TileMap.Load("
		.. U.encode(mapId)
		.. ")\nlocal object = map:GetObject("
		.. U.encode(objectId)
		.. ")\nlocal connection = map:OnInteract(object.Id, function(player)\n    -- Use object:SetState(...), object:MoveTo(x, y), or map:Travel(player, spawn).\nend)"
end
function GameWorkflows.brief(project, mapId, selection, description, note, placeId)
	local doc = assert(project.maps[mapId], "Select a map before preparing a brief")
	assert(type(note) == "string" and #note <= 4096, "Keep the behavior request within 4096 bytes")
	local selected = {}
	local objects = {}
	for _, key in ipairs(Tree.descendants(doc, selection.nodes or {}, true)) do
		local node = doc.map.tree[key]
		if node.kind == "object" and not selected[node.id] then
			selected[node.id] = true
			local object = doc.tileObjects[node.id]
			table.insert(objects, { id = object.id, key = object.key, name = object.name, state = object.state })
		end
	end
	assert(#objects > 0 and #objects <= 128, "Select 1–128 instances for a behavior brief")
	table.sort(objects, function(a, b)
		return a.id < b.id
	end)
	local bindings, exits = {}, {}
	for id, binding in pairs(doc.map.bindings) do
		if selected[binding.objectId] then
			bindings[id] = U.copy(binding)
		end
	end
	for id, exit in pairs(doc.map.exits) do
		if selected[exit.objectId] or exit.requires and selected[exit.requires.objectId] then
			exits[id] = U.copy(exit)
		end
	end
	local context = {
		placeId = placeId,
		mapId = mapId,
		mapRevision = doc.revision,
		projectRevision = project.revision,
		libraryRevision = project.libraryRevision,
		instances = objects,
		bindings = bindings,
		exits = exits,
		capabilities = U.copy(description),
		request = note,
	}
	local text = "Studio2D behavior brief\nRead the current scene and selection before preparing changes. Instance transforms use world art pixels. This brief does not authorize overwriting newer state.\n\n"
		.. U.encode(context)
	assert(#text <= 64000, "This brief exceeds 64 KiB; select fewer instances")
	return text
end
local function id(prefix)
	return prefix .. HttpService:GenerateGUID(false)
end
local function choices(records, label, empty)
	local result = if empty then { { value = "", label = empty } } else {}
	for _, key in ipairs(U.keys(records)) do
		table.insert(result, { value = key, label = label and label(records[key], key) or key })
	end
	return result
end
function GameWorkflows.extend(E, ui)
	function E:newMapDialog()
		local draft = { name = "Untitled map", view = "top", width = 32, length = 24, cellSize = 16 }
		self:draftForm("New map", function(f)
			f:field("Name", draft.name, function(v)
				draft.name = v
			end)
			f:choice(
				"View",
				draft.view,
				{ { value = "top", label = "Top-down" }, { value = "side", label = "Side view" } },
				function(v)
					draft.view = v
				end
			)
			for _, entry in ipairs({
				{ "Width (cells)", "width" },
				{ "Height (cells)", "length" },
				{
					"Cell pixels",
					"cellSize",
				},
			}) do
				f:field(entry[1], draft[entry[2]], function(v)
					draft[entry[2]] = v
				end, true)
			end
			f:save("Create map", function()
				local mapId = id("map-")
				local op = U.copy(draft)
				op.kind = "createMap"
				op.id = mapId
				self.c:execute({
					op,
					{
						kind = "setSpawn",
						mapId = mapId,
						id = "entry",
						record = { u = math.floor(draft.width / 2), v = math.floor(draft.length / 2) },
					},
					{ kind = "setMap", mapId = mapId, patch = { defaultSpawn = "entry" } },
				}, "Create map")
				self.c:switch(mapId)
				self:fit()
			end)
		end)
	end
	function E:mapPropertiesDialog()
		local doc = self.c:doc()
		self:dataDialog("Map properties", doc.map, function(_, properties)
			self.c:execute(
				{ { kind = "setMap", mapId = doc.id, patch = { properties = properties } } },
				"Edit map properties"
			)
		end, false)
	end
	function E:changeView(view)
		local doc = self.c:doc()
		if doc.map.view == view then
			return
		end
		self:draftForm("Change map view", function(f)
			f:label(
				if view == "side"
					then "Side view uses cell collision and tree order. Resolve Block/Open colliders, deck art and Together groups before changing view."
					else "Top-down uses continuous shape collision and base sorting. Remove side cell collision overrides and movement settings before changing view.",
				92
			)
			f:save("Change view", function()
				self.c:execute({
					{
						kind = "setMap",
						mapId = doc.id,
						patch = { view = view },
						clear = if view == "top" then { "movement" } else nil,
					},
				}, "Change map view")
			end)
		end)
	end
	function E:bandDialog(key)
		local doc = self.c:doc()
		local node = doc.map.tree[key]
		assert(node and not node.world, "World stays between Ground and Foreground; move the other layers instead")
		-- In the order of the headings in Layers. Side-view instances stay in World.
		local bands = if doc.map.view == "top" or node.kind ~= "object" then { 2, 1, 0 } else { 1 }
		local options = {}
		for _, band in ipairs(bands) do
			table.insert(options, { value = band, label = TreeView.band(doc.map.view, band) })
		end
		self:choose("Change draw band", options, nil, function(band)
			local parent, before = TreeView.headingDrop(doc, band)
			self.c:execute(
				{ { kind = "moveNodes", mapId = doc.id, keys = { key }, parent = parent, before = before } },
				"Change draw band"
			)
		end)
	end
	function E:codeDialog(object)
		local doc = self.c:doc()
		self.code = true
		self:draftForm("Code hookup · " .. object.name, function(f)
			f:label(
				"Bindings run on the server when the nearest eligible object is interacted with. Moving the artwork preserves its identity.",
				66
			)
			f:action("New interaction…", function(_, close)
				close()
				self:bindingDialog(object)
			end)
			f:action("Copy brief for an agent…", function(_, close)
				close()
				self:codeBrief()
			end)
			for _, key in ipairs(U.keys(doc.map.bindings)) do
				local binding = doc.map.bindings[key]
				if binding.objectId == object.id then
					f:action(key .. " · " .. #binding.actions .. " actions", function(_, close)
						close()
						self:bindingDialog(object, key)
					end)
				end
			end
			f:heading("Server script")
			local source = GameWorkflows.script(doc.id, object.id)
			local box = ui.node("TextBox", f.body, {
				Text = source,
				Position = UDim2.fromOffset(10, f.y),
				Size = UDim2.new(1, -20, 0, 170),
				BackgroundColor3 = ui.color.field,
				TextColor3 = ui.color.text,
				Font = Enum.Font.Code,
				TextSize = 13,
				MultiLine = true,
				ClearTextOnFocus = false,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
			})
			box.Focused:Connect(function()
				self.typing = box
			end)
			box.FocusLost:Connect(function()
				if self.typing == box then
					self.typing = nil
				end
			end)
			f.y += 182
			f:label("Map: " .. doc.id .. "\nInstance: " .. object.id .. "\nKey: " .. object.key, 70)
		end, 740, 650)
	end
	function E:codeBrief()
		self:dialog("Behavior brief", function(body)
			local y, note = self:field(body, "Requested behavior", self.behaviorNote or "", 0, function() end)
			ui.text(
				body,
				"Select and copy the text below. It updates with the current selection and revision.",
				UDim2.fromOffset(10, y),
				UDim2.new(1, -20, 0, 44),
				15
			).TextWrapped =
				true
			local box = ui.node("TextBox", body, {
				Text = "",
				TextEditable = false,
				ClearTextOnFocus = false,
				MultiLine = true,
				TextWrapped = true,
				Position = UDim2.fromOffset(10, y + 50),
				Size = UDim2.new(1, -20, 0, 30),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundColor3 = ui.color.field,
				TextColor3 = ui.color.text,
				BorderSizePixel = 0,
				Font = Enum.Font.Code,
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
			})
			local overlay = self.modal
			local function refresh()
				if self.destroyed or self.modal ~= overlay then
					return
				end
				self.behaviorNote = note.Text
				local ok, value = pcall(
					GameWorkflows.brief,
					self.c.project,
					self.c.mapId,
					self.c.selection,
					self.c:describe(),
					note.Text,
					game.PlaceId
				)
				box.Text = if ok then value else tostring(value):match("^[^\n]+") or tostring(value)
			end
			note:GetPropertyChangedSignal("Text"):Connect(refresh)
			self.modalCleanup = self.c:onChange(refresh)
			refresh()
		end, 820, 700)
	end
	function E:bindingDialog(object, bindingId)
		local doc = self.c:doc()
		local draft = U.copy(
			bindingId and doc.map.bindings[bindingId]
				or { objectId = object.id, trigger = "interact", radius = 1.5, actions = {} }
		)
		local bindingKey = bindingId or id("binding-")
		local function newAction(kind, objectId)
			local target = doc.tileObjects[objectId or object.id]
			if kind == "state" then
				return { kind = kind, objectId = target.id, state = target.state }
			elseif kind == "move" then
				local x, y = T.anchor(target, doc.map.cellSize)
				return { kind = kind, objectId = target.id, x = x, y = y }
			elseif kind == "show" then
				return { kind = kind, objectId = target.id, visible = true }
			else
				local exitId = U.keys(doc.map.exits)[1]
				assert(exitId, "Add an exit first")
				return { kind = "exit", exitId = exitId, enabled = true }
			end
		end
		self:draftForm("Interaction · " .. object.name, function(f)
			f:field("Radius (cells)", draft.radius or 1.5, function(v)
				draft.radius = v
			end, true)
			f:choice("While in state", draft.requiresState or "", choices(object.states, nil, "Any state"), function(v)
				draft.requiresState = if v ~= "" then v else nil
			end)
			f:toggle("Run once per server", draft.once == true, function(v)
				draft.once = v
			end)
			for i, action in ipairs(draft.actions) do
				f:heading("Action " .. i)
				f:choice("Do", action.kind, {
					{ value = "state", label = "Change state" },
					{ value = "move", label = "Move instance" },
					{ value = "show", label = "Show / hide" },
					{ value = "exit", label = "Enable / disable exit" },
				}, function(v)
					draft.actions[i] = newAction(v, action.objectId)
				end)
				if action.kind == "exit" then
					f:choice(
						"Exit",
						action.exitId,
						choices(doc.map.exits, function(exit, key)
							return exit.name or key
						end),
						function(v)
							action.exitId = v
						end
					)
					f:toggle("Enabled", action.enabled, function(v)
						action.enabled = v
					end)
				else
					f:choice(
						"Instance",
						action.objectId,
						choices(doc.tileObjects, function(o)
							return o.name
						end),
						function(v)
							draft.actions[i] = newAction(action.kind, v)
						end
					)
					local target = doc.tileObjects[action.objectId]
					if action.kind == "state" then
						f:choice("State", action.state, choices(target.states), function(v)
							action.state = v
						end)
					elseif action.kind == "show" then
						f:toggle("Visible", action.visible, function(v)
							action.visible = v
						end)
					else
						f:field("World X (pixels)", action.x, function(v)
							action.x = v
						end, true)
						f:field("World Y (pixels)", action.y, function(v)
							action.y = v
						end, true)
					end
				end
				if i > 1 then
					f:action("Move earlier", function(show)
						draft.actions[i - 1], draft.actions[i] = draft.actions[i], draft.actions[i - 1]
						show()
					end)
				end
				f:action("Remove action", function(show)
					table.remove(draft.actions, i)
					show()
				end)
			end
			if #draft.actions < 16 then
				f:action("Add action", function(show)
					table.insert(draft.actions, newAction("state"))
					show()
				end)
			end
			f:save("Save interaction", function()
				self.c:execute(
					{ { kind = "bindBehavior", mapId = doc.id, id = bindingKey, record = draft } },
					"Edit interaction"
				)
			end)
			if bindingId then
				f:save("Delete interaction", function()
					self.c:execute(
						{ { kind = "bindBehavior", mapId = doc.id, id = bindingId, remove = true } },
						"Delete interaction"
					)
				end)
			end
		end)
	end
	function E:spawnDialog(spawnId)
		local doc = self.c:doc()
		local draft = U.copy(
			spawnId and doc.map.spawns[spawnId]
				or { u = math.floor(doc.map.width / 2), v = math.floor(doc.map.length / 2) }
		)
		local key = spawnId or "entry"
		local default = spawnId == doc.map.defaultSpawn or doc.map.defaultSpawn == nil
		self:draftForm(if spawnId then "Edit spawn" else "New spawn", function(f)
			if not spawnId then
				f:field("Name", key, function(v)
					key = v
				end)
			else
				f:label(spawnId)
			end
			f:field("Column", draft.u, function(v)
				draft.u = v
			end, true)
			f:field("Row", draft.v, function(v)
				draft.v = v
			end, true)
			f:toggle("Default arrival", default, function(v)
				default = v
			end)
			f:save("Save spawn", function()
				assert(spawnId or not doc.map.spawns[key], "A spawn with that name already exists")
				local ops = { { kind = "setSpawn", mapId = doc.id, id = key, record = draft } }
				if default then
					table.insert(ops, { kind = "setMap", mapId = doc.id, patch = { defaultSpawn = key } })
				elseif key == doc.map.defaultSpawn then
					table.insert(ops, { kind = "setMap", mapId = doc.id, patch = {}, clear = { "defaultSpawn" } })
				end
				self.c:execute(ops, "Edit spawn")
			end)
			if spawnId then
				f:save("Delete unused spawn", function()
					local ops = { { kind = "setSpawn", mapId = doc.id, id = spawnId, remove = true } }
					if doc.map.defaultSpawn == spawnId then
						table.insert(ops, { kind = "setMap", mapId = doc.id, patch = {}, clear = { "defaultSpawn" } })
					end
					self.c:execute(ops, "Delete spawn")
				end)
			end
		end)
	end
	function E:exitDialog(object, exitId)
		local doc = self.c:doc()
		local key = exitId or id("exit-")
		local draft = U.copy(exitId and doc.map.exits[exitId] or {
			name = "Exit",
			objectId = object and object.id,
			u = math.clamp(object and object.u or math.floor(doc.map.width / 2), 0, doc.map.width - 1),
			v = math.clamp(object and object.v or math.floor(doc.map.length / 2), 0, doc.map.length - 1),
			w = 1,
			h = 1,
			targetMap = doc.id,
			targetSpawn = doc.map.defaultSpawn or U.keys(doc.map.spawns)[1],
			mode = "interact",
		})
		local catalog = self.c:mapCatalog()
		self:draftForm("Map exit", function(f)
			f:field("Name", draft.name or "Exit", function(v)
				draft.name = v
			end)
			f:choice(
				"Trigger",
				draft.mode,
				{ { value = "walk", label = "Walk into area" }, { value = "interact", label = "Interact nearby" } },
				function(v)
					draft.mode = v
				end
			)
			f:choice(
				"Attached instance",
				draft.objectId or "",
				choices(doc.tileObjects, function(o)
					return o.name
				end, "None"),
				function(v)
					draft.objectId = if v ~= "" then v else nil
				end
			)
			for _, entry in ipairs({
				{ "Column", "u" },
				{ "Row", "v" },
				{ "Width (cells)", "w" },
				{
					"Height (cells)",
					"h",
				},
			}) do
				f:field(entry[1], draft[entry[2]], function(v)
					draft[entry[2]] = v
				end, true)
			end
			f:choice(
				"Destination map",
				draft.targetMap,
				choices(catalog, function(map)
					return map.name
				end),
				function(v)
					draft.targetMap = v
					local spawns = self.c:spawnCatalog(v)
					draft.targetSpawn = U.keys(spawns)[1]
				end
			)
			local spawns = self.c:spawnCatalog(draft.targetMap)
			f:choice("Destination spawn", draft.targetSpawn, choices(spawns), function(v)
				draft.targetSpawn = v
			end)
			if not next(spawns) then
				f:label("Add a spawn in the destination map before saving this exit.", 48)
			end
			f:toggle("Enabled", draft.enabled ~= false, function(v)
				draft.enabled = v
			end)
			f:choice(
				"Requires instance",
				draft.requires and draft.requires.objectId or "",
				choices(doc.tileObjects, function(o)
					return o.name
				end, "No state requirement"),
				function(v)
					draft.requires = if v ~= "" then { objectId = v, state = doc.tileObjects[v].state } else nil
				end
			)
			if draft.requires then
				f:choice(
					"Required state",
					draft.requires.state,
					choices(doc.tileObjects[draft.requires.objectId].states),
					function(v)
						draft.requires.state = v
					end
				)
			end
			f:save("Save exit", function()
				self.c:execute({ { kind = "setExit", mapId = doc.id, id = key, record = draft } }, "Edit exit")
			end)
			if exitId then
				f:save("Delete exit", function()
					self.c:execute({ { kind = "setExit", mapId = doc.id, id = key, remove = true } }, "Delete exit")
				end)
			end
		end)
	end
	function E:playDataDialog()
		local doc = self.c:doc()
		self:draftForm("Spawns and exits", function(f)
			f:heading("Spawns")
			for _, key in ipairs(U.keys(doc.map.spawns)) do
				local spawn = doc.map.spawns[key]
				f:action(
					key
						.. " · "
						.. spawn.u
						.. ", "
						.. spawn.v
						.. (if key == doc.map.defaultSpawn then " · default" else ""),
					function(_, close)
						close()
						self:spawnDialog(key)
					end
				)
			end
			f:action("Add spawn…", function(_, close)
				close()
				self:spawnDialog()
			end)
			f:heading("Exits")
			for _, key in ipairs(U.keys(doc.map.exits)) do
				local exit = doc.map.exits[key]
				f:action(exit.name or key, function(_, close)
					close()
					self:exitDialog(nil, key)
				end)
			end
			f:action("Add exit…", function(_, close)
				close()
				self:exitDialog()
			end)
		end)
	end
	function E:movementDialog()
		local doc = self.c:doc()
		assert(doc.map.view == "side", "Top-down movement is four cells per second")
		local defaults = { walkSpeed = 4, jumpSpeed = 10, gravity = 26, maxFallSpeed = 24, climbSpeed = 3 }
		local draft = U.copy(doc.map.movement or defaults)
		self:draftForm("Side-view movement", function(f)
			for _, entry in ipairs({
				{ "Walk speed", "walkSpeed" },
				{ "Jump speed", "jumpSpeed" },
				{ "Gravity", "gravity" },
				{ "Fall speed limit", "maxFallSpeed" },
				{ "Climb speed", "climbSpeed" },
			}) do
				f:field(entry[1], draft[entry[2]] or defaults[entry[2]], function(v)
					draft[entry[2]] = v
				end, true)
			end
			f:label("Speeds are cells per second. Gravity is cells per second squared.")
			f:save("Apply movement", function()
				self.c:execute({ { kind = "setMap", mapId = doc.id, patch = { movement = draft } } }, "Edit movement")
			end)
		end)
	end
end
return GameWorkflows
