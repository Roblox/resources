-- The ordered list of what to draw for a map: each visible tile and placed copy, sorted by band
-- and depth. The editor and the runtime both draw from it.
local Tree = require(script.Parent.Tree)
local T = require(script.Parent.Transform)
local Library = require(script.Parent.Library)
local Alpha = require(script.Parent.Alpha)
local M = require(script.Parent.Model)
local Spatial = require(script.Parent.DrawSpatial)
local MapChanges = require(script.Parent.MapChanges)
local Draw = {}
local cache = setmetatable({}, { __mode = "k" })
local function less(a, b)
	if a.band ~= b.band then
		return a.band < b.band
	end
	if a.depth ~= b.depth then
		return a.depth < b.depth
	end
	if a.rank ~= b.rank then
		return a.rank < b.rank
	end
	if a.actorId and b.actorId then
		return (a.userId or tonumber(a.actorId) or 0) < (b.userId or tonumber(b.actorId) or 0)
	end
	return a.id < b.id
end
local function bounds(item, c)
	local art = item.art
	local trim = art.trim or { x = 0, y = 0 }
	local rect = art.rect or { w = art.size.w, h = art.size.h }
	local fit = art.fit or { x = 1, y = 1 }
	item.bounds = T.bounds(
		item.transform,
		c,
		{ x = art.pivot.x * fit.x, y = art.pivot.y * fit.y },
		{ x = trim.x * fit.x, y = trim.y * fit.y, w = rect.w * fit.x, h = rect.h * fit.y }
	)
end
Draw.bounds = bounds
function Draw.compile(library, doc, editor, onlyNodes)
	local index = Tree.index(doc)
	local c = doc.map.cellSize
	local view = doc.map.view
	local units, groups, items, nodes = {}, {}, {}, {}
	local function add(item, key)
		nodes[key] = nodes[key] or {}
		table.insert(nodes[key], item)
		item.nodeKey = key
		item.band = index.band[key] or 1
		item.rank = index.rank[key] or 1000000
		if item.band ~= 1 or doc.map.view == "side" then
			item.depth = 0
		end
		if doc.map.view == "side" and item.objectId then
			item.rank = 100000
		end
		local together = index.together[key]
		if together then
			local g = groups[together]
			if not g then
				g = { id = together, band = item.band, rank = index.rank[together], depth = -math.huge, items = {} }
				groups[together] = g
				table.insert(units, g)
			end
			local setting = doc.map.tree[together].together
			item.groupId = together
			g.depth = if setting.anchorV then setting.anchorV * c else math.max(g.depth, item.depth)
			table.insert(g.items, item)
		else
			table.insert(units, item)
		end
		table.insert(items, item)
	end
	for _, key in ipairs(index.order) do
		if onlyNodes and not onlyNodes[key] then
			continue
		end
		if index.visible[key] and index.shown[key] then
			local node = doc.map.tree[key]
			if node.kind == "layer" then
				local layer = doc.map.layers[node.id]
				for cellKey, ref in pairs(layer.tiles) do
					local a, b = cellKey:match("^(%d+):(%d+)$")
					local u, v = tonumber(a), tonumber(b)
					local tile = library.tiles[ref.definitionId]
					local r = M.tileRect(library, tile)
					local fit = { x = c / r.w, y = c / r.h }
					local item = {
						id = "tile:" .. node.id .. ":" .. string.format("%06d:%06d", v, u),
						cell = { u = u, v = v },
						layerId = node.id,
						clockKey = node.id .. ":" .. cellKey,
						depth = Library.tileSortY(library, ref, u, v, c),
						transform = {
							u = u,
							v = v,
							dy = -c / 2,
							rotation = ref.rotation,
							flipX = ref.flipX,
							flipY = ref.flipY,
						},
						opacity = layer.opacity or 1,
						parallax = if editor then 1 else layer.parallax or 1,
					}
					item.sample = function(now, activation, playback)
						local art = Library.tile(library, ref, now, activation, playback)
						art.fit = fit
						return art
					end
					item.animated = tile.clip ~= nil
					item.art = item.sample(0)
					bounds(item, c)
					item.cullBounds = item.bounds
					add(item, key)
				end
			elseif node.kind == "object" then
				local object = doc.tileObjects[node.id]
				local owner = Library.owner(library, object)
				local item = {
					id = "object:" .. node.id,
					objectId = node.id,
					clockKey = node.id,
					depth = Library.sortY(library, object, c),
					transform = object,
					opacity = 1,
					parallax = 1,
				}
				item.sample = function(now, activation, playback)
					return Library.art(library, object, view, now, activation, playback)
				end
				item.animated = owner.clip ~= nil or owner.clips ~= nil
				item.art = item.sample(0)
				bounds(item, c)
				local all = { item.bounds[1], item.bounds[2], item.bounds[3], item.bounds[4] }
				if item.animated then
					for id in pairs(Library.frameSlices(library, object)) do
						local sample = { art = Library.static(library, library.slices[id]), transform = object }
						bounds(sample, c)
						all[1] = math.min(all[1], sample.bounds[1])
						all[2] = math.min(all[2], sample.bounds[2])
						all[3] = math.max(all[3], sample.bounds[3])
						all[4] = math.max(all[4], sample.bounds[4])
					end
				end
				item.cullBounds = all
				add(item, key)
			elseif node.kind == "reference" and editor then
				local reference = doc.map.referenceImages[node.id]
				local object = { scale = reference.scale, rotation = reference.rotation }
				T.position(object, reference.x, reference.y, c)
				local item = {
					id = "reference:" .. node.id,
					depth = reference.y,
					art = Library.static(library, library.slices[reference.slice]),
					transform = object,
					opacity = reference.opacity or 1,
					parallax = 1,
				}
				bounds(item, c)
				item.cullBounds = item.bounds
				add(item, key)
			end
		end
	end
	table.sort(units, less)
	for _, group in pairs(groups) do
		table.sort(group.items, function(a, b)
			return if a.rank == b.rank then a.id < b.id else a.rank < b.rank
		end)
	end
	return {
		units = units,
		items = items,
		nodes = nodes,
		groups = groups,
		index = index,
		library = library,
		editor = editor,
	}
