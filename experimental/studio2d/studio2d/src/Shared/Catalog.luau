-- The lists of Library art that the editor shows: by collection, by use on a map and by search.
-- They are built from the project when needed and are not saved. In Set Dress the server builds
-- them for one map, so an import's history and the other maps are not sent to a client.
local U = require(script.Parent.Util)
local M = require(script.Parent.Model)
local Library = require(script.Parent.Library)
local Facts = require(script.Parent.Facts)
local Catalog = {}
-- Edit and Set Dress list art that no import owns under this one heading.
-- It is never "Library", which names the definition tier and the column.
Catalog.unowned = "Not imported"

function Catalog.matches(row, query, tag)
	if tag and not table.find(row.tags or {}, tag) then
		return false
	end
	local text =
		table.concat({ row.name or "", row.id or "", row.group or "", table.concat(row.tags or {}, " ") }, " "):lower()
	for word in query:lower():gmatch("%S+") do
		if not text:find(word, 1, true) then
			return false
		end
	end
	return true
end

function Catalog.collections(library)
	local counts, labels = {}, {}
	for _, source in pairs(library.imports) do
		counts[source.fileName] = (counts[source.fileName] or 0) + 1
	end
	for id, source in pairs(library.imports) do
		labels[id] = source.fileName .. (if counts[source.fileName] > 1 then " · " .. id else "")
	end
	return labels
end

function Catalog.sourceIndex(library)
	local owners, frames = {}, {}
	local labels = Catalog.collections(library)
	for id, source in pairs(library.imports) do
		for key, target in pairs(source.names) do
			local path = Facts.parse(target)
			owners[path[1] .. ":" .. path[2]] = { id = id, label = labels[id] }
			if Facts.parse(key)[3] == "frame" then
				frames[path[2]] = true
			end
		end
	end
	-- A Studio-authored cut is displayed with its page, without inventing source ownership.
	for id, slice in pairs(library.slices) do
		if not owners["slice:" .. id] and slice.pixels.kind == "crop" then
			local pageOwner = owners["page:" .. slice.pixels.page]
			if pageOwner then
				owners["slice:" .. id] = pageOwner
			end
		end
	end
	return owners, frames
end

-- The art that a map uses, keyed "kind:id": every instance state, inactive ones included, and every painted cell.
function Catalog.used(doc)
	local used = {}
	for _, object in pairs(doc.tileObjects) do
		for _, state in pairs(object.states) do
			local art = state.art
			used[art.kind .. ":" .. (art.slice or art.sprite)] = true
		end
	end
	for _, layer in pairs(doc.map.layers) do
		for _, ref in pairs(layer.tiles) do
			used["tile:" .. ref.definitionId] = true
			if ref.terrainId then
				used["terrainSet:" .. ref.terrainId] = true
			end
		end
	end
	return used
end

function Catalog.build(library)
	local rows = {}
	local owners, frames = Catalog.sourceIndex(library)
	for kind, store in pairs(Facts.stores) do
		for id, record in pairs(library[store]) do
			local art
			if kind == "slice" then
				art = Library.static(library, record)
			elseif kind == "tile" then
				art = Library.tile(library, { definitionId = id }, 0)
			elseif kind == "character" and not record.removed then
				for _, key in ipairs(U.keys(record.clips)) do
					local clip = record.clips[key]
					if not clip.removed then
						local track = clip.facings[U.keys(clip.facings)[1]]
						art = Library.static(library, library.slices[track[1].slice])
						break
					end
				end
			elseif kind == "source" then
				local cell = record.cells[U.keys(record.cells)[1]]
				if cell then
					art = Library.tile(library, cell, 0)
				end
			elseif kind == "terrainSet" then
				art = Library.tile(library, { definitionId = record.variants["0"] }, 0)
			end
			local thumbnail = if art
				then { kind = art.kind, image = art.image, rect = art.rect }
				else { kind = if record.removed then "missing" else "empty" }
			-- A long asset URI must not hide an otherwise selectable definition.
			if #U.encode(thumbnail) > 4096 then
				thumbnail = { kind = "empty" }
			end
			local tab = if kind == "character"
				then "Characters"
				elseif
					kind == "source"
					or kind == "terrainSet"
					or record.kind == "ground"
					or record.kind == "wall"
					or kind == "tile" and not record.kind
				then "Terrain"
				else "Objects"
			local owner = owners[kind .. ":" .. id]
			table.insert(rows, {
				kind = kind,
				id = id,
				name = record.name or id,
				tab = tab,
				group = if owner then owner.label else Catalog.unowned,
				collectionId = owner and owner.id,
				removed = record.removed,
				frame = frames[id],
				tags = U.copy(record.tags),
				thumbnail = thumbnail,
			})
		end
	end
	return rows
