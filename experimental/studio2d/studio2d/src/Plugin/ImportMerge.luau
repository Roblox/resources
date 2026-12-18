-- The merge of a reimport. For each fact it compares three values: the Library's value now, the
-- value that the file gave at the last import, and the value that the file gives now. The result is
-- a proposal. It changes the project only when a reviewed transaction commits it.
local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local Facts = require(Shared.Facts)
local Geometry = require(script.Parent.ImportGeometry)
local Merge = {}
function Merge.apply(library, importId, proposals, source, choices)
	choices = choices or {}
	local candidate = U.copy(library)
	local previous = library.imports[importId]
	local base = previous and previous.base or {}
	local proposed, readers, owners, retained, studio = {}, {}, {}, {}, {}
	local removed = {}
	for _, proposal in ipairs(proposals) do
		local store = assert(Facts.stores[proposal.kind], "Unknown proposed owner")
		local root = Facts.key(proposal.kind, proposal.id)
		assert(not owners[root], "Duplicate proposed owner")
		owners[root] = true
		if proposal.studio then
			studio[root] = true
		end
		if not candidate[store][proposal.id] then
			candidate[store][proposal.id] = U.copy(proposal.record)
		end
		for key, value in pairs(Facts.flatten(proposal.kind, proposal.id, proposal.record)) do
			proposed[key] = value
			readers[key] = (proposal.readers or {})[key] or proposal.reader or "pixels"
		end
		if proposal.kind == "character" then
			for clipKey, oldClip in pairs((library.characters[proposal.id] or {}).clips or {}) do
				if not proposal.record.clips[clipKey] then
					local key = Facts.key("character", proposal.id, { "clips", clipKey })
					retained[key] = true
					local clip = U.copy(oldClip)
					clip.removed = true
					candidate.characters[proposal.id].clips[clipKey] = clip
					local marker = Facts.key("character", proposal.id, { "clips", clipKey, "removed" })
					proposed[marker] = U.presence(true)
					readers[marker] = "source removal"
					removed[key] = true
				end
			end
		end
	end
	local names = U.copy(previous and previous.names or {})
	for key, target in pairs(source.names) do
		names[key] = target
	end
	for key, target in pairs(previous and previous.names or {}) do
		if source.names[key] ~= target then
			local parts = Facts.parse(target)
			local store = assert(Facts.stores[parts[1]], "Unknown historical owner")
			local record = candidate[store][parts[2]]
			local root = Facts.key(parts[1], parts[2])
			if record and not owners[root] and U.set("slice tile character")[parts[1]] then
				record.removed = true
				removed[root] = true
				local marker = Facts.key(parts[1], parts[2], { "removed" })
				proposed[marker] = U.presence(true)
				readers[marker] = "source removal"
			end
		end
	end
	local function isRetained(key)
		for root in pairs(retained) do
			if Facts.prefix(root, key) and key ~= root:sub(1, -2) .. ',"removed"]' then
				return true
			end
		end
		return false
	end
	local union = {}
	for key in pairs(proposed) do
		union[key] = true
	end
	for key in pairs(base) do
		local parts = Facts.parse(key)
		if owners[Facts.key(parts[1], parts[2])] and not isRetained(key) then
			union[key] = true
		end
	end
	for key in pairs(candidate.overrides) do
		local parts = Facts.parse(key)
		if owners[Facts.key(parts[1], parts[2])] and not isRetained(key) then
			local ancestor = false
			for child in pairs(union) do
				if child ~= key and Facts.prefix(key, child) then
					ancestor = true
					break
				end
			end
			if not ancestor then
				union[key] = true
			end
		end
	end
	local selected = U.keys(choices)
	table.sort(selected, function(a, b)
		return if #Facts.parse(a) == #Facts.parse(b) then a < b else #Facts.parse(a) < #Facts.parse(b)
	end)
	for _, key in ipairs(selected) do
		local choice = choices[key]
		assert(choice == "studio" or choice == "file", "Choose Studio or file in import review")
		local known = false
		for child in pairs(union) do
			if Facts.prefix(key, child) then
				known = true
				break
			end
		end
		assert(known, "Review choice does not belong to this proposal")
		if choice == "file" then
			for pin in pairs(candidate.overrides) do
				if Facts.prefix(key, pin) then
					candidate.overrides[pin] = nil
				end
			end
		else
			local p = Facts.parse(key)
			if not studio[Facts.key(p[1], p[2])] then
				candidate.overrides[key] = true
			end
		end
	end
	local rows, conflicts = {}, 0
	local nextBase = U.copy(base)
	local nextReaders = U.copy(previous and previous.readers or {})
	for _, key in ipairs(U.keys(union)) do
		local from = proposed[key] or { present = false }
		local old = base[key]
		local parts = Facts.parse(key)
		local manual = studio[Facts.key(parts[1], parts[2])]
		local current = if library[Facts.stores[parts[1]]][parts[2]]
			then Facts.get(library, key)
			else { present = false }
		local pinKeys = Facts.pins(candidate, key)
		local pinned = #pinKeys > 0
		local choice = choices[key]
		for _, group in ipairs(selected) do
			if Facts.prefix(group, key) then
				choice = choices[group]
			end
		end
		if choice == "file" then
			assert(not pinned, "Take file for the whole pinned field " .. tostring(pinKeys[1]))
		end
		local changed = old == nil or not U.equal(old, from)
		local conflict = (pinned and changed and not U.equal(current, from))
			or (old == nil and current.present and not U.equal(current, from))
		local takeStudio = choice == "studio" or (choice ~= "file" and (pinned or conflict))
		if old == nil and conflict and choice ~= "file" and not pinned and not manual then
			candidate.overrides[key] = true
		end
		if readers[key] == "source removal" then
			takeStudio = false
			conflict = false
		end
		Facts.set(candidate, key, if takeStudio then current else from)
		if not manual then
			nextBase[key] = U.copy(from)
			nextReaders[key] = if from.present then readers[key] or "source" else nil
		end
		if conflict then
			conflicts += 1
		end
		if changed or conflict or not U.equal(current, from) then
			table.insert(rows, {
				key = key,
				before = current,
				base = old,
				source = from,
				reader = readers[key],
				conflict = conflict,
				choice = if takeStudio then "studio" else "file",
			})
		end
	end
	local record = U.copy(source)
	record.base = nextBase
	record.readers = nextReaders
	record.names = names
	candidate.imports[importId] = record
	local geometryGroups = Geometry.groups(library, candidate, proposals, proposed, union)
	for _, proposal in ipairs(proposals) do
		if proposal.studio then
			local pageId = proposal.record.pixels.page
			local oldPage, newPage = library.pages[pageId], candidate.pages[pageId]
			local function layout(page)
				return { image = page.image, parts = page.parts, width = page.width, height = page.height }
			end
			local key = Facts.key("slice", proposal.id, { "pixels" })
			local oldMember = previous and previous.members[proposal.sourceMember]
			local newMember = source.members[proposal.sourceMember]
			local sourceChanged = not oldMember or not newMember or oldMember.fingerprint ~= newMember.fingerprint
			local keep = choices[key] == "studio" or choices[Facts.key("slice", proposal.id)] == "studio"
			if not U.equal(layout(oldPage), layout(newPage)) or sourceChanged and not keep then
				local accepted = choices[key] == "file" or choices[Facts.key("slice", proposal.id)] == "file"
				for _, group in ipairs(geometryGroups) do
					if table.find(group.pages, pageId) then
						group.manualCuts = group.manualCuts or {}
						table.insert(group.manualCuts, proposal.id)
						if not accepted then
							group.mixed = true
							group.choice = "mixed"
						end
					end
				end
			end
		end
	end
	return candidate,
		{
			facts = rows,
			conflicts = conflicts,
			removed = U.keys(removed),
			geometryGroups = geometryGroups,
		}
end
return Merge
