local Tests = {}
function Tests.run(package)
	local U = require(package.Shared.Util)
	local W = require(package.Plugin.ImportWorkspace)
	local count, commits, draws = 0, 0, 0
	local draft = {
		id = "review",
		baseline = { library = {} },
		plan = {
			created = -1000,
			digest = "old",
			library = { slices = { art = { name = "Changed" } } },
			report = { affectedUses = 0 },
		},
	}
	local c = {}
	function c:refreshCutReview()
		draft.plan = U.copy(draft.plan)
		draft.plan.created, draft.plan.digest = os.clock(), "new"
		draft.plan.report.affectedUses = 1
	end
	function c:applyImport(_, digest)
		assert(digest == "new", "Only the current reviewed digest may activate")
		commits += 1
	end
	local w = setmetatable({ draft = draft, e = { c = c }, status = {} }, W)
	function w:refresh()
		draws += 1
	end
	local function check(value, why)
		count += 1
		assert(value, why)
	end
	check(
		not w:saveCuts() and commits == 0 and draws == 1,
		"Expired Save redisplays changed effects instead of silently committing new uses"
	)
	check(w:saveCuts() and commits == 1, "A second Save accepts the displayed effects")
	draft.plan.created = -1000
	check(
		w:saveCuts() and commits == 2 and draws == 1,
		"Expiry with unchanged effects renews without an unnecessary second click"
	)
	local d = { id = "cuts", cutReview = true, cutState = { cuts = { { id = "old" } } } }
	local canvas = { mode = "select", selected = { [1] = true } }
	function canvas:setMode(mode)
		self.mode, self.drag = mode, nil
	end
	local edits = setmetatable({ draft = d, cuts = d.cutState.cuts, selected = { [1] = true }, canvas = canvas }, W)
	edits.e = {
		c = {
			editCutReview = function(_, _, _, action)
				if action == "draw" then
					d.cutState.cuts = { { id = "new" }, { id = "old" } }
				end
			end,
		},
	}
	function edits:refresh()
		self.cuts = self.draft.cutState.cuts
	end
	function edits:inspector() end
	edits:edit("draw", {})
	check(
		edits.selected[1] and not edits.selected[2],
		"A new cut becomes selected without changing the original selection's identity"
	)
	edits:edit("resize", {})
	check(edits.selected[1] and edits.cuts[1].id == "new", "Resizing retains the same cut selection for the next drag")
	edits:setMode("draw")
	check(next(edits.selected) == nil and canvas.mode == "draw", "New cut mode clears the old yellow selection")
	canvas.drag = {}
	check(
		edits:cancelGesture() and canvas.mode == "select" and canvas.drag == nil,
		"Escape first cancels the cut gesture/tool instead of closing the review"
	)
	canvas.mode, d.job = "draw", { state = "queued" }
	check(
		edits:cancelGesture() and canvas.mode == "select",
		"Escape can cancel a transient cut tool even after the import is queued"
	)
	return count
end
return Tests
