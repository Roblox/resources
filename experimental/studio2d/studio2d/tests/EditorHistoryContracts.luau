local Tests = {}
function Tests.run(package, helpers)
	local S = package.Shared
	local U, M, C = require(S.Util), require(S.Model), require(S.Codec)
	local Commands, Transactions = require(S.Commands), require(S.Transactions)
	local n = 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 32, 32, 16)
	p.maps.other = M.newMap("other", "Other", "top", 32, 32, 16)
	p.startMapId = "room"
	p.maps.room.map.tree["folder/prop"] =
		{ kind = "folder", id = "prop", name = "Prop", parent = "folder/world", order = 1 }
	M.validate(p)
	U.freeze(p)
	local ops = { { kind = "removeNodes", mapId = "room", keys = { "folder/prop" } } }
	local after = Commands.apply(p, ops)
	check(
		after.library == p.library and after.maps.other == p.maps.other,
		"A local Delete preserves the immutable Library and unrelated maps"
	)
	check(U.equal(after, Commands.apply(U.copy(p), ops)), "Scoped Delete matches the complete command path")
	check(p.maps.room.map.tree["folder/prop"] ~= nil, "Delete never changes its baseline")
	local adapter = Transactions.memory(C.pack(p))
	local decodes = 0
	local tx = Transactions.new(adapter, {
		readCache = true,
		decode = function(bytes)
			decodes += 1
			return helpers.decode(bytes)
		end,
	})
	local baseline = tx:read()
	local plan = tx:prepare(ops, "Delete")
	tx:commit(plan.id, plan.digest)
	local count = decodes
	check(
		tx:read() == plan.candidate and decodes == count,
		"Commit adopts its verified candidate without a second whole-project decode"
	)
	adapter:undo()
	tx:invalidate()
	check(tx:read() == baseline and decodes == count, "Immediate Undo reuses the exact old state")
	adapter:redo()
	tx:invalidate()
	check(tx:read() == plan.candidate and decodes == count, "Redo reuses the committed state")
	local encoded = C.pack(plan.candidate)
	check(U.equal(encoded, C.pack(U.copy(plan.candidate))), "Memoized encoding matches canonical fresh encoding")
	local edits = { { kind = "setMap", mapId = "room", patch = { name = "Third" } } }
	local nextPlan = tx:prepare(edits)
	tx:commit(nextPlan.id, nextPlan.digest)
	local last = tx:read()
	adapter:undo()
	adapter:undo()
	tx:invalidate()
	local old = tx:read()
	check(U.equal(old, baseline), "An older Undo beyond the two-view cache restores exact semantics")
	check(old.library == last.library, "An older Undo retains unchanged validated Library identity")
	local bad = U.copy(old)
	bad.maps.room.map.width = 0
	check(not pcall(M.validate, U.freeze(bad)), "Frozen invalid input is still validated")
	local shallow = U.copy(old)
	table.freeze(shallow.library)
	M.validate(shallow)
	shallow.library.pages.bad = { name = "Bad", width = 0, height = 1 }
	check(not pcall(M.validate, shallow), "Shallow-frozen Library cannot receive a stale validation hit")
	local link = U.copy(old)
	link.maps.other.map.spawns.door = { u = 1, v = 1 }
	link.maps.room.map.exits.door =
		{ u = 1, v = 1, w = 1, h = 1, mode = "walk", targetMap = "other", targetSpawn = "door" }
	U.freeze(link)
	M.validate(link)
	M.validate(link)
	local broken = table.clone(link)
	broken.maps = table.clone(link.maps)
	broken.maps.other = U.copy(link.maps.other)
	broken.maps.other.map.spawns.door = nil
	check(not pcall(M.validate, broken), "Cached unchanged source map still checks changed exit destinations")
	check(#tx.readViews <= 2, "History read views stay bounded")
	local cycle = {}
	cycle.self = cycle
	table.freeze(cycle)
	check(not U.immutable(cycle), "Cycles cannot certify recursive immutability")
	local wrapper = table.freeze({ nested = {} })
	check(not U.immutable(wrapper), "A frozen wrapper is not a frozen value")
	local encodedCalls = 0
	local util = setmetatable({
		encode = function(...)
			encodedCalls += 1
			return U.encode(...)
		end,
	}, { __index = U })
	local codec = helpers.loadIsolated(S.Codec, {
		require = function(module)
			return if module == S.Util then util else require(module)
		end,
	})
	local packed = codec.pack(p)
	encodedCalls = 0
	check(
		U.equal(codec.pack(p), packed) and encodedCalls == 2,
		"Warm packing encodes only Format/Project, not unchanged immutable owners"
	)
	local mutable = U.copy(p)
	codec.pack(mutable)
	mutable.maps.room.map.name = "Changed mutable owner"
	check(not U.equal(codec.pack(mutable), packed), "Mutable owners never reuse stale encoded entries")
	return n
end
return Tests
