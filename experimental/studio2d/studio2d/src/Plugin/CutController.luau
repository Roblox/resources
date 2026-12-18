-- Adds Edit cuts to the controller. It opens the import's cutting workspace on a page that is
-- already in the Library, so a person can change its cuts with no source file and no upload.
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local Hash = require(S.SHA256)
local Facts = require(S.Facts)
local Review = require(S.CutReview)
local M = require(S.Model)
local CutController = {}
local function sync(c, draft)
	local state, member = draft.cutState, draft.pageId
	draft.settings =
		{ pages = { [member] = { mode = "rectangles", content = "objects", rectangles = U.copy(state.cuts) } } }
	local animations, indices = {}, {}
	for i, cut in ipairs(state.cuts) do
		indices[cut.id] = i
	end
	for _, cut in ipairs(state.cuts) do
		local slice = state.library.slices[cut.id]
		if slice and slice.clip and not slice.clip.removed then
			local frames = U.copy(slice.clip.frames)
			for _, f in ipairs(frames) do
				f.index = indices[f.slice]
			end
			table.insert(animations, { key = cut.id, name = slice.name, frames = frames, loop = slice.clip.loop })
		end
	end
	local issues = {}
	for _, cut in ipairs(state.cuts) do
		local s = state.library.slices[cut.id]
		if s and not s.alpha and s.collision ~= "none" and not s.hit then
			table.insert(issues, {
				code = "collision",
				member = member,
				blocking = false,
				message = s.name .. ": collision needs review; source occupancy is unknown.",
			})
		end
	end
	local affected, affectedUses = {}, 0
	for id, s in pairs(state.library.slices) do
		local original = draft.baseline.library.slices[id]
		if original and state.uses[id] and not U.equal(original, s) then
			table.insert(affected, { id = id, name = s.name, uses = state.uses[id] })
			affectedUses += state.uses[id]
		end
	end
	table.sort(affected, function(a, b)
		return a.id < b.id
	end)
	local plan = {
		id = draft.id,
		cutReview = true,
		ready = true,
		created = os.clock(),
		library = state.library,
		libraryRevision = draft.baseline.libraryRevision,
		projectHash = Hash.hex(U.encode(draft.baseline)),
		report = {
			issues = issues,
			structuredPages = {},
			animations = { [member] = animations },
			preserved = state.preserved,
			affected = affected,
			affectedUses = affectedUses,
		},
	}
	plan.digest = Hash.hex(U.encode({ library = plan.library, report = plan.report, projectHash = plan.projectHash }))
	draft.plan = plan
	c.importPlans[plan.id] = plan
	if draft.commitPlan then
		c.tx:cancel(draft.commitPlan.id)
		draft.commitPlan = nil
	end
end
function CutController.extend(Controller)
	function Controller:refreshCutReview(id)
		local draft = assert(self.importDrafts[id], "Cut review expired")
		assert(draft.cutReview and self.mode == "Edit" and not self.playing, "Refresh cuts after Stop")
		local latest, token = self:importBaseline()
		assert(
			U.equal(draft.baseline.library.pages[draft.pageId], latest.library.pages[draft.pageId]),
			"This page changed while you were editing; keep this review open and resolve the source change first"
		)
		local delta = U.diff(draft.baseline.library, draft.cutState.library)
		for _, change in ipairs(delta) do
			assert(
				U.equal(U.get(latest.library, change.path), U.get(draft.baseline.library, change.path)),
				"A cut you edited changed elsewhere; your draft is preserved"
			)
		end
		local state = Review.new(latest, draft.pageId)
		state.library = U.applyDelta(latest.library, delta)
		for cutId, count in pairs(state.uses) do
			local before, after = latest.library.slices[cutId], state.library.slices[cutId]
			if count > 0 and before and not before.removed and after and after.removed then
				after.removed = nil
				local key = Facts.key("slice", cutId, { "removed" })
				state.library.overrides[key] = latest.library.overrides[key]
				state.preserved += 1
			end
		end
		local candidate = U.copy(latest)
		candidate.library = state.library
		M.validate(candidate)
		state.cuts = Review.list(state.library, draft.pageId)
		draft.cutState, draft.baseline, draft.token = state, latest, token
		draft.cutUndo = {
			{
				undo = U.diff(state.library, latest.library),
				redo = U.diff(latest.library, state.library),
				before = 0,
				after = state.preserved,
			},
		}
		draft.cutRedo = {}
		sync(self, draft)
		return draft
	end
	function Controller:startCutReview(pageId, editor)
		assert(not self.destroyed and self.mode == "Edit" and not self.playing, "Edit cuts is available after Stop")
		local held = 0
		for _, d in pairs(self.importDrafts) do
			if (d.editor == true) == (editor == true) then
				held += 1
			end
		end
		assert(held < (if editor then 1 else 2), "Finish or cancel the open artwork review first")
		local baseline, token = self:importBaseline()
		local state = Review.new(baseline, pageId)
		local draft = {
			id = self.tx:id("cuts-"),
			cutReview = true,
			pageId = pageId,
			editor = editor == true or nil,
			baseline = baseline,
			token = token,
			cutState = state,
			members = { [pageId] = { name = baseline.library.pages[pageId].name } },
			bindings = {},
			choices = {},
			ui = { member = pageId },
			cutUndo = {},
			cutRedo = {},
		}
		self.importDrafts[draft.id] = draft
		sync(self, draft)
		return draft
	end
	function Controller:editCutReview(id, selected, action, value)
		assert(not self.destroyed and self.mode == "Edit" and not self.playing, "Edit cuts is available after Stop")
		local draft = assert(self.importDrafts[id], "Cut review expired")
		assert(draft.cutReview and not draft.closed, "Not an open cut review")
		local before = draft.cutState
		if action == "undo" or action == "redo" then
			local from, to =
				if action == "undo" then draft.cutUndo else draft.cutRedo,
				if action == "undo" then draft.cutRedo else draft.cutUndo
			local entry = table.remove(from)
			if not entry then
				return draft
			end
			local state = table.clone(before)
			state.library = U.applyDelta(before.library, entry[action])
			state.preserved = if action == "undo" then entry.before else entry.after
			state.cuts = Review.list(state.library, draft.pageId)
			draft.cutState = state
			table.insert(to, entry)
		else
			local after = Review.edit(before, selected, action, value, function(prefix)
				return self.tx:id(prefix)
			end)
			local entry = {
				undo = U.diff(after.library, before.library),
				redo = U.diff(before.library, after.library),
				before = before.preserved,
				after = after.preserved,
			}
			table.insert(draft.cutUndo, entry)
			draft.cutRedo = {}
			while #draft.cutUndo > 32 or #U.encode(draft.cutUndo) > 524288 do
				table.remove(draft.cutUndo, 1)
			end
			draft.cutState = after
		end
		sync(self, draft)
		return draft
	end
end
return CutController
