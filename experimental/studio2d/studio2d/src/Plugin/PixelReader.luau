-- Proposes cuts from an image's pixels alone: connected groups of opaque pixels, grids, and
-- collision from alpha. It does not guess from file names, upload anything or write to the project.
local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local Alpha = require(Shared.Alpha)
local Pixel = {}
local function validImage(image)
	assert(
		type(image) == "table"
			and U.integer(image.width, 1, 4096)
			and U.integer(image.height, 1, 4096)
			and typeof(image.pixels) == "buffer"
			and buffer.len(image.pixels) == image.width * image.height * 4,
		"Invalid decoded image"
	)
end
function Pixel.at(image, x, y)
	if x < 0 or y < 0 or x >= image.width or y >= image.height then
		return 0
	end
	return buffer.readu8(image.pixels, (y * image.width + x) * 4 + 3)
end
function Pixel.components(image, gap, step)
	validImage(image)
	gap = gap or 0
	assert(U.finite(gap) and gap >= 0 and gap <= 16, "Gap must be 0–16 pixels")
	local runs, parent, previous = {}, {}, {}
	local function root(id)
		while parent[id] ~= id do
			parent[id] = parent[parent[id]]
			id = parent[id]
		end
		return id
	end
	for y = 0, image.height - 1 do
		local row = {}
		local x = 0
		local pi = 1
		while x < image.width do
			if Pixel.at(image, x, y) == 0 then
				x += 1
				continue
			end
			local left = x
			repeat
				x += 1
			until x >= image.width or Pixel.at(image, x, y) == 0
			local id = #runs + 1
			assert(id <= 262144, "Pixel slicing exceeds the run budget; choose a grid or draw rectangles")
			local run = { x = left, y = y, w = x - left, id = id }
			runs[id] = run
			parent[id] = id
			table.insert(row, run)
			while previous[pi] and previous[pi].x + previous[pi].w <= left do
				pi += 1
			end
			local j = pi
			while previous[j] and previous[j].x < x do
				parent[root(id)] = root(previous[j].id)
				j += 1
			end
		end
		previous = row
		if step and y % 64 == 0 then
			step()
		end
	end
	local bounds = {}
	for _, run in ipairs(runs) do
		local id = root(run.id)
		local r = bounds[id]
		if not r then
			bounds[id] = { x = run.x, y = run.y, right = run.x + run.w, bottom = run.y + 1 }
		else
			r.x = math.min(r.x, run.x)
			r.y = math.min(r.y, run.y)
			r.right = math.max(r.right, run.x + run.w)
			r.bottom = math.max(r.bottom, run.y + 1)
		end
	end
	local rects = {}
	for _, r in pairs(bounds) do
		table.insert(rects, { x = r.x, y = r.y, w = r.right - r.x, h = r.bottom - r.y })
	end
	assert(#rects <= 65536, "Too many islands; choose a grid or draw rectangles")
	if (gap or 0) > 0 then
		table.sort(rects, function(a, b)
			return if a.x == b.x then a.y < b.y else a.x < b.x
		end)
		local links = {}
		for i in ipairs(rects) do
			links[i] = i
		end
		local function find(i)
			while links[i] ~= i do
				links[i] = links[links[i]]
				i = links[i]
			end
			return i
		end
		local pairsChecked = 0
		for i, a in ipairs(rects) do
			for j = i + 1, #rects do
				local b = rects[j]
				if b.x > a.x + a.w + gap * 2 then
					break
				end
				pairsChecked += 1
				assert(pairsChecked <= 262144, "Gap joining exceeds the work budget; reduce the gap or choose a grid")
				if b.y <= a.y + a.h + gap * 2 and a.y <= b.y + b.h + gap * 2 then
					links[find(j)] = find(i)
				end
			end
		end
		local joined = {}
		for i, r in ipairs(rects) do
			local id = find(i)
			local a = joined[id]
			if not a then
				joined[id] = U.copy(r)
			else
				local right, bottom = math.max(a.x + a.w, r.x + r.w), math.max(a.y + a.h, r.y + r.h)
				a.x, a.y = math.min(a.x, r.x), math.min(a.y, r.y)
				a.w, a.h = right - a.x, bottom - a.y
			end
		end
		rects = {}
		for _, r in pairs(joined) do
			table.insert(rects, r)
		end
	end
	table.sort(rects, function(a, b)
		if a.y ~= b.y then
			return a.y < b.y
		end
		if a.x ~= b.x then
			return a.x < b.x
		end
		return a.w < b.w
	end)
	return rects
end
local function transparentRuns(occupied, count)
	local runs = {}
	local i = 0
	while i < count do
		if occupied[i] then
			i += 1
			continue
		end
		local first = i
		repeat
			i += 1
		until i >= count or occupied[i]
		table.insert(runs, { start = first, size = i - first })
	end
	return runs
end
local function axes(runs)
	local result = {}
	local seen = {}
	for i = 1, #runs - 2 do
		local first = runs[i]
		local distance = runs[i + 1].start - first.start
		local width = distance - first.size
		if width < 1 or width > 1024 then
			continue
		end
		local count = 1
		local j = i + 1
		while runs[j] and runs[j].size == first.size and runs[j].start == first.start + (j - i) * distance do
			count += 1
			j += 1
		end
		if count >= 3 then
			local margin = if first.start >= width then first.start - width else first.start + first.size
			local key = width .. ":" .. margin .. ":" .. first.size
			if not seen[key] then
				seen[key] = true
				table.insert(result, { size = width, margin = margin, spacing = first.size, boundaries = count })
			end
		end
	end
	return result
end
function Pixel.grids(image, step)
	validImage(image)
	local cols, rows = {}, {}
	for y = 0, image.height - 1 do
		for x = 0, image.width - 1 do
			if Pixel.at(image, x, y) > 0 then
				cols[x] = true
				rows[y] = true
			end
		end
		if step and y % 64 == 0 then
			step()
		end
	end
	local result = {}
	local candidates = {}
	local work = 0
	local limited = false
	local horizontal, vertical = axes(transparentRuns(cols, image.width)), axes(transparentRuns(rows, image.height))
	for _, x in ipairs(horizontal) do
		for _, y in ipairs(vertical) do
			local countX = math.floor((image.width - x.margin + x.spacing) / (x.size + x.spacing))
			local countY = math.floor((image.height - y.margin + y.spacing) / (y.size + y.spacing))
			if countX > 0 and countY > 0 and countX * countY <= 4096 then
				if #candidates >= 256 then
					limited = true
					break
				end
				table.insert(candidates, {
					grid = {
						w = x.size,
						h = y.size,
						marginX = x.margin,
						marginY = y.margin,
						spacingX = x.spacing,
						spacingY = y.spacing,
					},
					boundaries = x.boundaries + y.boundaries,
					positions = countX * countY,
					columns = countX,
					rows = countY,
				})
			end
		end
	end
	for _, candidate in ipairs(candidates) do
		local g = candidate.grid
		local occupied = 0
		local exhausted = false
		for row = 0, candidate.rows - 1 do
			for col = 0, candidate.columns - 1 do
				local found = false
				for y = g.marginY + row * (g.h + g.spacingY), g.marginY + row * (g.h + g.spacingY) + g.h - 1 do
					for x = g.marginX + col * (g.w + g.spacingX), g.marginX + col * (g.w + g.spacingX) + g.w - 1 do
						work += 1
						if work > 16777216 then
							exhausted = true
							break
						end
						if Pixel.at(image, x, y) > 0 then
							found = true
							break
						end
					end
					if found or exhausted then
						break
					end
				end
				if found then
					occupied += 1
				end
				if exhausted then
					break
				end
			end
			if exhausted then
				break
			end
		end
		if exhausted then
			limited = true
			break
		end
		candidate.occupiedCells = occupied
		table.insert(result, candidate)
		if step then
			step()
		end
	end
	table.sort(result, function(a, b)
		if a.boundaries ~= b.boundaries then
			return a.boundaries > b.boundaries
		end
		if a.occupiedCells ~= b.occupiedCells then
			return a.occupiedCells > b.occupiedCells
		end
		return U.encode(a.grid) < U.encode(b.grid)
	end)
	local tied = result[2]
		and result[1].boundaries == result[2].boundaries
		and result[1].occupiedCells == result[2].occupiedCells
	return result,
		{
			manual = limited or #result == 0 or tied == true,
			limited = limited,
			missingAxis = #horizontal == 0 or #vertical == 0,
		}
end
-- A proposal only: repeated cut boundaries cannot establish animation semantics.
function Pixel.frameGrids(image, step)
	validImage(image)
	local xs, ys = {}, {}
	for y = 0, image.height - 1 do
		for x = 0, image.width - 1 do
			if Pixel.at(image, x, y) > 0 then
				if x > 0 and Pixel.at(image, x - 1, y) > 0 then
					xs[x] = (xs[x] or 0) + 1
				end
				if y > 0 and Pixel.at(image, x, y - 1) > 0 then
					ys[y] = (ys[y] or 0) + 1
				end
			end
		end
		if step and y % 64 == 0 then
			step()
		end
	end
	local function sizes(length, across, boundaries)
		local result = {}
		for size = 1, math.min(1024, length) do
			if length % size == 0 and length / size <= 128 then
				local crossed = 0
				for at = size, length - 1, size do
					crossed += boundaries[at] or 0
				end
				table.insert(result, {
					size = size,
					count = length / size,
					score = if size == length then 0.25 else crossed / ((length / size - 1) * across),
				})
			end
		end
		return result
	end
	local result = {}
	for _, x in ipairs(sizes(image.width, image.height, xs)) do
		for _, y in ipairs(sizes(image.height, image.width, ys)) do
			local count = x.count * y.count
			if count >= 2 and count <= 128 then
				table.insert(
					result,
					{ grid = { w = x.size, h = y.size }, frames = count, score = x.score + y.score, manual = true }
				)
			end
		end
	end
	table.sort(result, function(a, b)
		if a.score ~= b.score then
			return a.score < b.score
		end
		if a.frames ~= b.frames then
			return a.frames > b.frames
		end
		if a.grid.w ~= b.grid.w then
			return a.grid.w < b.grid.w
		end
		return a.grid.h < b.grid.h
	end)
	while #result > 8 do
		table.remove(result)
	end
	return result
end
function Pixel.evidence(image, pixels)
	local size = pixels.size
	assert(U.integer(size.w, 1, 1024) and U.integer(size.h, 1, 1024), "Logical art must fit 1024 whole pixels")
	if pixels.kind ~= "empty" then
		validImage(image)
		local r, trim = pixels.rect, pixels.trim
		assert(
			U.integer(r.x, 0, image.width - 1)
				and U.integer(r.y, 0, image.height - 1)
				and U.integer(r.w, 1, image.width - r.x)
				and U.integer(r.h, 1, image.height - r.y),
			"Crop is outside image"
		)
		assert(
			U.integer(trim.x, 0, size.w - r.w) and U.integer(trim.y, 0, size.h - r.h),
			"Crop is outside logical canvas"
		)
	end
	local function at(x, y)
		if pixels.kind == "empty" then
			return 0
		end
		local trim, r = pixels.trim, pixels.rect
		local xx, yy = x - trim.x, y - trim.y
		return if xx >= 0 and yy >= 0 and xx < r.w and yy < r.h then Pixel.at(image, r.x + xx, r.y + yy) else 0
	end
	local descriptor, blocks = Alpha.build(size, at)
	local occupied, lowest, left, right = 0, -1, size.w, 0
	for y = 0, size.h - 1 do
		for x = 0, size.w - 1 do
			if at(x, y) > 0 then
				occupied += 1
				if y > lowest then
					lowest = y
					left = x
					right = x + 1
				else
					left = math.min(left, x)
					right = math.max(right, x + 1)
				end
			end
		end
	end
	local kind = if descriptor.full
		then "ground"
		elseif size.w <= 16 and size.h <= 16 and occupied / (size.w * size.h) < 0.35 then "decor"
		elseif math.ceil(size.w / 16) * math.ceil(size.h / 16) > 256 then "ground"
		else "prop"
	local pivot = if lowest < 0 then { x = size.w / 2, y = size.h } else { x = (left + right) / 2, y = lowest + 1 }
	local hit = {}
	local bottomStart = math.max(0, lowest - 2)
	if lowest >= 0 then
		for _, r in
			ipairs(Alpha.rectangles(size.w, lowest - bottomStart + 1, function(x, y)
				return at(x, y + bottomStart) > 0
			end))
		do
			table.insert(hit, {
				shape = "rect",
				offset = { x = r.x + r.w / 2, y = bottomStart + r.y + r.h / 2 },
				size = { w = r.w, h = r.h },
			})
		end
	end
	return {
		alpha = descriptor,
		blocks = blocks,
		kind = kind,
		pivot = pivot,
		hit = if #hit > 0 then hit else nil,
		overflow = #hit > 4,
		coverage = occupied / (size.w * size.h),
		occupied = occupied,
	}
end
function Pixel.collision(image, pixels)
	local r = pixels.rect
	local size = pixels.size
	local trim = pixels.trim or { x = 0, y = 0 }
	local rectangles = Alpha.rectangles(size.w, size.h, function(x, y)
		return pixels.kind == "crop"
			and x >= trim.x
			and y >= trim.y
			and x < trim.x + r.w
			and y < trim.y + r.h
			and Pixel.at(image, r.x + x - trim.x, r.y + y - trim.y) > 0
	end)
	local shapes = {}
	for _, box in ipairs(rectangles) do
		table.insert(shapes, {
			shape = "rect",
			offset = { x = box.x + box.w / 2, y = box.y + box.h / 2 },
			size = { w = box.w, h = box.h },
		})
	end
	return shapes
end
function Pixel.approximate(shapes)
	local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
	for _, s in ipairs(shapes) do
		l = math.min(l, s.offset.x - s.size.w / 2)
		t = math.min(t, s.offset.y - s.size.h / 2)
		r = math.max(r, s.offset.x + s.size.w / 2)
		b = math.max(b, s.offset.y + s.size.h / 2)
	end
	return { { shape = "rect", offset = { x = (l + r) / 2, y = (t + b) / 2 }, size = { w = r - l, h = b - t } } }
end
return Pixel
