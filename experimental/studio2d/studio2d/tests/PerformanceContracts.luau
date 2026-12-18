-- Checks of how much work the code does, not of time. They do not measure frame rate in Studio.
local Tests = {}
function Tests.run(package)
	local S = package.Shared
	local M, U = require(S.Model), require(S.Util)
	local Commands, Draw, T = require(S.Commands), require(S.DrawList), require(S.Transform)
	local n = 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	check(type(Commands.movePreview) == "function", "Move has a disposable incremental preview")
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 128, 128, 16)
	p.startMapId = "room"
	p.library.pages.sheet = { name = "Sheet", width = 16, height = 16, image = "rbxassetid://0" }
	p.library.slices.prop = {
		name = "Prop",
		kind = "decor",
		pixels = {
			kind = "crop",
			page = "sheet",
			rect = { x = 0, y = 0, w = 16, h = 16 },
			size = { w = 16, h = 16 },
			trim = { x = 0, y = 0 },
		},
	}
	local ops = {}
	for i = 1, 1000 do
		table.insert(ops, {
			kind = "createInstance",
			mapId = "room",
			id = "o" .. i,
			art = { kind = "slice", slice = "prop" },
			x = (i % 100) * 16,
			y = math.floor(i / 100) * 16 + 32,
		})
	end
	p = Commands.apply(p, ops)
	local before = U.encode(p)
	local preview = Commands.movePreview(p, "room", { "object/o1" })
	local a, operations = preview:update(7.25, 9.5)
	local doc = a.maps.room
	local expected = Commands.apply(p, operations)
	check(U.equal(doc, expected.maps.room), "Preview agrees with validated command result")
	check(doc.tileObjects.o2 == p.maps.room.tileObjects.o2, "Unmoved records are shared read-only")
	check(doc.map.layers == p.maps.room.map.layers, "Tile data is not cloned on every Move")
	local list = Draw.build(a.library, doc, 0, { editor = true })
	local unchanged
	for _, item in ipairs(list) do
		if item.objectId == "o2" then
			unchanged = item
		end
	end
	local b = preview:update(-2, 3)
	check(a == b and b.maps.room == doc, "Pointer samples reuse one detached preview")
	Draw.refreshMoved(a.library, doc, preview.keys)
	local second = Draw.build(a.library, doc, 0, { editor = true })
	local full = Draw.compile(a.library, doc, true)
	local equivalent = true
	for i, item in ipairs(second) do
		equivalent = equivalent and item.id == full.units[i].id and U.equal(item.bounds, full.units[i].bounds)
		if item.objectId == "o2" then
			check(item == unchanged, "Unchanged draw item is reused")
		end
	end
	check(equivalent, "All thousand incremental items match fresh draw order and bounds")
	local x, y = T.anchor(doc.tileObjects.o1, 16)
	check(x == 14 and y == 35, "Samples derive from the press, not accumulated deltas")
	check(U.encode(p) == before, "Preview never mutates authored data")
	local locked = U.copy(p)
	locked.maps.room.tileObjects.o1.lockMove = true
	check(not pcall(function()
		Commands.movePreview(locked, "room", { "object/o1" }):update(1, 2)
	end), "Move preview preserves movement locks")
	local family = Commands.apply(p, {
		{ kind = "setObjectTransform", mapId = "room", id = "o1", rotation = 27, scale = 1.25, flipY = true },
		{ kind = "moveNodes", mapId = "room", keys = { "object/o2" }, parent = "object/o1" },
		{
			kind = "setCollider",
			mapId = "room",
			id = "attached",
			parent = "object/o1",
			record = {
				id = "attached",
				kind = "block",
				geometry = { shape = "rect", offset = { x = 25, y = 50 }, size = {
					w = 5,
					h = 7,
				} },
			},
		},
	})
	local f = Commands.movePreview(family, "room", { "object/o1", "object/o2" })
	local viewed, changes = f:update(15.375, -12.125)
	check(#changes == 1, "A selected follower moves exactly once with its parent")
	check(
		U.equal(viewed.maps.room, Commands.apply(family, changes).maps.room),
		"Rotated/flipped followers and attached collision match commit exactly"
	)
	local lockedChild = U.copy(family)
	lockedChild.maps.room.map.tree["collider/attached"].locked = true
	check(not pcall(function()
		Commands.movePreview(lockedChild, "room", { "object/o1" }):update(1, 2)
	end), "Inherited collider locks refuse the preview")
	check(not pcall(function()
		preview:update(0 / 0, 1)
	end), "Nonfinite preview movement is refused")
	for _, fixed in ipairs({ false, true }) do
		local grouped = Commands.apply(family, {
			{ kind = "groupNodes", mapId = "room", keys = { "object/o1", "object/o3" }, id = "clump", name = "Clump" },
			{
				kind = "setNode",
				mapId = "room",
				key = "folder/clump",
				patch = {
					together = if fixed then { anchorV = 5 } else {},
				},
			},
		})
		local moved = Commands.movePreview(grouped, "room", { "object/o1" })
		local previewed = moved:update(1, 0)
		local view = {
			editor = true,
			camera = { x = 0, y = 0 },
			viewport = { x = 500, y = 500 },
			actors = {
				remote = { id = "2", x = 4, y = 4 },
			},
		}
		Draw.build(grouped.library, previewed.maps.room, 0, view)
		moved:update(35, 90)
		Draw.refreshMoved(grouped.library, previewed.maps.room, moved.keys)
		local incremental = Draw.build(grouped.library, previewed.maps.room, 0, view)
		local fresh = Draw.build(grouped.library, U.copy(previewed.maps.room), 0, view)
		local same = #incremental == #fresh
		for i, item in ipairs(incremental) do
			same = same and item.id == fresh[i].id and U.equal(item.bounds, fresh[i].bounds)
		end
		check(same, "Moved followers and Together depth match fresh drawing, spatial culling and player interleaving")
	end
	return n
end
return Tests
