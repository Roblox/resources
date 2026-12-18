local Tests = {}
function Tests.run(package, helpers)
	local decode = helpers.decode
	local S, P = package.Shared, package.Plugin
	local U = require(S.Util)
	local M = require(S.Model)
	local Commands = require(S.Commands)

	local T = require(S.Transform)
	local Library = require(S.Library)
	local Catalog = require(S.Catalog)
	local Collision = require(S.Collision)

	local Tools = require(P.CanvasTools)
	local Semantic = require(S.Semantic)
	local Terrain = require(S:FindFirstChild("Terrain"))

	local Parts = require(P.ImportParts)
	local Actors = require(S.Actors)
	local Signal = require(S.Signal)
	local Queue = require(P.RequestQueue)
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
		return math.abs(a - b) < 0.002
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 32, 24, 16)
	p.startMapId = "room"
	p.library.pages["sheet-fixture"] =
		{ name = "Synthetic page", width = 64, height = 64, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet-fixture.0.0"] = { page = "sheet-fixture", col = 0, row = 0, collision = "solid" }
	p.library.slices["slc-a"] = {
		name = "Prop",
		kind = "prop",
		pixels = {
			kind = "crop",
			page = "sheet-fixture",
			rect = { x = 0, y = 0, w = 16, h = 24 },
			size = { w = 16, h = 24 },
			trim = {
				x = 0,
				y = 0,
			},
		},
		pivot = { x = 5, y = 21 },
		hit = {
			{ shape = "rect", offset = { x = 5, y = 19 }, size = { w = 6, h = 4 }, rotation = 23 },
			{ shape = "circle", offset = { x = 12, y = 19 }, radius = 2 },
		},
	}
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "a",
			name = "A",
			art = { kind = "slice", slice = "slc-a" },
			x = 80.25,
			y = 100.75,
		},
		{
			kind = "createInstance",
			mapId = "room",
			id = "b",
			name = "B",
			art = { kind = "slice", slice = "slc-a" },
			x = 144,
			y = 100,
		},
	})
	-- Editing one inherited shape never edits its shared definition, artwork or neighbour.
	for _, rotation in ipairs({ 0, 37, -143 }) do
		for _, flipX in ipairs({ false, true }) do
			local rotated = Commands.apply(p, {
				{
					kind = "setObjectTransform",
					mapId = "room",
					id = "a",
					rotation = rotation,
					scale = 1.75,
					flipX = flipX,
					flipY = true,
				},
			})
			for index = 1, 2 do
				local target = Tools.target(
					rotated,
					rotated.maps.room,
					{ nodes = {}, collision = { objectId = "a", index = index } },
					true
				)
				local desired = U.copy(target.shape)
				desired.x += 2.375
				desired.y -= 1.125
				if desired.shape == "rect" then
					desired.w += 3
					desired.h += 1.5
					desired.rotation = U.rotation(desired.rotation + 17)
				else
					desired.r += 2.25
				end
				local changed = Commands.apply(rotated, { Tools.shapeCommand(target, desired) })
				local after = Tools.target(
					changed,
					changed.maps.room,
					{ nodes = {}, collision = { objectId = "a", index = index } },
					true
				).shape
				check(
					near(after.x, desired.x) and near(after.y, desired.y),
					"Reflected/rotated collision center round-trips"
				)
				check(
					if after.shape == "circle"
						then near(after.r, desired.r)
						else near(after.w, desired.w) and near(after.h, desired.h) and near(
							math.abs(math.cos(math.rad(after.rotation - desired.rotation))),
							1
						),
					"Collision size and rectangle axes round-trip"
				)
				check(
					U.equal(changed.library, rotated.library)
						and U.equal(changed.maps.room.tileObjects.b, rotated.maps.room.tileObjects.b),
					"One inherited hit edits only its instance"
				)
				local a = U.copy(changed.maps.room.tileObjects.a)
				a.collision = nil
				check(
					U.equal(a, rotated.maps.room.tileObjects.a),
					"Collision edit leaves the art transform and state alone"
				)
			end
		end
	end
	local target = Tools.target(p, p.maps.room, { nodes = { "object/a" } }, false)
	local depth
	for _, handle in ipairs(Tools.handles(target, 2)) do
		if handle.kind == "depth" then
			depth = handle
		end
	end
	local deeper = Commands.apply(p, { Tools.change(target, depth, depth.x, depth.y + 11.5, false) })
	local beforeField = Collision.top(p, p.maps.room)
	local afterField = Collision.top(deeper, deeper.maps.room)
	local ax, ay = T.anchor(p.maps.room.tileObjects.a, 16)
	local bx, by = T.anchor(deeper.maps.room.tileObjects.a, 16)
	check(
		ax == bx and ay == by and near(deeper.maps.room.tileObjects.a.zOffset, 11.5),
		"Depth handle changes depth without moving art"
	)
	check(beforeField:clear(80, 99, 1) == afterField:clear(80, 99, 1), "Depth never changes collision")
	-- Canvas previews use a shared read-only Library and preserve every input byte.
	p.maps.other = M.newMap("other", "Other", "top", 8, 8, 16)
	local before = U.encode(p)
	for _, ops in ipairs({
		{
			{
				kind = "paint",
				mapId = "room",
				layerId = "ground",
				cells = {
					{ u = 1, v = 2, ref = { definitionId = "sheet-fixture.0.0" } },
				},
			},
		},
		{ { kind = "setObjectTransform", mapId = "room", id = "a", x = 80.125, y = 99.5, rotation = 31 } },
		{ { kind = "setInstance", mapId = "room", id = "a", patch = { collision = { mode = "off" } } } },
	}) do
		local preview = Commands.apply(p, ops, { previewMap = "room" })
		local commit = Commands.apply(p, ops)
		check(U.equal(preview, commit), "Canvas preview equals the committed command result")
		check(
			preview.library == p.library and preview.maps.other == p.maps.other and preview.maps.room ~= p.maps.room,
			"Preview copies just its map"
		)
		check(U.encode(p) == before, "Preview leaves the original project unchanged")
	end
	refuses(function()
		Commands.apply(p, { { kind = "setProject", patch = { camera = { cellsHigh = 20 } } } }, { previewMap = "room" })
	end, "Preview cannot mutate another store")
	-- Deck geometry and explicit false, including inactive side-view states.
	local deck = U.copy(p)
	deck.library.slices["slc-a"].properties = { deck = true }
	check(Library.deck(deck.library.slices["slc-a"], deck.maps.room.tileObjects.a), "An absent deck override inherits")
	deck.maps.room.tileObjects.a.properties = { deck = false }
	check(
		not Library.deck(deck.library.slices["slc-a"], deck.maps.room.tileObjects.a),
		"Explicit false turns inherited deck off"
	)
	deck.maps.room.map.view = "side"
	deck.maps.room.tileObjects.b.properties = { deck = false }
	M.validate(deck)
	n += 1
	deck.maps.room.tileObjects.a.states.hidden = { art = { kind = "slice", slice = "slc-a" } }
	deck.library.slices["slc-safe"] = U.copy(deck.library.slices["slc-a"])
	deck.library.slices["slc-safe"].properties = nil
	deck.maps.room.tileObjects.a.states.default.art.slice = "slc-safe"
	deck.maps.room.tileObjects.a.properties = nil
	refuses(function()
		M.validate(deck)
	end, "Side view rejects a deck in an inactive state")
	local malformed = U.copy(p)
	malformed.maps.room.tileObjects.a.states.extra = {
		art = { kind = "slice", slice = "slc-a" },
		collision = {
			mode = "on",
			shapes = { { shape = "rect", offset = { x = 4095, y = 0 }, size = { w = 4096, h = 2 } } },
		},
	}
	refuses(function()
		M.validate(malformed)
	end, "Transformed inactive geometry must fit its map axis margin")
	-- Side cell collision travels with the placement and terrain resolution.
	local side = U.copy(p)
	side.maps.room.map.view = "side"
	side.maps.room.map.layers.ground.tiles["2:2"] =
		{ definitionId = "sheet-fixture.0.0", collision = "none", terrainId = "grass" }
	local variants = {}
	for _, mask in ipairs(Terrain.masks("edge")) do
		variants[tostring(mask)] = "sheet-fixture.0.0"
	end
	side.library.terrainSets.grass = { name = "Grass", mode = "edge", variants = variants }
	local moved = Commands.apply(
		side,
		{ { kind = "transformCells", mapId = "room", layerId = "ground", keys = { "2:2" }, dx = 1, dy = 1 } }
	)
	check(
		moved.maps.room.map.layers.ground.tiles["3:3"].collision == "none",
		"Cell collision override survives transform and terrain resolution"
	)
	check(not Collision.side(moved, moved.maps.room).cells["3:3"], "Side occupancy respects the placement override")
	local ops =
		{ { kind = "setCellCollision", mapId = "room", layerId = "ground", keys = { "2:2" }, collision = "platform" } }
	local edited = Commands.apply(side, ops)
	check(
		edited.maps.room.map.layers.ground.tiles["2:2"].collision == "platform"
			and edited.library.tiles["sheet-fixture.0.0"].collision == "solid",
		"Collision tool changes one side cell without editing its tile"
	)
	edited = Commands.apply(
		edited,
		{ { kind = "setCellCollision", mapId = "room", layerId = "ground", keys = { "2:2" }, clear = true } }
	)
	check(
		edited.maps.room.map.layers.ground.tiles["2:2"].collision == nil
			and Collision.side(edited, edited.maps.room).cells["2:2"] == "solid",
		"Clearing a side cell override restores inheritance"
	)
	local paths = Semantic.paths(
		side,
		{ { kind = "transformCells", mapId = "room", layerId = "ground", keys = { "2:2" }, dx = 1, dy = 0 } },
		{}
	)
	local hasCell, hasNeighbor = false, false
	for _, path in ipairs(paths) do
		check(not (path[4] == "tree" and path[5] == "2:2"), "Cell references do not become fictitious tree nodes")
		if path[6] == "tiles" and path[7] == "2:2" then
			hasCell = true
		end
		if path[6] == "tiles" and path[7] == "1:1" then
			hasNeighbor = true
		end
	end
	check(hasCell and hasNeighbor, "Semantic guards include entire cells and terrain neighbours")
	-- Library catalog is complete, bounded, deterministic, and excludes history.
	local catalogProject = U.copy(p)
	for i = 1, 80 do
		local id = "slc-fixture-" .. i
		catalogProject.library.slices[id] = U.copy(p.library.slices["slc-a"])
		catalogProject.library.slices[id].name = string.format("Fixture %03d", i)
	end
	catalogProject.library.slices["slc-fixture-80"].removed = true
	local rows = Catalog.build(catalogProject.library)
	local first = Catalog.page(catalogProject, "room", { tab = "Objects", page = 1 }, rows)
	check(first.total == 80 and #first.items <= 32, "Catalog omits removed art and pages all active definitions")
	local ids = {}
	for page = 1, first.pages do
		local result = Catalog.page(catalogProject, "room", { tab = "Objects", page = page }, rows)
		check(#U.encode(result) <= 28000 and #result.items <= 32, "Catalog response respects byte and row limits")
		for _, item in ipairs(result.items) do
			check(not ids[item.id], "Catalog has no duplicate across pages")
			ids[item.id] = true
		end
	end
	check(U.count(ids) == first.total, "Every active definition is reachable by pagination")
	check(
		U.equal(Catalog.page(catalogProject, "room", { tab = "Objects", page = 1 }, rows), first),
		"Identical catalog queries are deterministic"
	)
	local picked = Catalog.pickPage(p.library, { pageId = "sheet-fixture", x = 3, y = 3, tab = "Terrain" })
	check(
		picked.kind == "tile" and picked.id == "sheet-fixture.0.0",
		"Page picking uses an explicit sparse grid definition"
	)
	picked = Catalog.pickPage(p.library, { pageId = "sheet-fixture", x = 35, y = 35, tab = "Terrain" })
	check(picked.kind == "page", "An absent grid cell is never fabricated")
	catalogProject.library.slices["slc-inner"] = U.copy(p.library.slices["slc-a"])
	catalogProject.library.slices["slc-inner"].pixels.rect = { x = 1, y = 1, w = 4, h = 4 }
	picked = Catalog.pickPage(catalogProject.library, { pageId = "sheet-fixture", x = 2, y = 2, tab = "Objects" })
	check(picked.id == "slc-inner", "Smallest containing slice wins page picking")
	local private = Library.definitions(catalogProject.library, { { store = "slices", id = "slc-inner" } }, true)
	check(
		U.count(private.slices) == 1 and not next(private.imports) and not next(private.overrides),
		"Selected definition closure excludes unused art and source history"
	)
	for i = 2, 12 do
		catalogProject.library.pages["sheet-" .. i] = U.copy(p.library.pages["sheet-fixture"])
	end
	local pages = Catalog.page(catalogProject, "room", { pages = true }, Catalog.build(catalogProject.library))
	check(#pages.items == 8 and pages.pages == 2, "Original-page previews use at most eight rows")
	local long = U.copy(p)
	long.library.pages["sheet-fixture"].image = "rbxassetid://" .. string.rep("1", 6000)
	local longRows = Catalog.build(long.library)
	for _, row in ipairs(longRows) do
		check(#U.encode(row) < 5000, "Oversized thumbnail URIs cannot make catalog items unreachable")
	end
	-- Safe split proposals never cut through a sprite, and cover each page pixel once.
	local cropList = { { x = 990, y = 0, w = 60, h = 64 }, { x = 10, y = 100, w = 48, h = 48 } }
	local parts = Parts.propose(2048, 1024, cropList)
	local area = 0
	for _, part in pairs(parts) do
		local r = part.rect
		check(r.w <= 1024 and r.h <= 1024, "Suggested page parts fit image limits")
		area += r.w * r.h
	end
	check(area == 2048 * 1024, "Suggested parts cover the complete page")
	for _, r in ipairs(cropList) do
		local contained = 0
		for _, part in pairs(parts) do
			local a = part.rect
			if r.x >= a.x and r.y >= a.y and r.x + r.w <= a.x + a.w and r.y + r.h <= a.y + a.h then
				contained += 1
			end
		end
		check(contained == 1, "Every crop fits wholly in exactly one suggested part")
	end
	refuses(function()
		Parts.propose(2048, 1024, { { x = 0, y = 0, w = 1100, h = 10 } })
	end, "Oversized sprites need an explicit split")
	-- Remote display owns bounded immutable poses, never authoritative movement.
	local actors = Actors.new()
	local poses = {}
	Actors.record(poses, { x = 1, y = 2, motion = "idle", facing = "down" }, 10, 10, 1)
	Actors.record(poses, { x = 3, y = 6, motion = "walk", facing = "right" }, 10.1, 10.1, 2)
	actors:push({ { id = "1", epoch = 1, x = 3, y = 6, samples = poses } }, 10.1, 10.15)
	actors.tracks["1"].playTime = 10.05
	actors.tracks["1"].renderedAt = 10.15
	local middle = actors:sample(10.15)
	check(
		near(middle["1"].x, 2) and near(middle["1"].y, 4) and middle["1"].motion == "idle",
		"Remote positions interpolate with discrete state from the matching clock"
	)
	middle["1"].x = 999
	check(actors:sample(11)["1"].x == 3, "Actor queries return copies and do not extrapolate")
	check(not actors:push({}, 10, 10.2), "Late actor snapshots are discarded")
	for i = 1, 20 do
		actors:push({}, 11 + i, 11 + i)
	end
	check(not next(actors.tracks) and not next(actors:sample(50)), "Departed actors release their history")
	-- A disconnected event is not delivered after it has been queued.
	local deferred = {}
	local event = Signal.new(function(fn)
		table.insert(deferred, fn)
	end)
	local called = 0
	local connection = event.Event:Connect(function()
		called += 1
	end)
	event:fire()
	connection:Disconnect()
	deferred[1]()
	check(called == 0 and not connection.Connected, "Disconnect cancels pending callback delivery")
	event:destroy()
	refuses(function()
		event.Event:Connect(function() end)
	end, "Destroyed events reject subscriptions")
	-- Request retries remain consumed after receipt eviction and after failures.
	local delivered, applied, replayed = {}, 0, 0
	local queue
	queue = Queue.new({
		decode = decode,
		session = function()
			return "editor"
		end,
		emit = function(id, value)
			delivered[id] = U.copy(value)
			return U.copy(value)
		end,
		replay = function(answer, id)
			replayed += 1
			delivered[id] = U.copy(answer)
		end,
		dispatch = function(r)
			if r.command == "describe" then
				return { nextSequence = queue.sequence + 1 }
			end
			applied += 1
			if r.command == "nested" then
				queue:receive(U.encode({
					requestId = "nested-next",
					command = "read",
					editorSession = "editor",
					sequence = r.sequence + 1,
				}))
			end
			if r.command == "fail" then
				error("expected refusal")
			end
			return { count = applied }
		end,
	})
	local firstRequest = U.encode({ requestId = "one", command = "apply", editorSession = "editor", sequence = 1 })
	queue:receive(firstRequest)
	queue:receive(firstRequest)
	check(applied == 1 and replayed == 1, "A duplicate request applies once")
	queue:receive(U.encode({ requestId = "one", command = "different", editorSession = "editor", sequence = 1 }))
	check(not delivered.one.ok and applied == 1, "Conflicting duplicate is refused")
	for sequence = 2, 131 do
		queue:receive(U.encode({
			requestId = "request-" .. sequence,
			command = "read",
			editorSession = "editor",
			sequence = sequence,
		}))
	end
	queue:receive(firstRequest)
	check(applied == 131 and not delivered.one.ok, "An evicted request cannot replay its mutation")
	queue:receive(U.encode({ requestId = "failure", command = "fail", editorSession = "editor", sequence = 132 }))
	check(not delivered.failure.ok and queue.sequence == 132, "A terminal failure consumes its admitted sequence")
	queue:receive(U.encode({ requestId = "nest", command = "nested", editorSession = "editor", sequence = 133 }))
	check(queue.sequence == 134 and delivered["nested-next"].ok, "Yielding/nested work uses one ordered worker")
	queue:receive("12")
	check(not delivered.invalid.ok and not queue.running, "Malformed scalar request does not wedge the worker")
	queue:destroy()
	local count = applied
	queue:receive(firstRequest)
	check(applied == count, "Closed endpoint accepts no work")
	local executions, failPublication = 0, true
	local publicationQueue = Queue.new({
		decode = decode,
		session = function()
			return "editor"
		end,
		dispatch = function()
			executions += 1
			return { executions = executions }
		end,
		emit = function(id, value)
			assert(not failPublication, "Injected publication failure")
			delivered[id] = U.copy(value)
			return U.copy(value)
		end,
		replay = function()
			error("Injected replay failure")
		end,
	})
	publicationQueue:receive(firstRequest)
	check(
		not publicationQueue.running and executions == 1 and publicationQueue.deliveryProblem,
		"Publication failure releases the worker after consuming execution"
	)
	failPublication = false
	publicationQueue:receive(firstRequest)
	check(
		executions == 1 and delivered.one.ok and delivered.one.result.executions == 1,
		"Retry after failed delivery publishes the retained result without applying again"
	)
	publicationQueue:receive(firstRequest)
	check(not publicationQueue.running and executions == 1, "Replay publication failure does not wedge the worker")
	publicationQueue:receive(
		U.encode({ requestId = "next", command = "apply", editorSession = "editor", sequence = 2 })
	)
	check(executions == 2 and delivered.next.ok, "Requests continue after publication and replay failures")
	publicationQueue:destroy()
	return n
end
return Tests