end
-- Carry known unchanged dependencies into a new immutable document without
-- changing the previous compiled view (including its spatial index).
function Draw.reuse(library, before, doc)
	local previous = cache[before]
	if not previous or previous.library ~= library or not table.isfrozen(doc) then
		return false
	end
	local ids = MapChanges.affected(before, doc)
	if not ids then
		return false
	end
	local keys, nextEntry = {}, { library = library }
	for id in pairs(ids) do
		keys["object/" .. id] = true
	end
	for _, which in ipairs({ "edit", "play" }) do
		local old = previous[which]
		if not old then
			continue
		end
		if not next(keys) then
			nextEntry[which] = old
			continue
		end
		local partial = Draw.compile(library, doc, which == "edit", keys)
		local scene = table.clone(old)
		scene.index, scene.nodes, scene.items = partial.index, table.clone(old.nodes), {}
		local groups, removed, added = {}, {}, {}
		for key in pairs(keys) do
			for _, item in ipairs(old.nodes[key] or {}) do
				if item.groupId then
					groups[item.groupId] = true
				else
					removed[item] = true
				end
			end
			scene.nodes[key] = partial.nodes[key]
		end
		for _, item in ipairs(old.items) do
			if not keys[item.nodeKey] then
				table.insert(scene.items, item)
			end
		end
		for _, item in ipairs(partial.items) do
			table.insert(scene.items, item)
			if item.groupId then
				groups[item.groupId] = true
			else
				table.insert(added, item)
			end
		end
		scene.groups = table.clone(old.groups)
		for id in pairs(groups) do
			local group = table.clone(old.groups[id] or partial.groups[id])
			group.items = {}
			if old.groups[id] then
				removed[old.groups[id]] = true
				for _, item in ipairs(old.groups[id].items) do
					if not keys[item.nodeKey] then
						table.insert(group.items, item)
					end
				end
			end
			for _, item in ipairs(if partial.groups[id] then partial.groups[id].items else {}) do
				table.insert(group.items, item)
			end
			local setting = doc.map.tree[id].together
			group.depth = if setting.anchorV then setting.anchorV * doc.map.cellSize else -math.huge
			if not setting.anchorV then
				for _, item in ipairs(group.items) do
					group.depth = math.max(group.depth, item.depth)
				end
			end
			table.sort(group.items, function(a, b)
				return if a.rank == b.rank then a.id < b.id else a.rank < b.rank
			end)
			scene.groups[id] = if #group.items > 0 then group else nil
			if #group.items > 0 then
				table.insert(added, group)
			end
		end
		scene.units = {}
		for _, unit in ipairs(old.units) do
			if not removed[unit] then
				table.insert(scene.units, unit)
			end
		end
		for _, unit in ipairs(added) do
			local lo, hi = 1, #scene.units + 1
			while lo < hi do
				local mid = math.floor((lo + hi) / 2)
				if less(scene.units[mid], unit) then
					lo = mid + 1
				else
					hi = mid
				end
			end
			table.insert(scene.units, lo, unit)
		end
		scene.spatial = if old.spatial then old.spatial:fork(removed, added) else nil
		nextEntry[which] = scene
	end
	cache[doc] = nextEntry
	return true
