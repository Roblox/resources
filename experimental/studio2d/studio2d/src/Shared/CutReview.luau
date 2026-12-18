-- The working state of Edit cuts, where a person changes a page's cuts in Studio with no source
-- file. It works on a copy of the Library's geometry. It is not a reader of source files, and it
-- does not keep a second record of what a source file held.
local U = require(script.Parent.Util)
local M = require(script.Parent.Model)
local Facts = require(script.Parent.Facts)
local Alpha = require(script.Parent.Alpha)
local Review = {}

function Review.uses(project)
	local uses = {}
	local function add(id)
		if id then
			uses[id] = (uses[id] or 0) + 1
		end
	end
	for _, doc in pairs(project.maps) do
		for _, object in pairs(doc.tileObjects) do
			for _, state in pairs(object.states) do
				if state.art.kind == "slice" then
					add(state.art.slice)
				end
			end
		end
		for _, ref in pairs(doc.map.referenceImages or {}) do
			add(ref.slice)
		end
	end
	for _, slice in pairs(project.library.slices) do
		for _, frame in ipairs(slice.clip and slice.clip.frames or {}) do
			add(frame.slice)
		end
	end
	for _, character in pairs(project.library.characters) do
		for _, clip in pairs(character.clips) do
			for _, frames in pairs(clip.facings) do
				for _, frame in ipairs(frames) do
					add(frame.slice)
				end
			end
		end
	end
	return uses
end

local function sourceOwned(library, id)
	for _, source in pairs(library.imports) do
		for _, key in pairs(source.names) do
			local p = Facts.parse(key)
			if p[1] == "slice" and p[2] == id then
				return true
			end
		end
	end
	return false
end
local function pin(library, id, field)
	if sourceOwned(library, id) then
		if field == "alpha" then
			local key, known = Facts.key("slice", id, { field }), false
			for _, source in pairs(library.imports) do
				if source.base[key] then
					known = true
					break
				end
			end
			if not known then
				library.slices[id].alpha = nil
				return
			end
		end
		library.overrides[Facts.key("slice", id, { field })] = true
	end
end

function Review.list(library, pageId)
	local cuts = {}
	for id, tile in pairs(library.tiles) do
		if tile.page == pageId and not tile.removed then
			local r = U.copy(M.tileRect(library, tile))
			r.id, r.name, r.role = id, tile.name or id, "tiles"
			table.insert(cuts, r)
		end
	end
	for id, slice in pairs(library.slices) do
		local p = slice.pixels
		if not slice.removed and p.kind == "crop" and p.page == pageId then
			local r = U.copy(p.rect)
			r.id, r.name, r.role = id, slice.name, "objects"
			r.pivot = {
				x = (slice.pivot and slice.pivot.x or p.size.w / 2) - p.trim.x,
				y = (slice.pivot and slice.pivot.y or p.size.h) - p.trim.y,
			}
			r.facts = { collision = slice.collision, hit = U.copy(slice.hit) }
			for _, shape in ipairs(r.facts.hit or {}) do
				shape.offset.x -= p.trim.x
				shape.offset.y -= p.trim.y
			end
			table.insert(cuts, r)
		end
	end
	table.sort(cuts, function(a, b)
		return if a.y ~= b.y then a.y < b.y elseif a.x ~= b.x then a.x < b.x else a.id < b.id
	end)
	return cuts
end
function Review.new(project, pageId)
	assert(project.library.pages[pageId], "Page is missing")
	return {
		pageId = pageId,
		library = U.copy(project.library),
		evidence = project.library,
		uses = Review.uses(project),
		cuts = Review.list(project.library, pageId),
		preserved = 0,
	}
end

