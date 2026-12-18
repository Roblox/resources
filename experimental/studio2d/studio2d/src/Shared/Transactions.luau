-- Prepares and commits changes to the project. Prepare applies commands to a copy, checks the whole
-- result and encodes it. Commit checks that the project did not change in the meantime, then
-- writes. A plan that is out of date or that failed writes nothing.
local U = require(script.Parent.Util)
local M = require(script.Parent.Model)
local Codec = require(script.Parent.Codec)
local Commands = require(script.Parent.Commands)
local Collision = require(script.Parent.Collision)
local Hash = require(script.Parent.SHA256)
local Snapshots = require(script.Parent.Snapshots)
local Requirements = require(script.Parent.Requirements)
local Transactions = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Transactions.__index = Transactions

function Transactions.new(adapter, options)
	options = options or {}
	return setmetatable({
		adapter = adapter,
		options = options,
		plans = {},
		receipts = {},
		receiptOrder = {},
		generation = 0,
		high = { project = 0, library = 0, maps = {} },
		serial = 0,
		readViews = {},
	}, Transactions)
end
function Transactions:id(prefix)
	self.serial += 1
	return prefix .. (if self.options.guid then self.options.guid() else tostring(self.serial))
end
function Transactions:remember(project, entries, identity)
	if not self.options.readCache then
		return
	end
	U.freeze(project)
	local bytes = 0
	for path, value in pairs(entries) do
		bytes += #path + #value
	end
	-- Two recent exact-byte views, each bounded by 8 MiB. History outside that
	-- window decodes normally and may reuse only equal immutable owners.
	if bytes > 8 * 1024 * 1024 then
		table.clear(self.readViews)
		return
	end
	table.insert(
		self.readViews,
		1,
		{ identity = identity, entries = table.freeze(table.clone(entries)), project = project }
	)
	while #self.readViews > 2 do
		table.remove(self.readViews)
	end
end
function Transactions:read()
	local entries, identity = self.adapter:read()
	local p
	if self.options.readCache and entries then
		for i, view in ipairs(self.readViews) do
			if view.identity == identity and U.equal(view.entries, entries) then
				p = view.project
				table.remove(self.readViews, i)
				table.insert(self.readViews, 1, view)
				break
			end
		end
	end
	self.lastReadCacheHit = p ~= nil
	if not p then
		local previous = self.readViews[1]
		p = if entries
			then Codec.unpack(
				entries,
				self.options.decode,
				nil,
				if previous and previous.identity == identity then previous.project else nil,
				self.options.readCache
			)
			else M.project()
		if self.options.readCache and entries then
			self:remember(p, entries, identity)
		end
	end
	self.high.project = math.max(self.high.project, p.revision)
	self.high.library = math.max(self.high.library, p.libraryRevision)
	for id, d in pairs(p.maps) do
		self.high.maps[id] = math.max(self.high.maps[id] or 0, d.revision)
	end
	return p, entries or {}, identity
end
function Transactions:invalidate()
	self.generation += 1
	self.plans = {}
end
function Transactions:prepare(operations, label, expected, returnDelta)
	for id, plan in pairs(self.plans) do
		if plan.generation ~= self.generation or os.clock() - plan.created > 300 then
			self.plans[id] = nil
		end
	end
	if U.count(self.plans) >= 8 then
		local oldest
		for id, plan in pairs(self.plans) do
			if not oldest or plan.created < self.plans[oldest].created then
				oldest = id
			end
		end
		self.plans[oldest] = nil
	end
	local generation = self.generation
	local p, before, identity = self:read()
	expected = expected or {}
	assert(not expected.revision or expected.revision == p.revision, "Stale project revision")
	assert(not expected.libraryRevision or expected.libraryRevision == p.libraryRevision, "Stale Library revision")
	for id, revision in pairs(expected.maps or {}) do
		assert(p.maps[id] and p.maps[id].revision == revision, "Stale map revision: " .. id)
	end
	local candidate, report
	if returnDelta then
		candidate = U.applyDelta(p, returnDelta)
		report = { created = {}, removed = {}, reviewRequired = false }
	else
		candidate, report = Commands.apply(p, operations, {
			allocate = function(prefix)
				return self:id(prefix)
			end,
			importPlans = self.options.importPlans,
		})
	end
	local delta = U.diff(p, candidate)
	local maps = {}
	local libraryChanged = not U.equal(p.library, candidate.library)
	for id, d in pairs(candidate.maps) do
		if not U.equal(p.maps[id], d) then
			maps[id] = true
			d.revision = (self.high.maps[id] or 0) + 1
		end
	end
	for id in pairs(p.maps) do
		if not candidate.maps[id] then
			maps[id] = true
		end
	end
	local projectChanged = libraryChanged
		or U.count(maps) > 1
		or not U.equal(p.startMapId, candidate.startMapId)
		or not U.equal(p.camera, candidate.camera)
	for id in pairs(maps) do
		if not p.maps[id] or not candidate.maps[id] then
			projectChanged = true
		end
	end
	if libraryChanged then
		candidate.libraryRevision = self.high.library + 1
	end
	if projectChanged then
		candidate.revision = self.high.project + 1
	end
	M.validate(candidate)
	if self.options.preflight then
		self.options.preflight(candidate, p, operations)
	end
	-- Geometry is derived, never another stored collision representation.
	for id, d in pairs(candidate.maps) do
		if maps[id] or libraryChanged then
			Collision.build(candidate, d)
			Snapshots.pages(candidate, id, "preflight", false)
			Snapshots.pages(candidate, id, "preflight", true)
		end
	end
	local after = if #delta == 0 then before else Codec.pack(candidate, true)
	local id = self:id("tx-")
	local digest = Hash.hex(U.encode(operations))
	local plan = {
		id = id,
		label = label or "Studio2D edit",
		digest = digest,
		created = os.clock(),
		generation = generation,
		identity = identity,
		before = before,
		after = after,
		beforeHash = Codec.manifest(before),
		afterHash = Codec.manifest(after),
		candidate = candidate,
		delta = delta,
		report = report,
		maps = maps,
		libraryChanged = libraryChanged,
		beforeRevision = p.revision,
		beforeLibraryRevision = p.libraryRevision,
		changes = Codec.difference(before, after),
		required = Requirements.from(candidate),
	}
	U.freeze(plan)
	self.plans[id] = plan
	return plan
