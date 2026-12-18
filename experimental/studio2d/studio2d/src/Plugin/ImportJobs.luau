-- Import jobs: the work that runs after a person or an agent starts an import, which is the upload
-- of its images and then the change to the project. The plugin owns a job, so the job goes on when
-- its window closes. The editor and the agent endpoint only start, resume and cancel it.
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local Hash = require(S.SHA256)
local Facts = require(S.Facts)
local Library = require(S.Library)
local Upload = require(script.Parent.ImportUpload)
local Jobs = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Jobs.__index = Jobs
Jobs.limit, Jobs.maxBytes = 3, 512 * 1024
local terminal = U.set("complete cancelled")
local journalFields = {
	"id",
	"importId",
	"newImportId",
	"editor",
	"source",
	"settings",
	"choices",
	"bindings",
	"identities",
	"creator",
	"effects",
	"parts",
	"state",
	"completed",
	"total",
	"message",
	"activationImport",
}

-- Binding IDs are an expected result of publishing, not an extra fact-choice prompt.
-- Changed consumers of existing art are not silently covered by older consent.
function Jobs.effects(plan, project)
	local rows, owners, consumers, beforeBindings = {}, {}, {}, {}
	for _, row in ipairs(plan.report.facts or {}) do
		local key = Facts.parse(row.key)
		if key[1] == "page" and (key[3] == "image" or key[3] == "parts") then
			continue
		end
		table.insert(rows, row)
		if not U.equal(row.before, if row.choice == "studio" then row.before else row.source) then
			owners[Facts.key(key[1], key[2])] = { store = Facts.stores[key[1]], id = key[2] }
		end
	end
	for _, page in ipairs(plan.report.upload.pages) do
		local before = project.library.pages[page.pageId]
		beforeBindings[page.pageId] = if before then { image = before.image, parts = before.parts } else {}
	end
	for mapId, doc in pairs(project.maps) do
		local closure = Library.closure(project, mapId, false, true)
		for _, owner in pairs(owners) do
			if closure[owner.store] and closure[owner.store][owner.id] then
				consumers[mapId] = Hash.hex(U.encode(doc))
				break
			end
		end
	end
	return Hash.hex(
		U.encode({ facts = rows, removed = plan.report.removed, bindings = beforeBindings, consumers = consumers })
	)
end
function Jobs.parts(plan)
	local pages = U.copy(plan.report.upload.pages)
	for _, page in ipairs(pages) do
		page.needed = nil
	end
	return Hash.hex(U.encode(pages))
