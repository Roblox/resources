local Tests = {}
function Tests.run(package)
	local S = package.Shared
	local U = require(S.Util)
	local M = require(S.Model)
	local Commands = require(S.Commands)
	local Cells = require(S.CellEdits)
	local Draw = require(S.DrawList)
	local Tree = require(S.Tree)
	local Snapshots = require(S.Snapshots)

	local Facts = require(S.Facts)
	local Merge = require(package.Plugin.ImportMerge)
	local n = 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	local function refuses(fn, message)
		local ok = pcall(fn)
		check(not ok, message)
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 64, 48, 16)
	p.startMapId = "room"
	p.library.pages.sheet =
		{ name = "Sheet", width = 32, height = 16, image = "rbxassetid://123", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet.0.0"] = { page = "sheet", col = 0, row = 0 }
	p.library.tiles["sheet.1.0"] = { page = "sheet", col = 1, row = 0 }
	p.library.slices.prop = {
		name = "Prop",
		pixels = {
			kind = "crop",
			page = "sheet",
			rect = { x = 0, y = 0, w = 16, h = 16 },
			size = { w = 16, h = 16 },
			trim = {
				x = 0,
				y = 0,
			},
		},
		kind = "decor",
	}
	local layer = p.maps.room.map.layers.ground
	layer.tiles["2:2"] = { definitionId = "sheet.0.0" }
	layer.tiles["3:2"] = { definitionId = "sheet.1.0" }
	local moved = Commands.apply(
		p,
		{ { kind = "transformCells", mapId = "room", layerId = "ground", keys = { "2:2", "3:2" }, dx = 1, dy = 0 } }
	)
	check(moved.maps.room.map.layers.ground.tiles["2:2"] == nil, "Cell move removes original source")
	check(
		moved.maps.room.map.layers.ground.tiles["3:2"].definitionId == "sheet.0.0"
			and moved.maps.room.map.layers.ground.tiles["4:2"].definitionId == "sheet.1.0",
		"Overlapping cell move reads one detached capture"
	)
	local pattern = Cells.capture(layer, { "2:2", "3:2" })
	for turns = -4, 4 do
		local rotated = Cells.transformed(pattern, turns, false, false)
		local back = Cells.transformed(rotated, -turns, false, false)
		check(U.equal(back, pattern), "Grid turns preserve references and compose exactly")
	end
	local flipped = Cells.transformed(pattern, 0, true, false)
	check(
		flipped.cells["1:0"].definitionId == "sheet.0.0" and flipped.cells["1:0"].flipX,
		"Flip moves cells and flips the tile"
	)
	local extracted = Commands.apply(p, {
		{
			kind = "transformCells",
			mapId = "room",
			layerId = "ground",
			keys = { "2:2" },
			newLayerId = "extract",
			newLayerName = "Selection",
		},
	})
	check(
		extracted.maps.room.map.layers.extract.tiles["2:2"] ~= nil
			and not extracted.maps.room.map.layers.ground.tiles["2:2"],
		"Extract moves cells into one new layer"
	)
	check(Tree.index(extracted.maps.room).rank["layer/extract"] == 2, "Extract is adjacent to its source layer")
	refuses(function()
		Commands.apply(
			p,
			{ { kind = "transformCells", mapId = "room", layerId = "ground", keys = { "2:2", "3:2" }, dx = 64 } }
		)
	end, "Off-map move refuses the whole gesture")
	local locked = U.copy(p)
	locked.maps.room.map.tree["folder/world"].locked = true
	refuses(function()
		Commands.apply(
			locked,
			{ { kind = "createInstance", mapId = "room", id = "one", art = { kind = "slice", slice = "prop" } } }
		)
	end, "Cannot place into a locked World")
	refuses(function()
		Commands.apply(
			locked,
			{ { kind = "moveNodes", mapId = "room", keys = { "layer/ground" }, parent = "folder/world" } }
		)
	end, "Cannot reparent into a locked World")
	local replaced = Commands.apply(p, {
		{
			kind = "replaceArtwork",
			mapId = "room",
			scope = "selection",
			cells = { ground = { "2:2" } },
			from = { kind = "tile", id = "sheet.0.0" },
			to = { kind = "tile", id = "sheet.1.0" },
		},
	})
	check(
		replaced.maps.room.map.layers.ground.tiles["2:2"].definitionId == "sheet.1.0"
			and replaced.maps.room.map.layers.ground.tiles["3:2"].definitionId == "sheet.1.0",
		"Replace changes only the captured cell selection"
	)
	local many = {}
	for i = 1, 300 do
		table.insert(many, {
			kind = "createInstance",
			mapId = "room",
			id = "prop" .. i,
			art = { kind = "slice", slice = "prop" },
			x = 16 * (i % 30) + 8,
			y = 16 * 10,
		})
	end
	p = Commands.apply(p, many)
	local first = Draw.build(
		p.library,
		p.maps.room,
		0,
		{ actors = { { id = "2", x = 4, y = 10 }, { id = "1", x = 4, y = 10, localActor = true } } }
	)
	local again = Draw.build(
		p.library,
		p.maps.room,
		1,
		{ actors = { { id = "2", x = 4, y = 10 }, { id = "1", x = 4, y = 10, localActor = true } } }
	)
	check(#first == 304 and #again == 304, "All 300 equal-depth instances remain separate drawables")
	for i = 1, #first do
		check(first[i].id == again[i].id, "Cached order has deterministic ties")
	end
	local picked = Draw.pick(first, p.library, 16, 24, 159)
	check(picked and picked.objectId, "Reverse drawing order picks individual overlapping instances")
	check(
		#Draw.build(p.library, p.maps.room, 2, { camera = { x = 0, y = 0 }, viewport = { x = 32, y = 32 } }) < #first,
		"Draw list culls outside the visible camera"
	)
	p.library.slices.animated = U.copy(p.library.slices.prop)
	p.library.slices.animated.clip = { loop = "loop", frames = { { slice = "prop", ms = 100 } } }
	p = Commands.apply(p, {
		{
			kind = "setReferenceImage",
			mapId = "room",
			id = "reference",
			record = { slice = "animated", x = 10, y = 10 },
		},
	})
	local snapshot = Snapshots.project(p, "room", true)
	check(
		snapshot.library.slices.animated and snapshot.library.slices.prop,
		"Editor reference roots include clip dependencies"
	)
	M.validate(snapshot, true)
	check(true, "Reference-only snapshot validates")
	local character = {
		name = "Hero",
		size = { w = 16, h = 16 },
		pivot = { x = 8, y = 16 },
		clips = {
			idle = { loop = "loop", facings = { down = { { slice = "prop", ms = 100 } } } },
			walk = { loop = "loop", facings = { down = { { slice = "prop", ms = 100 } } } },
		},
	}
	local lib = U.copy(p.library)
	lib.characters.hero = character
	local names = {}
	names[U.encode({ "import-1", "hero.json", "character", "Hero", "" })] = Facts.key("character", "hero")
	local source = {
		format = 2,
		fileName = "hero.json",
		fingerprint = string.rep("a", 64),
		profile = "test",
		settings = {},
		members = {},
		pages = {},
		names = names,
	}
	lib.imports["import-1"] = U.copy(source)
	lib.imports["import-1"].base = Facts.flatten("character", "hero", character)
	lib.imports["import-1"].readers = {}
	local proposed = U.copy(character)
	proposed.clips.walk = nil
	local merged = Merge.apply(lib, "import-1", { { kind = "character", id = "hero", record = proposed } }, source)
	check(
		merged.characters.hero.clips.walk.removed and #merged.characters.hero.clips.walk.facings.down == 1,
		"Removed character clip retains frames with a tombstone"
	)
	check(merged.characters.hero.clips.idle.removed == nil, "Active character clip remains active")
	local key = Facts.key("character", "hero", { "clips", "idle" })
	lib.overrides[key] = true
	proposed.clips.idle.facings.down[1].ms = 200
	local keep = Merge.apply(lib, "import-1", { { kind = "character", id = "hero", record = proposed } }, source)
	check(keep.characters.hero.clips.idle.facings.down[1].ms == 100, "Structured clip pin preserves all child facts")
	local take = Merge.apply(
		lib,
		"import-1",
		{ { kind = "character", id = "hero", record = proposed } },
		source,
		{ [key] = "file" }
	)
	check(
		take.characters.hero.clips.idle.facings.down[1].ms == 200 and not take.overrides[key],
		"Taking file at pinned parent clears its intent"
	)
	return n
end
return Tests
