-- Real Lune Roblox Instances with an injected history adapter; Studio's own Undo is not part of these checks.
local Tests = {}
function Tests.run(package, helpers)
	local decode = helpers.decode
	local S = package.Shared
	local U = require(S.Util)
	local Codec = require(S.Codec)
	local Transactions = require(S.Transactions)
	local Storage = require(package.Plugin.Storage)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(fn, message)
		local ok = pcall(fn)
		check(not ok, message)
	end
	local function history()
		local h = { active = false, commits = 0 }
		function h:TryBeginRecording()
			if self.busy then
				return nil
			end
			assert(not self.active, "Recording overlap")
			self.active = true
			return "recording"
		end
		function h:FinishRecording(_, operation)
			if operation == Enum.FinishRecordingOperation.Commit and self.failFinish then
				error("Injected native finish failure")
			end
			if operation == Enum.FinishRecordingOperation.Commit then
				self.commits += 1
			end
			self.active = false
		end
		return h
	end
	local server = Instance.new("Folder")
	server.Name = "ServerStorage"
	local unrelated = Instance.new("Folder")
	unrelated.Name = "DeveloperContent"
	unrelated.Parent = server
	local h = history()
	local options = {
		server = server,
		history = h,
		now = function()
			return 1
		end,
	}
	local storage = Storage.new(options)
	local tx = Transactions.new(storage, { decode = decode })
	local initial =
		tx:prepare({ { kind = "createMap", id = "room", name = "Room", width = 16, length = 16 } }, "Fresh project")
	tx:commit(initial.id, initial.digest)
	local bytes, root = storage:read()
	local hash = Codec.manifest(bytes)
	local original = {}
	for _, node in ipairs(root:GetDescendants()) do
		original[node] = node.Parent
	end
	local plan = tx:prepare({
		{ kind = "setMap", mapId = "room", patch = { name = "Changed" } },
		{
			kind = "setProject",
			patch = { camera = { cellsHigh = 20 } },
		},
	}, "Multiple records")
	for failAt = 1, #plan.changes do
		options.afterWrite = function(index)
			if index == failAt then
				error("Injected write " .. index)
			end
		end
		refuses(function()
			tx:commit(plan.id, plan.digest)
		end, "Every staged-write fault refuses commit")
		local current, identity = storage:read()
		check(
			identity == root and Codec.manifest(current) == hash,
			"Write fault restores exact bytes and root identity"
		)
		check(#root:GetDescendants() == U.count(original), "Write fault restores exact descendant membership")
		for node, parent in pairs(original) do
			check(node.Parent == parent, "Write fault restores each original Instance parent")
		end
		check(
			unrelated.Parent == server and storage:pending() == nil,
			"Rollback preserves developer content and clears its pending marker"
		)
	end
	options.afterWrite = nil
	h.failFinish = true
	refuses(function()
		tx:commit(plan.id, plan.digest)
	end, "History finish failure refuses the whole transaction")
	check(
		Codec.manifest(storage:read()) == hash and not h.active,
		"Finish failure restores the preimage and cancels recording"
	)
	h.failFinish = false
	h.busy = true
	refuses(function()
		tx:commit(plan.id, plan.digest)
	end, "Busy native history does not write")
	check(Codec.manifest(storage:read()) == hash, "Busy history keeps the exact preimage")
	h.busy = false
	local receipt = tx:commit(plan.id, plan.digest)
	check(
		receipt.manifest == Codec.manifest(storage:read()) and root == server:FindFirstChild("Studio2DProject"),
		"Retry commits the same plan without replacing its root"
	)
	local count = h.commits
	tx:commit(plan.id, plan.digest)
	check(h.commits == count, "Duplicate transaction delivery makes no second recording")
	-- Completed owned backups are bounded; unrelated and pending backups are kept.
	local backups = server:FindFirstChild("Studio2DBackups")
	local ownerBackup = Instance.new("Folder")
	ownerBackup.Name = "OwnerBackup"
	ownerBackup.Parent = backups
	local pendingBackup = Instance.new("Folder")
	pendingBackup.Name = "pending"
	pendingBackup:SetAttribute("Studio2DTransaction", true)
	pendingBackup.Parent = backups
	for i = 1, 10 do
		local nextPlan = tx:prepare({ { kind = "setMap", mapId = "room", patch = { name = "Room " .. i } } }, "Rename")
		tx:commit(nextPlan.id, nextPlan.digest)
	end
	local completed = 0
	for _, backup in ipairs(backups:GetChildren()) do
		if backup:GetAttribute("Studio2DTransaction") and backup:GetAttribute("Complete") then
			completed += 1
		end
	end
	check(
		completed == 8 and ownerBackup.Parent == backups and pendingBackup.Parent == backups,
		"Pruning retains eight complete backups plus unrelated and pending data"
	)
	local members = {}
	for _, backup in ipairs(backups:GetChildren()) do
		members[backup] = true
	end
	local bad = tx:prepare(
		{ { kind = "setMap", mapId = "room", patch = { name = "Rollback pruning" } } },
		"Fault after pruning"
	)
	local prior = Codec.manifest(storage:read())
	h.failFinish = true
	refuses(function()
		tx:commit(bad.id, bad.digest)
	end, "Failure after pruning rolls back")
	h.failFinish = false
	check(Codec.manifest(storage:read()) == prior, "Pruning rollback restores project bytes")
	for backup in pairs(members) do
		check(backup.Parent == backups, "Pruned backup membership is restored on failure")
	end
	-- Recovery uses a verified exact preimage and refuses a damaged one.
	local recovery =
		tx:prepare({ { kind = "setMap", mapId = "room", patch = { name = "Interrupted" } } }, "Recoverable write")
	tx:commit(recovery.id, recovery.digest)
	local marker = Instance.new("StringValue")
	marker.Name = "PendingCommit"
	marker.Value = recovery.id
	marker.Parent = root
	refuses(function()
		storage:read()
	end, "Readers refuse a mixed pending project")
	local beforeBackup = backups:FindFirstChild(recovery.id)
	local manifest = beforeBackup.Manifest.Value
	beforeBackup.Manifest.Value = "{}"
	refuses(function()
		storage:recover(recovery.id, decode)
	end, "Damaged recovery manifest cannot restore")
	beforeBackup.Manifest.Value = manifest
	storage:recover(recovery.id, decode)
	check(
		Codec.manifest(storage:read()) == recovery.beforeHash and storage:pending() == nil,
		"Recovery restores exact stored bytes"
	)
	check(unrelated.Parent == server, "Recovery preserves unrelated content")
	-- A failed first commit leaves no authored project or backup container.
	local empty = Instance.new("Folder")
	local freshOptions = {
		server = empty,
		history = history(),
		now = function()
			return 1
		end,
		afterWrite = function()
			error("First-write failure")
		end,
	}
	local fresh = Storage.new(freshOptions)
	local freshTx = Transactions.new(fresh, { decode = decode })
	local freshPlan = freshTx:prepare({ { kind = "createMap", id = "fresh", name = "Fresh" } }, "First write")
	refuses(function()
		freshTx:commit(freshPlan.id, freshPlan.digest)
	end, "Failed initial transaction is atomic")
	check(
		empty:FindFirstChild("Studio2DProject") == nil and empty:FindFirstChild("Studio2DBackups") == nil,
		"Failed initial write restores original absence"
	)
	-- An outside header delete names its owner; a reviewed backup restore is exact and staged.
	local outside = Instance.new("Folder")
	outside.Name = "ServerStorage"
	local oh = history()
	local stamp = 0
	local rs = Storage.new({
		server = outside,
		history = oh,
		now = function()
			stamp += 1
			return stamp
		end,
	})
	local rtx = Transactions.new(rs, { decode = decode })
	local function commitOps(operations, label)
		local next = rtx:prepare(operations, label)
		rtx:commit(next.id, next.digest)
		return next
	end
	local first = commitOps({ { kind = "createMap", id = "room", name = "Room", width = 16, length = 16 } }, "Fresh")
	commitOps({ { kind = "setMap", mapId = "room", patch = { name = "Second" } } }, "Rename")
	local last = commitOps({ { kind = "createLayer", mapId = "room", id = "upper", name = "Upper" } }, "Add layer")
	local live = outside.Studio2DProject
	live.Maps.room.Metadata.Parent = nil
	local readOk, readProblem = pcall(function()
		rtx:read()
	end)
	check(
		not readOk
			and tostring(readProblem):find("Missing storage header: map Maps/room has ", 1, true)
			and not tostring(readProblem):find("Unknown storage entry", 1, true),
		"A header removed outside Studio2D is reported by its map owner"
	)
	local review = rs:review(decode)
	local newest, oldest = review.backups[1], review.backups[#review.backups]
	check(
		#review.backups == 3 and newest.id == last.id and newest.restorable,
		"Review lists every complete backup, newest first"
	)
	check(
		newest.restores.count == 1
			and newest.restores.paths[1] == "Maps/room/Metadata"
			and newest.removes.count == 2
			and newest.removes.paths[1] == "Maps/room/Layers/upper/Metadata",
		"Review lists what the newest restore puts back and removes"
	)
	check(
		oldest.id == first.id and not oldest.restorable and oldest.problem:find("saved no project", 1, true),
		"A backup of an absent project is listed but not restorable"
	)
	refuses(function()
		rs:restore(oldest.id, decode, review.manifest, "tx-restore-absent")
	end, "Restoring an absent-project backup is refused")
	local middle = outside.Studio2DBackups[review.backups[2].id]
	local savedProject = middle.Before.Project.Value
	middle.Before.Project.Value = savedProject .. " "
	local damaged = rs:review(decode)
	check(
		not damaged.backups[2].restorable and damaged.backups[2].problem:find("damaged", 1, true),
		"Review marks a backup whose preimage no longer matches its manifest"
	)
	refuses(function()
		rs:restore(middle.Name, decode, damaged.manifest, "tx-restore-damaged")
	end, "A damaged backup cannot be restored")
	middle.Before.Project.Value = savedProject
	local stray = Instance.new("StringValue")
	stray.Name, stray.Value, stray.Parent = "Stray", "{}", live
	refuses(function()
		rs:restore(newest.id, decode, review.manifest, "tx-restore-stale")
	end, "A restore after the store changed since its review is refused")
	stray:Destroy()
	local backupCount = #outside.Studio2DBackups:GetChildren()
	oh.busy = true
	refuses(function()
		rs:restore(newest.id, decode, review.manifest, "tx-restore-busy")
	end, "Busy native history restores nothing")
	oh.busy, oh.failFinish = false, true
	refuses(function()
		rs:restore(newest.id, decode, review.manifest, "tx-restore-fail")
	end, "A failed native finish rolls the restore back")
	oh.failFinish = false
	check(
		outside.Studio2DProject == live
			and live.Name == "Studio2DProject"
			and Codec.manifest(Storage.readEntries(live)) == review.manifest
			and #outside.Studio2DBackups:GetChildren() == backupCount
			and not oh.active,
		"Refused restores keep the current store, every backup and no staged copy"
	)
	local recordings = oh.commits
	rs:restore(newest.id, decode, review.manifest, "tx-restore-ok")
	local restored = outside.Studio2DProject
	check(oh.commits == recordings + 1, "One restore is one native recording")
	check(
		restored ~= live
			and Codec.manifest(Storage.readEntries(restored))
				== decode(outside.Studio2DBackups[newest.id].Manifest.Value).before,
		"Restore writes the backup's exact preimage"
	)
	check(rtx:read().maps.room.map.name == "Second", "The restored project reads again")
	local staged = outside.Studio2DBackups["tx-restore-ok"]
	local stagedManifest = decode(staged.Manifest.Value)
	check(
		staged:GetAttribute("Complete") == true
			and stagedManifest.restoredFrom == newest.id
			and stagedManifest.before == review.manifest
			and live.Parent == staged
			and Codec.manifest(Storage.readEntries(live)) == review.manifest,
		"The replaced store stays byte-exact as a staged backup"
	)
	local pendingMarker = Instance.new("StringValue")
	pendingMarker.Name, pendingMarker.Value, pendingMarker.Parent = "PendingCommit", "tx-other", restored
	refuses(function()
		rs:review(decode)
	end, "Review waits for interrupted-transaction recovery")
	refuses(function()
		rs:restore(newest.id, decode, Codec.manifest(Storage.readEntries(restored, "tx-other")), "tx-restore-pending")
	end, "Restore waits for interrupted-transaction recovery")
	pendingMarker:Destroy()
	outside:Destroy()
	server:Destroy()
	empty:Destroy()
	return n
end
return Tests
