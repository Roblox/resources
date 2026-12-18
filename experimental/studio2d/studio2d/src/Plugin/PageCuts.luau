-- A page's cuts and owner, as derived views of its Library records.
local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local M = require(Shared.Model)
local Facts = require(Shared.Facts)
local PageCuts = {}
local function crop(library, tile)
	local page = library.pages[tile.page]
	return page and page.grid and M.tileRect(library, tile)
end
local function uses(project)
	local found = {}
	local function add(id, where)
		local use = found[id] or { count = 0, first = where }
		use.count += 1
		found[id] = use
	end
	for _, mapId in ipairs(U.keys(project.maps)) do
		local map = project.maps[mapId].map
		for _, layerId in ipairs(U.keys(map.layers)) do
			local layer = map.layers[layerId]
			for _, key in ipairs(U.keys(layer.tiles)) do
				add(layer.tiles[key].definitionId, map.name .. " · " .. layer.name .. " " .. key)
			end
		end
	end
	for id, source in pairs(project.library.sources) do
		for _, ref in pairs(source.cells) do
			add(ref.definitionId, "pattern " .. (source.name or id))
		end
	end
	for id, set in pairs(project.library.terrainSets) do
		for _, tileId in pairs(set.variants) do
			add(tileId, "terrain set " .. (set.name or id))
		end
	end
	for id, tile in pairs(project.library.tiles) do
		for _, frame in ipairs(tile.clip and tile.clip.frames or {}) do
			add(frame.tile, "the clip of tile " .. (tile.name or id))
		end
	end
	return found
end
-- A tile's ID is its page, column and row, so a new grid moves its crop under the same ID.
-- Refuse that when the tile is in use, or when only its source file can measure the new crop.
function PageCuts.guard(candidate, previous, activation)
	local regridded = {}
	for id, page in pairs(candidate.library.pages) do
		local before = previous.library.pages[id]
		if before and not U.equal(before.grid, page.grid) then
			regridded[id] = true
		end
	end
	if not next(regridded) then
		return
	end
	local moved, measured = {}, 0
	for _, id in ipairs(U.keys(candidate.library.tiles)) do
		local tile, before = candidate.library.tiles[id], previous.library.tiles[id]
		if
			before
			and regridded[tile.page]
			and not tile.removed
			and not U.equal(crop(previous.library, before), crop(candidate.library, tile))
		then
			table.insert(moved, id)
			if tile.alpha then
				measured += 1
			end
		end
	end
	if #moved == 0 then
		return
	end
	local inUse = uses(candidate)
	local tiles, places, first = 0, 0, nil
	for _, id in ipairs(moved) do
		local use = inUse[id]
		if use then
			tiles += 1
			places += use.count
			first = first or use.first
		end
	end
	if tiles > 0 then
		error(
			string.format(
				"This grid moves %d %s in use %d %s, such as %s. Keep the current grid, or import the file as new and Replace the old tiles.",
				tiles,
				if tiles == 1 then "tile" else "tiles",
				places,
				if places == 1 then "time" else "times",
				first
			),
			0
		)
	end
	if measured > 0 and not activation then
		error(
			string.format(
				"This grid moves %d %s whose pixel evidence came from the page's file. Reimport that file from its collection's heading to cut the page again.",
				measured,
				if measured == 1 then "tile" else "tiles"
			),
			0
		)
	end
end
-- The page that a page, tile or slice draws from.
function PageCuts.page(library, item)
	if item.kind == "page" then
		return item.id
	elseif item.kind == "tile" then
		return library.tiles[item.id].page
	elseif item.kind == "slice" then
		return library.slices[item.id].pixels.page
	end
	return nil
end
-- The import whose source member gave this page, if any.
function PageCuts.owner(library, pageId)
	for _, importId in ipairs(U.keys(library.imports)) do
		for key, id in pairs(library.imports[importId].pages) do
			if id == pageId then
				return importId, Facts.parse(key)[2]
			end
		end
	end
	return nil
end
return PageCuts
