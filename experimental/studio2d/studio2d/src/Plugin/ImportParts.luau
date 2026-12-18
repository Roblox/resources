-- Splits a page that is too large for one Roblox image into parts, along lines that cut through no
-- tile and no slice.
local U = require(script.Parent.Parent.Shared.Util)
local M = require(script.Parent.Parent.Shared.Model)
local Parts = {}
function Parts.crops(library, pageId)
	local result = {}
	for _, slice in pairs(library.slices) do
		if not slice.removed and slice.pixels.kind == "crop" and slice.pixels.page == pageId then
			table.insert(result, U.copy(slice.pixels.rect))
		end
	end
	for _, tile in pairs(library.tiles) do
		if not tile.removed and tile.page == pageId then
			table.insert(result, M.tileRect(library, tile))
		end
	end
	return result
end
function Parts.propose(width, height, crops)
	assert(U.integer(width, 1, 8192) and U.integer(height, 1, 8192), "Invalid page dimensions")
	for _, r in ipairs(crops) do
		assert(
			U.integer(r.x, 0, width - 1)
				and U.integer(r.y, 0, height - 1)
				and U.integer(r.w, 1, math.min(1024, width - r.x))
				and U.integer(r.h, 1, math.min(1024, height - r.y)),
			"Split artwork larger than 1024 pixels before suggesting page parts"
		)
	end
	local budget = 0
	local function split(box, items, depth)
		budget += 1
		if budget > 2048 or depth > 64 then
			return nil
		end
		if box.w <= 1024 and box.h <= 1024 then
			return { box }
		end
		local axes = if box.w >= box.h then { { "x", "w" }, { "y", "h" } } else { { "y", "h" }, { "x", "w" } }
		for _, axis in ipairs(axes) do
			local pos, size = axis[1], axis[2]
			local low, high = box[pos], box[pos] + box[size]
			local candidates = { [math.min(low + 1024, high - 1)] = true }
			for _, r in ipairs(items) do
				candidates[r[pos]] = true
				candidates[r[pos] + r[size]] = true
			end
			local cuts = {}
			for value in pairs(candidates) do
				if value > low and value < high and value - low <= 1024 then
					table.insert(cuts, value)
				end
			end
			table.sort(cuts, function(a, b)
				return a > b
			end)
			for _, cut in ipairs(cuts) do
				local left, right = {}, {}
				local safe = true
				for _, r in ipairs(items) do
					if r[pos] < cut and r[pos] + r[size] > cut then
						safe = false
						break
					end
					table.insert(if r[pos] >= cut then right else left, r)
				end
				if safe then
					local a, b = U.copy(box), U.copy(box)
					a[size] = cut - low
					b[pos] = cut
					b[size] = high - cut
					local aa = split(a, left, depth + 1)
					local bb = aa and split(b, right, depth + 1)
					if aa and bb and #aa + #bb <= 64 then
						for _, r in ipairs(bb) do
							table.insert(aa, r)
						end
						return aa
					end
				end
			end
		end
		return nil
	end
	local rectangles = assert(
		split({ x = 0, y = 0, w = width, h = height }, crops, 0),
		"No safe automatic part boundaries. Adjust the cuts, enter parts manually, or re-export the sheet."
	)
	table.sort(rectangles, function(a, b)
		return if a.y == b.y then a.x < b.x else a.y < b.y
	end)
	local parts = {}
	for i, r in ipairs(rectangles) do
		parts[string.format("part_%03d", i)] = { rect = r }
	end
	return parts
end
return Parts
