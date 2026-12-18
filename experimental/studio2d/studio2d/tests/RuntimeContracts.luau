local Tests = {}
function Tests.run(package, helpers)
	local decode = helpers.decode
	local S = package.Shared
	local U = require(S.Util)
	local M = require(S.Model)
	local Commands = require(S.Commands)
	local Dress = require(S.Dress)
	local Codec = require(S.Codec)
	local Framing = require(S.Framing)
	local Movement = require(S.Movement)
	local Field = require(S.CollisionField)
	local Library = require(S.Library)
	local Draw = require(S.DrawList)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(fn, message)
		local ok = pcall(fn)
		check(not ok, message)
	end
	local function near(a, b)
		return math.abs(a - b) < 0.001
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 64, 24, 16)
	p.startMapId = "room"
	p.library.pages["sheet-test"] =
		{ name = "Synthetic", width = 64, height = 64, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	p.library.slices["slc-prop"] = {
		name = "Prop",
		kind = "decor",
		pixels = {
			kind = "crop",
			page = "sheet-test",
			rect = { x = 0, y = 0, w = 16, h = 16 },
			size = { w = 16, h = 16 },
			trim = {
				x = 0,
				y = 0,
			},
		},
	}
	p.library.tiles["sheet-test.0.0"] = { page = "sheet-test", col = 0, row = 0, collision = "none" }
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "prop",
			name = "Prop",
			art = {
				kind = "slice",
				slice = "slc-prop",
			},
			x = 100,
			y = 100,
		},
		{
			kind = "createInstance",
			mapId = "room",
			id = "door",
			record = {
				name = "Door",
				key = "door",
				state = "closed",
				u = 20,
				v = 10,
				states = {
					closed = { art = { kind = "slice", slice = "slc-prop" } },
					open = { art = { kind = "slice", slice = "slc-prop" }, collision = { mode = "off" } },
				},
			},
		},
	})
	local move = { { kind = "setObjectTransform", mapId = "room", id = "prop", x = 120, y = 115 } }
	local dress = Dress.new(p, "session", 7)
	local live = dress:apply(p, move, 7, "session", 1)
	check(dress.sequence == 1 and #dress.undoStack == 1, "Dress accepts one gesture")
	live = Commands.apply(
		live,
		{ { kind = "setState", mapId = "room", id = "door", state = "open" } },
		{ gameplay = true }
	)
	local retried = dress:apply(live, move, 7, "session", 1)
	check(retried == live and #dress.undoStack == 1, "Duplicate Dress delivery does not reapply or rewind gameplay")
	refuses(function()
		dress:apply(live, { { kind = "setObjectTransform", mapId = "room", id = "prop", x = 130 } }, 7, "session", 1)
	end, "Sequence cannot change contents")
	live = dress:undo(live, 7, "session", 2)
	check(live.maps.room.tileObjects.door.state == "open", "Dress Undo preserves an unrelated gameplay door")
	check(U.equal(live.maps.room.tileObjects.prop, p.maps.room.tileObjects.prop), "Dress Undo restores only its prop")
	live = dress:redo(live, 7, "session", 3)
	check(live.maps.room.tileObjects.door.state == "open", "Dress Redo preserves gameplay")
	local divergent = Commands.apply(live, {
		{
			kind = "setInstance",
			mapId = "room",
			id = "prop",
			patch = {
				states = {
					default = { art = { kind = "slice", slice = "slc-prop" }, collision = {
						mode = "off",
					} },
				},
			},
		},
	}, { gameplay = true })
	refuses(function()
		dress:undo(divergent, 7, "session", 4)
	end, "Undo checks unchanged semantic state dependencies")
	check(dress.sequence == 3 and #dress.undoStack == 1, "Failed Undo does not consume history")
	refuses(function()
		dress:apply(live, move, 8, "session", 4)
	end, "Another player cannot write Dress")
	refuses(function()
		dress:apply(live, move, 7, "stale-session", 4)
	end, "Old session cannot write Dress")
	local fail = true
	local failing = Dress.new(p, "failed", 7, {
		validate = function()
			if fail then
				error("injected geometry failure")
			end
		end,
	})
	refuses(function()
		failing:apply(p, move, 7, "failed", 1)
	end, "Collision/wire failure rejects Dress before history")
	check(
		failing.sequence == 0 and failing.bytes == 0 and #failing.undoStack == 0 and U.equal(failing.overlay, p),
		"Failed Dress has exact original journal"
	)
	fail = false
	local accepted = failing:apply(p, move, 7, "failed", 1)
	fail = true
	refuses(function()
		failing:undo(accepted, 7, "failed", 2)
	end, "Undo preflights before mutation")
	check(failing.sequence == 1 and #failing.undoStack == 1, "Failed Undo retains its gesture")
	local saved = dress:save(7, "session")
	check(
		Dress.validateSave(saved) and saved.libraryHash ~= nil and #saved.guards > 0,
		"Save has guarded authoring data"
	)
	check(dress:save(7, "session") == saved, "Save retry is stable")
	check(
		U.applyDelta(p, saved.delta).maps.room.tileObjects.door.state == "closed",
		"Saved journal excludes gameplay state"
	)
	refuses(function()
		dress:undo(live, 7, "session", 4)
	end, "Save locks future gestures")
	local broken = U.copy(saved)
	broken.delta[1].after.value = 999
	refuses(function()
		Dress.validateSave(broken)
	end, "Modified save fails digest")
	local bulk = Dress.new(p, "bulk", 7)
	local replace = {
		{
			kind = "replaceArtwork",
			mapId = "room",
			from = { kind = "slice", id = "slc-prop" },
			to = { kind = "slice", id = "slc-prop" },
			scope = "map",
		},
	}
	local preview = bulk:preview(p, replace, 7, "bulk", 1)
	check(preview.reviewRequired and bulk.sequence == 0, "Bulk Dress preview is read-only")
	refuses(function()
		bulk:apply(p, replace, 7, "bulk", 1)
	end, "Bulk Dress needs its review digest")
	bulk:apply(p, replace, 7, "bulk", 1, preview.digest)
	check(bulk.sequence == 1, "Reviewed bulk Dress applies")
	for _, operation in ipairs({
		{ kind = "setProject", patch = {}, clear = { "maps" } },
		{ kind = "setMap", mapId = "room", patch = {}, clear = { "tree" } },
		{ kind = "setInstance", mapId = "room", id = "prop", patch = {}, clear = { "u" } },
		{ kind = "setObjectTransform", mapId = "room", id = "prop", x = 120, scsale = 2 },
		{
			kind = "paint",
			mapId = "room",
			layerId = "ground",
			cells = {
				{ u = 0, v = 0, ref = { definitionId = "sheet-test.0.0" }, height = 2 },
			},
		},
		{ kind = "moveNodes", mapId = "room", keys = { "object/prop", "object/prop" } },
		{ kind = "setNode", mapId = "room", key = "object/prop", patch = { locked = true }, clear = { "locked" } },
	}) do
		refuses(function()
			Commands.apply(p, { operation })
		end, "Malformed command fails closed")
	end
	local entries = Codec.pack(p)
	for path, value in pairs({
		Project = { library = {} },
		["Maps/room/Metadata"] = { map = { layers = {} } },
		["Maps/room/Layers/ground/Metadata"] = { tiles = {} },
	}) do
		local bad = U.copy(entries)
		local record = decode(bad[path])
		if path == "Maps/room/Metadata" then
			record.map.layers = {}
		else
			for key, v in pairs(value) do
				record[key] = v
			end
		end
		bad[path] = U.encode(record)
		refuses(function()
			Codec.unpack(bad, decode)
		end, "Serialized duplicate home is rejected")
	end
	local bytes = string.rep("arch 🏠 é\n", 2000)
	local parts = Framing.split(bytes, "framed")
	local buffer = {}
	local completed
	for i = #parts, 1, -1 do
		completed = Framing.accept(buffer, parts[i])
		if i > 1 then
			check(completed == nil, "Partial bridge payload remains incomplete")
		end
	end
	check(completed == bytes, "Reordered UTF-8 frames reassemble exactly")
	check(Framing.accept(buffer, parts[1]) == bytes, "Identical bridge frame retry is accepted")
	local badPart = U.copy(parts[1])
	badPart.chunk = "changed"
	refuses(function()
		Framing.accept(buffer, badPart)
	end, "Conflicting duplicate frame refused")
	local mixed = U.copy(parts[1])
	mixed.id = "other"
	refuses(function()
		Framing.accept(buffer, mixed)
	end, "Mixed session frames refused")
	local frames = { { slice = "a", ms = 100 }, { slice = "b", ms = 200 }, { slice = "c", ms = 100 } }
	for _, case in ipairs({ { 0, "a" }, { 0.1, "b" }, { 0.3, "c" }, { 0.4, "b" }, { 0.6, "a" } }) do
		check(
			Library.sample(frames, "pingpong", case[1] + 1e-8).slice == case[2],
			"Ping-pong endpoints and variable timing"
		)
	end
	check(Library.sample(frames, "once", 10).slice == "c", "One-shot holds last frame")
	check(Library.sample(frames, "loop", 0.4).slice == "a", "Loop uses elapsed time")
	local field = Field.new({}, 1024, 512, 16)
	local body = Movement.new(2, 2)
	local server = Movement.new(2, 2)
	local budget = Movement.budget(0)
	for i = 1, 60 do
		body = Movement.top(field, body, { x = 1, y = 0 }, 1 / 60, 16, 0.17)
		budget = Movement.refill(budget, i / 60, "top")
		local cost
		server, cost = Movement.checkTop(field, server, { x = body.x, y = body.y, path = body.path }, budget, 16, 0.17)
		Movement.spend(budget, cost)
		check(near(body.x, server.x), "Client path is accepted by shared top solver")
	end
	check(near(body.x, 6), "Top speed is four cells per second")
	check(near(budget.x, 0.25), "Steady walking neither creates nor loses server-time credit")
	local batchBudget = Movement.refill(Movement.budget(0), 0.2, "top")
	local batchBody = Movement.new(2, 2)
	for _ = 1, 4 do
		local cost
		batchBody, cost = Movement.checkTop(field, batchBody, { x = batchBody.x + 0.2, y = 2 }, batchBudget, 16, 0.17)
		Movement.spend(batchBudget, cost)
		batchBudget = Movement.refill(batchBudget, 0.2, "top")
	end
	check(
		near(batchBody.x, 2.8) and near(batchBudget.x, 0.25),
		"A delayed batch spends earned time once without clipping intermediate credit"
	)
	local capped = Movement.refill(batchBudget, 1000, "top")
	check(near(capped.x, 2.25) and capped.reports == 10, "Long idle time cannot bank unlimited movement or packet work")
	Movement.spend(capped, { x = 2.25, y = 0 })
	check(Movement.refill(capped, 1000, "top").x == 0, "Repeated same-time refill cannot create credit")
	check(Movement.refill(capped, 999, "top").x == 0, "Clock regression cannot create credit")
	local unchanged = U.copy(capped)
	refuses(function()
		Movement.checkTop(field, batchBody, { x = batchBody.x + 1, y = 2 }, capped, 16, 0.17)
	end, "Spent credit cannot fund another move")
	check(U.equal(unchanged, capped), "Rejected validation neither spends nor resets credit")
	refuses(function()
		Movement.checkTop(field, batchBody, { x = 0 / 0, y = 2 }, capped, 16, 0.17)
	end, "Non-finite movement is refused")
	local speed = Movement.new(2, 2)
	refuses(function()
		Movement.checkTop(field, speed, { x = 2.25, y = 2 }, { x = 0.2 }, 16, 0.17)
	end, "No unlimited 25 percent speed surcharge")
	refuses(function()
		Movement.checkTop(field, speed, { x = 2.01, y = 2, path = {} }, budget, 16, 0.17)
	end, "Empty path cannot move")
	local tooMany = {}
	for i = 1, 129 do
		tooMany[i] = { x = 2, y = 2 }
	end
	refuses(function()
		Movement.checkTop(field, speed, { x = 2, y = 2, path = tooMany }, budget, 16, 0.17)
	end, "Path is bounded at 128 endpoints")
	local wall =
		Field.new({ { id = "thin", kind = "block", shape = "rect", x = 50, y = 50, w = 0.2, h = 100 } }, 160, 160, 16)
	refuses(function()
		Movement.checkTop(wall, Movement.new(2, 2), { x = 4, y = 2 }, { x = 2.25 }, 16, 0.17)
	end, "Server cannot tunnel through a thin wall")
	local grid = { width = 20, height = 20, cells = {} }
	for u = 0, 19 do
		grid.cells[u .. ":10"] = "solid"
	end
	grid.cells["7:7"] = "platform"
	grid.cells["8:7"] = "ladder"
	local size = { w = 0.6, h = 0.9 }
	local settings = Movement.settings({})
	local sideCap = Movement.refill(Movement.budget(0), 1000, "side", settings)
	check(near(sideCap.x, 2.25) and near(sideCap.y, 12.25), "Side budgets use the permitted speeds independently")
	check(Movement.grounded(grid, 5.5, 10, size), "Side feet rest on solid row")
	local side = Movement.new(5.5, 10)
	side.facing = "right"
	local acceptedSide = U.copy(side)
	local sideBudget = Movement.budget(0)
	for i = 1, 30 do
		local nextBody = Movement.side(grid, side, { x = 1, y = 0, jump = i == 1 }, 1 / 60, size, settings)
		sideBudget = Movement.refill(sideBudget, i / 60, "side", settings)
		local cost
		acceptedSide, cost = Movement.checkSide(
			grid,
			acceptedSide,
			{ x = nextBody.x, y = nextBody.y, path = nextBody.path },
			sideBudget,
			size,
			settings
		)
		Movement.spend(sideBudget, cost)
		check(
			near(nextBody.x, acceptedSide.x) and near(nextBody.y, acceptedSide.y),
			"Client jump path matches server check"
		)
		side = nextBody
	end
	local _, y, hit = Movement.sweepSide(grid, 7.5, 6, 0, 3, size, false)
	check(hit and near(y, 7), "One-way platform catches downward feet")
	local _, up, blocked = Movement.sweepSide(grid, 7.5, 8, 0, -2, size, false)
	check(not blocked and near(up, 6), "One-way platform allows movement from below")
	local _, drop = Movement.sweepSide(grid, 7.5, 7, 0, 1, size, true)
	check(near(drop, 8), "Explicit drop passes a platform")
	check(Movement.ladder(grid, 8.5, 7.9, size), "Ladder body contact detected")
	local list = Draw.build(p.library, p.maps.room, 0, {
		actors = {
			{ id = "10", x = 2, y = 10 },
			{ id = "2", x = 2, y = 10 },
			{ id = "1", x = 2, y = 10, localActor = true },
		},
	})
	local actors = {}
	for _, item in ipairs(list) do
		if item.actorId then
			table.insert(actors, item.actorId)
		end
	end
	check(table.concat(actors, ",") == "2,10,1", "Remote actors sort by numeric user ID; local is last")
	return n
end
return Tests