end
function Jobs.summary(draft, page)
	local plan = draft.plan
	local result = {
		draftId = draft.id,
		digest = plan and plan.digest,
		ready = plan and plan.ready,
		error = draft.problem,
		pages = {},
		issues = {},
	}
	if not plan then
		return result
	end
	local report = plan.report
	result.definitions, result.conflicts, result.removed = report.definitions, report.conflicts, #report.removed
	if not report.upload then
		return result
	end
	result.uploadDigest, result.uploadReady = report.upload.digest, report.upload.ready
	local pages = report.upload.pages
	page = page or 1
	assert(U.integer(page, 1, math.max(1, math.ceil(#pages / 12))), "Invalid summary page")
	result.page, result.pageCount = page, math.max(1, math.ceil(#pages / 12))
	for i = (page - 1) * 12 + 1, math.min(#pages, page * 12) do
		local source = pages[i]
		table.insert(result.pages, {
			member = source.member,
			parts = #source.parts,
			uploadNeeded = source.needed,
			content = report.pageKinds[source.member],
			metadata = report.structuredPages[source.member],
		})
	end
	result.issueCount = #report.issues
	for i = 1, math.min(8, #report.issues) do
		local issue = U.copy(report.issues[i])
		issue.message = issue.message:sub(1, 384)
		table.insert(result.issues, issue)
	end
	return result
end
function Jobs.new(controller, io)
	local saved = io.read() or { format = 1, entries = {} }
	assert(type(saved) == "table" and saved.format == 1, "Unknown import resume journal")
	U.list(saved.entries, 0, Jobs.limit, "Import resume jobs")
	assert(#U.encode(saved) <= Jobs.maxBytes, "Import resume journal exceeds 512 KiB")
	local self = setmetatable({ c = controller, io = io, entries = {}, order = {} }, Jobs)
	for _, entry in ipairs(saved.entries) do
		U.fields(entry, U.set(table.concat(journalFields, " ")), "Import resume journal")
		assert(
			U.id(entry.id) and U.id(entry.newImportId) and type(entry.source) == "string",
			"Invalid import resume identity"
		)
		assert(not self.entries[entry.id], "Duplicate import resume job")
		local job = U.copy(entry)
		job.state = "reselect"
		self.entries[job.id] = job
		table.insert(self.order, job.id)
	end
	return self
end
function Jobs:save()
	local entries = {}
	for _, id in ipairs(self.order) do
		local job = self.entries[id]
		if not terminal[job.state] then
			local entry = {}
			for _, key in ipairs(journalFields) do
				entry[key] = U.copy(job[key])
			end
			table.insert(entries, entry)
		end
	end
	assert(#entries <= Jobs.limit, "Finish or cancel an import job first")
	local value = { format = 1, entries = entries }
	assert(#U.encode(value) <= Jobs.maxBytes, "Import choices exceed the 512 KiB resume budget; import fewer pages")
	self.io.write(value)
end
function Jobs:changed(job)
	local ok, problem = pcall(self.save, self)
	if not ok then
		job.state, job.message = "storage-error", tostring(problem)
	end
	if not self.c.destroyed then
		self.c:changed("imports")
	end
	return ok
end
function Jobs:unfinished(source)
	for _, id in ipairs(self.order) do
		local job = self.entries[id]
		if not terminal[job.state] and (source == nil or job.source == source) then
			return job
		end
	end
	return nil
end
-- Import opens this job before it picks files, so a job stays reachable when its exact batch is gone.
function Jobs:returning()
	local count, oldest = 0, nil
	for _, id in ipairs(self.order) do
		local job = self.entries[id]
		if not terminal[job.state] then
			if job.editor or not self.c.importDrafts[id] then
				return job
			end
			count, oldest = count + 1, oldest or job
		end
	end
	return if count >= Jobs.limit then oldest else nil
end
-- The source members a job names, read from the qualified names in its journal identities.
-- An Objects or Animation cut's key ends in ":<recipe hash>"; a key that still does not parse names nothing.
function Jobs.members(job)
	local names = {}
	for key in pairs(job.identities or {}) do
		local ok, parts = pcall(Facts.parse, key:match("^%[.*%]") or key)
		if ok and type(parts[2]) == "string" then
			names[parts[2]] = true
		end
	end
	return U.keys(names)
end
-- A job outlives its window, so the status line is where a person learns how it ended.
function Jobs:report(job)
	if self.c.destroyed or job.state == "reselect" then
		return
	end
	local message = tostring(job.message or job.state)
	if terminal[job.state] then
		self.c:status(message)
	else
		local reason = message:gsub("%.?$", ".", 1)
		local step = if job.editor
			then " Choose Import to return to it."
			else " To continue, pick the same files with Import."
		self.c:status("Import stopped: " .. reason .. step)
	end
end
function Jobs:status(id)
	if not id then
		local list = {}
		for _, key in ipairs(self.order) do
			table.insert(list, self:status(key))
		end
		for _, key in ipairs(U.keys(self.c.importDrafts)) do
			if not self.entries[key] and not self.c.importDrafts[key].cutReview then
				table.insert(list, self:status(key))
			end
		end
		return { jobs = list }
	end
	local draft = self.c.importDrafts[id]
	local job = self.entries[id]
	if not job and draft then
		return {
			jobId = id,
			draftId = id,
			state = "review",
			completed = 0,
			total = 0,
			importId = draft.newImportId,
			message = draft.problem,
		}
	end
	assert(job, "Import job is unavailable")
	return {
		jobId = id,
		draftId = draft and id,
		importId = job.newImportId,
		state = job.state,
		completed = job.completed or 0,
		total = job.total or 0,
		message = job.message,
		creator = U.copy(job.creator),
		running = job.running == true,
		needsSource = draft == nil and not terminal[job.state],
		digest = draft and draft.plan and draft.plan.digest,
	}
end
function Jobs:start(id, digest, creator)
	local c = self.c
	assert(not c.destroyed and c.mode == "Edit" and not c.playing, "Import jobs run in Edit after Stop")
	assert(c.upload, c.uploadProblem or "Activate the local plugin to publish")
	local draft = assert(c.importDrafts[id], "Import draft expired")
	assert(not draft.cutReview, "Save cuts does not publish; use the cut-review action")
	assert(not draft.busy and not Jobs.locked(draft.job), "Import is already queued or running")
	local plan = assert(draft.plan, "Resolve source errors first")
	assert(plan.digest == digest and plan.report.upload.ready, "Review the current source and cuts before Import")
	c:checkImportBaseline(draft)
	local old = self.entries[id]
	if not old then
		-- Keep only the three most recent terminal summaries; unfinished jobs are never evicted.
		for i = #self.order, 1, -1 do
			local key = self.order[i]
			if terminal[self.entries[key].state] then
				self.entries[key] = nil
				table.remove(self.order, i)
			end
		end
		assert(#self.order < Jobs.limit, "Finish or cancel an import job first")
		table.insert(self.order, id)
	end
	local job = {
		id = id,
		importId = draft.importId,
		newImportId = draft.newImportId,
		editor = draft.editor,
		source = draft.acquired.fingerprint,
		settings = U.copy(draft.settings),
		choices = U.copy(draft.choices),
		bindings = U.copy(draft.bindings),
		identities = U.copy(draft.identities),
		creator = Upload.creator(creator or c.uploadCreator),
		effects = Jobs.effects(plan, draft.baseline),
		parts = Jobs.parts(plan),
		state = "queued",
		completed = 0,
		total = plan.report.upload.totalParts,
	}
	self.entries[id], draft.job = job, job
	if not self:changed(job) then
		return self:status(id)
	end
	self:launch()
	return self:status(id)
end
function Jobs:activate(job, draft)
	local c = self.c
	job.state = "validating"
	if not self:changed(job) then
		return
	end
	c:reviewImport(draft.id, { refresh = true }, job)
	assert(draft.plan, draft.problem or "Binding validation failed")
	if Jobs.parts(draft.plan) ~= job.parts or Jobs.effects(draft.plan, draft.baseline) ~= job.effects then
		-- Old explicit choices must not silently decide newly changed facts.
		c:reviewImport(draft.id, { choices = {} }, job)
		job.state, job.message =
			"review",
			"The reviewed effects changed. Inspect grouped conflicts, then Import again. Uploaded assets are retained."
		return
	end
	if not draft.plan.ready then
		job.state, job.message =
			"waiting-assets",
			"Publishing finished; image readiness needs attention. Resume checks the existing assets without uploading again."
		return
	end
	assert(not draft.closed and not c.destroyed and not c.playing, "Import interrupted before activation")
	job.activationImport = Hash.hex(U.encode(draft.plan.library.imports[job.newImportId]))
	job.state = "activating"
	if not self:changed(job) then
		return
	end
	job.receipt = c:applyImport(draft.id, draft.plan.digest, job)
	job.state, job.message = "complete", "Imported · one Undo step. Undo does not delete uploaded Roblox assets."
	c.importCollection = job.newImportId
	c:changed("imports")
end
function Jobs.locked(job)
	return job and (job.running or job.state == "queued")
end
function Jobs.matches(job, draft)
	return draft.plan
		and draft.acquired
		and draft.acquired.fingerprint == job.source
		and U.equal(draft.settings, job.settings)
		and U.equal(draft.choices, job.choices)
		and Jobs.parts(draft.plan) == job.parts
end
function Jobs:work(job)
	local c = self.c
	local draft = assert(c.importDrafts[job.id], "Reselect the source batch to resume")
	job.running = true
	local ok, problem = pcall(function()
		while not c.destroyed and not draft.closed do
			if not Jobs.matches(job, draft) then
				job.state, job.message =
					"review",
					"Source or recipe changed after consent. Review and Import again; no further assets were published."
				return
			end
			if c.playing or c.outside then
				job.state, job.message = "paused", "Stop Play or resolve the outside change, then Resume."
				return
			end
			job.state = "uploading"
			local progress = c:stepImportUpload(draft, job.creator, { retry = job.retry == true })
			job.retry = nil
			job.completed, job.total = progress.completed, progress.total
			if progress.status == "complete" then
				break
			end
			if progress.status ~= "pending" then
				job.state = if progress.status == "cancelled" and not draft.closed then "paused" else progress.status
				job.message = progress.error
				for _, receipt in ipairs(progress.receipts or {}) do
					if receipt.outcome ~= "succeeded" and receipt.message then
						job.message = receipt.message
						break
					end
				end
				return
			end
			if not self:changed(job) then
				return
			end
			(self.io.yield or task.wait)()
		end
		if c.destroyed or draft.closed then
			return
		end
		for attempt = 1, 6 do
			self:activate(job, draft)
			if job.state ~= "waiting-assets" or attempt == 6 then
				break
			end
			local transient = false
			for _, evidence in pairs(draft.plan.report.bindingChecks or {}) do
				if evidence.pixelsMatch == false then
					return
				end
				transient = transient or evidence.fetchStatus == "Failure" or evidence.fetchStatus == "TimedOut"
			end
			if not transient then
				return
			end
			job.message = "Waiting for Roblox image delivery. No additional assets are being uploaded."
			if not self:changed(job) then
				return
			end
			local clock, wait = self.io.clock or os.clock, self.io.wait or task.wait
			local deadline = clock() + math.min(30, 2 ^ attempt)
			repeat
				if c.destroyed or draft.closed then
					return
				end
				if c.playing or c.outside then
					job.state = "paused"
					return
				end
				wait(math.min(0.25, math.max(0, deadline - clock())))
			until clock() >= deadline
		end
	end)
	job.running = false
	if not ok then
		job.state, job.message = "paused", tostring(problem)
	end
	if draft.closed then
		job.state, job.message = "cancelled", "Cancelled. Assets already published remain in Roblox."
		if c.importDrafts[job.id] then
			c:cancelImport(job.id)
		end
	elseif c.destroyed and not terminal[job.state] then
		job.state = "reselect"
	end
	self:changed(job)
	self:report(job)
end
function Jobs:launch()
	if self.active then
		return
	end
	self.active = true
	(self.io.spawn or task.spawn)(function()
		for _, id in ipairs(self.order) do
			local job = self.entries[id]
			if self.c.destroyed then
				break
			end
			if job.state == "queued" then
				self:work(job)
			end
		end
		self.active = false
	end)
end
function Jobs:resume(id, retry)
	local job = assert(self.entries[id], "Import job is unavailable")
	assert(not Jobs.locked(job) and not terminal[job.state], "This job is queued, running or finished")
	local draft = assert(self.c.importDrafts[id], "Reselect the source batch to resume")
	assert(Jobs.matches(job, draft), "Source recipe changed; review and use Import again, not Resume")
	assert(job.state ~= "review", "Review changed effects, then use Import with the current digest")
	assert(job.state ~= "reconcile", "Reconcile the uncertain receipt before Resume; do not upload it again")
	assert(job.state ~= "failed" or retry == true, "Retry a definite publishing failure explicitly")
	job.state, job.retry, job.message = "queued", retry == true, nil
	if self:changed(job) then
		self:launch()
	end
	return self:status(id)
end
function Jobs:cancel(id)
	local job = self.entries[id]
	if job then
		job.state = "cancelled"
		self:changed(job)
	end
end
function Jobs:restore(id, files, handles)
	local job = assert(self.entries[id], "Import resume job is unavailable")
	assert(not self.c.importDrafts[id] and job.state == "reselect", "This job does not need source reselection")
	local c = self.c
	local project = c:importBaseline()
	local accepted = project.library.imports[job.newImportId]
	if job.activationImport and accepted and Hash.hex(U.encode(accepted)) == job.activationImport then
		job.state, job.message = "complete", "This import already committed before restart."
		self:changed(job)
		self:report(job)
		return nil
	end
	local draft = c:startImport(files, job.importId, handles, nil, job.editor, nil, {
		settings = job.settings,
		bindings = job.bindings,
		choices = job.choices,
		identities = job.identities,
		newImportId = job.newImportId,
		draftId = id,
		source = job.source,
	})
	if not draft.acquired then
		c:cancelImport(id)
		error(draft.problem or "Source verification failed", 0)
	end
	draft.job = job
	if
		not draft.plan
		or Jobs.parts(draft.plan) ~= job.parts
		or Jobs.effects(draft.plan, draft.baseline) ~= job.effects
	then
		c:reviewImport(id, { choices = {} })
		job.state, job.message =
			"review",
			"Project effects changed since restart. Review before continuing; successful uploads will be reused."
	else
		job.state, job.message =
			"paused", "Source verified. Resume reuses successful uploads and checks uncertain receipts."
	end
	self:changed(job)
	return draft
end
return Jobs
