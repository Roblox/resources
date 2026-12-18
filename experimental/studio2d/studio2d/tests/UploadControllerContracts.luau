-- The controller's real upload guards, with stand-ins for storage and for the publisher. These
-- checks do not prove an upload to Roblox.
local Tests = {}
function Tests.run(package)
	local U = require(package.Shared.Util)
	local M = require(package.Shared.Model)
	local Controller = require(package.Plugin.Controller)
	local n, published = 0, 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(fn, message)
		local before = published
		check(not pcall(fn) and before == published, message)
	end
	local project, entries, root = M.project(), { Project = "original bytes" }, {}
	local c = setmetatable({
		mode = "Edit",
		importDrafts = {},
		importPlans = {},
		uploadCreator = { type = "User", id = 123 },
		tx = {
			generation = 1,
			read = function()
				return U.copy(project), U.copy(entries), root
			end,
		},
		upload = {
			step = function()
				published += 1
				return { status = "complete", bindings = {}, receipts = {} }
			end,
		},
	}, Controller)
	local baseline, token = c:importBaseline()
	local draft = {
		id = "draft",
		baseline = baseline,
		token = token,
		bindings = {},
		publisher = function() end,
		plan = {
			id = "plan",
			digest = "review",
			created = os.clock(),
			report = {
				upload = { digest = "parts", ready = true, pages = {} },
			},
		},
	}
	c.importDrafts.draft = draft
	local function upload(digest, parts)
		return c:uploadImport("draft", digest or "review", parts or "parts")
	end
	refuses(function()
		upload("old")
	end, "A changed review cannot publish")
	refuses(function()
		upload(nil, "old")
	end, "Changed part/source digest cannot publish")
	entries.Project = "same records, different source bytes"
	refuses(upload, "Byte-only store changes invalidate an upload before publishing")
	entries.Project = "original bytes"
	local oldRoot = root
	root = {}
	refuses(upload, "Replacing the native project root invalidates the upload")
	root = oldRoot
	c.tx.generation += 1
	refuses(upload, "Undo invalidates an older upload even when bytes match")
	c.tx.generation -= 1
	project.camera = { cellsHigh = 22 }
	refuses(upload, "Intervening authored edits invalidate upload")
	project.camera = nil
	c.outside = { message = "outside change" }
	refuses(upload, "An unacknowledged outside change stops upload")
	c.outside = nil
	draft.plan.created = os.clock() - 301
	refuses(upload, "Expired drafts cannot create assets")
	draft.plan.created = os.clock()
	draft.plan.report.upload.ready = false
	refuses(upload, "Unreviewed geometry cannot create assets")
	draft.plan.report.upload.ready = true
	c.uploadActive = "other"
	refuses(upload, "Two drafts cannot publish concurrently")
	c.uploadActive = nil
	local before = U.encode(project)
	local result = upload()
	check(
		result.status == "complete" and published == 1 and before == U.encode(project),
		"Upload does not commit authored records"
	)
	c.upload.step = function()
		c:cancelImport("draft")
		check(draft.closed and c.importDrafts.draft == draft, "Cancellation waits for an in-flight result")
		return {
			status = "cancelled",
			bindings = {},
			receipts = { { outcome = "succeeded", image = "rbxassetid://42" } },
		}
	end
	local stopped = upload()
	check(
		stopped.status == "cancelled" and stopped.receipts[1].image == "rbxassetid://42" and c.importDrafts.draft == nil,
		"A cancelled draft is released after returning its asset receipt"
	)
	return n
end
return Tests
