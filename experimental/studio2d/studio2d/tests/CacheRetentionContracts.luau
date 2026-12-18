local Tests = {}
function Tests.run(package)
	local Cache = require(package.Plugin.DecodedImages)
	local n, decodes = 0, 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local cache = Cache.new(128, 2)
	local function image(bytes)
		return function()
			decodes += 1
			check(
				cache.active == nil and cache.activeKey == nil,
				"Release prior working reference before a cache-miss decode"
			)
			return { pixels = buffer.create(bytes) }
		end
	end
	local large = cache:get("large", image(129))
	for _ = 1, 8 do
		check(cache:get("large", image(129)) == large, "Oversized working page is decoded once, not once per cut")
	end
	check(
		decodes == 1 and cache.bytes == 0 and cache.count == 0,
		"Active oversized image is outside reusable retention budget"
	)
	local art = cache:get("art", image(64))
	cache:get("mask", image(64))
	check(cache:get("art", image(64)) == art and decodes == 3, "Small art and mask survive alternation")
	check(cache.active == art and cache.entries.art.image == art, "Active small image shares its retained buffer")
	cache:get("large", image(129))
	check(decodes == 4, "Old oversized image is released when the working page changes")
	check(cache.bytes == 128 and cache.count == 2, "Large working image does not evict reusable small pages")
	check(not pcall(function()
		cache:get("broken", function()
			error("failed decode")
		end)
	end), "Decode failures propagate")
	check(
		cache.active == nil and cache.activeKey == nil and not cache.entries.broken,
		"Failed decode cannot leave a stale active hit"
	)
	check(cache:get("art", image(64)) == art, "Failure does not discard valid reusable pages")
	for _, bounds in ipairs({ { 0, 2 }, { 128, 0 }, { -1, 2 }, { 128, 1.5 } }) do
		check(not pcall(Cache.new, bounds[1], bounds[2]), "Invalid budgets fail before eviction")
	end
	for _, size in ipairs({ 32, 129 }) do
		local shared = Cache.new(128, 2)
		local winner
		local actual = shared:get("same", function()
			winner = shared:get("same", function()
				return { pixels = buffer.create(size) }
			end)
			return { pixels = buffer.create(size) }
		end)
		check(actual == winner and shared.active == winner, "Overlapping same-key readers reuse retained completion")
		check(
			shared.count == (if size <= 128 then 1 else 0) and shared.bytes == (if size <= 128 then size else 0),
			"Same-key completion counts retained bytes and entries once"
		)
		for _, key in ipairs({ "next", "last", "evict" }) do
			shared:get(key, function()
				return { pixels = buffer.create(64) }
			end)
		end
		check(shared.bytes == 128 and shared.count == 2, "Eviction remains bounded after overlapping completions")
	end
	local overlapping = Cache.new(128, 2)
	overlapping:get("outer", function()
		overlapping:get("inner", function()
			return { pixels = buffer.create(64) }
		end)
		return { pixels = buffer.create(64) }
	end)
	check(overlapping.entries.outer.used > overlapping.entries.inner.used, "LRU recency follows completion order")
	overlapping:get("new", function()
		return { pixels = buffer.create(64) }
	end)
	check(overlapping.entries.outer and not overlapping.entries.inner, "Last completed image survives LRU eviction")
	return n
end
return Tests