-- Accepted occupancy can prove a subcrop, but all occupied does not prove all opaque.
function Review.alpha(library, pageId, rect)
	local samples, unknownOpacity, empty = {}, false, false
	if rect.w * rect.h > 4194304 then
		return nil
	end
	local sources = {}
	for _, s in pairs(library.slices) do
		local p = s.pixels
		if
			s.alpha
			and not s.removed
			and p.kind == "crop"
			and p.page == pageId
			and p.rect.x < rect.x + rect.w
			and rect.x < p.rect.x + p.rect.w
			and p.rect.y < rect.y + rect.h
			and rect.y < p.rect.y + p.rect.h
		then
			table.insert(sources, s)
		end
	end
	-- Bound synchronous evidence work and refuse contradictory overlapping evidence.
	-- Source iteration order must never decide whether a pixel exists.
	if #sources == 0 or rect.w * rect.h * #sources > 4194304 then
		return nil
	end
	for y = 0, rect.h - 1 do
		for x = 0, rect.w - 1 do
			local value, opaque = nil, true
			for _, s in ipairs(sources) do
				local p, ax, ay = s.pixels, x + rect.x, y + rect.y
				if ax >= p.rect.x and ay >= p.rect.y and ax < p.rect.x + p.rect.w and ay < p.rect.y + p.rect.h then
					local sample =
						Alpha.at(library, s.alpha, p.size, ax - p.rect.x + p.trim.x, ay - p.rect.y + p.trim.y)
					if value ~= nil and sample ~= value then
						return nil
					end
					value = sample
					opaque = opaque and s.alpha.full
				end
			end
			if value == nil then
				return nil
			end
			empty = empty or not value
			unknownOpacity = unknownOpacity or value and not opaque
			samples[y * rect.w + x + 1] = if value then 255 else 0
		end
	end
	if unknownOpacity and not empty then
		return nil
	end
	return Alpha.build({ w = rect.w, h = rect.h }, function(x, y)
		return samples[y * rect.w + x + 1]
	end)
end

local function geometry(state, id, rect, fresh)
	local s, page = state.library.slices[id], state.library.pages[state.pageId]
	for _, k in ipairs({ "x", "y", "w", "h" }) do
		assert(U.integer(rect[k], if k == "w" or k == "h" then 1 else 0, 8192), "Use whole pixel rectangles")
	end
	assert(rect.x + rect.w <= page.width and rect.y + rect.h <= page.height, "Cut leaves the page")
	local old = s.pixels
	local pivot = s.pivot or { x = old.size.w / 2, y = old.size.h }
	if not fresh then
		local dx, dy = old.rect.x - old.trim.x - rect.x, old.rect.y - old.trim.y - rect.y
		s.pivot = { x = pivot.x + dx, y = pivot.y + dy }
		if s.sortOrigin then
			s.sortOrigin = { x = s.sortOrigin.x + dx, y = s.sortOrigin.y + dy }
		end
		for _, shape in ipairs(s.hit or {}) do
			shape.offset.x += dx
			shape.offset.y += dy
		end
		assert(not s.center, "This slice has 9-slice metadata; draw a new cut instead of resizing it")
	end
	s.pixels = {
		kind = "crop",
		page = state.pageId,
		rect = U.copy(rect),
		size = { w = rect.w, h = rect.h },
		trim = { x = 0, y = 0 },
	}
	local descriptor, blocks = Review.alpha(state.evidence, state.pageId, rect)
	s.alpha = descriptor
	if blocks then
		state.library.alpha[descriptor.fingerprint] = blocks
	end
	for _, field in ipairs({ "pixels", "pivot", "sortOrigin", "hit", "alpha" }) do
		pin(state.library, id, field)
	end
end

