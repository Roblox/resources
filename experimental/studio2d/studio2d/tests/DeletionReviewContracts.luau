-- The command's removal report drives both the human confirmation and agent/Dress review.
local Tests = {}
function Tests.run(package, helpers)
	local S = package.Shared
	local U, M, C, Commands = require(S.Util), require(S.Model), require(S.Codec), require(S.Commands)
	local Transactions, Dress = require(S.Transactions), require(S.Dress)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(callback, message)
		check(not pcall(callback), message)
	end
	local p = M.project()
	p.maps.town = M.newMap("town", "Town", "top", 16, 16, 16)
	p.maps.inside = M.newMap("inside", "House interior", "top", 16, 16, 16)
	p.startMapId = "town"
	p.maps.inside.map.spawns.door = { u = 1, v = 1 }
	p.library.pages.sheet = { name = "Synthetic", width = 16, height = 16, image = "rbxassetid://0" }
	p.library.slices.prop = {
		name = "Prop",
		pixels = {
			kind = "crop",
			page = "sheet",
			rect = { x = 0, y = 0, w = 16, h = 16 },
			size = { w = 16, h = 16 },
			trim = { x = 0, y = 0 },
		},
	}
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "town",
			id = "house",
			name = "House",
			art = { kind = "slice", slice = "prop" },
			x = 32,
			y = 32,
		},
		{
			kind = "createInstance",
			mapId = "town",
			id = "other",
			name = "Other",
			art = { kind = "slice", slice = "prop" },
			x = 64,
			y = 32,
		},
	})
	p.maps.town.map.exits.entry = {
		name = "House door",
		objectId = "house",
		u = 2,
		v = 2,
		w = 1,
		h = 1,
		targetMap = "inside",
		targetSpawn = "door",
		mode = "interact",
	}
	M.validate(p)
	local baseline = C.pack(p)
	local adapter = Transactions.memory(baseline)
	local tx = Transactions.new(adapter, { decode = helpers.decode, readCache = true })
	local c = { mode = "Edit", project = tx:read(), selection = { nodes = { "object/house" } } }
	function c:doc()
		return self.project.maps.town
	end
	function c:select(selection)
		self.selection = selection
	end
	function c:commit(plan, digest)
		local receipt = tx:commit(plan.id, plan.digest, digest)
		self.project = tx:read()
		return receipt
	end
	local Editor = require(package.Plugin.Editor)
	local E = { delete = Editor.delete }
	require(package.Plugin.Workflows).extend(E, {
		text = function(body, label)
			table.insert(body.labels, label)
			return {}
		end,
	})
	E.__index = E
	local e = setmetatable({ c = c }, E)
	function e:dialog(title, build)
		self.title, self.body, self.buttons, self.closed = title, { labels = {} }, {}, false
		build(self.body, function()
			self.closed = true
		end)
	end
	function e:sectionButton(_, label, y, callback)
		self.buttons[label] = callback
		return y + 38
	end
	function c:execute(operations, label)
		self.plan = tx:prepare(operations, label)
		if self.plan.report.reviewRequired then
			e:reviewChanges(self.plan)
			return { review = self.plan }
		end
		return self:commit(self.plan)
	end
	check(pcall(e.delete, e), "Delete of a childless object with an entrance opens review instead of refusing")
	check(e.title == "Delete selection?" and c.plan.report.deletion, "Linked deletion has a specific confirmation")
	local labels = table.concat(e.body.labels, "\n")
	check(
		labels:find("House door", 1, true) and labels:find("House interior", 1, true),
		"Confirmation names the entrance and destination"
	)
	check(
		U.equal(adapter.entries, baseline) and c.selection.nodes[1] == "object/house",
		"Preview preserves stored bytes and selection"
	)
	e.buttons.Cancel()
	check(e.closed and U.equal(adapter.entries, baseline), "Cancel changes nothing")
	e:delete()
	local plan = c.plan
	refuses(function()
		tx:commit(plan.id, plan.digest)
	end, "Agent commit requires the reviewed deletion digest too")
	check(e.buttons["Delete · one Undo step"] ~= nil, "The primary action clearly says Delete")
	e.buttons["Delete · one Undo step"]()
	check(
		not c:doc().tileObjects.house and not c:doc().map.exits.entry,
		"Confirmation deletes the copy and attached entrance together"
	)
	check(
		U.equal(c.project.maps.inside, p.maps.inside) and U.equal(c.project.library, p.library),
		"Interior map and Library artwork are preserved"
	)
	check(
		c:doc().tileObjects.other and #adapter.undoStack == 1,
		"Unrelated objects survive and deletion is one Undo step"
	)
	adapter:undo()
	tx:invalidate()
	check(U.equal(adapter.entries, baseline), "Undo restores exact house and entrance bytes")
	adapter:redo()
	tx:invalidate()
	check(not tx:read().maps.town.tileObjects.house, "Redo removes the same reviewed set")
	local linked = U.copy(p)
	local doc = linked.maps.town
	doc.map.bindings.own = {
		objectId = "house",
		trigger = "interact",
		actions = { { kind = "show", objectId = "other", visible = true } },
	}
	doc.map.bindings.indirect =
		{ objectId = "other", trigger = "interact", actions = { { kind = "exit", exitId = "entry", enabled = true } } }
	doc.map.bindings.action = {
		objectId = "other",
		trigger = "interact",
		actions = { { kind = "show", objectId = "house", visible = false } },
	}
	doc.map.bindings.keep = {
		objectId = "other",
		trigger = "interact",
		actions = { { kind = "show", objectId = "other", visible = true } },
	}
	doc.map.exits.required = U.copy(doc.map.exits.entry)
	doc.map.exits.required.objectId = nil
	doc.map.exits.required.requires = { objectId = "house", state = doc.tileObjects.house.state }
	local op = { kind = "removeNodes", mapId = "town", keys = { "object/house" }, removeReferences = true }
	local result, report = Commands.apply(linked, { op })
	local removed = {}
	for _, row in ipairs(report.removed) do
		removed[row.kind .. "/" .. row.id] = true
	end
	check(
		removed["exit/entry"]
			and removed["exit/required"]
			and removed["binding/own"]
			and removed["binding/indirect"]
			and removed["binding/action"],
		"Review includes attached/required exits, owned/action bindings and bindings targeting removed exits"
	)
	check(result.maps.town.map.bindings.keep and not removed["binding/keep"], "Unrelated behavior remains")
	local unsafe = U.copy(op)
	unsafe.removeReferences = false
	refuses(function()
		Commands.apply(linked, { unsafe })
	end, "Low-level deletion still refuses dangling references")
	local plain = Commands.apply(
		p,
		{ { kind = "removeNodes", mapId = "town", keys = { "object/other" }, removeReferences = true } }
	)
	check(not plain.maps.town.tileObjects.other, "Unlinked objects still delete normally")
	local _, plainReport = Commands.apply(
		p,
		{ { kind = "removeNodes", mapId = "town", keys = { "object/other" }, removeReferences = true } }
	)
	check(not plainReport.reviewRequired, "Plain props gain no extra confirmation")
	local dress = Dress.new(p, "delete-test", 7)
	local preview = dress:preview(p, { op }, 7, "delete-test", 1)
	refuses(function()
		dress:apply(p, { op }, 7, "delete-test", 1)
	end, "Set Dress also requires confirmation")
	local live = dress:apply(p, { op }, 7, "delete-test", 1, preview.digest)
	check(
		not live.maps.town.map.exits.entry and live.maps.inside,
		"Set Dress uses the same reviewed removal and keeps the destination"
	)
	local withChild = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "town",
			id = "child",
			parent = "object/house",
			art = { kind = "slice", slice = "prop" },
			x = 36,
			y = 32,
		},
	})
	local detachedOp = U.copy(op)
	detachedOp.children = "detach"
	local detached, detachedReport = Commands.apply(withChild, { detachedOp })
	check(
		detached.maps.town.tileObjects.child and detached.maps.town.map.tree["object/child"].parent == "folder/world",
		"Keeping children detaches them without deleting their parent’s linked exit silently"
	)
	check(
		detachedReport.reviewRequired
			and U.equal(detached.maps.town.tileObjects.child, withChild.maps.town.tileObjects.child),
		"Detach preserves child coordinates and still requires link review"
	)
	local cascadeOp = U.copy(op)
	cascadeOp.children = "cascade"
	local cascaded, cascadeReport = Commands.apply(withChild, { cascadeOp })
	check(
		not cascaded.maps.town.tileObjects.child and #cascadeReport.removed == 3,
		"Cascade lists both copies and their entrance"
	)
	local locked = U.copy(p)
	locked.maps.town.map.tree["folder/world"].locked = true
	refuses(function()
		Commands.apply(locked, { op })
	end, "Review does not bypass inherited locks")
	local staleAdapter = Transactions.memory(baseline)
	local staleTx = Transactions.new(staleAdapter, { decode = helpers.decode })
	local stalePlan = staleTx:prepare({ op }, "Delete")
	local intervening = U.copy(p)
	intervening.maps.town.map.exits.entry.name = "Changed while review is open"
	staleAdapter.entries = C.pack(intervening)
	local interveningBytes = U.copy(staleAdapter.entries)
	refuses(function()
		staleTx:commit(stalePlan.id, stalePlan.digest, stalePlan.report.digest)
	end, "Confirming after an intervening edit refuses the stale plan")
	check(U.equal(staleAdapter.entries, interveningBytes), "Stale confirmation preserves the intervening edit")
	local noEntrance = U.copy(p)
	noEntrance.maps.town.map.exits = {}
	local liveDress = Dress.new(noEntrance, "live-links", 7)
	local liveReview = liveDress:preview(p, { op }, 7, "live-links", 1)
	check(liveReview.reviewRequired and liveReview.deletion, "A gameplay-only entrance also requires deletion review")
	e:reviewChanges({ operations = { op }, report = liveReview })
	local liveLabels = table.concat(e.body.labels, "\n")
	check(
		liveLabels:find("Live game: Exit", 1, true) and liveLabels:find("House door", 1, true),
		"Review names live-only dependencies, not just the authoring overlay"
	)
	refuses(function()
		liveDress:apply(intervening, { op }, 7, "live-links", 1, liveReview.digest)
	end, "A changed live entrance invalidates its reviewed digest")
	check(#liveDress.undoStack == 0, "Refused live confirmation leaves the journal untouched")
	local mixedDress = Dress.new(noEntrance, "mixed-live-links", 7)
	local mixedOps = { op, { kind = "setInstance", mapId = "town", id = "other", patch = { hidden = true } } }
	local mixedLiveReport = mixedDress:preview(p, mixedOps, 7, "mixed-live-links", 1)
	check(
		mixedLiveReport.reviewRequired and not mixedLiveReport.deletion,
		"Mixed live-linked removal uses generic review"
	)
	e:reviewChanges({ operations = mixedOps, report = mixedLiveReport })
	local mixedLabels = table.concat(e.body.labels, "\n")
	check(
		mixedLabels:find("Live game: Remove exit House door", 1, true),
		"Generic mixed review also names live-only removed dependencies"
	)
	check(
		mixedLabels:find("2 removed rows", 1, true),
		"Generic removal count includes live-only links and deduplicates the shared object"
	)
	local sharedDress = Dress.new(p, "shared-links", 7)
	local sharedReview = sharedDress:preview(p, mixedOps, 7, "shared-links", 1)
	e:reviewChanges({ operations = mixedOps, report = sharedReview })
	local sharedLabels = table.concat(e.body.labels, "\n")
	local _, doorMentions = sharedLabels:gsub("Remove exit House door", "")
	check(
		doorMentions == 1 and sharedLabels:find("2 removed rows", 1, true),
		"Identical authored/live removal effects appear once in generic review"
	)
	local mixed = U.copy(op)
	local _, mixedReport = Commands.apply(p, { mixed, { kind = "removeMap", mapId = "inside" } })
	check(
		mixedReport.deletion == nil and mixedReport.reviewRequired,
		"Mixed transactions use generic review, never promise destination maps are kept"
	)
	return n
end
return Tests
