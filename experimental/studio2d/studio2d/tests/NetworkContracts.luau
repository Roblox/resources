local Tests = {}
function Tests.run(package, helpers)
	local decode = helpers.decode
	local S = package.Shared
	local U = require(S.Util)
	local M = require(S.Model)
	local Network = require(S.Network)
	local Playback = require(S.Playback)
	local Library = require(S.Library)
	local Codec = require(S.Codec)
	local Snapshots = require(S.Snapshots)
	local Framing = require(S.Framing)
	local Commands = require(S.Commands)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(callback, message)
		check(not pcall(callback), message)
	end
	local function near(a, b)
		return math.abs(a - b) < 1e-6
	end
	local clock, changed = Playback.update(nil, "near", 1, false, 100)
	check(changed and Playback.position(clock, 101) == 0, "Near starts at the first frame before entry")
	clock, changed = Playback.update(clock, "near", 1, true, 101)
	check(changed and near(Playback.position(clock, 101.4), 0.4), "Near runs from the authoritative entry time")
	local unchanged, different = Playback.update(clock, "near", 1, true, 101.5)
	check(unchanged == clock and not different, "A second nearby player does not restart the shared clip")
	clock = Playback.update(clock, "near", 1, false, 101.5)
	check(Playback.position(clock, 103) == 1, "Leaving still lets the once track finish")
	clock = Playback.update(clock, "near", 1, true, 104)
	check(Playback.position(clock, 104) == 0, "A later aggregate entry restarts near")
	clock = Playback.update(nil, "hold", 2, true, 100)
	clock = Playback.update(clock, "hold", 2, false, 100.75)
	check(near(Playback.position(clock, 101), 0.5), "Hold reverses at its current phase")
	clock = Playback.update(clock, "hold", 2, true, 101)
	check(near(Playback.position(clock, 101.25), 0.75), "Hold resumes from the reversed phase")
	for _, time in ipairs({ 99, 100, 101, 200 }) do
		local value = Playback.position(clock, time)
		check(value >= 0 and value <= 2, "Clock phase stays bounded")
	end
	Playback.validate(clock)
	for _, edit in ipairs({
		{ rate = 2 },
		{ position = -1 },
		{ duration = 0 },
		{ mode = "loop" },
		{ near = "yes" },
		{
			at = 0 / 0,
		},
	}) do
		local bad = U.copy(clock)
		for k, v in pairs(edit) do
			bad[k] = v
		end
		refuses(function()
			Playback.validate(bad)
		end, "Malformed clocks fail")
	end
	local activation, playbacks, removed = {}, {}, {}
	for i = 1, 193 do
		activation["obj-" .. i] = i / 10
		playbacks["obj-" .. i] = U.copy(clock)
		removed["gone-" .. i] = true
	end
	local pages = Network.clockPages(activation, playbacks, removed)
	check(#pages > 3, "Clock records are paged")
	for _, page in ipairs(pages) do
		check(#page <= 16000 and #decode(page) <= 64, "Each clock page has bounded bytes and entries")
	end
	local parsed = Network.readClocks(pages, decode)
	check(
		U.equal(parsed.activations, activation)
			and U.equal(parsed.playbacks, playbacks)
			and U.equal(parsed.removed, removed),
		"All clock kinds round-trip"
	)
	check(next(Network.readClocks({ "[]" }, decode).playbacks) == nil, "Empty updates do not invent clocks")
	local removal = Network.readClocks(Network.clockPages({}, {}, { old = true }), decode)
	check(removal.removed.old, "Removal-only updates are valid bounded records")
	refuses(function()
		Network.readClocks({ pages[1], pages[1] }, decode)
	end, "Duplicate clock records fail")
	refuses(function()
		Network.readClocks({ U.encode({ { kind = "removed", id = "x", value = true } }) }, decode)
	end, "A removed clock cannot carry a value")
	refuses(function()
		Network.readClocks(Network.clockPages({}, { x = clock }, { x = true }), decode)
	end, "Setting and removing the same clock is ambiguous")
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 32, 24, 16)
	p.startMapId = "room"
	local wire, manifest, entries = Snapshots.pages(p, "room", "session", false)
	local header = {
		count = #wire,
		manifest = manifest,
		session = "session",
		epoch = 1,
		token = "lease",
		mapId = "room",
		clockCount = #pages,
		clockSequence = 5,
	}
	local completePages = Network.clockPages(activation, playbacks)
	header.clockCount = #completePages
	local snapshot = Network.snapshot(wire, header, completePages, decode)
	check(
		snapshot.doc.id == "room" and snapshot.clocks.activations["obj-1"] == 0.1,
		"Snapshot stages map and clocks together"
	)
	check(Codec.manifest(snapshot.entries) == manifest, "Snapshot exposes exact assembled entries for later patches")
	for _, change in ipairs({
		{ session = "old" },
		{ manifest = string.rep("0", 64) },
		{ epoch = 0 },
		{ mapId = "missing" },
		{ clockCount = 999 },
		{ clockSequence = -1 },
	}) do
		local bad = U.copy(header)
		for k, v in pairs(change) do
			bad[k] = v
		end
		refuses(function()
			Network.snapshot(wire, bad, completePages, decode)
		end, "Invalid/mixed snapshot lease fails")
	end
	local nextProject = Commands.apply(
		p,
		{ { kind = "setMap", mapId = "room", patch = { name = "Renamed", camera = { cellsHigh = 21 } } } }
	)
	nextProject.maps.room.revision = 1
	local _, _, after = Snapshots.pages(nextProject, "room", "session", false)
	local parts = Network.patch(entries, after, "session", "room", 1, p.libraryRevision, completePages, 6)
	local buffer, bytes = {}, nil
	for i = #parts, 1, -1 do
		bytes = Framing.accept(buffer, parts[i])
	end
	local payload = decode(bytes)
	local patched = Network.apply(entries, payload, "session", "room")
	check(U.equal(patched, after), "Out-of-order frames produce the exact reviewed entry patch")
	check(
		Codec.unpack(patched, decode, true).maps.room.map.camera.cellsHigh == 21,
		"The complete patched model validates"
	)
	check(U.equal(entries, snapshot.entries), "Applying a patch does not mutate the visible preimage")
	refuses(function()
		Network.apply(after, payload, "session", "room")
	end, "A gap requests a new snapshot")
	refuses(function()
		Network.apply(entries, payload, "other", "room")
	end, "Patch from an obsolete session fails")
	refuses(function()
		Network.apply(entries, payload, "session", "other")
	end, "Patch from another map fails")
	local bad = U.copy(payload)
	table.insert(bad.changes, U.copy(bad.changes[1]))
	refuses(function()
		Network.apply(entries, bad, "session", "room")
	end, "Repeated changed entry fails")
	bad = U.copy(payload)
	bad.changes[1].bytes = "broken"
	refuses(function()
		Network.apply(entries, bad, "session", "room")
	end, "After manifest catches damaged payload")
	bad = U.copy(payload)
	bad.clockSequence = -1
	refuses(function()
		Network.apply(entries, bad, "session", "room")
	end, "Invalid clock sequence cannot accompany a patch")
	local many = {}
	for i = 1, 190 do
		many[tostring(i)] = string.rep("x", 27900)
	end
	check(
		Network.patch({}, many, "session", "room", 1, 0, {}, 0) == nil,
		"An oversized live change explicitly falls back to a snapshot"
	)
	local lib = U.copy(p.library)
	lib.slices.a = { name = "A", pixels = { kind = "empty", size = { w = 2, h = 2 } } }
	lib.slices.b = { name = "B", pixels = { kind = "empty", size = { w = 3, h = 3 } } }
	lib.slices.owner = {
		name = "Owner",
		pixels = { kind = "empty", size = { w = 2, h = 2 } },
		playback = "near",
		clip = { loop = "once", frames = { { slice = "a", ms = 100 }, { slice = "b", ms = 100 } } },
	}
	local object = { state = "default", states = { default = { art = { kind = "slice", slice = "owner" } } } }
	check(
		Library.art(lib, object, "top", 999).size.w == 2,
		"A missing near clock stays at frame one instead of running on wall time"
	)
	check(
		Library.art(lib, object, "top", 100.15, nil, Playback.update(nil, "near", 0.2, true, 100)).size.w == 3,
		"Late join samples the server phase"
	)
	return n
end
return Tests