end
-- Only the editor's captured Move preview is mutable.
function Draw.refreshMoved(library, doc, keys)
	local entry = cache[doc]
	local scene = entry and entry.library == library and entry.edit
	if not scene then
		return
	end
	local c, groups, changed = doc.map.cellSize, {}, {}
	for _, key in ipairs(keys) do
		for _, item in ipairs(scene.nodes[key] or {}) do
			local x, y = T.anchor(item.transform, c)
			if item.objectId then
				item.transform = doc.tileObjects[item.objectId]
				item.depth = Library.sortY(library, item.transform, c)
			elseif doc.map.tree[key].kind == "reference" then
				local ref = doc.map.referenceImages[doc.map.tree[key].id]
				item.transform = { scale = ref.scale, rotation = ref.rotation }
				T.position(item.transform, ref.x, ref.y, c)
				item.depth = ref.y
			else
				continue
			end
			local nx, ny = T.anchor(item.transform, c)
			local b = item.cullBounds
			item.cullBounds = { b[1] + nx - x, b[2] + ny - y, b[3] + nx - x, b[4] + ny - y }
			bounds(item, c)
			if item.band ~= 1 or doc.map.view == "side" then
				item.depth = 0
			end
			if item.groupId then
				groups[scene.groups[item.groupId]] = true
			else
				changed[item] = true
			end
		end
	end
	for group in pairs(groups) do
		changed[group] = true
		local setting = doc.map.tree[group.id].together
		group.depth = if setting.anchorV then setting.anchorV * c else -math.huge
		if not setting.anchorV then
			for _, item in ipairs(group.items) do
				group.depth = math.max(group.depth, item.depth)
			end
		end
	end
	table.sort(scene.units, less)
	if scene.spatial then
		for unit in pairs(changed) do
			scene.spatial:replace(unit)
		end
	end
end
local function actorItem(library, doc, actor, now)
	local c = doc.map.cellSize
	local object = {}
	T.position(object, actor.x * c, actor.y * c, c)
	local art
	if library.player then
		local player = library.player
		local clip = player.clips[doc.map.view][actor.motion or "idle"]
		object.facing = actor.facing or (if doc.map.view == "top" then "down" else "right")
		object.state = "actor"
		object.states = { actor = { art = { kind = "character", sprite = player.sprite, clip = clip } } }
		art = Library.art(library, object, doc.map.view, now, actor.activatedAt)
	else
		art = { kind = "marker", size = { w = c * 0.65, h = c * 0.85 }, pivot = { x = c * 0.325, y = c * 0.85 } }
	end
	local item = {
		id = "actor:" .. actor.id,
		actorId = actor.id,
		userId = actor.userId or tonumber(actor.id),
		localActor = actor.localActor,
		band = 1,
		depth = if doc.map.view == "top" then actor.y * c else 0,
		rank = if actor.localActor then 3000001 else 2000000,
		art = art,
		transform = object,
		opacity = 1,
		parallax = 1,
	}
	bounds(item, c)
	return item
