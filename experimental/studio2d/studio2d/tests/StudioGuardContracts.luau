--# selene: allow(shadowing)
-- Stand-ins that fire events as Roblox Instances do. Only a session in Studio can prove the real
-- order of events, how Studio's selection behaves and how keys arrive.
local Tests = {}
function Tests.run(package, helpers)
	local decode = helpers.decode
	local S = package.Shared
	local M = require(S.Model)
	local Codec = require(S.Codec)
	local Transactions = require(S.Transactions)
	local Guard = require(package.Plugin.StudioGuard)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(fn, message)
		check(not pcall(fn), message)
	end
	local live = 0
	local function signal()
		local listeners, s = {}, {}
		function s:Connect(callback)
			local connection = { Connected = true }
			live += 1
			function connection:Disconnect()
				if self.Connected then
					self.Connected = false
					live -= 1
					listeners[self] = nil
				end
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
	local function instance(class, name, value)
		local data, children, changed = { ClassName = class, Name = name, Value = value }, {}, {}
		local events = {
			ChildAdded = signal(),
			ChildRemoved = signal(),
			DescendantAdded = signal(),
			DescendantRemoving = signal(),
		}
		local methods = { _children = children }
		function methods:IsA(kind)
			return kind == class
		end
		function methods:GetChildren()
			return table.clone(children)
		end
		function methods:GetDescendants()
			local result = {}
			for _, child in ipairs(children) do
				table.insert(result, child)
				for _, descendant in ipairs(child:GetDescendants()) do
					table.insert(result, descendant)
				end
			end
			return result
		end
		function methods:FindFirstChild(childName)
			for _, child in ipairs(children) do
				if child.Name == childName then
					return child
				end
			end
			return nil
		end
		function methods:GetPropertyChangedSignal(property)
			changed[property] = changed[property] or signal()
			return changed[property]
		end
		local node = {}
		setmetatable(node, {
			__index = function(_, key)
				if data[key] ~= nil or key == "Parent" or key == "Value" then
					return data[key]
				end
				return events[key] or methods[key]
			end,
			__newindex = function(_, key, item)
				if key == "Parent" then
					local old = data.Parent
					if old == item then
						return
					end
					local subtree = { node }
					for _, descendant in ipairs(node:GetDescendants()) do
						table.insert(subtree, descendant)
					end
					if old then
						local ancestor = old
						while ancestor do
							for _, descendant in ipairs(subtree) do
								ancestor.DescendantRemoving:Fire(descendant)
							end
							ancestor = ancestor.Parent
						end
						table.remove(old._children, table.find(old._children, node))
						old.ChildRemoved:Fire(node)
					end
					data.Parent = item
					if item then
						table.insert(item._children, node)
						item.ChildAdded:Fire(node)
						local ancestor = item
						while ancestor do
							for _, descendant in ipairs(subtree) do
								ancestor.DescendantAdded:Fire(descendant)
							end
							ancestor = ancestor.Parent
						end
					end
				else
					data[key] = item
				end
				if changed[key] then
					changed[key]:Fire()
				end
			end,
		})
		return node
	end
	local function store(entries)
		local root = instance("Folder", "Studio2DProject")
		for path, bytes in pairs(entries) do
			local parent, parts = root, string.split(path, "/")
			for i = 1, #parts - 1 do
				local child = parent:FindFirstChild(parts[i])
				if not child then
					child = instance("Folder", parts[i])
					child.Parent = parent
				end
				parent = child
			end
			instance("StringValue", parts[#parts], bytes).Parent = parent
		end
		return root
	end
	local function find(root, path)
		local node = root
		for _, part in ipairs(string.split(path, "/")) do
			node = node and node:FindFirstChild(part)
		end
		return node
	end

	-- Studio2DProject and backup membership changes that Studio2D did not make are reported.
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 8, 8, 16)
	p.startMapId = "room"
	local entries = Codec.pack(p)
	local server = instance("Folder", "ServerStorage")
	local root = store(entries)
	root.Parent = server
	local backups = instance("Folder", "Studio2DBackups")
	backups.Parent = server
	local backup = instance("Folder", "tx-one")
	backup.Parent = backups
	local selection = { items = { "Explorer item" }, sets = 0 }
	function selection:Get()
		return table.clone(self.items)
	end
	function selection:Set(items)
		self.sets += 1
		self.items = items
	end
	local queue, reports = {}, {}
	local guard = Guard.new({
		server = server,
		selection = selection,
		schedule = function(task)
			table.insert(queue, task)
		end,
		report = function(change)
			table.insert(reports, change or false)
		end,
	})
	local function flush()
		while queue[1] do
			table.remove(queue, 1)()
		end
	end
	local function latest()
		return reports[#reports]
	end
	flush()
	check(#reports == 0 and #queue == 0, "An accepted store reports nothing before a change")
	local map = find(root, "Maps/room")
	local header = find(root, "Maps/room/Metadata")
	header.Parent = nil
	check(#queue == 1, "A burst of instance events schedules one comparison")
	flush()
	check(
		latest() and latest().list[1] == "Removed Maps/room/Metadata" and latest().count == 1,
		"An outside removal of the map header is named"
	)
	header.Parent = map
	flush()
	check(latest() == false, "Undoing the outside removal clears the report")
	local tree = find(root, "Maps/room/Tree")
	local layer = find(root, "Maps/room/Tree/layer_ground")
	local saved = layer.Value
	header.Value = header.Value .. " "
	instance("StringValue", "folder_extra", "{}").Parent = tree
	guard:accept()
	local before = #reports
	flush()
	check(
		#reports == before + 1 and latest() == false,
		"Studio2D's own writes, accepted before the comparison, report nothing"
	)
	layer.Value = "{}"
	flush()
	check(latest() and latest().list[1] == "Changed Maps/room/Tree/layer_ground", "An outside value change is named")
	layer.Value = saved
	flush()
	check(latest() == false, "Restoring the value clears the report")
	layer.Name = "layer_moved"
	flush()
	check(
		latest() and latest().list[1] == "Moved Maps/room/Tree/layer_ground to Maps/room/Tree/layer_moved",
		"An outside rename is named as a move"
	)
	layer.Name = "layer_ground"
	flush()
	local copy = instance("StringValue", "layer_ground", saved)
	copy.Parent = tree
	flush()
	check(
		latest() and latest().list[1]:find("cannot be read: ", 1, true) and latest().list[1]:find("Duplicate", 1, true),
		"An outside duplicate that breaks the store layout is named"
	)
	copy.Parent = nil
	flush()
	check(latest() == false, "Removing the duplicate clears the report")
	backup.Parent = nil
	flush()
	check(latest() and latest().list[1] == "Removed backup tx-one", "An outside backup removal is named")
	backup.Parent = backups
	flush()
	check(latest() == false, "Putting the backup back clears the report")
	-- A Studio2D restore replaces the root; the guard follows the new root.
	local replaced = store(Codec.pack(p))
	root.Parent = nil
	replaced.Parent = server
	guard:accept()
	flush()
	check(latest() == false, "An accepted root replacement reports nothing")
	before = #reports
	find(root, "Maps/room/Metadata").Parent = nil
	flush()
	check(#reports == before and #queue == 0, "The detached old root is no longer watched")
	find(replaced, "Maps/room/Metadata").Parent = nil
	flush()
	check(latest() and latest().list[1] == "Removed Maps/room/Metadata", "The replacement root is watched")
	guard:clearSelection()
	check(selection.sets == 1 and #selection.items == 0, "The guard clears Studio's whole selection")
	guard:clearSelection()
	check(selection.sets == 1, "An empty selection is not set again")
	guard:destroy()
	check(live == 0, "Destroy releases every guard connection")
	find(replaced, "Maps/room/Layers/ground/Metadata").Parent = nil
	check(#queue == 0, "A destroyed guard schedules nothing")

	-- The controller stops editing on an outside change and resumes only after Undo or acknowledgment.
	local history = { canUndo = true, name = "DeleteSelectedAction" }
	local controller = helpers.loadIsolated(package.Plugin.Controller, {
		game = helpers.game({
			StudioTestService = { EditModeActive = true },
			ChangeHistoryService = {
				GetCanUndo = function()
					return history.canUndo, history.name
				end,
			},
			HttpService = {
				JSONDecode = function(_, bytes)
					return decode(bytes)
				end,
			},
		}),
		task = { defer = function() end },
	})
	local adapter = Transactions.memory(Codec.pack(p))
	local c = setmetatable({
		mode = "Edit",
		listeners = {},
		selection = { nodes = {} },
		saveReceipts = {},
		connections = {},
		importDrafts = {},
		importPlans = {},
	}, controller)
	c.tx = Transactions.new(adapter, { decode = decode })
	local fake = { accepts = 0, clears = 0, destroyed = 0 }
	function fake:accept()
		self.accepts += 1
	end
	function fake:clearSelection()
		self.clears += 1
	end
	function fake:destroy()
		self.destroyed += 1
	end
	c.guard = fake
	c:refresh()
	local rename = { { kind = "setMap", mapId = "room", patch = { name = "Renamed" } } }
	c:outsideChanged({ list = { "Removed Maps/room/Metadata" }, count = 1 })
	local message = c.outside and c.outside.message or ""
	check(
		message:find("Removed Maps/room/Metadata", 1, true)
			and message:find("Cmd+Z once", 1, true)
			and message:find("DeleteSelectedAction", 1, true)
			and message:find("still reads", 1, true),
		"The stop message names the change and the one Undo that restores it"
	)
	refuses(function()
		c:prepare(rename, "Rename")
	end, "An outside change stops editing")
	c:acknowledgeOutside()
	check(c.outside == nil and fake.accepts == 1, "Acknowledging a readable change accepts it and resumes")
	c.tx:cancel(c:prepare(rename, "Rename").id)
	local good = adapter.entries
	local damaged = table.clone(good)
	damaged["Maps/room/Metadata"] = nil
	adapter.entries = damaged
	c:outsideChanged({ list = { "Removed Maps/room/Metadata" }, count = 1 })
	check(
		c.outside.readable == false and c.outside.message:find("cannot be read", 1, true),
		"An unreadable store is reported as such"
	)
	refuses(function()
		c:acknowledgeOutside()
	end, "An unreadable store cannot be acknowledged")
	adapter.entries = good
	c:outsideChanged(nil)
	check(
		c.outside == nil and c.problem == nil and c.message:find("undone", 1, true),
		"Undoing the outside change resumes editing"
	)
	history.name = "Studio2D.tx-last"
	c:outsideChanged({ list = { "Changed Maps/room/Metadata" }, count = 1 })
	check(
		c.outside.message:find("Undo will not restore it", 1, true),
		"The message does not promise Undo when Studio's newest step is a Studio2D edit"
	)
	c:historyMoved("Studio2D.tx-last")
	check(fake.clears == 1 and fake.accepts == 1, "A Studio2D history step cannot accept a pending outside change")
	c.storage = {
		recover = function() end,
	}
	c:recover("tx-any")
	check(c.outside == nil and fake.accepts == 2, "Recovery is a Studio2D write and clears the stop")
	c:historyMoved("Studio2D.tx-last")
	check(fake.clears == 2 and fake.accepts == 3, "A Studio2D history step clears Studio's selection and is accepted")
	c:historyMoved("DeleteSelectedAction")
	check(fake.clears == 2 and fake.accepts == 3, "An outside history step is left to the comparison")
	c:execute(rename, "Rename")
	check(fake.accepts == 4 and c.project.maps.room.map.name == "Renamed", "A Studio2D commit accepts its own state")
	local renamed = adapter.entries
	adapter.entries = damaged
	c:outsideChanged({ list = { "Removed Maps/room/Metadata" }, count = 1 })
	c.storage.restore = function()
		adapter.entries = renamed
	end
	c:restoreBackup("tx-saved", "reviewed-manifest")
	check(
		c.outside == nil and c.problem == nil and fake.accepts == 5,
		"A reviewed restore is a Studio2D write and clears the stop"
	)
	c:guardStudioSelection()
	check(fake.clears == 3, "Editor input reaches the selection guard")
	c:destroy()
	check(fake.destroyed == 1, "Destroying the controller releases its guard")
	return n
end
return Tests
