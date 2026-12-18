local Tests = {}
function Tests.run(package)
	local S = package.Shared
	local U = require(S.Util)
	local M = require(S.Model)
	local Commands = require(S.Commands)
	local Collision = require(S.Collision)
	local Library = require(S.Library)
	local Alpha = require(S.Alpha)
	local Terrain = require(S:FindFirstChild("Terrain"))
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function near(a, b)
		return math.abs(a - b) < 0.001
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.startMapId = "room"
	p.library.pages.sheet =
		{ name = "Synthetic", width = 32, height = 16, image = "rbxassetid://0", grid = { w = 8, h = 16 } }
	for col = 0, 3 do
		p.library.tiles["sheet." .. col .. ".0"] = { page = "sheet", col = col, row = 0 }
	end
	local bottom, top = p.library.tiles["sheet.0.0"], p.library.tiles["sheet.1.0"]
	bottom.kind = "wall"
	top.kind = "ground"
	local alpha, blocks = Alpha.build({ w = 8, h = 16 }, function()
		return 255
	end)
	top.alpha = alpha
	p.library.alpha[alpha.fingerprint] = blocks
	p = Commands.apply(p, {
		{ kind = "createLayer", mapId = "room", id = "top", name = "Top" },
		{ kind = "moveNodes", mapId = "room", keys = { "layer/top" }, before = "folder/world" },
		{
			kind = "paint",
			mapId = "room",
			layerId = "ground",
			cells = { { u = 2, v = 2, ref = {
				definitionId = "sheet.0.0",
			} } },
		},
		{
			kind = "paint",
			mapId = "room",
			layerId = "top",
			cells = { { u = 2, v = 2, ref = {
				definitionId = "sheet.1.0",
			} } },
		},
	})
	local function merged(q)
		local result, report =
			Commands.apply(q, { { kind = "mergeTileLayers", mapId = "room", ids = { "ground", "top" } } })
		return report.discarded[1], result
	end
	local note = merged(p)
	check(
		note.collisionChanged and note.before.physics.kind == "solid" and note.after.physics.kind == "none",
		"Merge reports kind-derived collision loss"
	)
	check(not note.pixelLoss, "Exact full alpha can prove an opaque static overlap")
	local q = U.copy(p)
	q.library.tiles["sheet.1.0"].properties = { deck = true }
	note = merged(q)
	check(
		note.deckChanged and note.after.physics.kind == "open",
		"Merge reports a deck opening independently of explicit collision"
	)
	q = U.copy(p)
	q.library.tiles["sheet.1.0"] = U.copy(q.library.tiles["sheet.0.0"])
	q.library.tiles["sheet.1.0"].col = 1
	q.library.tiles["sheet.0.0"].shapes = { { x = 0, y = 0, w = 2, h = 4 } }
	q.library.tiles["sheet.1.0"].shapes = { { x = 0, y = 0, w = 2, h = 4 } }
	q.maps.room.map.layers.top.tiles["2:2"].rotation = 90
	note = merged(q)
	check(
		note.transformChanged and note.collisionChanged,
		"Merge reports transformed collision even for identical source rectangles"
	)
	check(
		near(note.before.physics.shapes[1].w, 4) and near(note.before.physics.shapes[1].h, 4),
		"Collision preview fits a rectangular source tile to the map cell"
	)
	check(
		U.equal(note.after.physics, Collision.tile(q.library, q.maps.room.map.layers.top.tiles["2:2"], "top", 2, 2, 16)),
		"Preview uses the runtime tile contribution"
	)
	check(
		note.sortChanged
			and near(note.after.sortY, Library.tileSortY(q.library, q.maps.room.map.layers.top.tiles["2:2"], 2, 2, 16)),
		"Tile sort point follows the same fitted symmetry"
	)
	q.maps.room.map.view = "side"
	note = merged(q)
	check(
		note.transformChanged and not note.collisionChanged and not note.sortChanged,
		"Side-view art transforms leave occupancy and order unchanged"
	)
	q.maps.room.map.layers.top.tiles["2:2"].collision = "none"
	note = merged(q)
	check(
		note.collisionChanged and note.after.physics.kind == "none",
		"Side-view placement collision overrides appear in Merge"
	)
	q = U.copy(p)
	q.library.tiles["sheet.2.0"].clip = { loop = "loop", frames = { { tile = "sheet.0.0", ms = 100 } } }
	local variants = {}
	for _, mask in ipairs(Terrain.masks("edge")) do
		variants[tostring(mask)] = "sheet.0.0"
	end
	q.library.terrainSets.terrain = { name = "Terrain", mode = "edge", variants = variants }
	q.library.sources.pattern =
		{ name = "Pattern", width = 1, length = 1, cells = { ["0:0"] = { definitionId = "sheet.0.0" } } }
	local changed, report = Commands.apply(q, {
		{
			kind = "replaceArtwork",
			mapId = "room",
			scope = "map",
			from = { kind = "tile", id = "sheet.0.0" },
			to = { kind = "tile", id = "sheet.1.0" },
		},
	})
	local excluded = {}
	for _, row in ipairs(report.excluded) do
		excluded[row.kind] = true
	end
	check(excluded.tileClip and excluded.terrainSet and excluded.source, "Replace lists every indirect tile dependency")
	check(U.equal(changed.library, q.library), "Scoped Replace preserves shared Library definitions")
	check(report.notes[1].collisionChanged, "Tile Replace previews inherited collision loss")
	q = U.copy(p)
	q.library.slices.a = {
		name = "A",
		kind = "decor",
		pixels = {
			kind = "crop",
			page = "sheet",
			rect = { x = 0, y = 0, w = 8, h = 16 },
			size = { w = 8, h = 16 },
			trim = {
				x = 0,
				y = 0,
			},
		},
	}
	q.library.slices.b = U.copy(q.library.slices.a)
	q.library.slices.b.name = "B"
	q.library.slices.b.kind = "prop"
	q.library.slices.b.hit = { { shape = "rect", offset = { x = 4, y = 14 }, size = { w = 8, h = 4 } } }
	q = Commands.apply(q, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "object",
			record = {
				name = "Object",
				key = "object",
				state = "active",
				u = 4,
				v = 4,
				states = {
					active = { art = { kind = "slice", slice = "a" } },
					unused = { art = { kind = "slice", slice = "a" }, collision = { mode = "off" } },
				},
			},
		},
	})
	changed, report = Commands.apply(q, {
		{
			kind = "replaceArtwork",
			mapId = "room",
			scope = "map",
			from = { kind = "slice", id = "a" },
			to = {
				kind = "slice",
				id = "b",
			},
		},
	})
	local byState = {}
	for _, row in ipairs(report.notes) do
		if type(row) == "table" then
			byState[row.state] = row
		end
	end
	check(
		report.replaced == 2 and byState.active.collisionChanged,
		"Replace covers all direct states and resolved inherited collision"
	)
	check(
		byState.unused.inactive and not byState.unused.collisionChanged and byState.unused.after.physics.kind == "none",
		"Explicit state off survives replacement"
	)
	check(
		changed.maps.room.tileObjects.object.id == "object" and changed.maps.room.tileObjects.object.u == 4,
		"Replacement preserves stable identity and placement"
	)
	check(
		U.equal(
			byState.active.after.physics,
			Collision.object(changed.library, changed.maps.room.tileObjects.object, "top", 16, 16, 16)
		),
		"Instance preview and runtime use the same geometry"
	)
	return n
end
return Tests
