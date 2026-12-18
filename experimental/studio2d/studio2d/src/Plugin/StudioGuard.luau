-- Studio's own commands also write the saved project. Keep Studio's selection empty
-- under Studio2D input, and report every store change Studio2D did not write or accept.
local NativeStore = require(script.Parent.Parent.Shared.NativeStore)
local Guard = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Guard.__index = Guard
local PROJECT, BACKUPS, LISTED = "Studio2DProject", "Studio2DBackups", 8

local function snapshot(server)
	local root = server:FindFirstChild(PROJECT)
	local state = { root = root, backups = {} }
	if root then
		local marker = root:FindFirstChild("PendingCommit")
		local pending = if marker and marker:IsA("StringValue") then marker.Value else nil
		local ok, entries = pcall(NativeStore.entries, root, pending)
		if ok then
			state.entries = entries
		else
			state.problem = tostring(entries)
		end
	end
	local backups = server:FindFirstChild(BACKUPS)
	for _, backup in ipairs(backups and backups:GetChildren() or {}) do
		state.backups[backup.Name] = true
	end
	return state
end

local function sorted(set)
	local list = {}
	for key in pairs(set) do
		table.insert(list, key)
	end
	table.sort(list)
	return list
end

-- One line per difference, in a stable order.
local function differences(before, after)
	local lines = {}
	if before.root ~= after.root then
		table.insert(lines, if after.root then "Replaced the project folder" else "Removed the project folder")
	end
	if after.problem and after.problem ~= before.problem then
		table.insert(lines, "The store layout cannot be read: " .. after.problem)
	end
	if before.entries and after.entries then
		local removed, added = {}, {}
		for path, bytes in pairs(before.entries) do
			if after.entries[path] == nil then
				removed[path] = bytes
			end
		end
		for path, bytes in pairs(after.entries) do
			if before.entries[path] == nil then
				added[path] = bytes
			end
		end
		local addedPaths, byBytes = sorted(added), {}
		for _, path in ipairs(addedPaths) do
			byBytes[added[path]] = byBytes[added[path]] or {}
			table.insert(byBytes[added[path]], path)
		end
		for _, path in ipairs(sorted(removed)) do
			local moved = byBytes[removed[path]] and table.remove(byBytes[removed[path]], 1)
			if moved then
				added[moved] = nil
				table.insert(lines, "Moved " .. path .. " to " .. moved)
			else
				table.insert(lines, "Removed " .. path)
			end
		end
		for _, path in ipairs(addedPaths) do
			if added[path] then
				table.insert(lines, "Added " .. path)
			end
		end
		local changed = {}
		for path, bytes in pairs(before.entries) do
			if after.entries[path] ~= nil and after.entries[path] ~= bytes then
				changed[path] = true
			end
		end
		for _, path in ipairs(sorted(changed)) do
			table.insert(lines, "Changed " .. path)
		end
	end
	for _, name in ipairs(sorted(before.backups)) do
		if not after.backups[name] then
			table.insert(lines, "Removed backup " .. name)
		end
	end
	for _, name in ipairs(sorted(after.backups)) do
		if not before.backups[name] then
			table.insert(lines, "Added backup " .. name)
		end
	end
	return lines
end

function Guard.new(options)
	local self = setmetatable({
		server = options.server,
		selection = options.selection,
		schedule = options.schedule or task.defer,
		report = options.report,
		connections = {},
		bound = {},
		nodes = {},
	}, Guard)
	local function serverChild(child)
		if child.Name == PROJECT or child.Name == BACKUPS then
			self:dirty()
		end
	end
	table.insert(self.connections, self.server.ChildAdded:Connect(serverChild))
	table.insert(self.connections, self.server.ChildRemoved:Connect(serverChild))
	self:accept()
	return self
end
function Guard:watch(node)
	if self.nodes[node] then
		return
	end
	local function dirty()
		self:dirty()
	end
	local list = {
		node:GetPropertyChangedSignal("Name"):Connect(dirty),
		node:GetPropertyChangedSignal("Parent"):Connect(dirty),
	}
	if node:IsA("StringValue") then
		table.insert(list, node:GetPropertyChangedSignal("Value"):Connect(dirty))
	end
	self.nodes[node] = list
end
function Guard:unwatch(node)
	for _, connection in ipairs(self.nodes[node] or {}) do
		connection:Disconnect()
	end
	self.nodes[node] = nil
end
function Guard:unbind()
	for node in pairs(self.nodes) do
		self:unwatch(node)
	end
	for _, connection in ipairs(self.bound) do
		connection:Disconnect()
	end
	self.bound, self.root, self.backups = {}, nil, nil
end
function Guard:rebind()
	local root, backups = self.server:FindFirstChild(PROJECT), self.server:FindFirstChild(BACKUPS)
	if self.root == root and self.backups == backups then
		return
	end
	self:unbind()
	self.root, self.backups = root, backups
	if root then
		self:watch(root)
		for _, node in ipairs(root:GetDescendants()) do
			self:watch(node)
		end
		table.insert(
			self.bound,
			root.DescendantAdded:Connect(function(node)
				self:watch(node)
				self:dirty()
			end)
		)
		table.insert(
			self.bound,
			root.DescendantRemoving:Connect(function(node)
				self:unwatch(node)
				self:dirty()
			end)
		)
	end
	if backups then
		self:watch(backups)
		for _, backup in ipairs(backups:GetChildren()) do
			self:watch(backup)
		end
		table.insert(
			self.bound,
			backups.ChildAdded:Connect(function(backup)
				self:watch(backup)
				self:dirty()
			end)
		)
		table.insert(
			self.bound,
			backups.ChildRemoved:Connect(function(backup)
				self:unwatch(backup)
				self:dirty()
			end)
		)
	end
end
-- Changes arrive in bursts; one deferred comparison covers each burst.
function Guard:dirty()
	if self.destroyed or self.pending then
		return
	end
	self.pending = true
	self.schedule(function()
		self.pending = false
		if not self.destroyed then
			self:check()
		end
	end)
end
-- Studio2D wrote this state or accepted it from its own history step.
function Guard:accept()
	self:rebind()
	self.accepted = snapshot(self.server)
end
function Guard:check()
	self:rebind()
	local lines = differences(self.accepted, snapshot(self.server))
	if self.report then
		self.report(
			if lines[1] then { list = { table.unpack(lines, 1, math.min(#lines, LISTED)) }, count = #lines } else nil
		)
	end
end
function Guard:clearSelection()
	if self.selection and #self.selection:Get() > 0 then
		self.selection:Set({})
	end
end
function Guard:destroy()
	self.destroyed = true
	self:unbind()
	for _, connection in ipairs(self.connections) do
		connection:Disconnect()
	end
	self.connections = {}
end
return Guard
