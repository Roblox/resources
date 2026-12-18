local Tests = {}
function Tests.run(package)
	local S, P = package.Shared, package.Plugin
	local U = require(S.Util)
	local M = require(S.Model)
	local Commands = require(S.Commands)
	local Selection = require(P.CellSelection)
	local View = require(P.TreeView)

	local n = 0
	local function check(v, message)
		n += 1
		assert(v, message)
	end
	local function refuses(fn, message)
		local ok = pcall(fn)
		check(not ok, message)
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.startMapId = "room"
	p.library.pages.sheet =
		{ name = "Synthetic", width = 16, height = 16, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet.0.0"] = { page = "sheet", col = 0, row = 0 }
	p = Commands.apply(p, {
		{ kind = "createLayer", mapId = "room", id = "upper", parent = "folder/world" },
		{ kind = "createLayer", mapId = "room", id = "hidden" },
		{ kind = "setNode", mapId = "room", key = "layer/hidden", patch = { visible = false } },
		{
			kind = "paint",
			mapId = "room",
			layerId = "ground",
			cells = { { u = 1, v = 1, ref = {
				definitionId = "sheet.0.0",
			} } },
		},
		{
			kind = "paint",
			mapId = "room",
			layerId = "upper",
			cells = {
				{ u = 3, v = 2, ref = { definitionId = "sheet.0.0", flipX = true } },
			},
		},
	})
	local doc = p.maps.room
	local rectangle = { u = 1, v = 1, width = 3, length = 2 }
	local selected = Selection.region(doc, "ground", true, rectangle)
	check(
		Selection.count(selected) == 12 and selected.upper and selected.ground and not selected.hidden,
		"All-layer selection includes visible layers only"
	)
	check(
		Selection.count(Selection.region(doc, "ground", false, rectangle)) == 6,
		"This-layer selection has one canonical entry"
	)
	check(
		Selection.has(selected, "2:1") and not Selection.has(selected, "0:0"),
		"Hit testing reads the shared cell selection"
	)
	local clipboard = Selection.capture(doc, selected)
	check(
		#clipboard.layers == 2 and clipboard.width == 3 and clipboard.length == 2,
		"Clipboard preserves layers and common bounds"
	)
	check(
		clipboard.layers[1].pattern.cells["0:0"] and clipboard.layers[2].pattern.cells["2:1"],
		"Clipboard does not flatten overlapping layer coordinates"
	)
	local operations = Selection.operations(doc, selected, { turns = 1 })
	local changed, report = Commands.apply(p, operations)
	check(
		changed.maps.room.map.layers.ground.tiles["2:1"] ~= nil
			and changed.maps.room.map.layers.upper.tiles["1:3"] ~= nil,
		"All layers rotate around the common origin"
	)
	check(
		Selection.count(report.selection.cells) == 12 and not report.cellSelection,
		"Command returns the same canonical selection, including empty selected cells"
	)
	local preview = Commands.apply(p, operations, { previewMap = "room" })
	check(U.equal(preview, changed), "Multi-layer canvas preview equals the committed command result")
	local copied = Commands.apply(p, Selection.operations(doc, selected, { dx = 4, copy = true }))
	check(
		copied.maps.room.map.layers.ground.tiles["1:1"] and copied.maps.room.map.layers.ground.tiles["5:1"],
		"Copy retains the original on its layer"
	)
	local locked = U.copy(p)
	locked.maps.room.map.tree["layer/upper"].locked = true
	local before = U.encode(locked)
	refuses(function()
		Commands.apply(locked, Selection.operations(locked.maps.room, selected, { dx = 1 }))
	end, "A locked selected layer rejects the complete gesture")
	check(U.encode(locked) == before, "Rejected multi-layer edit changes no input bytes")
	refuses(function()
		Selection.operations(doc, selected, { toLayerId = "ground" })
	end, "Multi-layer selection cannot silently share one destination")
	refuses(function()
		Commands.apply(p, {
			{
				kind = "transformCells",
				mapId = "room",
				layerId = "ground",
				keys = { "1:1" },
				bounds = {
					u = 2,
					v = 2,
					width = 1,
					length = 1,
				},
			},
		})
	end, "Explicit bounds must contain every selected cell")
	local pruned = Selection.prune(doc, { ground = { ["1:1"] = true, ["999:999"] = true }, gone = { ["1:1"] = true } })
	check(
		Selection.count(pruned) == 1 and pruned.ground["1:1"],
		"Reconciliation prunes deleted layers and out-of-map cells"
	)
	local parent, beforeKey = View.placement(doc, "layer/ground")
	check(parent == nil and beforeKey == "folder/world", "New layer goes above the selected Ground sibling")
	parent, beforeKey = View.placement(doc, "layer/upper")
	check(parent == "folder/world" and beforeKey == nil, "New World layer preserves its band")
	parent = View.placement(doc, "folder/world")
	check(parent == "folder/world", "World selection inserts inside World")
	local serial = 0
	local extracted = Commands.apply(p, Selection.operations(doc, selected, { newLayerName = "Selection" }), {
		allocate = function(prefix)
			serial += 1
			return prefix .. serial
		end,
	})
	check(U.count(extracted.maps.room.map.layers) == 5, "Layer via Cut creates separate layers atomically")
	return n
end
return Tests
