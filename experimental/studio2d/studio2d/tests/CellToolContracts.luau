-- The canvas's cell tools, through a stand-in for the editor that has no GUI. These checks do not
-- prove pointer input or drawing in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local S, P = package.Shared, package.Plugin
	local U = require(S.Util)
	local M = require(S.Model)
	local Commands = require(S.Commands)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local editor = helpers.loadIsolated(P.Editor, {
		require = function(module)
			if module == package.Runtime.Renderer then
				return {}
			end
			return require(module)
		end,
	})
	local p = M.project()
	p.library.pages.sheet =
		{ name = "Synthetic", width = 32, height = 16, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet.0.0"] = { page = "sheet", col = 0, row = 0 }
	p.library.tiles["sheet.1.0"] = { page = "sheet", col = 1, row = 0 }
	p.maps.room = M.newMap("room", "Room", "top", 8, 8, 16)
	p.maps.side = M.newMap("side", "Side", "side", 8, 8, 16)
	p.startMapId = "room"
	local stone = { definitionId = "sheet.1.0" }
	p = Commands.apply(p, {
		{ kind = "createLayer", mapId = "room", id = "upper", parent = "folder/world" },
		{
			kind = "paint",
			mapId = "room",
			layerId = "ground",
			cells = { { u = 2, v = 2, ref = stone }, { u = 5, v = 5, ref = stone } },
		},
		{
			kind = "paint",
			mapId = "side",
			layerId = "ground",
			cells = { { u = 1, v = 1, ref = stone }, { u = 2, v = 1, ref = stone } },
		},
	})
	-- The canvas path on every pointer move: dragTo collects brush cells, then previewDrag builds the commands.
	local function gesture(kind, from, to, options)
		options = options or {}
		local mapId = options.mapId or "room"
		local e = setmetatable({
			c = { project = p, selection = options.selection or { nodes = {} }, snap = false },
			camera = { x = 0, y = 0, scale = 1 },
			brush = { kind = "tile", id = "sheet.0.0" },
			brushSize = 1,
			fillMode = options.fillMode,
			eraseAll = options.eraseAll,
			sideKind = "platform",
			status = {},
		}, editor)
		local d = {
			kind = kind,
			doc = p.maps[mapId],
			project = p,
			layerId = options.layerId or "ground",
			x = from[1] * 16 + 8,
			y = from[2] * 16 + 8,
			cells = {},
		}
		e.drag = d
		e:dragTo(Vector2.new(from[1] * 16 + 8, from[2] * 16 + 8))
		e:dragTo(Vector2.new(to[1] * 16 + 8, to[2] * 16 + 8))
		return d.operations or {}, e.previewProject, d.problem
	end
	local function cells(op)
		local keys = {}
		for _, cell in ipairs(op.cells) do
			table.insert(keys, U.key(cell.u, cell.v))
		end
		table.sort(keys)
		return table.concat(keys, " ")
	end
	local ops = gesture("paint", { 1, 1 }, { 3, 1 })
	check(
		#ops == 1
			and ops[1].kind == "paint"
			and ops[1].layerId == "ground"
			and cells(ops[1]) == "1:1 2:1 3:1"
			and ops[1].cells[1].ref.definitionId == "sheet.0.0",
		"A paint stroke paints every cell under the brush"
	)
	ops = gesture("erase", { 1, 2 }, { 3, 2 })
	check(
		#ops == 1 and cells(ops[1]) == "1:2 2:2 3:2" and ops[1].cells[1].ref == nil,
		"An erase stroke clears every cell under the brush"
	)
	ops = gesture("erase", { 0, 0 }, { 0, 0 }, { eraseAll = true })
	check(#ops == 2 and ops[1].layerId ~= ops[2].layerId, "Erase on all layers writes each unlocked layer")
	local preview, problem
	ops, preview, problem = gesture("fill", { 0, 0 }, { 0, 0 })
	check(
		#ops == 1 and ops[1].kind == "fill" and ops[1].u == 0 and ops[1].v == 0 and not problem,
		"A contiguous fill sends one seeded fill command"
	)
	local tiles = preview.maps.room.map.layers.ground.tiles
	check(
		U.count(tiles) == 64 and tiles["2:2"].definitionId == "sheet.1.0",
		"Without a selection, a contiguous fill floods to the map edge and skips other tiles"
	)
	ops = gesture("fill", { 1, 1 }, { 2, 3 }, { fillMode = "rectangle" })
	check(#ops == 1 and cells(ops[1]) == "1:1 1:2 1:3 2:1 2:2 2:3", "A rectangle fill covers the dragged rectangle")
	ops = gesture("fill", { 2, 2 }, { 2, 2 }, { fillMode = "matching" })
	check(#ops == 1 and cells(ops[1]) == "2:2 5:5", "Matching fill replaces every matching tile on the layer")
	ops = gesture("sideCollision", { 0, 1 }, { 3, 1 }, { mapId = "side" })
	check(
		#ops == 1
			and ops[1].kind == "setCellCollision"
			and table.concat(ops[1].keys, " ") == "1:1 2:1"
			and ops[1].collision == "platform",
		"Side collision paints only occupied cells under the brush"
	)
	-- An active cell selection bounds every cell tool to its selected cells on its layers.
	local square = { ground = { ["1:1"] = true, ["2:1"] = true, ["1:2"] = true, ["2:2"] = true } }
	local selected = { nodes = {}, cells = square }
	ops, preview, problem = gesture("fill", { 1, 1 }, { 1, 1 }, { selection = selected })
	tiles = preview and preview.maps.room.map.layers.ground.tiles or {}
	check(
		tiles["1:1"] and tiles["2:1"] and tiles["1:2"] and U.count(tiles) == 5,
		"Fill (G) inside a selection stops at the selection edge instead of flooding the map"
	)
	check(
		#ops == 1 and ops[1].kind == "fill" and ops[1].keys and #ops[1].keys == 4 and not problem,
		"Fill (G) inside a selection sends the selected keys with its start"
	)
	check(tiles["2:2"].definitionId == "sheet.1.0", "Fill (G) keeps a different tile inside the selection")
	ops = gesture("fill", { 6, 6 }, { 6, 6 }, { selection = selected })
	check(#ops == 0, "A fill click outside the selection changes nothing")
	local empty = { nodes = {}, cells = { ground = { ["5:0"] = true, ["6:0"] = true, ["5:1"] = true } } }
	ops = gesture("fill", { 6, 0 }, { 6, 0 }, { selection = empty })
	local executed
	local chrome = setmetatable({
		c = {
			project = p,
			selection = empty,
			doc = function()
				return p.maps.room
			end,
			execute = function(_, operations)
				executed = operations
			end,
		},
		brush = { kind = "tile", id = "sheet.0.0" },
	}, editor)
	chrome:fillSelection()
	check(
		U.equal(Commands.apply(p, ops), Commands.apply(p, executed)),
		"On an empty selection, Fill (G) and the task bar's Fill produce the same map"
	)
	ops = gesture("paint", { 0, 1 }, { 4, 1 }, { selection = selected })
	check(#ops == 1 and cells(ops[1]) == "1:1 2:1", "A paint stroke changes only selected cells")
	ops = gesture("paint", { 6, 6 }, { 7, 6 }, { selection = selected })
	check(#ops == 0, "A stroke wholly outside the selection sends no command")
	ops = gesture("paint", { 1, 1 }, { 2, 1 }, { selection = selected, layerId = "upper" })
	check(#ops == 0, "A cell tool on a layer outside the selection changes nothing")
	ops = gesture("erase", { 0, 0 }, { 3, 3 }, { selection = selected })
	check(#ops == 1 and cells(ops[1]) == "1:1 2:2", "An erase stroke clears only selected cells")
	ops = gesture("erase", { 1, 1 }, { 1, 1 }, { selection = selected, eraseAll = true })
	check(#ops == 1 and ops[1].layerId == "ground", "Erase on all layers skips layers outside the selection")
	ops = gesture("fill", { 0, 0 }, { 3, 3 }, { selection = selected, fillMode = "rectangle" })
	check(#ops == 1 and cells(ops[1]) == "1:1 1:2 2:1 2:2", "A rectangle fill stays inside the selection")
	ops = gesture("fill", { 2, 2 }, { 2, 2 }, { selection = selected, fillMode = "matching" })
	check(#ops == 1 and cells(ops[1]) == "2:2", "Matching fill replaces matching tiles only inside the selection")
	ops = gesture(
		"sideCollision",
		{ 0, 1 },
		{ 3, 1 },
		{ mapId = "side", selection = { nodes = {}, cells = { ground = { ["1:1"] = true } } } }
	)
	check(#ops == 1 and table.concat(ops[1].keys, " ") == "1:1", "Side collision paints only selected occupied cells")
	-- Agents use the same bound through fill.keys; commands never read editor state.
	local function fill(u, v, keys)
		return Commands.apply(p, {
			{
				kind = "fill",
				mapId = "room",
				layerId = "ground",
				u = u,
				v = v,
				ref = { definitionId = "sheet.0.0" },
				keys = keys,
			},
		})
	end
	tiles = fill(0, 0, { "0:0", "1:0", "3:0" }).maps.room.map.layers.ground.tiles
	check(
		tiles["0:0"] and tiles["1:0"] and not tiles["3:0"] and not tiles["2:0"] and not tiles["0:1"],
		"fill.keys bounds the flood, which stays contiguous inside the keys"
	)
	local function refuses(callback, message)
		check(not pcall(callback), message)
	end
	refuses(function()
		fill(4, 4, { "0:0" })
	end, "A fill that starts outside its keys is refused")
	refuses(function()
		fill(0, 0, { "0:0", "8:0" })
	end, "Fill keys must lie inside the map")
	refuses(function()
		fill(0, 0, { "0:0", "0:0" })
	end, "Fill keys must be unique")
	local Semantic = require(S.Semantic)
	local paths = Semantic.paths(p, {
		{ kind = "fill", mapId = "room", layerId = "ground", u = 0, v = 0, ref = stone, keys = { "0:0" } },
	}, {})
	local layerGuarded = false
	for _, path in ipairs(paths) do
		check(not (path[4] == "tree" and path[5] == "0:0"), "Fill keys do not become fictitious tree nodes")
		if path[4] == "layers" and path[5] == "ground" and path[6] == "tiles" and path[7] == nil then
			layerGuarded = true
		end
	end
	check(layerGuarded, "A bounded fill keeps its whole-layer guard")
	return n
end
return Tests
