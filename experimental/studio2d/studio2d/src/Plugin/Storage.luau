-- Writes the project to ServerStorage.Studio2DProject. One commit is one Undo step in Studio, and
-- a failed commit puts the old state back. A large change keeps a backup first, which Recovery can
-- restore.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ServerStorage = game:GetService("ServerStorage")

local Shared = script.Parent.Parent.Shared
local Codec = require(Shared.Codec)
local NativeStore = require(Shared.NativeStore)
local Hash = require(Shared.SHA256)
local U = require(Shared.Util)
local Storage = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Storage.__index = Storage
local function folder(name, parent)
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end
local function at(root, path, create)
	local components = string.split(path, "/")
	local parent = root
	for i = 1, #components - 1 do
		local child = parent:FindFirstChild(components[i])
		if not child then
			if not create then
				return nil
			end
			child = folder(components[i], parent)
		end
		assert(child:IsA("Folder"), "Storage path contains a value")
		parent = child
	end
	return parent, components[#components]
end
local function put(root, path, bytes)
	local parent, name = at(root, path, bytes ~= nil)
	if not parent then
		return
	end
	local value = parent:FindFirstChild(name)
	if bytes == nil then
		if value then
			value.Parent = nil
		end
		return
	end
	if not value then
		value = Instance.new("StringValue")
		value.Name = name
		value.Value = bytes
		value.Parent = parent
	else
		assert(value:IsA("StringValue"), "Storage leaf is not a StringValue")
		value.Value = bytes
	end
end
local function capture(root)
	local snapshot = { root = root, nodes = {}, members = {} }
	if root then
		local nodes = { root }
		for _, child in ipairs(root:GetDescendants()) do
			table.insert(nodes, child)
		end
		for _, node in ipairs(nodes) do
			snapshot.members[node] = true
			table.insert(
				snapshot.nodes,
				{ node = node, parent = node.Parent, value = if node:IsA("StringValue") then node.Value else nil }
			)
		end
	end
	return snapshot
end
local function restore(server, snapshot)
	local current = server:FindFirstChild("Studio2DProject")
	if current and current ~= snapshot.root then
		current.Parent = nil
	end
	if snapshot.root then
		for _, node in ipairs(snapshot.root:GetDescendants()) do
			if not snapshot.members[node] then
				node.Parent = nil
			end
		end
		for _, entry in ipairs(snapshot.nodes) do
			entry.node.Parent = entry.parent
			if entry.value ~= nil then
				entry.node.Value = entry.value
			end
		end
	end
end
local function pruneEmpty(root)
	local children = root:GetChildren()
	for _, child in ipairs(children) do
		if child:IsA("Folder") then
			pruneEmpty(child)
			if #child:GetChildren() == 0 then
				child.Parent = nil
			end
		end
	end
end
function Storage.new(options)
	options = options or {}
	return setmetatable({
		server = options.server or ServerStorage,
		history = options.history or ChangeHistoryService,
		options = options,
	}, Storage)
end
function Storage:read()
	local root = self.server:FindFirstChild("Studio2DProject")
	return NativeStore.entries(root), root
end
function Storage:pending()
	local root = self.server:FindFirstChild("Studio2DProject")
	local marker = root and root:FindFirstChild("PendingCommit")
	return marker and marker:IsA("StringValue") and marker.Value or nil
end
function Storage:prune(backups, keep)
	local complete, removed = {}, {}
	for _, backup in ipairs(backups:GetChildren()) do
		if
			backup ~= keep
			and backup:GetAttribute("Studio2DTransaction") == true
			and backup:GetAttribute("Complete") == true
		then
			table.insert(complete, backup)
		end
	end
	table.sort(complete, function(a, b)
		local aa, bb = a:GetAttribute("CreatedAt") or 0, b:GetAttribute("CreatedAt") or 0
		return if aa == bb then a.Name < b.Name else aa < bb
	end)
	while #complete > 7 do
		local old = table.remove(complete, 1)
		table.insert(removed, old)
		old.Parent = nil
	end
	return removed
end
function Storage:commit(plan)
	local current, root = self:read()
	assert(
		root == plan.identity and Codec.manifest(current or {}) == plan.beforeHash,
		"Project changed before native commit"
	)
	local before = capture(root)
	local stamp = if self.options.now then self.options.now() else DateTime.now().UnixTimestampMillis
	self.lastStamp = math.max(stamp, (self.lastStamp or 0) + 0.001)
	local backup = folder(plan.id, nil)
	backup:SetAttribute("Studio2DTransaction", true)
	backup:SetAttribute("CreatedAt", self.lastStamp)
	local metadata = Instance.new("StringValue")
	metadata.Name = "Manifest"
	metadata.Value = U.encode({
		id = plan.id,
		digest = plan.digest,
		before = plan.beforeHash,
		after = plan.afterHash,
		existed = root ~= nil,
	})
	metadata.Parent = backup
	local pre = if root then root:Clone() else folder("Before", nil)
	pre.Name = "Before"
	pre.Parent = backup
	local acquired = self.history:TryBeginRecording("Studio2D." .. plan.id, plan.label)
	if not acquired then
		backup:Destroy()
		error("Studio history is busy; retry after the current action finishes")
	end
	local oldBackups = self.server:FindFirstChild("Studio2DBackups")
	local backups = oldBackups
	local pruned = {}
	local ok, problem = xpcall(function()
		if backups then
			assert(backups:IsA("Folder"), "Backup path is occupied")
		else
			backups = folder("Studio2DBackups", self.server)
		end
		assert(not backups:FindFirstChild(plan.id), "Transaction backup ID already exists")
		backup.Parent = backups
		if not root then
			root = folder("Studio2DProject", self.server)
			root:SetAttribute("Studio2DOwned", true)
		end
		local marker = Instance.new("StringValue")
		marker.Name = "PendingCommit"
		marker.Value = plan.id
		marker.Parent = root
		for i, change in ipairs(plan.changes) do
			put(root, change.path, change.after)
			if self.options.afterWrite then
				self.options.afterWrite(i)
			end
		end
		pruneEmpty(root)
		assert(Codec.manifest(NativeStore.entries(root, plan.id)) == plan.afterHash, "Native postimage differs")
		marker.Parent = nil
		backup:SetAttribute("Complete", true)
		pruned = self:prune(backups, backup)
		self.history:FinishRecording(acquired, Enum.FinishRecordingOperation.Commit)
	end, debug.traceback)
	if not ok then
		pcall(function()
			self.history:FinishRecording(acquired, Enum.FinishRecordingOperation.Cancel)
		end)
		local restored, restoreProblem = pcall(function()
			restore(self.server, before)
			for _, old in ipairs(pruned) do
				old.Parent = oldBackups
			end
			if not oldBackups and backups then
				backups.Parent = nil
			end
			local entries, identity = self:read()
			assert(
				identity == before.root and Codec.manifest(entries or {}) == plan.beforeHash,
				"Preimage or root identity differs"
			)
		end)
		if restored then
			backup.Parent = nil
		else
			if backups then
				backups.Parent = self.server
				backup.Parent = backups
			end
			local active = self.server:FindFirstChild("Studio2DProject") or folder("Studio2DProject", self.server)
			local marker = active:FindFirstChild("PendingCommit") or Instance.new("StringValue")
			marker.Name = "PendingCommit"
			marker.Value = plan.id
			marker.Parent = active
			error(
				tostring(problem)
					.. "; restore failed: "
					.. tostring(restoreProblem)
					.. ". Recover transaction "
					.. plan.id,
				0
			)
		end
		error(problem, 0)
	end
end
-- A backup's saved preimage must still match its recorded manifest and pass the reader.
local function preimage(backup, decode)
	assert(backup and backup:GetAttribute("Studio2DTransaction"), "Recovery transaction is missing")
	local manifest = decode(backup.Manifest.Value)
	local before = backup.Before
	local entries = if manifest.existed then NativeStore.entries(before) else nil
	assert(Codec.manifest(entries or {}) == manifest.before, "Recovery preimage is damaged")
	if entries then
		Codec.unpack(entries, decode)
	end
	return manifest, before
end
-- Replace the project root inside one native recording; a failure puts the old root back.
local function replaceRoot(self, root, replacement, name, label, staged, rollback)
	local recording = self.history:TryBeginRecording(name, label)
	assert(recording, "Studio history is busy")
	local ok, problem = pcall(function()
		root.Parent = nil
		if staged then
			staged()
		end
		if replacement then
			replacement.Parent = self.server
		end
		self.history:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end)
	if not ok then
		pcall(function()
			self.history:FinishRecording(recording, Enum.FinishRecordingOperation.Cancel)
		end)
		if replacement then
			replacement.Parent = nil
		end
		if rollback then
			rollback()
		end
		root.Parent = self.server
		error(problem, 0)
	end
end
function Storage:recover(transactionId, decode)
	local backups = self.server:FindFirstChild("Studio2DBackups")
	local manifest, before = preimage(backups and backups:FindFirstChild(transactionId), decode)
	local root = self.server:FindFirstChild("Studio2DProject")
	local marker = root and root:FindFirstChild("PendingCommit")
	assert(marker and marker.Value == transactionId, "Project no longer has this pending transaction")
	local replacement = if manifest.existed then before:Clone() else nil
	if replacement then
		replacement.Name = "Studio2DProject"
	end
	replaceRoot(self, root, replacement, "Studio2D.Recover", "Recover Studio2D transaction")
end
local function unpending(self)
	local root = self.server:FindFirstChild("Studio2DProject")
	assert(root, "No Studio2D project to restore")
	assert(not root:FindFirstChild("PendingCommit"), "Recover the interrupted transaction first")
	return root, NativeStore.entries(root)
end
local function listed(paths)
	table.sort(paths)
	return { count = #paths, paths = { table.unpack(paths, 1, math.min(#paths, 8)) } }
end
-- What restoring each complete backup would do to the current store. Writes nothing.
function Storage:review(decode)
	local _, current = unpending(self)
	local backups = self.server:FindFirstChild("Studio2DBackups")
	local complete = {}
	for _, backup in ipairs(backups and backups:GetChildren() or {}) do
		if backup:GetAttribute("Studio2DTransaction") == true and backup:GetAttribute("Complete") == true then
			table.insert(complete, backup)
		end
	end
	table.sort(complete, function(a, b)
		local aa, bb = a:GetAttribute("CreatedAt") or 0, b:GetAttribute("CreatedAt") or 0
		return if aa == bb then a.Name > b.Name else aa > bb
	end)
	local review = { manifest = Codec.manifest(current), backups = {} }
	for _, backup in ipairs(complete) do
		local item = { id = backup.Name, createdAt = backup:GetAttribute("CreatedAt") }
		local ok, problem = pcall(function()
			local manifest, before = preimage(backup, decode)
			assert(manifest.existed, "This backup saved no project")
			item.restoredFrom = manifest.restoredFrom
			local saved = NativeStore.entries(before)
			local removes, restores, changes = {}, {}, {}
			for path, bytes in pairs(current) do
				if saved[path] == nil then
					table.insert(removes, path)
				elseif saved[path] ~= bytes then
					table.insert(changes, path)
				end
			end
			for path in pairs(saved) do
				if current[path] == nil then
					table.insert(restores, path)
				end
			end
			item.removes, item.restores, item.changes = listed(removes), listed(restores), listed(changes)
		end)
		item.restorable = ok
		item.problem = if ok then nil else tostring(problem)
		table.insert(review.backups, item)
	end
	return review
end
-- Replace the current store with one complete backup's exact preimage, staging the current store first.
function Storage:restore(backupId, decode, expected, restoreId)
	local root, current = unpending(self)
	assert(Codec.manifest(current) == expected, "Project changed since the restore review; review it again")
	local backups = self.server:FindFirstChild("Studio2DBackups")
	local backup = backups and backups:FindFirstChild(backupId)
	assert(backup and backup:GetAttribute("Complete") == true, "Choose a complete Studio2D backup")
	local manifest, before = preimage(backup, decode)
	assert(manifest.existed, "This backup saved no project")
	assert(U.id(restoreId) and not backups:FindFirstChild(restoreId), "Transaction backup ID already exists")
	local replacement = before:Clone()
	replacement.Name = "Studio2DProject"
	local stamp = if self.options.now then self.options.now() else DateTime.now().UnixTimestampMillis
	self.lastStamp = math.max(stamp, (self.lastStamp or 0) + 0.001)
	local staged = folder(restoreId, nil)
	staged:SetAttribute("Studio2DTransaction", true)
	staged:SetAttribute("CreatedAt", self.lastStamp)
	local record = Instance.new("StringValue")
	record.Name = "Manifest"
	record.Value = U.encode({
		id = restoreId,
		digest = Hash.hex(U.encode({ kind = "restore", backupId = backupId, expected = expected })),
		before = expected,
		after = manifest.before,
		existed = true,
		restoredFrom = backupId,
	})
	record.Parent = staged
	local pruned = {}
	replaceRoot(self, root, replacement, "Studio2D." .. restoreId, "Restore Studio2D backup", function()
		root.Name = "Before"
		root.Parent = staged
		staged.Parent = backups
		staged:SetAttribute("Complete", true)
		pruned = self:prune(backups, staged)
	end, function()
		for _, old in ipairs(pruned) do
			old.Parent = backups
		end
		staged.Parent = nil
		root.Name = "Studio2DProject"
	end)
end
Storage.readEntries = NativeStore.entries
return Storage
