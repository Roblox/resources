-- Set Dress: edits to the live map during a play test. This module checks each edit, keeps the
-- session's own Undo and Redo, and prepares the save that brings the edits back to the project.
local U = require(script.Parent.Util)
local Commands = require(script.Parent.Commands)
local M = require(script.Parent.Model)
local Codec = require(script.Parent.Codec)
local Hash = require(script.Parent.SHA256)
local Collision = require(script.Parent.Collision)
local Snapshots = require(script.Parent.Snapshots)
local Semantic = require(script.Parent.Semantic)
local Dress = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Dress.__index = Dress

function Dress.new(baseline, session, owner, options)
	return setmetatable({
		baseline = U.freeze(U.copy(baseline)),
		overlay = U.copy(baseline),
		session = session,
		owner = owner,
		sequence = 0,
		undoStack = {},
		redoStack = {},
		receipts = {},
		receiptOrder = {},
		locked = false,
		bytes = 0,
		allocations = 0,
		options = options or {},
		manifest = Codec.manifest(Codec.pack(baseline)),
	}, Dress)
end
function Dress:check(owner, session, sequence)
	assert(owner == self.owner and session == self.session, "Set Dress belongs to another author/session")
	assert(not self.locked, "Set Dress is locked for save")
	assert(sequence == self.sequence + 1, "Out-of-sequence Set Dress command")
end
function Dress:retry(owner, session, sequence, digest)
	assert(owner == self.owner and session == self.session, "Set Dress belongs to another author/session")
	local receipt = self.receipts[sequence]
	if receipt then
		assert(receipt.digest == digest, "Dress sequence already consumed by another command")
		return U.copy(receipt.report)
	end
	return nil
end
function Dress:record(sequence, digest, report)
	self.sequence = sequence
	self.receipts[sequence] = { digest = digest, report = U.copy(report) }
	table.insert(self.receiptOrder, sequence)
	if #self.receiptOrder > 128 then
		self.receipts[table.remove(self.receiptOrder, 1)] = nil
	end
end
function Dress:validate(candidate, previous)
	M.validate(candidate)
	for id, doc in pairs(candidate.maps) do
		if not U.equal(doc, previous.maps[id]) then
			Collision.build(candidate, doc)
			Snapshots.pages(candidate, id, self.session, false)
			Snapshots.pages(candidate, id, self.session, true)
		end
	end
	if self.options.validate then
		self.options.validate(candidate, previous)
	end
end
local function bump(live, changed)
	local maps = {}
	for _, d in ipairs(changed) do
		if d.path[1] == "maps" then
			maps[d.path[2]] = true
		end
	end
	for id in pairs(maps) do
		if live.maps[id] then
			live.maps[id].revision += 1
		end
	end
