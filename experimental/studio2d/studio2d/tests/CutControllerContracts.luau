-- Controller/command doubles establish transaction contracts, not Studio's own Undo history.
local Tests = {}
function Tests.run(package)
	local U, M = require(package.Shared.Util), require(package.Shared.Model)
	local Commands = require(package.Shared.Commands)
	local Controller = require(package.Plugin.Controller)
	local count, serial, commits = 0, 0, 0
	local function check(value, why)
		count += 1
		assert(value, why)
	end
	local project = M.project()
	project.library.pages.page = { name = "Objects", width = 16, height = 16, image = "rbxassetid://1" }
	project.library.slices.art = {
		name = "Art",
		collision = "none",
		pixels = {
			kind = "crop",
			page = "page",
			rect = { x = 0, y = 0, w = 16, h = 16 },
			size = { w = 16, h = 16 },
			trim = { x = 0, y = 0 },
		},
	}
	local c = setmetatable({
		mode = "Edit",
		importDrafts = {},
		importPlans = {},
		tx = {
			generation = 0,
			id = function(_, prefix)
				serial += 1
				return prefix .. serial
			end,
			read = function()
				return U.copy(project), {}, nil
			end,
			cancel = function() end,
		},
	}, Controller)
	function c:prepare(ops)
		local candidate = Commands.apply(project, ops, { importPlans = self.importPlans })
		return { id = "tx", candidate = candidate }
	end
	function c:commit(plan)
		project = plan.candidate
		commits += 1
		return { committed = true }
	end
	local draft = c:startCutReview("page", true)
	check(draft.cutReview and draft.plan.ready, "Saved art opens without file/publishing services")
	c:editCutReview(draft.id, { [1] = true }, "split-y", 5)
	local digest = draft.plan.digest
	check(not pcall(c.applyImport, c, draft.id, "old") and commits == 0, "A stale review digest cannot write")
	c:editCutReview(draft.id, {}, "undo")
	check(
		#draft.cutState.cuts == 1 and not draft.cutState.library.slices.art.removed,
		"Draft Undo restores cuts without native writes"
	)
	c:editCutReview(draft.id, {}, "redo")
	check(draft.plan.digest == digest and commits == 0, "Draft Redo retains the allocated piece identities")
	project.camera = { cellsHigh = 22 }
	check(
		not pcall(c.applyImport, c, draft.id, digest),
		"Changed project state refuses activation and preserves the review"
	)
	c:refreshCutReview(draft.id)
	check(
		#draft.cutState.cuts == 2 and draft.baseline.camera.cellsHigh == 22,
		"Refresh preserves cuts and nonconflicting intervening edits"
	)
	c:applyImport(draft.id, draft.plan.digest)
	check(
		commits == 1 and not c.importDrafts[draft.id] and project.camera.cellsHigh == 22,
		"Save makes one command commit and releases the review"
	)
	local nextDraft = c:startCutReview("page", true)
	local before = U.copy(project)
	c:editCutReview(nextDraft.id, { [1] = true }, "name", "Changed")
	c:cancelImport(nextDraft.id)
	check(U.equal(before, project) and commits == 1, "Cancel never changes authored data")
	check(
		table.find(Commands.names, "applyCutReview") ~= nil and not Commands.dress.applyCutReview,
		"Reviewed cuts are advertised and Edit-only"
	)
	local child = nextDraft.cutState.cuts[1].id
	project.library.slices[child].clip = { frames = { { slice = child, ms = 100 } }, loop = "loop" }
	local review = c:startCutReview("page", true)
	c:editCutReview(review.id, { [1] = true }, "name", "My correction")
	check(
		review.plan.report.affectedUses == 1 and review.plan.report.affected[1].id == child,
		"The review reports animation uses affected by a same-ID correction"
	)
	project.library.slices[child].name = "Intervening correction"
	check(
		not pcall(c.refreshCutReview, c, review.id) and review.cutState.library.slices[child].name == "My correction",
		"Overlapping refresh refuses without losing the draft or overwriting author edits"
	)
	c:cancelImport(review.id)
	return count
end
return Tests
