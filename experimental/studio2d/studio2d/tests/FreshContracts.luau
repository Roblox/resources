--# selene: allow(shadowing)
local Tests = {}
function Tests.run(package, helpers)
	local decode = helpers.decode
	local U = require(package.Shared.Util)
	local M = require(package.Shared.Model)
	local T = require(package.Shared.Transform)
	local Tree = require(package.Shared.Tree)
	local Alpha = require(package.Shared.Alpha)
	local Library = require(package.Shared.Library)
	local Collision = require(package.Shared.Collision)
	local Commands = require(package.Shared.Commands)
	local Codec = require(package.Shared.Codec)
	local Transactions = require(package.Shared.Transactions)
	local n = 0
	local function check(value, label)
		n += 1
		assert(value, label)
	end
	local function refuses(fn, label)
		local ok = pcall(fn)
		check(not ok, label)
	end
	local function near(a, b)
		return math.abs(a - b) < 1 / 512
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 32, 24, 16)
	p.startMapId = "room"
	p.camera = { cellsHigh = 19 }
	p.library.pages["sheet-test"] = { name = "Synthetic page", width = 64, height = 64, grid = { w = 16, h = 16 } }
	p.library.tiles["sheet-test.0.0"] = { page = "sheet-test", col = 0, row = 0, kind = "ground", collision = "none" }
	p.library.slices["slc-arch"] = {
		name = "Arch",
		pixels = {
			kind = "crop",
			page = "sheet-test",
			rect = { x = 0, y = 0, w = 32, h = 32 },
			size = { w = 32, h = 32 },
			trim = {
				x = 0,
				y = 0,
			},
		},
		pivot = { x = 16, y = 32 },
		hit = {
			{ shape = "rect", offset = { x = 3, y = 26 }, size = { w = 6, h = 12 } },
			{ shape = "rect", offset = { x = 29, y = 26 }, size = { w = 6, h = 12 } },
		},
	}
	local serial = 0
	local function apply(base, ops)
		return Commands.apply(base, ops, {
			allocate = function(prefix)
				serial += 1
				return prefix .. serial
			end,
		})
	end
	p = apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "arch-a",
			name = "Arch A",
			art = { kind = "slice", slice = "slc-arch" },
			x = 128,
			y = 128,
		},
		{
			kind = "createInstance",
			mapId = "room",
			id = "arch-b",
			name = "Arch B",
			art = { kind = "slice", slice = "slc-arch" },
			x = 224,
			y = 128,
		},
		{
			kind = "paint",
			mapId = "room",
			layerId = "ground",
			cells = {
				{ u = 0, v = 0, ref = { definitionId = "sheet-test.0.0" } },
				{ u = 17, v = 17, ref = { definitionId = "sheet-test.0.0" } },
			},
		},
	})
	check(M.validate(p) == p, "C1 fresh project validates")
	local function invalid(change, label)
		local q = U.copy(p)
		change(q)
		refuses(function()
			M.validate(q)
		end, label)
	end
	invalid(function(q)
		q.schemaVersion = 3
	end, "Old schema refused")
	invalid(function(q)
		q.maps.room.map.tree["object/arch-a"].renderPlane = "front"
	end, "Second band owner refused")
	invalid(function(q)
		q.maps.room.tileObjects["arch-a"].states.default.art.cells = {}
	end, "Legacy art variant refused")
	invalid(function(q)
		q.maps.room.map.layers.ground.tiles["0:0"].definitionId = "sheet-test.1.0"
	end, "Sparse absent tile not fabricated")
	invalid(function(q)
		q.maps.room.tileObjects["arch-a"].collision = { mode = "on", shapes = {} }
	end, "Empty collision shapes refused")
	invalid(function(q)
		q.maps.room.map.tree["folder/world"].parent = "object/arch-a"
	end, "World cannot be nested")
	invalid(function(q)
		q.maps.room.map.tree["folder/world"].order = 1
	end, "Sibling order collision refused")
	invalid(function(q)
		q.maps.room.tileObjects["arch-a"].key = "arch-b"
	end, "Key cannot shadow another object ID")
	invalid(function(q)
		q.maps.room.map.collision.x =
			{ id = "x", kind = "open", geometry = { shape = "circle", offset = { x = 10, y = 10 }, radius = 2 } }
	end, "Every collider needs a node")
	invalid(function(q)
		q.maps.room.tileObjects["arch-a"].scale = 0
	end, "Zero scale refused")
	invalid(function(q)
		q.library.slices["slc-arch"].pixels.trim.x = 40
	end, "Bad trim refused")
	invalid(function(q)
		q.maps.room.map.width = 513
	end, "Map size ceiling enforced")
	local field = Collision.top(p, p.maps.room)
	check(field:canMove(128, 100, 0, 45, 2.72), "C2 arch opening passes a whole body")
	check(not field:canMove(115, 100, 0, 45, 2.72), "C2 arch left support blocks")
	check(not field:canMove(141, 100, 0, 45, 2.72), "C2 arch right support blocks")
	local moved = apply(p, {
		{
			kind = "setObjectTransform",
			mapId = "room",
			id = "arch-a",
			x = 130.25,
			y = 129.125,
			scale = 1.3,
			rotation = 27,
			flipX = true,
		},
	})
	check(
		U.equal(p.maps.room.tileObjects["arch-b"], moved.maps.room.tileObjects["arch-b"]),
		"Second instance remains independent"
	)
	local o = moved.maps.room.tileObjects["arch-a"]
	local x, y = T.anchor(o, 16)
	check(near(x, 130.25) and near(y, 129.125), "Fractional world pivot retained")
	for turn = -175, 175, 25 do
		for _, flip in ipairs({ false, true }) do
			local obj = U.copy(o)
			obj.rotation = turn
			obj.flipY = flip
			for _, q in ipairs({ { 0, 0 }, { 16, 32 }, { 7.3, 21.9 } }) do
				local xx, yy = T.point(obj, 16, { x = 16, y = 32 }, q[1], q[2])
				local lx, ly = T.localPoint(obj, 16, { x = 16, y = 32 }, xx, yy)
				check(near(lx, q[1]) and near(ly, q[2]), "C3 transform inverse")
			end
		end
	end
	for xx = -40, 40, 0.125 do
		local obj = {}
		T.position(obj, xx, xx / 3, 16)
		local ax, ay = T.anchor(obj, 16)
		check(
			near(ax, xx)
				and near(ay, xx / 3)
				and (obj.dx or 0) >= -8
				and (obj.dx or 0) < 8
				and (obj.dy or 0) >= -8
				and (obj.dy or 0) < 8,
			"Pivot quantization/decomposition"
		)
	end
	local followed =
		apply(p, { { kind = "moveNodes", mapId = "room", keys = { "object/arch-b" }, parent = "object/arch-a" } })
	check(U.equal(followed.maps.room.tileObjects, p.maps.room.tileObjects), "Reparent preserves world transforms")
	followed = apply(
		followed,
		{ { kind = "setObjectTransform", mapId = "room", id = "arch-a", x = 144, y = 144, scale = 2, rotation = 90 } }
	)
	x, y = T.anchor(followed.maps.room.tileObjects["arch-b"], 16)
	check(near(x, 144) and near(y, 336), "Follower applies one parent affine delta")
	local locked = U.copy(p)
	locked.maps.room.map.tree["object/arch-b"].parent = "object/arch-a"
	locked.maps.room.tileObjects["arch-b"].lockMove = true
	refuses(function()
		apply(locked, { { kind = "setObjectTransform", mapId = "room", id = "arch-a", x = 140 } })
	end, "Locked follower refuses whole gesture")
	local grouped = apply(p, {
		{
			kind = "groupNodes",
			mapId = "room",
			keys = { "object/arch-a", "object/arch-b" },
			id = "arches",
			name = "Arches",
		},
	})
	grouped = apply(grouped, { { kind = "setNode", mapId = "room", key = "folder/arches", patch = { together = {} } } })
	check(Tree.index(grouped.maps.room).together["object/arch-a"] == "folder/arches", "Together resolves once in tree")
	local ungrouped = apply(grouped, { { kind = "ungroupFolder", mapId = "room", key = "folder/arches" } })
	check(
		not ungrouped.maps.room.map.tree["folder/arches"]
			and U.equal(ungrouped.maps.room.tileObjects, p.maps.room.tileObjects),
		"Ungroup preserves instances"
	)
	refuses(function()
		apply(p, { { kind = "removeNodes", mapId = "room", keys = { "folder/world" }, children = "cascade" } })
	end, "Cannot delete World")
	local attached = apply(p, {
		{
			kind = "setCollider",
			mapId = "room",
			id = "support",
			parent = "object/arch-a",
			record = { kind = "block", geometry = { shape = "circle", offset = { x = 128, y = 110 }, radius = 3 } },
		},
	})
	attached = apply(
		attached,
		{ { kind = "setInstance", mapId = "room", id = "arch-a", patch = { collision = { mode = "off" } } } }
	)
	check(
		not Collision.top(attached, attached.maps.room):clear(128, 110, 1),
		"Attached collider independent of state blocking"
	)
	attached = apply(attached, { { kind = "setInstance", mapId = "room", id = "arch-a", patch = { hidden = true } } })
	check(
		Collision.top(attached, attached.maps.room):clear(128, 110, 1),
		"Hidden ancestor suppresses attached collider"
	)
	local eye = apply(p, { { kind = "setNode", mapId = "room", key = "object/arch-a", patch = { visible = false } } })
	check(not Collision.top(eye, eye.maps.room):clear(115, 124, 1), "Eye does not suppress collision")
	local descriptor, blocks = Alpha.build({ w = 16, h = 16 }, function(px, py)
		return if px == 7 and py == 9 then 1 else 0
	end)
	local al = { alpha = { [descriptor.fingerprint] = blocks } }
	check(
		Alpha.at(al, descriptor, { w = 16, h = 16 }, 7, 9) == true
			and not Alpha.at(al, descriptor, { w = 16, h = 16 }, 8, 9),
		"One-pixel alpha survives"
	)
	Alpha.validate(al, descriptor, { w = 16, h = 16 })
	check(true, "Alpha hash validates")
	local half, hblocks = Alpha.build({ w = 16, h = 16 }, function()
		return 128
	end)
	check(half.any and not half.full and next(hblocks) ~= nil, "Half transparency is not full opacity")
	local full, fblocks = Alpha.build({ w = 16, h = 16 }, function()
		return 255
	end)
	check(full.full and fblocks == nil, "Full alpha allocates no stored block table")
	Alpha.validate({ alpha = {} }, full, { w = 16, h = 16 })
	check(true, "Constant alpha has no stored blocks")
	local cover = Alpha.rectangles(20, 10, function(px)
		return px < 3 or px >= 17
	end)
	check(#cover == 2 and cover[1].w == 3 and cover[2].h == 10, "Run cover preserves two supports")
	local frames = { { slice = "a", ms = 100 }, { slice = "b", ms = 200 }, { slice = "c", ms = 100 } }
	check(Library.sample(frames, "once", 5).slice == "c", "Once holds last frame")
	check(Library.sample(frames, "loop", 0.45).slice == "a", "Loop uses stable epoch")
	check(Library.sample(frames, "pingpong", 0.45).slice == "b", "Pingpong reverse interior frame")
	local entries = Codec.pack(p)
	local loaded = Codec.unpack(entries, decode)
	check(U.equal(p, loaded), "C10 exact fresh storage round-trip")
	check(entries["Maps/room/Layers/ground/Chunks/1_1/Page0001"] ~= nil, "Cells store in correct chunk")
	local pages, hash = Codec.wire(entries, "test-session", 0, 0)
	local assembled = Codec.assemble(pages, decode)
	check(Codec.manifest(assembled) == hash and U.equal(entries, assembled), "C10 bounded wire round-trip")
	refuses(function()
		Codec.unpack({ Format = "8" }, decode)
	end, "Older container rejected before children")
	local badEntries = U.copy(entries)
	badEntries.Unknown = "{}"
	refuses(function()
		Codec.unpack(badEntries, decode)
	end, "Unknown storage path rejected")
	-- Every owner header is required, and the reader names the owner, never a child.
	local covered = {}
	for path in pairs(entries) do
		local owner = path:match("^(.+)/Metadata$")
		local children = 0
		for other in pairs(entries) do
			if owner and other ~= path and other:sub(1, #owner + 1) == owner .. "/" then
				children += 1
			end
		end
		if children > 0 then
			local damaged = U.copy(entries)
			damaged[path] = nil
			local ok, problem = pcall(Codec.unpack, damaged, decode)
			problem = tostring(problem)
			check(
				not ok
					and problem:find("Missing storage header: ", 1, true)
					and problem:find(" " .. owner .. " has ", 1, true)
					and not problem:find("Unknown storage entry", 1, true),
				"A missing header names its owner: " .. path
			)
			covered[(owner:match("^(%a+)/"))] = true
		end
	end
	check(covered.Maps and covered.Tilesets, "Owner-header checks cover the fixture's maps, layers and pages")
	for kind, owner in pairs({
		page = "Tilesets/p",
		source = "Sources/s",
		character = "Characters/c",
		clip = "Characters/c/Clips/walk",
		import = "Imports/i",
		map = "Maps/m",
		layer = "Maps/m/Layers/l",
	}) do
		local synthetic = {
			["Characters/c/Metadata"] = "{}",
			["Maps/m/Metadata"] = "{}",
			[owner .. "/Metadata"] = "{}",
			[owner .. "/Child/Page0001"] = "{}",
		}
		check(#Codec.orphans(synthetic) == 0, "A present " .. kind .. " header owns its children")
		synthetic[owner .. "/Metadata"] = nil
		local found = Codec.orphans(synthetic)
		check(
			#found == 1 and found[1].kind == kind and found[1].path == owner and found[1].entries == 1,
			"Codec.orphans names a missing " .. kind .. " header"
		)
	end
	local large = string.rep("x", 28001)
	refuses(function()
		Codec.wire({ x = large }, "s", 0, 0)
	end, "Oversized single wire entry rejected")
	local adapter = Transactions.memory(entries)
	local tx = Transactions.new(adapter, { decode = decode })
	local plan = tx:prepare({ { kind = "setObjectTransform", mapId = "room", id = "arch-a", x = 131.25 } }, "Move arch")
	check(U.equal(adapter.entries, entries), "C6 prepare writes nothing")
	adapter.failAt = 2
	refuses(function()
		tx:commit(plan.id, plan.digest)
	end, "Injected staged failure")
	check(U.equal(adapter.entries, entries), "C6 exact failure rollback")
	adapter.failAt = nil
	local receipt = tx:commit(plan.id, plan.digest)
	local committed = tx:read()
	check(
		committed.camera.cellsHigh == 19 and committed.maps.room.revision == 1,
		"Camera preserved and map revision increments once"
	)
	check(tx:commit(plan.id, plan.digest) == receipt, "Idempotent receipt")
	adapter:undo()
	tx:invalidate()
	check(U.equal(adapter.entries, entries), "Native-adapter inverse restores all bytes")
	check(
		tx:commit(plan.id, plan.digest) == receipt and U.equal(adapter.entries, entries),
		"Retry after Undo is consumed"
	)
	local nextPlan =
		tx:prepare({ { kind = "setObjectTransform", mapId = "room", id = "arch-a", x = 141 } }, "Move again")
	check(nextPlan.candidate.maps.room.revision == 2, "Revision high-water survives Undo")
	adapter.entries.Project = adapter.entries.Project .. " "
	refuses(function()
		tx:commit(nextPlan.id, nextPlan.digest)
	end, "Exact-byte staleness refuses before writes")
	adapter.entries = U.copy(entries)
	local cancel = tx:prepare({ { kind = "setObjectTransform", mapId = "room", id = "arch-a", x = 150 } }, "Cancel")
	tx:cancel(cancel.id)
	refuses(function()
		tx:commit(cancel.id, cancel.digest)
	end, "Cancelled plan cannot commit")
	local noMap = M.project()
	noMap.library.pages["sheet-empty"] = { name = "Empty", width = 16, height = 16, grid = { w = 16, h = 16 } }
	noMap = apply(noMap, { { kind = "createTile", record = { page = "sheet-empty", col = 0, row = 0 } } })
	check(next(noMap.maps) == nil and next(noMap.library.tiles) ~= nil, "Library edits need no dummy map")
	refuses(function()
		apply(M.project(), { { kind = "createPage", record = { name = "Empty", width = 16, height = 16 } } })
	end, "A page enters the Library through Import, for people and agents alike")
	check(not table.find(Commands.names, "createPage"), "Agents are not offered a page command that people lack")
	-- Hundreds of independent instances are valid at one depth, spread over chunks.
	local many = U.copy(p)
	for i = 1, 300 do
		local id = "obj-many-" .. i
		local o = U.copy(p.maps.room.tileObjects["arch-a"])
		o.id = id
		o.key = id
		T.position(o, 16 + i, 256, 16)
		many.maps.room.tileObjects[id] = o
		many.maps.room.map.tree["object/" .. id] = { kind = "object", id = id, parent = "folder/world", order = 10 + i }
	end
	check(M.validate(many) == many, "C7 300 equal-depth independent instances")
	return n
end
return Tests
