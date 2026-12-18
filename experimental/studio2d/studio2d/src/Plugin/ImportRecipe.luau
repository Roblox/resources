-- Turns what a person does on the import canvas (draw, move, split or remove a cut, put frames in
-- order) into the import's settings. A gesture never writes a Library record. Import makes the
-- records from the settings.
local U = require(script.Parent.Parent.Shared.Util)
local Intake = require(script.Parent.Intake)
local Raw = require(script.Parent.RawImport)
local PNG = require(script.Parent.PixelPNG)
local Recipe = {}
function Recipe.config(draft, member)
	return U.copy((draft.settings.pages or {})[member] or {})
end
function Recipe.cuts(draft, member)
	local config = Recipe.config(draft, member)
	local source = draft.plan and draft.plan.library.imports[draft.newImportId]
	if (config.mode or draft.settings.mode) == "grid" then
		config.grid = config.grid or draft.settings.grid
		local ok, cuts, _, _, count =
			pcall(Raw.cuts, PNG.header(draft.members[member].bytes), config, source, member, Intake)
		return if ok then cuts else {}, if ok then count else 0
	end
	return U.copy(config.rectangles or (source and Intake.savedCuts(source, member, true)) or {}), 0
end

function Recipe.change(config, cuts, gridCount, selected, action, value)
	config = U.copy(config)
	local subset, extra, chosen = {}, {}, {}
	local role
	for i, r in ipairs(cuts) do
		if selected[i] and action ~= "draw" then
			local use = r.role or (config.roles or {})[tostring(i)] or config.content
			assert(use == "objects" or use == "animation", "Choose Objects or Animation for selected cuts first")
			if action == "merge" then
				assert(not role or role == use, "Merge cuts with the same use")
			end
			role = use
			local copy = U.copy(r)
			copy.role = use
			table.insert(subset, copy)
			chosen[#subset] = true
		elseif i > gridCount then
			table.insert(extra, U.copy(r))
		end
	end
	local geometry = action == "draw"
		or action == "resize"
		or action == "merge"
		or action == "delete"
		or action:find("split", 1, true)
	if gridCount > 0 and not geometry then
		local edited = Recipe.edit(cuts, selected, action, value)
		config.cutEdits = config.cutEdits or {}
		config.rectangles = {}
		for i, r in ipairs(edited) do
			if i > gridCount then
				table.insert(config.rectangles, r)
			elseif selected[i] then
				config.cutEdits[tostring(i)] = { name = r.name, pivot = r.pivot, facts = r.facts }
			end
		end
		return config
	end
	if gridCount == 0 then
		config.mode = "rectangles"
		config.rectangles = Recipe.edit(cuts, selected, action, value)
		for _, r in ipairs(config.rectangles) do
			r.role = r.role or role or config.content
		end
		return config
	end
	if action == "draw" then
		subset, chosen = {}, {}
	end
	local changed = Recipe.edit(subset, chosen, action, value)
	config.roles, config.cutEdits = config.roles or {}, config.cutEdits or {}
	if action ~= "draw" then
		for i in pairs(selected) do
			if i <= gridCount then
				config.roles[tostring(i)], config.cutEdits[tostring(i)] = "skip", nil
			end
		end
	else
		-- Drawing adds a new cut; it does not remove the previous selection.
		extra = {}
		for i = gridCount + 1, #cuts do
			table.insert(extra, U.copy(cuts[i]))
		end
	end
	for _, r in ipairs(changed) do
		r.role = r.role or role or (if config.content == "animation" then "animation" else "objects")
		table.insert(extra, r)
	end
	config.rectangles = extra
	return config
end
function Recipe.use(config, cuts, gridCount, selected, role)
	config = U.copy(config)
	config.roles = config.roles or {}
	config.rectangles = {}
	if gridCount == 0 then
		config.mode, config.roles = "rectangles", nil
	end
	for i, cut in ipairs(cuts) do
		if i <= gridCount then
			if selected[i] then
				config.roles[tostring(i)] = role
				if config.cutEdits and role ~= "objects" and role ~= "animation" then
					config.cutEdits[tostring(i)] = nil
				end
			end
		else
			local r = U.copy(cut)
			if selected[i] then
				assert(role ~= "tiles", "Tiles occupy grid cells; select a grid cell for Tiles")
				r.role = role
			end
			r.role = r.role or config.content
			table.insert(config.rectangles, r)
		end
	end
	return config
end
function Recipe.edit(cuts, selected, action, value)
	local result = U.copy(cuts)
	local indices = {}
	for i in pairs(selected) do
		if cuts[i] then
			table.insert(indices, i)
		end
	end
	table.sort(indices)
	if action == "draw" then
		table.insert(result, U.copy(value))
	elseif action == "merge" then
		assert(#indices >= 2, "Select at least two cuts to merge")
		local x, y, right, bottom = math.huge, math.huge, 0, 0
		for _, i in ipairs(indices) do
			local r = cuts[i]
			x, y, right, bottom =
				math.min(x, r.x), math.min(y, r.y), math.max(right, r.x + r.w), math.max(bottom, r.y + r.h)
		end
		for i = #indices, 1, -1 do
			table.remove(result, indices[i])
		end
		table.insert(result, { x = x, y = y, w = right - x, h = bottom - y, role = cuts[indices[1]].role })
	elseif action == "delete" then
		for i = #indices, 1, -1 do
			table.remove(result, indices[i])
		end
	else
		assert(#indices > 0, "Select artwork on the canvas first")
		for j = #indices, 1, -1 do
			local i = indices[j]
			local r = result[i]
			if action == "split-x" or action == "split-y" then
				local axis, length = if action == "split-x" then "x" else "y", if action == "split-x" then "w" else "h"
				assert(r[length] >= 2, "This cut is too small to split")
				local other = { x = r.x, y = r.y, w = r.w, h = r.h, role = r.role }
				-- A cut whose geometry changes gets a new pivot and new collision; its old local
				-- coordinates are never carried over.
				r = U.copy(other)
				local half = if value ~= nil then value - r[axis] else math.floor(r[length] / 2)
				assert(U.integer(half, 1, r[length] - 1), "Place the divider inside the cut")
				r[length], other[length], other[axis] = half, other[length] - half, other[axis] + half
				result[i] = r
				table.insert(result, i + 1, other)
			elseif action == "resize" then
				assert(#indices == 1, "Resize one selected cut")
				result[i] = { x = value.x, y = value.y, w = value.w, h = value.h, name = r.name, role = r.role }
			elseif action == "pivot" then
				r.pivot = { x = value.x - r.x, y = value.y - r.y }
				r.facts = r.facts or {}
				r.facts.pivot = U.copy(r.pivot)
			elseif action == "collision" then
				local x, y = math.max(r.x, value.x), math.max(r.y, value.y)
				local right, bottom = math.min(r.x + r.w, value.x + value.w), math.min(r.y + r.h, value.y + value.h)
				assert(right > x and bottom > y, "Draw collision inside the selected cut")
				r.facts = r.facts or {}
				r.facts.hit = r.facts.hit or {}
				assert(
					#r.facts.hit < 4,
					"A cut supports four collision shapes; clear or split it before adding another"
				)
				r.facts.collision = "solid"
				table.insert(r.facts.hit, {
					shape = "rect",
					offset = { x = (x + right) / 2 - r.x, y = (y + bottom) / 2 - r.y },
					size = { w = right - x, h = bottom - y },
				})
			elseif action == "none" then
				r.facts = r.facts or {}
				r.facts.collision, r.facts.hit = "none", nil
			elseif action == "name" then
				assert(#indices == 1, "Rename one cut at a time")
				r.name = value
			else
				error("Unknown cut gesture " .. action)
			end
		end
	end
	return result
end
function Recipe.animation(draft, member)
	local animation = U.copy(Recipe.config(draft, member).animation or {})
	animation.group, animation.ms, animation.loop =
		animation.group or "all", animation.ms or 100, animation.loop or "loop"
	animation.clips = animation.clips or {}
	for _, report in ipairs(draft.plan and draft.plan.report.animations[member] or {}) do
		if not animation.clips[report.key] then
			local clip = { name = report.name, loop = report.loop, order = {}, durations = {} }
			for _, frame in ipairs(report.frames) do
				table.insert(clip.order, frame.index)
				table.insert(clip.durations, frame.ms)
			end
			animation.clips[report.key] = clip
		end
	end
	return animation
end
function Recipe.moveFrame(clip, from, to)
	assert(U.integer(from, 1, #clip.order) and U.integer(to, 1, #clip.order), "Select a frame in the filmstrip")
	local result = U.copy(clip)
	table.insert(result.order, to, table.remove(result.order, from))
	if result.durations then
		table.insert(result.durations, to, table.remove(result.durations, from))
	end
	return result
end
return Recipe
