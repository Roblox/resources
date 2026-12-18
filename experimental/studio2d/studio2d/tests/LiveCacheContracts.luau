local Tests = {}
function Tests.run(package, helpers)
	local S = package.Shared
	local U, M, Commands = require(S.Util), require(S.Model), require(S.Commands)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 64, 64, 16)
	p.startMapId = "room"
	p.library.pages.sheet =
		{ name = "Synthetic", width = 32, height = 16, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet.0.0"] = { page = "sheet", col = 0, row = 0, kind = "ground", collision = "none" }
	p.library.slices.prop = {
		name = "Prop",
		kind = "decor",
		pixels = {
			kind = "crop",
			page = "sheet",
			rect = { x = 16, y = 0, w = 16, h = 16 },
			size = { w = 16, h = 16 },
			trim = { x = 0, y = 0 },
		},
	}
	for v = 0, 47 do
		for u = 0, 63 do
			p.maps.room.map.layers.ground.tiles[U.key(u, v)] = { definitionId = "sheet.0.0" }
		end
	end
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "prop",
			art = { kind = "slice", slice = "prop" },
			x = 40,
			y = 40,
		},
	})
	U.freeze(p)
	local ops = { { kind = "setObjectTransform", mapId = "room", id = "prop", x = 300, y = 300 } }
	local q = Commands.apply(p, ops, { gameplay = true, validated = true })
	check(q.maps.room.map == p.maps.room.map, "A live object move must not deep-copy static map structure")
	check(U.equal(q, Commands.apply(p, ops, { gameplay = true })), "Shared candidate equals full command semantics")
	check(p.maps.room.tileObjects.prop.u == 2, "Baseline stays immutable")
	U.freeze(q)
	local Tree, Collision = require(S.Tree), require(S.Collision)
	check(Tree.index(p.maps.room) == Tree.index(q.maps.room), "Motion retains the immutable hierarchy index")
	local shallow = U.copy(p.maps.room)
	U.freeze(shallow.tileObjects)
	table.freeze(shallow.map)
	table.freeze(shallow)
	Tree.index(shallow)
	shallow.map.tree["object/prop"].visible = false
	check(
		not Tree.index(shallow).visible["object/prop"],
		"Shallow-frozen documents with mutable trees are not cache hits"
	)
	local shallowNodes = U.copy(p.maps.room)
	U.freeze(shallowNodes.tileObjects)
	table.freeze(shallowNodes.map.tree)
	table.freeze(shallowNodes.map)
	table.freeze(shallowNodes)
	Tree.index(shallowNodes)
	shallowNodes.map.tree["object/prop"].visible = false
	check(
		not Tree.index(shallowNodes).visible["object/prop"],
		"Frozen tree dictionaries with mutable nodes are not cache hits"
	)
	local field = Collision.build(p, p.maps.room)
	local cachedQuery = field:query(20, 20, 4, 4, 2)
	check(Collision.update(q, p.maps.room, q.maps.room, field) == field, "Noncolliding motion retains the warm field")
	check(field:query(20, 20, 4, 4, 2) == cachedQuery, "Warm collision query stays reusable")
	local mapCalls = 0
	local model = setmetatable({
		map = function(...)
			mapCalls += 1
			return M.map(...)
		end,
	}, { __index = M })
	local commands = helpers.loadIsolated(S.Commands, {
		require = function(module)
			return if module == S.Model then model else require(module)
		end,
	})
	commands.apply(p, ops, { gameplay = true, validated = true })
	check(mapCalls == 0, "A validated small update never traverses terrain in the full map validator")
	check(
		not pcall(
			commands.apply,
			p,
			{ { kind = "setState", mapId = "room", id = "prop", state = "missing" } },
			{ gameplay = true, validated = true }
		),
		"Missing state still fails without mutating the baseline"
	)
	check(
		not pcall(
			commands.apply,
			p,
			{ { kind = "setObjectTransform", mapId = "room", id = "prop", x = math.huge } },
			{ gameplay = true, validated = true }
		),
		"Nonfinite transforms still fail"
	)
	local library = require(S.Library)
	local tileReads = 0
	local countedLibrary = setmetatable({
		tile = function(...)
			tileReads += 1
			return library.tile(...)
		end,
	}, { __index = library })
	local draw = helpers.loadIsolated(S.DrawList, {
		require = function(module)
			return if module == S.Library then countedLibrary else require(module)
		end,
	})
	local options = { camera = { x = 0, y = 0 }, viewport = { x = 160, y = 160 } }
	local function picture(doc, time)
		local values = {}
		for _, item in ipairs(draw.build(p.library, doc, time or 0, options)) do
			table.insert(values, {
				id = item.id,
				z = item.z,
				bounds = U.copy(item.bounds),
				image = item.art.image,
				rect = U.copy(item.art.rect),
				transform = U.copy(item.transform),
			})
		end
		return values
	end
	local originalPicture = picture(p.maps.room)
	check(tileReads == 3072, "Fixture actually compiles 3072 static cells")
	tileReads = 0
	check(draw.reuse(p.library, p.maps.room, q.maps.room), "Known motion carries drawing dependencies forward")
	local movedPicture = picture(q.maps.room)
	check(tileReads == 0, "Moving one object does not recompile unchanged terrain")
	check(U.equal(originalPicture, picture(p.maps.room)), "The previous cached document still draws its own image")
	check(
		U.equal(movedPicture, picture(table.freeze(table.clone(q.maps.room)))),
		"Incremental draw equals a fresh full compile"
	)

	-- Full-path setup; hot state/hidden/transform changes must match the same core.
	local solid = {
		art = { kind = "slice", slice = "prop" },
		collision = {
			mode = "on",
			shapes = {
				{ shape = "rect", offset = { x = 0, y = -4 }, size = { w = 12, h = 8 } },
			},
		},
	}
	local base = Commands.apply(p, {
		{
			kind = "setInstance",
			mapId = "room",
			id = "prop",
			patch = {
				states = {
					default = solid,
					open = {
						art = { kind = "slice", slice = "prop" },
						collision = { mode = "off" },
					},
				},
			},
		},
		{
			kind = "createInstance",
			mapId = "room",
			id = "child",
			art = { kind = "slice", slice = "prop" },
			parent = "object/prop",
			x = 48,
			y = 44,
		},
		{ kind = "addFolder", mapId = "room", id = "group", name = "Together", parent = "folder/world" },
		{ kind = "setNode", mapId = "room", key = "folder/group", patch = { together = {} } },
		{ kind = "moveNodes", mapId = "room", keys = { "object/prop" }, parent = "folder/group" },
	})
	U.freeze(base)
	local before = base
	local baselineField = Collision.build(base, base.maps.room)
	local baselineShapes = U.copy(baselineField.shapes)
	local liveField = baselineField
	for i = 1, 18 do
		picture(before.maps.room)
		local changes = if i % 3 == 0
			then { { kind = "setInstance", mapId = "room", id = "prop", patch = { hidden = i % 2 == 0 } } }
			elseif i % 3 == 1 then {
				{
					kind = "setObjectTransform",
					mapId = "room",
					id = "prop",
					x = 40 + i * 3,
					y = 48 + i,
					rotation = i * 7,
				},
			}
			else {
				{ kind = "setState", mapId = "room", id = "prop", state = if i % 2 == 0 then "open" else "default" },
			}
		local after = Commands.apply(before, changes, { gameplay = true, validated = true })
		check(
			U.equal(after, Commands.apply(before, changes, { gameplay = true })),
			"Follower/state/hidden command differential"
		)
		U.freeze(after)
		check(
			draw.reuse(p.library, before.maps.room, after.maps.room),
			"Together and hidden descendants use known transitions"
		)
		check(
			U.equal(picture(after.maps.room), picture(table.freeze(table.clone(after.maps.room)))),
			"Together/hidden drawing matches full compile"
		)
		liveField = Collision.update(after, before.maps.room, after.maps.room, liveField)
		local fullField = Collision.build(after, after.maps.room)
		check(U.equal(liveField.shapes, fullField.shapes), "Changed collision contributions equal the full field")
		for x = 20, 120, 20 do
			check(
				liveField:clear(x, 48, 2) == fullField:clear(x, 48, 2),
				"Incremental collision answers match full geometry"
			)
		end
		before = after
	end
	check(U.equal(baselineField.shapes, baselineShapes), "Collision updates never change the retained baseline field")
	local attached = Commands.apply(base, {
		{
			kind = "setCollider",
			mapId = "room",
			id = "support",
			parent = "object/prop",
			record = {
				id = "support",
				kind = "block",
				geometry = { shape = "circle", offset = { x = 45, y = 45 }, radius = 3 },
			},
		},
		{ kind = "setSpawn", mapId = "room", id = "entry", record = { u = 1, v = 1 } },
		{
			kind = "setExit",
			mapId = "room",
			id = "door",
			record = {
				u = 2,
				v = 2,
				w = 2,
				h = 1,
				targetMap = "room",
				targetSpawn = "entry",
				mode = "walk",
				objectId = "prop",
				requires = { objectId = "prop", state = "open" },
			},
		},
	})
	U.freeze(attached)
	local attachedField = Collision.build(attached, attached.maps.room)
	for _, op in ipairs({
		{ kind = "setState", mapId = "room", id = "prop", state = "open" },
		{ kind = "setInstance", mapId = "room", id = "prop", patch = { hidden = true } },
		{ kind = "setInstance", mapId = "room", id = "prop", patch = { hidden = false } },
		{ kind = "setObjectTransform", mapId = "room", id = "prop", x = 60, y = 70 },
	}) do
		local nextProject = U.freeze(Commands.apply(attached, { op }, { gameplay = true, validated = true }))
		attachedField = Collision.update(nextProject, attached.maps.room, nextProject.maps.room, attachedField)
		local expected = Collision.build(nextProject, nextProject.maps.room)
		check(
			U.equal(attachedField.shapes, expected.shapes),
			"Attached colliders and state/visibility-dependent exits stay coherent"
		)
		check(
			U.equal(nextProject, Commands.apply(attached, { op }, { gameplay = true })),
			"Attached transform fallback retains command semantics"
		)
		attached = nextProject
	end

	local crowd = M.project()
	crowd.library = p.library
	crowd.startMapId = "room"
	crowd.maps.room = M.newMap("room", "Crowd", "top", 64, 64, 16)
	for i = 1, 257 do
		local object = U.copy(p.maps.room.tileObjects.prop)
		object.id, object.key, object.u, object.v = "obj-" .. i, "obj-" .. i, if i == 257 then 16 else 0, 0
		crowd.maps.room.tileObjects[object.id] = object
		crowd.maps.room.map.tree["object/" .. object.id] =
			{ kind = "object", id = object.id, parent = "folder/world", order = i }
	end
	M.validate(crowd)
	U.freeze(crowd)
	check(
		not pcall(
			Commands.apply,
			crowd,
			{ { kind = "setObjectTransform", mapId = "room", id = "obj-257", x = 8, y = 8 } },
			{ gameplay = true, validated = true }
		),
		"A small move cannot overflow the 256-object chunk limit"
	)
	check(crowd.maps.room.tileObjects["obj-257"].u == 16, "Refused capacity change leaves the baseline intact")
	local wrongLibrary = table.clone(q)
	wrongLibrary.library = table.clone(q.library)
	check(not M.objectDelta(p, q.maps.room, wrongLibrary), "Changed Library identity requires full validation")
	local side = U.copy(p)
	side.maps.room.map.view = "side"
	M.validate(side)
	U.freeze(side)
	local sideAfter = U.freeze(Commands.apply(side, ops, { gameplay = true, validated = true }))
	check(
		U.equal(
			Collision.update(sideAfter, side.maps.room, sideAfter.maps.room, Collision.build(side, side.maps.room)),
			Collision.build(sideAfter, sideAfter.maps.room)
		),
		"Side-view collision keeps the conservative complete-cell path"
	)

	local Field = require(S.CollisionField)
	local spatial = Field.new({ { shape = "rect", kind = "solid", x = 80, y = 80, w = 8, h = 8 } }, 1024, 1024, 16)
	local distant = spatial:query(700, 700, 1, 1, 2)
	local localQuery = spatial:query(80, 80, 1, 1, 2)
	local updated = spatial:patch({ [1] = { shape = "rect", kind = "solid", x = 90, y = 80, w = 8, h = 8 } })
	check(updated:query(700, 700, 1, 1, 2) == distant, "Distant collision boundaries retain their cache")
	check(updated:query(80, 80, 1, 1, 2) ~= localQuery, "Overlapping collision boundaries are invalidated")
	check(spatial:query(80, 80, 1, 1, 2) == localQuery, "Prior collision query remains valid")
	local large = { shape = "rect", kind = "open", x = 512, y = 512, w = 1000, h = 1000 }
	local withLarge = updated:patch({ [2] = large })
	local rebuilt = Field.new({ updated.shapes[1], large }, 1024, 1024, 16)
	for _, pos in ipairs({ 20, 80, 90, 500, 900 }) do
		check(withLarge:clear(pos, 80, 2) == rebuilt:clear(pos, 80, 2), "Large Open shapes preserve union/precedence")
	end
	local removedLarge = withLarge:patch({ [2] = false })
	check(U.equal(removedLarge.shapes, updated.shapes), "Removing a large shape restores the remaining primitives")
	check(
		removedLarge:clear(90, 80, 2) == updated:clear(90, 80, 2),
		"Removing Open does not erase overlapping solid collision"
	)

	local hashed = {}
	local Hash = require(S.SHA256)
	local codec = helpers.loadIsolated(S.Codec, {
		require = function(module)
			return if module == S.SHA256
				then {
					hex = function(bytes)
						hashed[bytes] = (hashed[bytes] or 0) + 1
						return Hash.hex(bytes)
					end,
				}
				else require(module)
		end,
	})
	local entries = { a = "unchanged payload", b = "before" }
	local first = codec.prepareWire(entries, "session", 1, 0)
	local changed = table.clone(first.entries)
	changed.b = "after"
	local second = codec.prepareWire(changed, "session", 2, 0, first)
	check(not pcall(function()
		first.hashes.a = "corrupt"
	end), "Published hash metadata is immutable")
	check(not pcall(function()
		first.payloads[1][1] = "corrupt"
	end), "Prepared lease payloads are immutable")
	check(hashed[entries.a] == 1, "Snapshot updates hash unchanged entry bytes only once")
	local rootCount = U.count(hashed)
	check(
		codec.manifest(first.entries) == first.manifest and codec.manifest(second.entries) == second.manifest,
		"Publication reuses exact immutable manifests"
	)
	check(U.count(hashed) == rootCount and hashed[entries.a] == 1, "Publication does not repeat payload hashing")
	local client = table.freeze(table.clone(first.entries))
	codec.manifest(client)
	hashed = {}
	local received = table.freeze(table.clone(second.entries))
	check(
		codec.updatedManifest(received, client) == second.manifest,
		"Client incremental fingerprint matches canonical bytes"
	)
	check(not hashed[entries.a] and hashed.after == 1, "Client hashes only changed entry payloads plus the root")
	local mutable = { a = "old" }
	local oldHash = codec.manifest(mutable)
	mutable.a = "new"
	check(codec.manifest(mutable) ~= oldHash, "Mutable inputs never receive stale cached manifests")
	return n
end
return Tests
