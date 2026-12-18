-- Groups the geometry choices of a reimport that a person must decide together. A page's image and
-- the crops that point into it are one group: a kept image with crops measured on a new image
-- would draw the wrong pixels.
local U = require(script.Parent.Parent.Shared.Util)
local Facts = require(script.Parent.Parent.Shared.Facts)
local Geometry = {}
function Geometry.groups(before, after, proposals, proposed, union)
	local records, parents = {}, {}
	for _, proposal in ipairs(proposals) do
		records[Facts.key(proposal.kind, proposal.id)] = proposal.record
	end
	local function root(key)
		parents[key] = parents[key] or key
		if parents[key] ~= key then
			parents[key] = root(parents[key])
		end
		return parents[key]
	end
	local function join(a, b)
		a, b = root(a), root(b)
		if a ~= b then
			if a < b then
				parents[b] = a
			else
				parents[a] = b
			end
		end
	end
	local function pages(kind, id, record, new, result)
		if not record then
			return
		end
		if kind == "page" then
			result[id] = true
		elseif kind == "tile" then
			result[record.page] = true
		elseif kind == "slice" then
			if record.pixels.kind == "crop" then
				result[record.pixels.page] = true
			end
		elseif kind == "character" then
			for _, clip in pairs(record.clips) do
				for _, track in pairs(clip.facings) do
					for _, frame in ipairs(track) do
						local slice = if new
							then records[Facts.key("slice", frame.slice)] or before.slices[frame.slice]
							else before.slices[frame.slice]
						if slice and slice.pixels.kind == "crop" then
							result[slice.pixels.page] = true
						end
					end
				end
			end
		end
	end
	local ownerPages, keys = {}, {}
	for key in pairs(union) do
		local p = Facts.parse(key)
		local path = {}
		for i = 3, #p do
			table.insert(path, p[i])
		end
		if Facts.importGeometry(p[1], path) then
			local owner = Facts.key(p[1], p[2])
			keys[key] = owner
			root(owner)
			if not ownerPages[owner] then
				local set = {}
				ownerPages[owner] = set
				pages(p[1], p[2], before[Facts.stores[p[1]]][p[2]], false, set)
				pages(p[1], p[2], records[owner], true, set)
				for id in pairs(set) do
					join(owner, Facts.key("page", id))
				end
			end
		end
	end
	local groups = {}
	for key, owner in pairs(keys) do
		local groupId = root(owner)
		local group = groups[groupId]
		if not group then
			group = { id = groupId, keys = {}, pages = {}, file = false, studio = false }
			groups[groupId] = group
		end
		table.insert(group.keys, key)
		for id in pairs(ownerPages[owner]) do
			group.pages[id] = true
		end
		local p = Facts.parse(key)
		local old = if before[Facts.stores[p[1]]][p[2]] then Facts.get(before, key) else { present = false }
		local source = proposed[key] or { present = false }
		if not U.equal(old, source) then
			if U.equal(Facts.get(after, key), source) then
				group.file = true
			else
				group.studio = true
			end
		end
	end
	local result = {}
	for _, id in ipairs(U.keys(groups)) do
		local group = groups[id]
		table.sort(group.keys)
		group.pages = U.keys(group.pages)
		group.mixed = group.file and group.studio
		group.choice = if group.mixed then "mixed" elseif group.studio then "studio" else "file"
		group.file = nil
		group.studio = nil
		table.insert(result, group)
	end
	return result
end
return Geometry