function Review.edit(before, selected, action, value, allocate)
	local state = U.copy(before)
	state.evidence = before.evidence
	for id, count in pairs(Review.uses({ maps = {}, library = state.library })) do
		state.uses[id] = math.max(state.uses[id] or 0, count)
	end
	local ids = {}
	for index in pairs(selected) do
		assert(before.cuts[index], "Cut selection changed")
		assert(
			before.cuts[index].role ~= "tiles",
			"Tile identities keep their grid. Draw an independent object cut, or reimport the source to review a grid change."
		)
		table.insert(ids, before.cuts[index].id)
	end
	table.sort(ids)
	local function add(rect, name)
		local id = allocate("slc-")
		assert(U.id(id) and not state.library.slices[id], "New cut ID is already used")
		state.library.slices[id] = {
			name = name or "Cut",
			collision = "none",
			pixels = {
				kind = "crop",
				page = state.pageId,
				rect = U.copy(rect),
				size = { w = rect.w, h = rect.h },
				trim = { x = 0, y = 0 },
			},
		}
		geometry(state, id, rect, true)
	end
	local function retire(id)
		if state.uses[id] then
			state.preserved += 1
			return
		end
		state.library.slices[id].removed = true
		pin(state.library, id, "removed")
	end
	if action == "draw" then
		add(value)
	elseif action == "merge" then
		assert(#ids >= 2, "Select two or more cuts")
		local x, y, right, bottom = math.huge, math.huge, 0, 0
		for _, id in ipairs(ids) do
			local r = state.library.slices[id].pixels.rect
			x, y, right, bottom =
				math.min(x, r.x), math.min(y, r.y), math.max(right, r.x + r.w), math.max(bottom, r.y + r.h)
			retire(id)
		end
		add({ x = x, y = y, w = right - x, h = bottom - y }, "Merged cut")
	else
		assert(#ids > 0, "Select a cut first")
		for _, id in ipairs(ids) do
			local s = state.library.slices[id]
			local r = U.copy(s.pixels.rect)
			if action == "split-x" or action == "split-y" then
				assert(#ids == 1, "Split one selected cut")
				local axis, length = if action == "split-x" then "x" else "y", if action == "split-x" then "w" else "h"
				assert(U.integer(value, r[axis] + 1, r[axis] + r[length] - 1), "Place the divider inside the cut")
				local other = U.copy(r)
				r[length], other[axis], other[length] = value - r[axis], value, other[axis] + other[length] - value
				retire(id)
				add(r, s.name .. " 1")
				add(other, s.name .. " 2")
			elseif action == "resize" then
				assert(#ids == 1, "Resize one selected cut")
				geometry(state, id, value, false)
			elseif action == "delete" then
				assert(not state.uses[id], "This cut is in use; replace its uses before removing it")
				retire(id)
			elseif action == "name" then
				assert(#ids == 1 and type(value) == "string" and #value > 0, "Name one selected cut")
				s.name = value
				pin(state.library, id, "name")
			elseif action == "pivot" then
				s.pivot = { x = value.x - r.x + s.pixels.trim.x, y = value.y - r.y + s.pixels.trim.y }
				pin(state.library, id, "pivot")
			elseif action == "none" then
				s.collision, s.hit = "none", nil
				pin(state.library, id, "collision")
				pin(state.library, id, "hit")
			elseif action == "collision" then
				s.hit = s.hit or {}
				assert(#s.hit < 4, "A cut supports four collision shapes")
				local x, y = math.max(value.x, r.x), math.max(value.y, r.y)
				local right, bottom = math.min(value.x + value.w, r.x + r.w), math.min(value.y + value.h, r.y + r.h)
				assert(right > x and bottom > y, "Draw collision inside the cut")
				table.insert(s.hit, {
					shape = "rect",
					offset = {
						x = (x + right) / 2 - r.x + s.pixels.trim.x,
						y = (y + bottom) / 2 - r.y + s.pixels.trim.y,
					},
					size = { w = right - x, h = bottom - y },
				})
				s.collision = "solid"
				pin(state.library, id, "collision")
				pin(state.library, id, "hit")
			elseif action == "clip" then
				assert(#ids == 1 and s.clip, "Select an existing animation")
				s.clip = U.copy(value)
				pin(state.library, id, "clip")
			else
				error("Unknown cut action: " .. tostring(action))
			end
		end
	end
	-- Whole-Library validation also enforces part containment and clip references.
	local project = M.project()
	project.library = state.library
	M.validate(project)
	state.cuts = Review.list(state.library, state.pageId)
	return state
end
return Review