end
function Transactions:cancel(id)
	self.plans[id] = nil
end
function Transactions:commit(id, digest, reviewDigest)
	local receipt = self.receipts[id]
	if receipt then
		assert(receipt.digest == digest, "Transaction ID already consumed with another digest")
		return receipt
	end
	local plan = assert(self.plans[id], "Plan expired or was cancelled; prepare again")
	assert(plan.digest == digest, "Plan digest differs")
	assert(plan.generation == self.generation and os.clock() - plan.created <= 300, "Plan expired; prepare again")
	assert(
		not plan.report.reviewRequired or reviewDigest == plan.report.digest,
		"Review the change report before applying"
	)
	local observed, identity = self.adapter:read()
	observed = observed or {}
	assert(
		identity == plan.identity and Codec.manifest(observed) == plan.beforeHash,
		"Project changed after preview; prepare again"
	)
	if #plan.delta > 0 then
		self.adapter:commit(plan)
	end
	if plan.identity and #plan.delta > 0 then
		self:remember(plan.candidate, plan.after, plan.identity)
	end
	local p = plan.candidate
	self.high.project = math.max(self.high.project, p.revision)
	self.high.library = math.max(self.high.library, p.libraryRevision)
	for mapId, d in pairs(p.maps) do
		self.high.maps[mapId] = math.max(self.high.maps[mapId] or 0, d.revision)
	end
	receipt = U.freeze({
		id = id,
		digest = digest,
		revision = p.revision,
		libraryRevision = p.libraryRevision,
		manifest = plan.afterHash,
		maps = U.copy(plan.maps),
		report = U.copy(plan.report),
		noop = #plan.delta == 0,
	})
	self.receipts[id] = receipt
	table.insert(self.receiptOrder, id)
	if #self.receiptOrder > 128 then
		self.receipts[table.remove(self.receiptOrder, 1)] = nil
	end
	self.generation += 1
	self.plans = {}
	return receipt
end

-- Adapter for source contracts. Faults are injected before/after each staged write.
function Transactions.memory(entries)
	local adapter = { entries = entries and U.copy(entries), identity = {}, undoStack = {}, redoStack = {} }
	function adapter:read()
		return self.entries and U.copy(self.entries), self.identity
	end
	function adapter:commit(plan)
		local original = self.entries and U.copy(self.entries)
		local staged = U.copy(self.entries or {})
		for i, c in ipairs(plan.changes) do
			if self.failAt == i then
				error("Injected write failure")
			end
			staged[c.path] = c.after
		end
		self.entries = staged
		table.insert(self.undoStack, { before = original, after = U.copy(staged) })
		self.redoStack = {}
	end
	function adapter:undo()
		local entry = table.remove(self.undoStack)
		if entry then
			self.entries = U.copy(entry.before)
			table.insert(self.redoStack, entry)
		end
	end
	function adapter:redo()
		local entry = table.remove(self.redoStack)
		if entry then
			self.entries = U.copy(entry.after)
			table.insert(self.undoStack, entry)
		end
	end
	return adapter
end
return Transactions