end
function Draw.build(library, doc, now, options)
	options = options or {}
	local editor = options.editor == true
	local entry = cache[doc]
	if not entry or entry.library ~= library then
		entry = { library = library }
		cache[doc] = entry
	end
	local which = if editor then "edit" else "play"
	local scene = entry[which]
	if not scene then
		scene = Draw.compile(library, doc, editor)
		entry[which] = scene
	end
	local actors = {}
	for _, actor in pairs(options.actors or {}) do
		table.insert(actors, actorItem(library, doc, actor, now))
	end
	table.sort(actors, less)
	local result = {}
	local c = doc.map.cellSize
	local camera, viewport = options.camera, options.viewport
	local units = scene.units
	if camera and viewport then
		scene.spatial = scene.spatial or Spatial.new(scene.units, c)
		local candidates = scene.spatial:query(camera, viewport)
		-- A mostly visible map already has a sorted static list. Do not sort it again
		-- every frame just to discard a handful of offscreen units.
		if candidates and #candidates * 2 < #scene.units then
			table.sort(candidates, less)
			units = candidates
		end
	end
	if options.stats then
		options.stats.unitsVisited, options.stats.unitsTotal = #units, #scene.units
	end
	local function append(item)
		local b = item.cullBounds or item.bounds
		if viewport and camera then
			local x, y = camera.x * item.parallax, camera.y * item.parallax
			if b[3] < x or b[4] < y or b[1] > x + viewport.x or b[2] > y + viewport.y then
				return
			end
		end
		if item.animated then
			item.art = item.sample(
				now,
				options.activations and options.activations[item.clockKey],
				options.playbacks and options.playbacks[item.clockKey]
			)
			bounds(item, c)
		end
		if item.art.kind == "empty" then
			return
		end
		item.z = #result + 1
		table.insert(result, item)
	end
	local ai = 1
	for _, unit in ipairs(units) do
		while actors[ai] and less(actors[ai], unit) do
			append(actors[ai])
			ai += 1
		end
		if unit.items then
			for _, item in ipairs(unit.items) do
				append(item)
			end
		else
			append(unit)
		end
	end
	while actors[ai] do
		append(actors[ai])
		ai += 1
	end
	return result
end
function Draw.pick(items, library, cell, x, y, accept)
	for i = #items, 1, -1 do
		local item = items[i]
		local box = item.bounds
		if
			not item.actorId
			and (not accept or accept(item))
			and x >= box[1]
			and x <= box[3]
			and y >= box[2]
			and y <= box[4]
		then
			local art = item.art
			local fit = art.fit or { x = 1, y = 1 }
			local px, py =
				T.localPoint(item.transform, cell, { x = art.pivot.x * fit.x, y = art.pivot.y * fit.y }, x, y)
			px /= fit.x
			py /= fit.y
			local occupied = if art.alpha then Alpha.at(library, art.alpha, art.size, px, py) else nil
			if occupied ~= false then
				return item
			end
		end
	end
	return nil
end
function Draw.occluded(items, library, cell)
	for index, actor in ipairs(items) do
		if actor.localActor then
			local b = actor.bounds
			local covered = 0
			for _, position in ipairs({ { 0.5, 0.25 }, { 0.25, 0.5 }, { 0.75, 0.5 }, { 0.5, 0.6 }, { 0.5, 0.85 } }) do
				local x, y = b[1] + (b[3] - b[1]) * position[1], b[2] + (b[4] - b[2]) * position[2]
				for i = #items, index + 1, -1 do
					local item = items[i]
					local r = item.bounds
					if
						not item.actorId
						and item.opacity >= 0.5
						and x >= r[1]
						and x < r[3]
						and y >= r[2]
						and y < r[4]
					then
						local fit = item.art.fit or { x = 1, y = 1 }
						local px, py = T.localPoint(
							item.transform,
							cell,
							{ x = item.art.pivot.x * fit.x, y = item.art.pivot.y * fit.y },
							x,
							y
						)
						if
							item.art.alpha and Alpha.at(library, item.art.alpha, item.art.size, px / fit.x, py / fit.y)
						then
							covered += 1
							break
						end
					end
				end
			end
			if covered >= 3 then
				local x, y = T.anchor(actor.transform, cell)
				return { x = x, y = y }
			end
		end
	end
	return nil
end
return Draw