end

function Catalog.page(project, mapId, request, rows)
	U.fields(request, U.set("kind tab query tag page includeFrames includeRemoved pages"), "Library catalog request")
	assert(request.tag == nil or U.label(request.tag), "Invalid artwork group")
	assert(request.kind == nil or Facts.stores[request.kind], "Unknown Library kind")
	assert(request.tab == nil or U.set("Terrain Objects Characters")[request.tab], "Unknown Library tab")
	for _, key in ipairs({ "includeFrames", "includeRemoved", "pages" }) do
		assert(request[key] == nil or type(request[key]) == "boolean", "Invalid catalog flag")
	end
	local query = request.query or ""
	assert(type(query) == "string" and #query <= 128, "Search is too long")
	query = query:lower()
	local page = request.page or 1
	assert(U.integer(page, 1, 65536), "Invalid catalog page")
	local filtered = {}
	local used = Catalog.used(assert(project.maps[mapId], "Catalog map is missing"))
	for _, row in ipairs(rows or Catalog.build(project.library)) do
		local matches = if request.kind
			then row.kind == request.kind
			elseif request.pages then row.kind == "page"
			else row.kind ~= "page" and (not request.tab or row.tab == request.tab)
		local inUse = used[row.kind .. ":" .. row.id]
		if
			matches
			and (request.includeRemoved or not row.removed)
			and (request.includeFrames or not row.frame or inUse)
			and Catalog.matches(row, query, request.tag)
		then
			local item = U.copy(row)
			item.used = inUse
			if inUse then
				item.group = "Used on this map"
			end
			table.insert(filtered, item)
		end
	end
	table.sort(filtered, function(a, b)
		if (a.used == true) ~= (b.used == true) then
			return a.used == true
		end
		if a.group ~= b.group then
			return a.group < b.group
		end
		if a.name ~= b.name then
			return a.name < b.name
		end
		return a.id < b.id
	end)
	local pages, current, bytes = {}, {}, 0
	local limit = if request.pages then 8 else 32
	for _, item in ipairs(filtered) do
		local size = #U.encode(item) + 1
		assert(size <= 27000, "Catalog item exceeds its bound")
		if #current >= limit or bytes + size > 27000 then
			table.insert(pages, current)
			current = {}
			bytes = 0
		end
		table.insert(current, item)
		bytes += size
	end
	if #current > 0 or #pages == 0 then
		table.insert(pages, current)
	end
	page = math.min(page, #pages)
	local result = {
		items = pages[page],
		page = page,
		pages = #pages,
		total = #filtered,
		libraryRevision = project.libraryRevision,
	}
	assert(#U.encode(result) <= 28000, "Catalog page exceeds 28,000 bytes")
	return result
end

function Catalog.pickPage(library, request, rows)
	U.fields(request, U.set("pageId x y tab includeFrames"), "Page pick")
	local page = assert(library.pages[request.pageId], "Page is missing")
	assert(U.finite(request.x) and U.finite(request.y), "Invalid page position")
	assert(request.tab == nil or U.set("Terrain Objects Characters")[request.tab], "Unknown Library tab")
	assert(request.includeFrames == nil or type(request.includeFrames) == "boolean", "Invalid frame flag")
	local x, y = request.x, request.y
	if x < 0 or y < 0 or x >= page.width or y >= page.height then
		return nil
	end
	if page.grid and request.tab == "Terrain" then
		local g = page.grid
		local col = math.floor((x - (g.marginX or 0)) / (g.w + (g.spacingX or 0)))
		local row = math.floor((y - (g.marginY or 0)) / (g.h + (g.spacingY or 0)))
		local id = request.pageId .. "." .. col .. "." .. row
		local tile = library.tiles[id]
		if tile and not tile.removed then
			local r = M.tileRect(library, tile)
			if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then
				return { kind = "tile", id = id }
			end
		end
	end
	local frames = {}
	if not request.includeFrames then
		if rows then
			for _, row in ipairs(rows) do
				if row.frame then
					frames[row.id] = true
				end
			end
		else
			local _
			_, frames = Catalog.sourceIndex(library)
		end
	end
	local best, area
	for id, slice in pairs(library.slices) do
		local p = slice.pixels
		if p.kind == "crop" and p.page == request.pageId and not slice.removed and not frames[id] then
			local r = p.rect
			local size = r.w * r.h
			if
				x >= r.x
				and y >= r.y
				and x < r.x + r.w
				and y < r.y + r.h
				and (not area or size < area or size == area and id < best)
			then
				best = id
				area = size
			end
		end
	end
	return if best then { kind = "slice", id = best } else { kind = "page", id = request.pageId }
end
return Catalog
