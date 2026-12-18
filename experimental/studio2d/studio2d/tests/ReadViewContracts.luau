-- Read-view reuse is keyed by exact stored bytes, never by revisions that Undo rewinds.
local Tests = {}
function Tests.run(package, helpers)
	local S = package.Shared
	local U, M, Codec = require(S.Util), require(S.Model), require(S.Codec)
	local Transactions, Draw = require(S.Transactions), require(S.DrawList)
	local n = 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 32, 32, 16)
	p.startMapId = "room"
	local before = Codec.pack(p)
	local changed = U.copy(p)
	changed.revision, changed.maps.room.revision = 1, 1
	changed.maps.room.map.name = "Changed"
	local after = Codec.pack(changed)
	local entries, identity, decodes = before, {}, 0
	local tx = Transactions.new({
		read = function()
			return entries, identity
		end,
	}, {
		readCache = true,
		decode = function(bytes)
			decodes += 1
			return helpers.decode(bytes)
		end,
	})
	local first = tx:read()
	check(tx.lastReadCacheHit == false, "Cold reads report a cache miss for native history diagnosis")
	local count = decodes
	check(
		tx:read() == first and decodes == count,
		"Unchanged stored bytes reuse the validated read view without decoding"
	)
	check(tx.lastReadCacheHit == true, "Repeated reads report the validated cache hit")
	check(not pcall(function()
		first.maps.room.map.name = "Poisoned"
	end), "Cached read views cannot be mutated by callers")
	entries = after
	local second = tx:read()
	check(second ~= first and second.maps.room.map.name == "Changed", "Changed bytes create a fresh validated view")
	check(second.library == first.library, "An unchanged shared Library keeps its identity across a map edit")
	Draw.build(first.library, first.maps.room, 0, { editor = true })
	Draw.build(second.library, second.maps.room, 0, { editor = true })
	count = decodes
	entries = before -- Native Undo restores these exact entries, including lower revisions.
	tx:invalidate()
	check(tx:read() == first and decodes == count, "Undo reuses its previously validated document and draw-cache key")
	check(tx.high.project == 1 and tx.high.maps.room == 1, "Undo retains revision high-water marks")
	entries = after
	check(tx:read() == second and decodes == count, "Redo reuses its validated document without decoding")
	local third = U.copy(changed)
	third.maps.room.map.name = "Same revision, different bytes"
	entries = Codec.pack(third)
	check(tx:read().maps.room.map.name == third.maps.room.map.name, "Revision equality cannot hide changed bytes")
	check(#tx.readViews <= 2, "Read-view history is bounded")
	entries = table.clone(entries)
	entries.Format = "8"
	check(not pcall(function()
		tx:read()
	end), "Unsupported bytes still run canonical validation and are refused")
	entries = after
	identity = {}
	count = decodes
	check(tx:read() ~= second and decodes > count, "A replaced native project root cannot reuse the old read view")
	return n
end
return Tests
