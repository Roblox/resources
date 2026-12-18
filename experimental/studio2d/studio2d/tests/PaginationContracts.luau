-- Frozen prefix encoders are byte-for-byte oracles, not a measure of speed in Studio.
local Tests = {}
function Tests.run(package, helpers)
	local U = require(package.Shared.Util)
	local M = require(package.Shared.Model)
	local Codec = require(package.Shared.Codec)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function referencePages(values)
		local pages, page, count = {}, {}, 0
		local function flush()
			if count > 0 then
				table.insert(pages, U.encode(page))
				page, count = {}, 0
			end
		end
		for _, key in ipairs(U.keys(values)) do
			page[key], count = values[key], count + 1
			if count > 64 or #U.encode(page) > Codec.entryBytes then
				page[key], count = nil, count - 1
				flush()
				page[key], count = values[key], 1
			end
			assert(#U.encode(page) <= Codec.entryBytes, "#U.encode(page) <= Codec.entryBytes")
		end
		flush()
		return pages
	end
	local function referenceWire(entries, session, revision, libraryRevision)
		local hash = Codec.manifest(entries)
		local payloads, items = {}, {}
		local function envelope(list, index, count)
			return {
				wire = 10,
				session = session,
				revision = revision,
				libraryRevision = libraryRevision,
				manifest = hash,
				index = index,
				count = count,
				entries = list,
			}
		end
		for _, path in ipairs(U.keys(entries)) do
			assert(
				type(entries[path]) == "string" and #entries[path] <= Codec.entryBytes,
				'type(entries[path]) == "string" and #entries[path] <= Codec.entryBytes'
			)
			local item = { path = path, bytes = entries[path] }
			table.insert(items, item)
			if #U.encode(envelope(items, 512, 512)) > Codec.pageBytes then
				table.remove(items)
				assert(#items > 0, "#items > 0")
				table.insert(payloads, items)
				items = { item }
			end
			assert(
				#U.encode(envelope(items, 512, 512)) <= Codec.pageBytes,
				"#U.encode(envelope(items, 512, 512)) <= Codec.pageBytes"
			)
		end
		if #items > 0 then
			table.insert(payloads, items)
		end
		assert(#payloads <= 512, "#payloads <= 512")
		local result = {}
		for i, list in ipairs(payloads) do
			result[i] = U.encode(envelope(list, i, #payloads))
		end
		return result
	end
	local function dictionaryCase(values)
		local p = M.project()
		-- Serializer-only fixture: arbitrary payloads isolate encoding and bounds.
		p.library.sources.test = { name = "Test", width = 1, length = 1, cells = values }
		local expectedOK, expected = pcall(referencePages, values)
		local actualOK, actual = pcall(Codec.pack, p, true)
		check(expectedOK == actualOK, "Dictionary refusal matches original")
		if not actualOK then
			return
		end
		local pages = {}
		for _, path in ipairs(U.keys(actual)) do
			if path:match("^Sources/test/Cells/") then
				table.insert(pages, actual[path])
				check(#actual[path] <= Codec.entryBytes, "Dictionary byte bound")
			end
		end
		check(U.equal(pages, expected), "Exact dictionary bytes and page cuts")
	end
	for _, count in ipairs({ 0, 1, 63, 64, 65, 129 }) do
		local values = {}
		for i = count, 1, -1 do
			values[string.format("key%03d", i)] = { text = string.rep('tea🌿\n"\\', i % 7), flag = i % 2 == 0 }
		end
		dictionaryCase(values)
	end
	for _, size in ipairs({ 27990, 27991, 27992, 27993, 28001 }) do
		dictionaryCase({ x = string.rep("a", size) })
	end
	dictionaryCase({ a = string.rep("a", 13990), b = string.rep("b", 14000), c = "last" })
	dictionaryCase({ ['quote"\\\n🌱'] = { {}, true, false, -1.25, 0, "\0" } })
	dictionaryCase({ a = string.char(255) })
	dictionaryCase({ a = math.huge })
	local nested = {}
	for _ = 1, 63 do
		nested = { nested }
	end
	dictionaryCase({ a = nested })
	dictionaryCase({ a = { nested } })
	local cycle = {}
	cycle.self = cycle
	dictionaryCase({ a = cycle })
	local function wireCase(entries)
		local session = 'session"\\\n🌿'
		local expectedOK, expected = pcall(referenceWire, entries, session, 101, 22)
		local actualOK, actual = pcall(Codec.wire, entries, session, 101, 22)
		check(expectedOK == actualOK, "Wire refusal matches original")
		if not actualOK then
			return
		end
		check(U.equal(actual, expected), "Exact escaped wire bytes and page cuts")
		for _, bytes in ipairs(actual) do
			check(#bytes <= Codec.pageBytes, "Wire page byte bound")
		end
		if #actual > 0 then
			check(U.equal(Codec.assemble(actual, helpers.decode), entries), "Wire round trip")
		end
	end
	wireCase({})
	wireCase({ a = "{}" })
	wireCase({ ['path"\\\n🌿'] = '\0\b\f\r\t"\\' })
	wireCase({ a = string.rep('"', 17000) })
	wireCase({ a = string.rep("a", 28001) })
	for _, count in ipairs({ 1, 9, 10, 31, 32, 64, 129 }) do
		local entries = {}
		for i = count, 1, -1 do
			entries[string.format("entry%03d", i)] = string.rep('🌿"\\\n', (i * 73) % 900)
		end
		wireCase(entries)
	end
	for size = 4480, 4520 do
		wireCase({ a = string.rep("a", 28000), b = string.rep("b", size) })
	end
	-- Count serialized members, not wall-clock time. Restore instrumentation on failure.
	local encode = U.encode
	local work = 0
	U.encode = function(value)
		work += if type(value) == "table" then U.count(value.entries or value) else 0
		return encode(value)
	end
	local ok, problem = pcall(function()
		local p = M.project()
		local values, entries = {}, {}
		for i = 1, 129 do
			local key = string.format("key%03d", i)
			values[key], entries[key] = true, "{}"
		end
		p.library.sources.test = { name = "Test", width = 1, length = 1, cells = values }
		Codec.pack(p, true)
		check(work < 400, "Dictionary sizing visits linear members, not growing prefixes")
		work = 0
		Codec.wire(entries, "session", 1, 1)
		check(work < 500, "Wire sizing visits linear members, not growing envelopes")
	end)
	U.encode = encode
	assert(ok, problem)
	return n
end
return Tests
