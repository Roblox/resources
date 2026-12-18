-- Named groups of art in the Library. A group is a tag on the art's records, shown as a group. It
-- is not an import and not a folder in a map.
local S = script.Parent.Parent.Shared
local U, Facts = require(S.Util), require(S.Facts)
local Groups = {}
local supported = { tile = true, slice = true, character = true }
function Groups.targets(library, doc, selection)
	local result, seen = {}, {}
	local function add(kind, id)
		if supported[kind] and library[Facts.stores[kind]][id] and not seen[kind .. ":" .. id] then
			seen[kind .. ":" .. id] = true
			table.insert(result, { kind = kind, id = id })
		end
	end
	if selection.library then
		add(selection.library.kind, selection.library.id)
	elseif doc then
		for _, key in ipairs(selection.nodes or {}) do
			local node = doc.map.tree[key]
			local object = node and node.kind == "object" and doc.tileObjects[node.id]
			local art = object and object.states[object.state].art
			if art then
				add(art.kind, art.slice or art.sprite)
			end
		end
		for id, cells in pairs(selection.cells or {}) do
			local layer = doc.map.layers[id]
			for key in pairs(cells) do
				local ref = layer and layer.tiles[key]
				if ref then
					add("tile", ref.definitionId)
				end
			end
		end
	end
	return result
end
function Groups.tags(library, targets)
	local counts = {}
	local function count(record)
		for _, tag in ipairs(record.tags or {}) do
			counts[tag] = (counts[tag] or 0) + 1
		end
	end
	if targets then
		for _, item in ipairs(targets) do
			count(library[Facts.stores[item.kind]][item.id])
		end
	else
		for kind in pairs(supported) do
			for _, record in pairs(library[Facts.stores[kind]]) do
				count(record)
			end
		end
	end
	return counts
end
function Groups.operations(library, targets, tag, remove)
	assert(U.label(tag), "Enter a group name (at most 128 UTF-8 bytes, no control characters)")
	local operations = {}
	for _, item in ipairs(targets) do
		local record = assert(library[Facts.stores[item.kind]][item.id], "Artwork disappeared")
		local tags = table.clone(record.tags or {})
		local index = table.find(tags, tag)
		if remove and index or not remove and not index then
			if remove then
				table.remove(tags, index)
			else
				table.insert(tags, tag)
			end
			table.insert(operations, {
				kind = "setLibraryFacts",
				ownerKind = item.kind,
				id = item.id,
				edits = {
					{ path = { "tags" }, value = U.presence(tags), ownership = "studio" },
				},
			})
		end
	end
	return operations
end
function Groups.open(e)
	assert(e.c.mode == "Edit", "Organize Library artwork after Stop")
	local library = e.c.project.library
	local targets = Groups.targets(library, e.c:doc(), e.c.selection)
	assert(#targets > 0, "Select artwork or placed objects to organize their source art")
	e:dialog("Organize " .. #targets .. " artwork items", function(body, close)
		local function choose(tag, remove)
			local operations = Groups.operations(e.c.project.library, targets, tag, remove)
			if #operations > 0 then
				e.c:execute(operations, if remove then "Remove artwork from group" else "Group artwork")
			end
			close()
			e:refresh()
		end
		local y, name = e:field(body, "New / existing group", "", 0, function() end)
		y = e:sectionButton(body, "Add to group", y, function()
			choose(name.Text, false)
		end)
		for _, tag in ipairs(U.keys(Groups.tags(library, targets))) do
			y = e:sectionButton(body, "Remove from " .. tag, y, function()
				choose(tag, true)
			end)
		end
		local tags = Groups.tags(library)
		for i, tag in ipairs(U.keys(tags)) do
			if i > 128 then
				break
			end
			y = e:sectionButton(body, tag .. " · " .. tags[tag], y, function()
				choose(tag, false)
			end)
		end
	end)
end
return Groups
