-- Reads the Library: resolves a tile, slice, clip or character to the image and crop to draw, its
-- pivot, its sort position and its collision.
local U = require(script.Parent.Util)
local M = require(script.Parent.Model)
local T = require(script.Parent.Transform)
local Alpha = require(script.Parent.Alpha)
local Playback = require(script.Parent.Playback)
local Library = {}

function Library.pivot(slice)
	return slice.pivot or { x = slice.pixels.size.w / 2, y = slice.pixels.size.h }
end
function Library.owner(library, object, stateName)
	local state = object.states[stateName or object.state]
	local art = state.art
	if art.kind == "slice" then
		local s = assert(library.slices[art.slice], "Missing slice")
		return s, Library.pivot(s), s.pixels.size, state
	end
	local c = assert(library.characters[art.sprite], "Missing character")
	return c, c.pivot, c.size, state
end
function Library.duration(frames, loop)
	local ms = 0
	for _, frame in ipairs(frames) do
		ms += frame.ms
	end
	if loop == "pingpong" then
		for i = 2, #frames - 1 do
			ms += frames[i].ms
		end
	end
	return ms
end
function Library.sample(frames, loop, seconds)
	local ms = math.max(0, seconds * 1000)
	local duration = Library.duration(frames, loop)
	if loop == "once" then
		ms = math.min(ms, duration - 1e-6)
	else
		ms = ms % duration
	end
	for i, frame in ipairs(frames) do
		if ms < frame.ms then
			return frame, i
		end
		ms -= frame.ms
	end
	if loop == "pingpong" then
		for i = #frames - 1, 2, -1 do
			if ms < frames[i].ms then
				return frames[i], i
			end
			ms -= frames[i].ms
		end
	end
	return frames[#frames], #frames
end
function Library.static(library, slice)
	if slice.removed then
		return { kind = "missing", size = slice.pixels.size, pivot = Library.pivot(slice) }
	end
	local p = slice.pixels
	if p.kind == "empty" then
		return { kind = "empty", size = p.size, pivot = Library.pivot(slice) }
	end
	local page = library.pages[p.page]
	local image, x, y = M.crop(page, p.rect)
	return {
		kind = if image then "crop" else "missing",
		image = image,
		rect = { x = x or 0, y = y or 0, w = p.rect.w, h = p.rect.h },
		size = p.size,
		trim = p.trim,
		pivot = Library.pivot(slice),
		alpha = slice.alpha,
	}
end
local function clock(loop, now, active, playback, mode)
	if playback and playback.position then
		return if playback.at then Playback.position(playback, now) else playback.position, "once"
	end
	if mode == "near" or mode == "hold" then
		return 0, "once"
	end
	return if loop == "once" then math.max(0, now - (active or 0)) else now, loop
end
function Library.art(library, object, view, now, activation, playback)
	local state = object.states[object.state]
	local a = state.art
	if a.kind == "slice" then
		local slice = library.slices[a.slice]
		if slice.removed or not slice.clip then
			return Library.static(library, slice)
		end
		if slice.clip.removed then
			return { kind = "missing", size = slice.pixels.size, pivot = Library.pivot(slice) }
		end
		local seconds, loop = clock(slice.clip.loop, now, activation, playback, slice.playback)
		local frame = Library.sample(slice.clip.frames, loop, seconds)
		return Library.static(library, library.slices[frame.slice])
	end
	local sprite = library.characters[a.sprite]
	local c = sprite.clips[a.clip]
	if sprite.removed or c.removed then
		return { kind = "missing", size = sprite.size, pivot = sprite.pivot }
	end
	local seconds, loop = clock(c.loop, now, activation, playback)
	local frame = Library.sample(c.facings[object.facing or (if view == "top" then "down" else "right")], loop, seconds)
	return Library.static(library, library.slices[frame.slice])
end
function Library.tile(library, ref, now, activation, playback)
	local owner = library.tiles[ref.definitionId]
	local tile = owner
	if owner.clip and not owner.clip.removed and not owner.removed then
		local seconds, loop = clock(owner.clip.loop, now, activation, playback, owner.playback)
		local frame = Library.sample(owner.clip.frames, loop, seconds)
		tile = library.tiles[frame.tile]
	end
	local rect = M.tileRect(library, tile)
	local image, x, y = M.crop(library.pages[tile.page], rect)
	local missing = tile.removed or owner.removed or (owner.clip and owner.clip.removed)
	return {
		kind = if image and not missing then "crop" else "missing",
		image = image,
		rect = { x = x or 0, y = y or 0, w = rect.w, h = rect.h },
		size = { w = rect.w, h = rect.h },
		trim = { x = 0, y = 0 },
		pivot = { x = rect.w / 2, y = rect.h / 2 },
		alpha = tile.alpha,
	}
end
function Library.sortY(library, object, cellSize)
	local owner, pivot = Library.owner(library, object)
	local origin = owner.sortOrigin or pivot
	local _, y = T.point(object, cellSize, pivot, origin.x, origin.y)
	return y + (object.zOffset or 0)
end
function Library.tileSortOrigin(library, tile)
	local r = M.tileRect(library, tile)
	return tile.sortOrigin or { x = r.w / 2, y = r.h }
end
function Library.tileSortY(library, ref, u, v, c)
	local tile = library.tiles[ref.definitionId]
	local r = M.tileRect(library, tile)
	local origin = Library.tileSortOrigin(library, tile)
	local placement = { u = u, v = v, dy = -c / 2, rotation = ref.rotation, flipX = ref.flipX, flipY = ref.flipY }
	local _, y = T.point(placement, c, { x = c / 2, y = c / 2 }, origin.x * c / r.w, origin.y * c / r.h)
	return y
end
function Library.frameSlices(library, object)
	local owner, _, _, state = Library.owner(library, object)
	local result = {}
	if state.art.kind == "slice" then
		if owner.clip then
			for _, f in ipairs(owner.clip.frames) do
				result[f.slice] = true
			end
		else
			result[state.art.slice] = true
		end
	else
		for _, frames in pairs(owner.clips[state.art.clip].facings) do
			for _, f in ipairs(frames) do
				result[f.slice] = true
			end
		end
	end
	return result
end
function Library.base(library, owner, size)
	if owner.pixels and owner.pixels.kind == "empty" then
		return nil, false
	end
	if not owner.alpha then
		return { { shape = "rect", offset = { x = size.w / 2, y = size.h / 2 }, size = { w = size.w, h = size.h } } },
			true
	end
	if not owner.alpha.any then
		return nil, false
	end
	local bottom = -1
	for y = size.h - 1, 0, -1 do
		for x = 0, size.w - 1 do
			if Alpha.at(library, owner.alpha, size, x, y) then
				bottom = y
				break
			end
		end
		if bottom >= 0 then
			break
		end
	end
	local rects = Alpha.rectangles(size.w, 3, function(x, y)
		local yy = bottom - 2 + y
		return yy >= 0 and Alpha.at(library, owner.alpha, size, x, yy) == true
	end)
	assert(
		#rects <= 4,
		"Collision base needs review: more than four primitives; edit, split or explicitly approximate it"
	)
	local shapes = {}
	for _, r in ipairs(rects) do
		table.insert(shapes, {
			shape = "rect",
			offset = { x = r.x + r.w / 2, y = bottom - 2 + r.y + r.h / 2 },
			size = { w = r.w, h = r.h },
		})
	end
	return if #shapes > 0 then shapes else nil, false
end
function Library.collision(library, object, view)
	local owner, pivot, size, state = Library.owner(library, object)
	local kind = owner.collision
		or (
			if state.art.kind == "character"
					or (owner.kind or "prop") == "prop"
					or owner.kind == "wall"
				then "solid"
				else "none"
		)
	local enabled = kind ~= "none"
	local geometry = owner.hit
	local origin = pivot
	local review = false
	local explicitOn = false
	local function resolve(choice)
		if not choice or choice.mode == "inherit" then
			return
		end
		if choice.mode == "off" then
			enabled = false
			return
		end
		enabled = true
		explicitOn = true
		if choice.kind then
			kind = choice.kind
		elseif kind == "none" then
			kind = "solid"
		end
		if choice.shapes then
			geometry = choice.shapes
			origin = { x = 0, y = 0 }
			review = false
		end
	end
	resolve(state.collision)
	resolve(object.collision)
	local explicitShapes = geometry ~= nil
	if enabled and kind == "solid" and not geometry and view == "top" then
		geometry, review = Library.base(library, owner, size)
		if explicitOn and not geometry then
			assert(not (owner.pixels and owner.pixels.kind == "empty"), "Empty art needs explicit collision shapes")
			geometry =
				{ { shape = "rect", offset = { x = size.w / 2, y = size.h / 2 }, size = { w = size.w, h = size.h } } }
			origin = pivot
			review = true
		end
	end
	return {
		enabled = enabled,
		kind = kind,
		shapes = geometry,
		pivot = origin,
		ownerPivot = pivot,
		size = size,
		needsReview = review,
		explicitShapes = explicitShapes,
	}
end

function Library.deck(owner, object)
	local value = object and object.properties and object.properties.deck
	if value ~= nil then
		return value == true
	end
	return owner.properties ~= nil and owner.properties.deck == true
end

function Library.tileCollisionKind(tile, ref)
	return ref and ref.collision
		or tile.collision
		or (if tile.kind == "wall" or tile.kind == "prop" then "solid" else "none")
end

function Library.definitions(library, roots, includeAlpha)
	local out = {
		pages = {},
		tiles = {},
		slices = {},
		characters = {},
		sources = {},
		terrainSets = {},
		alpha = {},
		imports = {},
		overrides = {},
	}
	local seen = {}
	local visit
	visit = function(kind, id)
		local token = kind .. "/" .. id
		if seen[token] then
			return
		end
		seen[token] = true
		local value = assert(library[kind][id], "Missing dependency " .. token)
		out[kind][id] = U.copy(value)
		if kind == "tiles" then
			visit("pages", value.page)
			if value.clip then
				for _, f in ipairs(value.clip.frames) do
					visit("tiles", f.tile)
				end
			end
		elseif kind == "slices" then
			if value.pixels.kind == "crop" then
				visit("pages", value.pixels.page)
			end
			if value.clip then
				for _, f in ipairs(value.clip.frames) do
					visit("slices", f.slice)
				end
			end
		elseif kind == "characters" then
			for _, c in pairs(value.clips) do
				for _, frames in pairs(c.facings) do
					for _, f in ipairs(frames) do
						visit("slices", f.slice)
					end
				end
			end
		elseif kind == "terrainSets" then
			for _, tile in pairs(value.variants) do
				visit("tiles", tile)
			end
		elseif kind == "sources" then
			for _, ref in pairs(value.cells) do
				visit("tiles", ref.definitionId)
				if ref.terrainId then
					visit("terrainSets", ref.terrainId)
				end
			end
		end
		if value.alpha then
			if includeAlpha then
				out.alpha[value.alpha.fingerprint] = U.copy(library.alpha[value.alpha.fingerprint])
			else
				out[kind][id].alpha = nil
			end
		end
	end
	for _, root in ipairs(roots) do
		visit(root.store, root.id)
	end
	return out
end
function Library.closure(project, mapId, includeAlpha, includeReferences)
	local doc = assert(project.maps[mapId], "Missing map")
	local roots = {}
	local function visit(store, id)
		table.insert(roots, { store = store, id = id })
	end
	for _, layer in pairs(doc.map.layers) do
		for _, ref in pairs(layer.tiles) do
			visit("tiles", ref.definitionId)
			if ref.terrainId then
				visit("terrainSets", ref.terrainId)
			end
		end
	end
	for _, o in pairs(doc.tileObjects) do
		for _, state in pairs(o.states) do
			if state.art.kind == "slice" then
				visit("slices", state.art.slice)
			else
				visit("characters", state.art.sprite)
			end
		end
	end
	if project.library.player then
		visit("characters", project.library.player.sprite)
	end
	if includeReferences then
		for _, reference in pairs(doc.map.referenceImages) do
			visit("slices", reference.slice)
		end
	end
	local out = Library.definitions(project.library, roots, includeAlpha or doc.map.view == "side")
	if project.library.player then
		out.player = U.copy(project.library.player)
	end
	return out
end

return Library
