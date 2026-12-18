--# selene: allow(shadowing)
-- A grid index of the draw list's items, to find quickly the items near a rectangle. The result is
-- a rough set: the caller still tests each item exactly and puts them in order.
local Spatial = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Spatial.__index = Spatial
local function key(x, y)
	return x .. ":" .. y
end
local function writable(self, bins, key)
	local bucket = bins[key]
	if self.owned and bucket and not self.owned[bucket] then
		bucket = table.clone(bucket)
		bins[key] = bucket
		self.owned[bucket] = true
	end
	return bucket
end
function Spatial:remove(unit)
	local old = self.records[unit]
	if old then
		local bins = self.bands[old.parallax]
		for _, k in ipairs(old.keys) do
			local bucket = writable(self, bins, k)
			bucket[unit] = nil
			if not next(bucket) then
				bins[k] = nil
			end
			self.memberships -= 1
		end
		if not next(bins) then
			self.bands[old.parallax] = nil
		end
	end
	self.records[unit], self.fallback[unit] = nil, nil
end
function Spatial:replace(unit)
	self:remove(unit)
	local box, parallax
	for _, item in ipairs(unit.items or { unit }) do
		if parallax ~= nil and parallax ~= item.parallax then
			self.fallback[unit] = true
			return
		end
		parallax = item.parallax
		local b = item.cullBounds or item.bounds
		box = if box
			then { math.min(box[1], b[1]), math.min(box[2], b[2]), math.max(box[3], b[3]), math.max(box[4], b[4]) }
			else table.clone(b)
	end
	if not box then
		return
	end
	local x1, y1 = math.floor(box[1] / self.size), math.floor(box[2] / self.size)
	local x2, y2 = math.floor(box[3] / self.size), math.floor(box[4] / self.size)
	local count = (x2 - x1 + 1) * (y2 - y1 + 1)
	if count > 64 or self.memberships + count > 262144 then
		self.fallback[unit] = true
		return
	end
	local bins = self.bands[parallax] or {}
	self.bands[parallax] = bins
	local keys = {}
	for y = y1, y2 do
		for x = x1, x2 do
			local k = key(x, y)
			bins[k] = writable(self, bins, k) or {}
			bins[k][unit] = true
			table.insert(keys, k)
		end
	end
	self.memberships += count
	self.records[unit] = { parallax = parallax, keys = keys }
end
function Spatial:fork(removed, added)
	local copy = setmetatable(table.clone(self), Spatial)
	copy.records, copy.fallback, copy.bands = table.clone(self.records), table.clone(self.fallback), {}
	copy.owned = {}
	for parallax, bins in pairs(self.bands) do
		copy.bands[parallax] = table.clone(bins)
	end
	for unit in pairs(removed) do
		copy:remove(unit)
	end
	for _, unit in ipairs(added) do
		copy:replace(unit)
	end
	return copy
end
function Spatial.new(units, cellSize)
	local self =
		setmetatable({ size = cellSize * 16, bands = {}, fallback = {}, records = {}, memberships = 0 }, Spatial)
	for _, unit in ipairs(units) do
		self:replace(unit)
	end
	return self
end
function Spatial:query(camera, viewport)
	local found = table.clone(self.fallback)
	local visited = 0
	for parallax, bins in pairs(self.bands) do
		local x, y = camera.x * parallax, camera.y * parallax
		local x1, y1 = math.floor(x / self.size), math.floor(y / self.size)
		local x2, y2 = math.floor((x + viewport.x) / self.size), math.floor((y + viewport.y) / self.size)
		visited += (x2 - x1 + 1) * (y2 - y1 + 1)
		if visited > 4096 then
			return nil
		end
		for by = y1, y2 do
			for bx = x1, x2 do
				for unit in pairs(bins[key(bx, by)] or {}) do
					found[unit] = true
				end
			end
		end
	end
	local result = {}
	for unit in pairs(found) do
		table.insert(result, unit)
	end
	return result
end
return Spatial
