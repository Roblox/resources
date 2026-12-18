-- A cache of decoded images (RGBA pixels) for one set of picked source files, which do not change.
-- It keeps the most recently used images within a limit on bytes and on entries, and makes room
-- before it decodes the next image.
local Cache = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Cache.__index = Cache
function Cache.new(maxBytes, maxEntries)
	maxBytes, maxEntries = maxBytes or 8 * 1024 * 1024, maxEntries or 32
	assert(type(maxBytes) == "number" and maxBytes >= 1 and maxBytes % 1 == 0, "Invalid decoded cache byte budget")
	assert(
		type(maxEntries) == "number" and maxEntries >= 1 and maxEntries % 1 == 0,
		"Invalid decoded cache entry budget"
	)
	return setmetatable({
		entries = {},
		bytes = 0,
		count = 0,
		clock = 0,
		maxBytes = maxBytes,
		maxEntries = maxEntries,
	}, Cache)
end
function Cache:get(key, decode)
	self.clock += 1
	local cached = self.entries[key]
	if cached then
		cached.used = self.clock
		self.activeKey, self.active = key, cached.image
		return cached.image
	end
	if self.activeKey == key then
		return self.active
	end
	-- In particular, do not hold an old oversized image while decoding another.
	self.activeKey, self.active = nil, nil
	local image = decode()
	-- Decoding may yield while another reader fills the same immutable key.
	-- Reuse that completion before any eviction or accounting of this one.
	self.clock += 1
	cached = self.entries[key]
	if cached then
		cached.used = self.clock
		self.activeKey, self.active = key, cached.image
		return cached.image
	end
	if self.activeKey == key then
		return self.active
	end
	local bytes = buffer.len(image.pixels)
	self.activeKey, self.active = key, image
	if bytes > self.maxBytes then
		return image
	end
	while self.bytes + bytes > self.maxBytes or self.count >= self.maxEntries do
		local oldest, stamp
		for name, entry in pairs(self.entries) do
			if not stamp or entry.used < stamp then
				oldest, stamp = name, entry.used
			end
		end
		local entry = self.entries[oldest]
		self.bytes -= entry.bytes
		self.count -= 1
		self.entries[oldest] = nil
	end
	self.entries[key] = { image = image, bytes = bytes, used = self.clock }
	self.bytes += bytes
	self.count += 1
	return image
end
return Cache
