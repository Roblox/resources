local Tests = {}
function Tests.run(package)
	local Cache = require(package.Plugin.DecodedImages)
	local n, decoded = 0, 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	local cache = Cache.new(128, 2)
	local function load(bytes)
		return function()
			decoded += 1
			return { pixels = buffer.create(bytes or 64) }
		end
	end
	local first = cache:get("art", load())
	cache:get("mask", load())
	check(cache:get("art", load()) == first and decoded == 2, "Alternating artwork and masks decode once")
	cache:get("third", load())
	check(not cache.entries.mask and cache.entries.art and cache.count == 2, "LRU evicts the least recently used image")
	cache:get("huge", load(129))
	check(not cache.entries.huge and cache.bytes == 128, "Oversized images are not retained")
	local bounded = Cache.new(128, 32)
	for i = 1, 50 do
		bounded:get(tostring(i), load(8))
	end
	check(bounded.bytes == 128 and bounded.count == 16, "RGBA byte limit stays bounded across many pages")
	local tiny = Cache.new(128, 2)
	for i = 1, 5 do
		tiny:get(tostring(i), load(1))
	end
	check(tiny.count == 2, "Entry count is bounded independently of bytes")
	check(not pcall(function()
		tiny:get("bad", function()
			error("decode failed")
		end)
	end) and not tiny.entries.bad, "Failed decodes never enter the cache")
	return n
end
return Tests
