local Tests = {}
function Tests.run(package, helpers)
	local S = package.Shared
	local U, M = require(S.Util), require(S.Model)
	local Codec, Snapshots = require(S.Codec), require(S.Snapshots)
	local Commands = require(S.Commands)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	check(
		type(Snapshots.prepare) == "function",
		"Runtime prepares bounded snapshots without serializing unchanged maps per move"
	)
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 64, 64, 16)
	p.startMapId = "room"
	p.library.slices.prop = { name = "Prop", kind = "decor", pixels = { kind = "empty", size = { w = 16, h = 16 } } }
	p.library.slices.other = U.copy(p.library.slices.prop)
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "prop",
			record = {
				name = "Prop",
				u = 2,
				v = 2,
				state = "idle",
				states = {
					idle = { art = { kind = "slice", slice = "prop" } },
					active = { art = { kind = "slice", slice = "prop" } },
				},
			},
		},
	})
	U.freeze(p)
	for _, editor in { false, true } do
		local first = Snapshots.prepare(p, "room", "session", editor)
		local firstPages = Codec.renderWire(first.wire)
		local q = Commands.apply(p, {
			{ kind = "setObjectTransform", mapId = "room", id = "prop", x = 600, y = 600 },
			{ kind = "setState", mapId = "room", id = "prop", state = "active" },
		}, { gameplay = true, validated = true })
		q.maps.room.revision += 1
		local nextSnapshot = Snapshots.prepare(q, "room", "session", editor, first, U.diff(p, q))
		check(nextSnapshot.incremental, "Object motion/state uses entry-level snapshot work")
		local expected, hash, entries = Snapshots.pages(q, "room", "session", editor)
		check(
			U.equal(nextSnapshot.entries, entries) and nextSnapshot.wire.manifest == hash,
			"Incremental entries/manifests equal a full canonical snapshot"
		)
		check(U.equal(Codec.renderWire(nextSnapshot.wire), expected), "Deferred pages retain exact canonical bytes")
		check(U.equal(Codec.renderWire(first.wire), firstPages), "An in-flight previous lease stays immutable")
		check(
			nextSnapshot.entries["Maps/room/Objects/0_0/prop"] == nil
				and nextSnapshot.entries["Maps/room/Objects/2_2/prop"] ~= nil,
			"Object relocation removes the old chunk entry"
		)
		local baseline = U.freeze(Codec.unpack(first.entries, helpers.decode, true))
		local decoded = 0
		local received, incremental = Codec.readPatch(baseline, first.entries, entries, function(bytes)
			decoded += 1
			return helpers.decode(bytes)
		end)
		check(incremental and decoded == 2, "Client motion decodes only its header and changed object")
		check(U.equal(received, Codec.unpack(entries, helpers.decode, true)), "Incremental read equals full validation")
		check(
			received.library == baseline.library and received.maps.room.map == baseline.maps.room.map,
			"Unchanged validated Library and map structure remain shared"
		)
		check(baseline.maps.room.tileObjects.prop.u == 2, "Patch adoption leaves the immutable baseline untouched")
		local malformed = table.clone(entries)
		malformed["Maps/room/Objects/0_0/prop"] = first.entries["Maps/room/Objects/0_0/prop"]
		check(
			not pcall(Codec.readPatch, baseline, first.entries, malformed, helpers.decode),
			"Duplicate chunk identity is refused"
		)
		malformed = table.clone(entries)
		malformed["Maps/room/Objects/3_2/prop"] = malformed["Maps/room/Objects/2_2/prop"]
		malformed["Maps/room/Objects/2_2/prop"] = nil
		check(
			not pcall(Codec.readPatch, baseline, first.entries, malformed, helpers.decode),
			"Misplaced object chunk is refused"
		)
		local invalid = U.copy(q.maps.room.tileObjects.prop)
		invalid.states.active.art.slice = "missing"
		malformed = table.clone(entries)
		malformed["Maps/room/Objects/2_2/prop"] = U.encode(invalid)
		check(
			not pcall(Codec.readPatch, baseline, first.entries, malformed, helpers.decode),
			"Changed art references still validate"
		)
		malformed = table.clone(entries)
		malformed["unknown"] = "{}"
		check(
			not pcall(Codec.readPatch, baseline, first.entries, malformed, helpers.decode),
			"Unknown entries still fail the full reader"
		)
		local structural = U.copy(Codec.unpack(entries, helpers.decode, true))
		structural.maps.room.map.name = "Renamed"
		local structuralEntries = Codec.pack(structural)
		local structuralRead, fast = Codec.readPatch(baseline, first.entries, structuralEntries, helpers.decode)
		check(not fast and U.equal(structuralRead, structural), "Header edits use the full reader")
		structural.library.slices.prop.name = "Renamed art"
		structuralEntries = Codec.pack(structural)
		structuralRead, fast = Codec.readPatch(baseline, first.entries, structuralEntries, helpers.decode)
		check(not fast and U.equal(structuralRead, structural), "Library edits use the full reader")
		local altered = Commands.apply(p, {
			{
				kind = "setInstance",
				mapId = "room",
				id = "prop",
				patch = {
					states = { idle = { art = { kind = "slice", slice = "other" } } },
				},
			},
		}, { gameplay = true, validated = true })
		altered.maps.room.revision += 1
		local replacement = Snapshots.prepare(altered, "room", "session", editor, first, U.diff(p, altered))
		check(
			not replacement.incremental and replacement.entries["Slices/other"] ~= nil,
			"Changing artwork dependencies takes the complete closure path"
		)
	end
	local encoded = 0
	local util = setmetatable({
		encode = function(value)
			if type(value) == "table" and value.path and value.bytes then
				encoded += 1
			end
			return U.encode(value)
		end,
	}, { __index = U })
	local codec = helpers.loadIsolated(S.Codec, {
		require = function(module)
			return if module == S.Util then util else require(module)
		end,
	})
	local entries = {}
	for i = 1, 100 do
		entries["entry-" .. i] = U.encode({ value = i, escaped = '\n"🌱' })
	end
	local before = codec.prepareWire(entries, "session", 1, 1)
	encoded = 0
	local after = table.clone(entries)
	after["entry-50"] = U.encode({ value = 900 })
	local wire = codec.prepareWire(after, "session", 2, 1, before)
	check(encoded == 1, "A one-entry change does not re-escape all unchanged wire entries")
	check(U.equal(codec.renderWire(wire), Codec.wire(after, "session", 2, 1)), "Reused wire work preserves byte output")
	local oversized = table.clone(after)
	oversized.extra = string.rep('"', 17000)
	check(
		not pcall(codec.prepareWire, oversized, "session", 3, 1, wire),
		"Incremental preflight still refuses escaped-byte overflow"
	)
	return n
end
return Tests