end
function Dress:prepare(live, operations, owner, session, sequence)
	self:check(owner, session, sequence)
	assert(#self.undoStack < 1024, "Save or undo before adding more than 1024 dress gestures")
	U.list(operations, 1, 4096, "Dress operations")
	for _, op in ipairs(operations) do
		Commands.validateOperation(op)
		assert(Commands.dress[op.kind] and op.mapId, "This command is Edit-only")
		assert(op.kind ~= "replaceArtwork" or op.scope ~= "project", "Project Replace is Edit-only")
	end
	local allocated = {}
	local serial = 0
	local function allocate(prefix)
		serial += 1
		allocated[serial] = allocated[serial] or prefix .. self.session .. "-" .. (self.allocations + serial)
		return allocated[serial]
	end
	local overlay, report = Commands.apply(self.overlay, operations, { allocate = allocate })
	serial = 0
	local nextLive, liveReport = Commands.apply(live, operations, { allocate = allocate })
	local authored = U.diff(self.overlay, overlay)
	local observed = U.diff(live, nextLive)
	local paths = Semantic.paths(live, operations, observed)
	local entry = {
		sequence = sequence,
		operations = U.copy(operations),
		allocated = allocated,
		authored = authored,
		live = observed,
		liveBefore = Semantic.capture(live, paths),
		liveAfter = Semantic.capture(nextLive, paths),
		baselinePaths = Semantic.paths(self.overlay, operations, authored),
	}
	local bytes = #U.encode(entry)
	assert(self.bytes + bytes <= 4 * 1024 * 1024, "Dress draft exceeds 4 MiB; save or undo")
	entry.bytes = bytes
	report.live = liveReport
	report.reviewRequired = report.reviewRequired or liveReport.reviewRequired
	report.digest = Hash.hex(U.encode({ report = report, sequence = sequence, preconditions = entry.liveBefore }))
	bump(nextLive, observed)
	self:validate(overlay, self.overlay)
	self:validate(nextLive, live)
	return { overlay = overlay, live = nextLive, entry = entry, report = report }
end
function Dress:preview(live, operations, owner, session, sequence)
	return self:prepare(live, operations, owner, session, sequence).report
end
function Dress:apply(live, operations, owner, session, sequence, reviewDigest)
	local digest = Hash.hex(U.encode({ action = "apply", operations = operations, reviewDigest = reviewDigest }))
	local receipt = self:retry(owner, session, sequence, digest)
	if receipt then
		return live, receipt
	end
	local plan = self:prepare(live, operations, owner, session, sequence)
	assert(
		not plan.report.reviewRequired or reviewDigest == plan.report.digest,
		"Review the live change report before applying"
	)
	-- Every potentially failing model/geometry/wire check precedes journal mutation.
	local entry = plan.entry
	if #entry.authored > 0 or #entry.live > 0 then
		self.allocations += #entry.allocated
		self.bytes += entry.bytes
		self.redoStack = {}
		table.insert(self.undoStack, entry)
	end
	self.overlay = plan.overlay
	self:record(sequence, digest, plan.report)
	return plan.live, plan.report
end
function Dress:history(live, owner, session, sequence, inverse)
	local digest = Hash.hex(inverse and "undo" or "redo")
	local receipt = self:retry(owner, session, sequence, digest)
	if receipt then
		return live, receipt
	end
	self:check(owner, session, sequence)
	local source = if inverse then self.undoStack else self.redoStack
	local destination = if inverse then self.redoStack else self.undoStack
	local entry = assert(source[#source], if inverse then "Nothing to undo" else "Nothing to redo")
	Semantic.check(live, if inverse then entry.liveAfter else entry.liveBefore)
	local nextLive = U.applyDelta(live, entry.live, inverse)
	local overlay = U.applyDelta(self.overlay, entry.authored, inverse)
	bump(nextLive, entry.live)
	self:validate(overlay, self.overlay)
	self:validate(nextLive, live)
	assert(inverse or self.bytes + entry.bytes <= 4 * 1024 * 1024, "Dress draft exceeds 4 MiB")
	table.remove(source)
	table.insert(destination, entry)
	self.overlay = overlay
	self.bytes += (if inverse then -entry.bytes else entry.bytes)
	local report = { history = if inverse then "undo" else "redo" }
	self:record(sequence, digest, report)
	return nextLive, report
end
function Dress:undo(live, owner, session, sequence)
	return self:history(live, owner, session, sequence, true)
end
function Dress:redo(live, owner, session, sequence)
	return self:history(live, owner, session, sequence, false)
end
function Dress:save(owner, session)
	assert(owner == self.owner and session == self.session, "Set Dress belongs to another author/session")
	if self.saved then
		return self.saved
	end
	local operations, paths = {}, {}
	for _, entry in ipairs(self.undoStack) do
		table.insert(operations, { operations = entry.operations, allocated = entry.allocated })
		for _, path in ipairs(entry.baselinePaths) do
			paths[U.encode(path)] = path
		end
	end
	local ordered = {}
	for _, key in ipairs(U.keys(paths)) do
		table.insert(ordered, paths[key])
	end
	local payload = {
		format = 2,
		session = self.session,
		author = self.owner,
		sequence = self.sequence,
		baseline = self.manifest,
		libraryRevision = self.baseline.libraryRevision,
		libraryHash = Hash.hex(U.encode(self.baseline.library)),
		delta = U.diff(self.baseline, self.overlay),
		guards = Semantic.capture(self.baseline, ordered),
		operations = operations,
	}
	local bytes = U.encode(payload)
	assert(#bytes <= 4 * 1024 * 1024 - 80, "Dress save exceeds 4 MiB")
	payload.hash = Hash.hex(bytes)
	self.locked = true
	self.saved = U.freeze(payload)
	return self.saved
end
function Dress.validateSave(payload)
	U.fields(
		payload,
		U.set("format session author sequence baseline libraryRevision libraryHash delta guards operations hash"),
		"Dress save"
	)
	assert(
		payload.format == 2
			and U.id(payload.session)
			and U.integer(payload.sequence, 0, 1000000)
			and U.finite(payload.author),
		"Invalid dress save"
	)
	local copy = U.copy(payload)
	local hash = copy.hash
	copy.hash = nil
	local bytes = U.encode(copy)
	assert(#bytes <= 4 * 1024 * 1024 and Hash.hex(bytes) == hash, "Incomplete or changed dress save")
	U.list(payload.delta, 0, 65536, "Dress field deltas")
	U.list(payload.guards, 0, 65536, "Dress guards")
	U.list(payload.operations, 0, 1024, "Dress gestures")
	local function path(p)
		U.list(p, 3, 32, "Dress field path")
		assert(p[1] == "maps" and U.id(p[2]) and p[3] ~= "revision", "Dress payload changes an Edit-only field")
	end
	for _, d in ipairs(payload.delta) do
		U.fields(d, U.set("path before after"), "Dress delta")
		path(d.path)
		for _, value in ipairs({ d.before, d.after }) do
			U.fields(value, U.set("present value"), "Dress Presence")
			assert(type(value.present) == "boolean" and value.present == (value.value ~= nil), "Invalid Dress Presence")
		end
	end
	for _, g in ipairs(payload.guards) do
		U.fields(g, U.set("path value"), "Dress guard")
		path(g.path)
	end
	return true
end
return Dress
