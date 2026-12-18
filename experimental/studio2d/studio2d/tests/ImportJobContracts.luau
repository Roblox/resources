local Tests = {}
function Tests.run(package)
	local U = require(package.Shared.Util)
	local M = require(package.Shared.Model)
	local Jobs = require(package.Plugin.ImportJobs)
	local Controller = require(package.Plugin.Controller)
	assert(type(Controller.startImportJob) == "function", "One shared Import action must own upload through activation")
	local checks = 1
	local function check(ok, message)
		checks += 1
		assert(ok, message)
	end
	local function fixture()
		local project, saved, scheduled = M.project(), nil, nil
		local c = setmetatable({
			mode = "Edit",
			listeners = {},
			importDrafts = {},
			importPlans = {},
			upload = {},
			uploadCreator = { type = "User", id = 1 },
			tx = { generation = 1 },
		}, Controller)
		c.tx.read = function()
			return U.copy(project), {}, "root"
		end
		local baseline, token = c:importBaseline()
		local plan = {
			id = "plan",
			digest = "reviewed",
			created = os.clock() - 600,
			ready = false,
			library = { imports = { new = { fingerprint = "source" } } },
			report = { facts = {}, removed = {}, upload = { ready = true, pages = {}, totalParts = 2 } },
		}
		local draft = {
			id = "job",
			newImportId = "new",
			baseline = baseline,
			token = token,
			plan = plan,
			acquired = { fingerprint = "source" },
			settings = {},
			choices = {},
			bindings = {},
			identities = {},
		}
		c.importDrafts.job = draft
		local calls, commits, reviews = 0, 0, 0
		local badStorage = false
		local jobs = Jobs.new(c, {
			read = function()
				return saved
			end,
			write = function(value)
				assert(not badStorage, "Settings unavailable")
				saved = U.copy(value)
			end,
			spawn = function(fn)
				scheduled = fn
			end,
			yield = function() end,
		})
		c.importJobs = jobs
		c.stepImportUpload = function()
			calls += 1
			return { status = if calls == 1 then "pending" else "complete", completed = calls, total = 2, receipts = {} }
		end
		c.reviewImport = function(_, _, patch)
			reviews += 1
			if patch.refresh then
				draft.baseline, draft.token = c:importBaseline()
			end
			draft.plan = U.copy(plan)
			draft.plan.ready = true
			draft.plan.digest = "fresh"
			return draft
		end
		c.prepare = function()
			return { id = "activation" }
		end
		c.commit = function()
			commits += 1
			return { noop = false }
		end
		c.tx.cancel = function() end
		return {
			c = c,
			jobs = jobs,
			draft = draft,
			project = project,
			run = function()
				local fn = scheduled
				scheduled = nil
				fn()
			end,
			counts = function()
				return calls, commits, reviews
			end,
			saved = function()
				return saved
			end,
			storage = function(value)
				badStorage = value
			end,
		}
	end
	local f = fixture()
	local status = f.c:startImportJob("job", "reviewed")
	check(
		status.state == "queued" and f.counts() == 0,
		"Starting is asynchronous and journals consent before any upload"
	)
	check(
		#f.saved().entries == 1 and not f.saved().entries[1].files,
		"Resume journal contains choices, never source bytes"
	)
	f.project.camera = { cellsHigh = 22 }
	f.run()
	local calls, commits, reviews = f.counts()
	check(
		calls == 2 and commits == 1 and reviews == 1,
		"One Import runs every part, refreshes and commits once, despite elapsed time and unrelated edits"
	)
	check(
		f.jobs:status("job").state == "complete" and #f.saved().entries == 0,
		"Completed jobs remove prospective journals"
	)
	check(
		f.c.importDrafts.job == nil and f.c.importCollection == "new",
		"Activation releases source resources and selects the imported collection"
	)
	check(
		f.c.message == "Imported · one Undo step. Undo does not delete uploaded Roblox assets."
			and f.jobs:unfinished() == nil,
		"A finished job reports on the status line, because its window may be closed"
	)

	f = fixture()
	local Intake = require(package.Plugin.Intake)
	local picked = { { name = "grass.png", bytes = "pixels" } }
	local _, fingerprint = Intake.acquire(picked)
	f.draft.acquired.fingerprint = fingerprint
	f.c:startImportJob("job", "reviewed")
	check(
		f.c:importJobFor(picked) == "job"
			and f.c:importJobFor({ { name = "grass.png", bytes = "other pixels" } }) == nil
			and f.c:importJobFor({ { name = "grass.png", bytes = false } }) == nil,
		"Only the exact source batch of an unfinished job returns to it; unreadable picks start a new review"
	)
	f.run()
	check(f.c:importJobFor(picked) == nil, "A complete job's source batch starts a new review")

	f = fixture()
	f.storage(true)
	f.c:startImportJob("job", "reviewed")
	check(f.counts() == 0 and f.jobs:status("job").state == "storage-error", "Journal failure prevents publishing")
	f.storage(false)
	f.c:resumeImportJob("job")
	f.run()
	check(f.jobs:status("job").state == "complete", "Explicit resume recovers storage without a new review")

	f = fixture()
	f.c:startImportJob("job", "reviewed")
	f.c:cancelImport("job")
	f.run()
	check(f.counts() == 0 and f.jobs:status("job").state == "cancelled", "Cancel queued work prevents all native work")

	f = fixture()
	f.c.stepImportUpload = function(_, draft)
		f.c:cancelImport(draft.id)
		return {
			status = "cancelled",
			completed = 1,
			total = 2,
			receipts = { { outcome = "succeeded", image = "rbxassetid://1" } },
		}
	end
	f.c:startImportJob("job", "reviewed")
	f.run()
	local _, cancelledCommits = f.counts()
	check(
		cancelledCommits == 0 and f.jobs:status("job").completed == 1 and not f.c.importDrafts.job,
		"Cancel in flight retains progress and never activates"
	)

	f = fixture()
	f.c.stepImportUpload = function()
		return {
			status = "reconcile",
			completed = 0,
			total = 2,
			receipts = { { outcome = "uncertain", message = "Response lost" } },
		}
	end
	f.c:startImportJob("job", "reviewed")
	f.run()
	check(
		f.jobs:status("job").state == "reconcile" and not pcall(f.c.resumeImportJob, f.c, "job", true),
		"Uncertain outcomes cannot be retried by Resume"
	)
	check(
		f.c.message == "Import stopped: Response lost. To continue, pick the same files with Import."
			and f.jobs:unfinished("source") == f.jobs.entries.job
			and f.jobs:unfinished("other") == nil,
		"A stopped job says why and how to return to it, and stays findable by its source batch"
	)
	local reloaded = Jobs.new(f.c, { read = f.saved, write = function() end })
	check(
		reloaded:status("job").state == "reselect",
		"Restart requires source reselection, not a blind background replay"
	)
	local restarted = setmetatable({ mode = "Edit", listeners = {}, importDrafts = {} }, Controller)
	restarted:enableUpload({
		GetSetting = function(_, key)
			return if key == "Studio2D.ImportJobs.v1" then f.saved() else nil
		end,
		SetSetting = function() end,
	})
	check(
		restarted.importJobs
			and restarted.importJobs:status("job").state == "reselect"
			and restarted.message == "An import stopped when Studio closed. Choose Import to resume or cancel it.",
		"After a restart the status line says how to resume an interrupted import"
	)
	check(
		f.jobs:returning() == nil and restarted:returningImportJob() == restarted.importJobs.entries.job,
		"Import returns to a job that a restart left without a draft, but not to an agent's job that has one"
	)
	restarted:cancelImport("job")
	check(
		restarted.importJobs:status("job").state == "cancelled" and restarted:returningImportJob() == nil,
		"A job with no draft can be cancelled without its files"
	)
	check(table.concat(
		Jobs.members({
			identities = {
				[U.encode({ "new", "walk.png", "page", "", "" })] = "a",
				[U.encode({ "new", "walk.png", "slice", "", "step" })] = "b",
				[U.encode({ "new", "crate.png", "page", "", "" })] = "c",
			},
		}),
		","
	) == "crate.png,walk.png", "A job names its source members from its journal identities")

	f = fixture()
	f.draft.editor = true
	f.c.stepImportUpload = function()
		return { status = "failed", completed = 1, total = 2, receipts = {}, error = "Upload refused" }
	end
	f.c:startImportJob("job", "reviewed")
	f.run()
	check(
		f.c.message == "Import stopped: Upload refused. Choose Import to return to it."
			and f.jobs:returning() == f.jobs.entries.job,
		"The editor's own stopped job is where Import returns, whatever files are picked"
	)

	local full = Jobs.new({ importDrafts = { a = {}, b = {}, c = {} } }, {
		read = function()
			return nil
		end,
		write = function() end,
	})
	for _, id in ipairs({ "a", "b", "c" }) do
		full.entries[id] = { id = id, state = "review" }
		table.insert(full.order, id)
	end
	check(full:returning() == full.entries.a, "While the journal is full, Import returns to its oldest unfinished job")
	full.entries.c.state = "complete"
	check(full:returning() == nil, "With room in the journal, an agent's job that has a draft stays with the agent")

	f = fixture()
	f.c:startImportJob("job", "reviewed")
	local original = f.c.reviewImport
	f.c.reviewImport = function(...)
		local draft = original(...)
		draft.plan.report.removed = { "changed-source-record" }
		return draft
	end
	f.run()
	local _, conflictCommits = f.counts()
	check(
		conflictCommits == 0 and f.jobs:status("job").state == "review",
		"Changed effects stop for fresh grouped review instead of using old consent"
	)
	f = fixture()
	f.c.prepare = function()
		f.c:cancelImport("job")
		return { id = "cancelled-prepare" }
	end
	f.c:startImportJob("job", "reviewed")
	f.run()
	local _, lateCommits = f.counts()
	check(
		lateCommits == 0 and f.jobs:status("job").state == "cancelled",
		"Cancellation during yielding activation preparation prevents commit"
	)
	f = fixture()
	f.c:startImportJob("job", "reviewed")
	check(
		not pcall(Controller.reviewImport, f.c, "job", { settings = { mode = "objects" } }),
		"The shared controller rejects queued recipe edits before analysis"
	)
	check(not pcall(f.c.startImportJob, f.c, "job", "reviewed"), "Queued consent cannot be replaced by a second Start")
	f.draft.settings = { mode = "changed-after-consent" }
	f.run()
	check(
		f.counts() == 0 and f.jobs:status("job").state == "review",
		"Queued recipe changes are refused before the first external upload"
	)
	f = fixture()
	local attempted = 0
	f.c.stepImportUpload = function()
		attempted += 1
		f.draft.choices = { changed = "after-first-part" }
		return { status = "pending", completed = attempted, total = 2, receipts = {} }
	end
	f.c:startImportJob("job", "reviewed")
	f.run()
	check(
		attempted == 1 and f.jobs:status("job").state == "review",
		"Consent is rechecked between work units, not only after publishing"
	)
	return checks
end
return Tests
