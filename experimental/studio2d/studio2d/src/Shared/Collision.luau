--# selene: allow(shadowing)
-- Works out what blocks movement on a map: tiles, placed copies and their states, and the map's
-- own colliders, for the top-down view and for the side view.
local T = require(script.Parent.Transform)
local Tree = require(script.Parent.Tree)
local Library = require(script.Parent.Library)
local Alpha = require(script.Parent.Alpha)
local M = require(script.Parent.Model)
local Shapes = require(script.Parent.Shapes)
local Field = require(script.Parent.CollisionField)
local U = require(script.Parent.Util)
local MapChanges = require(script.Parent.MapChanges)
local Collision = {}
function Collision.exitOpen(doc, exit)
	if exit.enabled == false or exit.mode ~= "walk" then
		return false
	end
	if exit.requires then
		local o = doc.tileObjects[exit.requires.objectId]
		if not o or o.state ~= exit.requires.state then
			return false
		end
	end
	if exit.objectId then
		local index = Tree.index(doc)
		if not index.shown["object/" .. exit.objectId] then
			return false
		end
	end
	return true
end

local function tileShapes(library, ref, u, v, c)
	local tile = library.tiles[ref.definitionId]
	local r = M.tileRect(library, tile)
	local transform =
		{ u = u, v = v, dy = -c / 2, rotation = ref.rotation, flipX = ref.flipX, flipY = ref.flipY, scale = 1 }
	-- Tile artwork is fitted to the map cell. Collision follows that same fit.
	local result = {}
	local sx, sy = c / r.w, c / r.h
	for _, s in ipairs(tile.shapes or { { x = 0, y = 0, w = r.w, h = r.h } }) do
		local shape = {
			shape = "rect",
			offset = { x = (s.x + s.w / 2) * sx, y = (s.y + s.h / 2) * sy },
			size = {
				w = s.w * sx,
				h = s.h * sy,
			},
		}
		table.insert(result, T.shape(shape, transform, c, { x = c / 2, y = c / 2 }))
	end
	return result
end

-- Disposable placement contributions. Previews and the live field share these
-- resolvers; neither infers collision from the presence of an override alone.
function Collision.tile(library, ref, view, u, v, c)
	local tile = library.tiles[ref.definitionId]
	local kind = Library.tileCollisionKind(tile, ref)
	local deck = view == "top" and Library.deck(tile)
	if view == "side" then
		return {
			kind = kind,
			deck = false,
			shapes = if kind == "none"
				then {}
				else { { shape = "rect", x = (u + 0.5) * c, y = (v + 0.5) * c, w = c, h = c, rotation = 0 } },
		}
	end
	kind = if deck then "open" elseif kind == "solid" then "solid" else "none"
	return { kind = kind, deck = deck, shapes = if kind == "none" then {} else tileShapes(library, ref, u, v, c) }
end

function Collision.top(project, doc)
	assert(doc.map.view == "top", "Top collision requires a top-down map")
	local library, m, c = project.library, doc.map, doc.map.cellSize
	local index = Tree.index(doc)
	local shapes = {}
	local reviews = {}
	local counts = {}
	local function add(shape, kind, id, owner)
		shape.kind = kind
		shape.id = id
		counts[owner] = (counts[owner] or 0) + 1
		shapes[owner .. "/" .. counts[owner]] = shape
	end
	for id, col in pairs(m.collision) do
		if col.enabled ~= false and index.shown["collider/" .. id] then
			local s = col.geometry
			add(
				if s.shape == "circle"
					then { shape = "circle", x = s.offset.x, y = s.offset.y, r = s.radius }
					else {
						shape = "rect",
						x = s.offset.x,
						y = s.offset.y,
						w = s.size.w,
						h = s.size.h,
						rotation = s.rotation,
					},
				col.kind,
				id,
				"collider/" .. id
			)
		end
	end
	for id, object in pairs(doc.tileObjects) do
		if index.shown["object/" .. id] then
			local hit = Collision.object(library, object, "top", c, m.width, m.length)
			if hit.needsReview then
				table.insert(reviews, id)
			end
			for _, s in ipairs(hit.shapes) do
				add(s, hit.kind, id, "object/" .. id)
			end
		end
	end
	for id, layer in pairs(m.layers) do
		-- Eye is presentation only; hidden instance ancestors suppress attached art.
		if index.shown["layer/" .. id] then
			for key, ref in pairs(layer.tiles) do
				local u, v = U.cell(key)
				local hit = Collision.tile(library, ref, "top", u, v, c)
				for _, s in ipairs(hit.shapes) do
					add(s, hit.kind, id .. ":" .. key, "cell/" .. id .. "/" .. key)
				end
			end
		end
	end
	for id, exit in pairs(m.exits) do
		if Collision.exitOpen(doc, exit) then
			add({
				shape = "rect",
				x = (exit.u + exit.w / 2) * c,
				y = (exit.v + exit.h / 2) * c,
				w = exit.w * c,
				h = exit.h * c,
			}, "open", id, "exit/" .. id)
		end
	end
	local field = Field.new(shapes, m.width * c, m.length * c, c)
	field.library = library
	return field, reviews
end

local function overlapCell(s, l, t, r, b)
	if s.shape == "circle" then
		local x = math.clamp(s.x, l, r)
		local y = math.clamp(s.y, t, b)
		return (x - s.x) ^ 2 + (y - s.y) ^ 2 < s.r ^ 2 - 1e-9
	end
	local rad = math.rad(s.rotation or 0)
	local ca, sa = math.cos(rad), math.sin(rad)
	local hx, hy = (r - l) / 2, (b - t) / 2
	local dx, dy = (l + r) / 2 - s.x, (t + b) / 2 - s.y
	local hw, hh = s.w / 2, s.h / 2
	return math.abs(dx) < hx + math.abs(ca) * hw + math.abs(sa) * hh - 1e-9
		and math.abs(dy) < hy + math.abs(sa) * hw + math.abs(ca) * hh - 1e-9
		and math.abs(ca * dx + sa * dy) < hw + math.abs(ca) * hx + math.abs(sa) * hy - 1e-9
		and math.abs(-sa * dx + ca * dy) < hh + math.abs(sa) * hx + math.abs(ca) * hy - 1e-9
end
local priority = { none = 0, platform = 1, ladder = 2, solid = 3 }
function Collision.object(library, o, view, c, width, length)
	local owner, pivot, size = Library.owner(library, o)
	local hit = Library.collision(library, o, view)
	if view == "top" then
		local deck = Library.deck(owner, o)
		local shapes = {}
		local kind = if deck then "open" elseif hit.enabled and hit.kind == "solid" then "solid" else "none"
		local raw = if deck and not hit.explicitShapes
			then { { shape = "rect", offset = { x = size.w / 2, y = size.h / 2 }, size = { w = size.w, h = size.h } } }
			else hit.shapes or {}
		if kind ~= "none" then
			for _, s in ipairs(raw) do
				table.insert(shapes, T.shape(s, o, c, if deck and not hit.explicitShapes then pivot else hit.pivot))
			end
		end
		return { kind = kind, deck = deck, shapes = shapes, needsReview = hit.needsReview }
	end
	local kind = if hit.enabled then hit.kind else "none"
	local grid = {}
	local function raster(shape, kind)
		local l, t, r, b = Shapes.bounds(shape)
		for v = math.max(0, math.floor(t / c)), math.min(length - 1, math.ceil(b / c) - 1) do
			for u = math.max(0, math.floor(l / c)), math.min(width - 1, math.ceil(r / c) - 1) do
				if overlapCell(shape, u * c, v * c, (u + 1) * c, (v + 1) * c) then
					grid[U.key(u, v)] = kind
				end
			end
		end
	end
	if kind ~= "none" then
		local anchor = { u = o.u, v = o.v }
		local ax, ay = T.anchor(anchor, c)
		if hit.shapes then
			for _, shape in ipairs(hit.shapes) do
				raster(T.shape(shape, anchor, c, hit.pivot), hit.kind)
			end
		else
			for frameId in pairs(Library.frameSlices(library, o)) do
				local slice = library.slices[frameId]
				local sz = slice.pixels.size
				local p = Library.pivot(slice)
				if slice.pixels.kind == "empty" then
					continue
				end
				if not slice.alpha then
					raster(
						{ shape = "rect", x = ax - p.x + sz.w / 2, y = ay - p.y + sz.h / 2, w = sz.w, h = sz.h },
						hit.kind
					)
				else
					local left, top = ax - p.x, ay - p.y
					for v = math.max(0, math.floor(top / c)), math.min(length - 1, math.ceil((top + sz.h) / c) - 1) do
						for u = math.max(0, math.floor(left / c)), math.min(width - 1, math.ceil((left + sz.w) / c) - 1) do
							local occupied = false
							for y = math.max(0, math.floor(v * c - top)), math.min(sz.h - 1, math.ceil((v + 1) * c - top) - 1) do
								for x = math.max(0, math.floor(u * c - left)), math.min(sz.w - 1, math.ceil((u + 1) * c - left) - 1) do
									if Alpha.at(library, slice.alpha, sz, x, y) then
										occupied = true
										break
									end
								end
								if occupied then
									break
								end
							end
							if occupied then
								grid[U.key(u, v)] = hit.kind
							end
						end
					end
				end
			end
		end
	end
	return { kind = kind, deck = false, cells = grid, needsReview = hit.needsReview }
end

function Collision.side(project, doc)
	assert(doc.map.view == "side", "Side collision requires a side-view map")
	local m, library, c = doc.map, project.library, doc.map.cellSize
	local grid = {}
	local index = Tree.index(doc)
	local function put(key, kind)
		if priority[kind] > priority[grid[key] or "none"] then
			grid[key] = kind
		end
	end
	for _, layer in pairs(m.layers) do
		for key, ref in pairs(layer.tiles) do
			put(key, Library.tileCollisionKind(library.tiles[ref.definitionId], ref))
		end
	end
	for id, o in pairs(doc.tileObjects) do
		if index.shown["object/" .. id] then
			local hit = Collision.object(library, o, "side", c, m.width, m.length)
			for key, kind in pairs(hit.cells) do
				put(key, kind)
			end
		end
	end
	for _, exit in pairs(m.exits) do
		if Collision.exitOpen(doc, exit) then
			for v = exit.v, exit.v + exit.h - 1 do
				for u = exit.u, exit.u + exit.w - 1 do
					grid[u .. ":" .. v] = nil
				end
			end
		end
	end
	return { cells = grid, width = m.width, height = m.length }
end
function Collision.build(project, doc)
	return if doc.map.view == "top" then Collision.top(project, doc) else Collision.side(project, doc)
end

function Collision.update(project, before, doc, previous)
	local ids, colliders, index
	if previous and previous.library == project.library then
		ids, colliders, index = MapChanges.affected(before, doc)
	end
	if not ids or doc.map.view ~= "top" then
		return Collision.build(project, doc)
	end
	local c, changes = doc.map.cellSize, {}
	local function replace(owner, id, kind, shapes)
		local count = 1
		while previous.shapes[owner .. "/" .. count] do
			count += 1
		end
		for i = 1, math.max(count - 1, #shapes) do
			local key, shape = owner .. "/" .. i, shapes[i]
			if shape then
				shape.id, shape.kind = id, kind
			end
			if not U.equal(previous.shapes[key], shape) then
				changes[key] = shape or false
			end
		end
	end
	for id in pairs(ids) do
		local hit = Collision.object(project.library, doc.tileObjects[id], "top", c, doc.map.width, doc.map.length)
		replace("object/" .. id, id, hit.kind, if index.shown["object/" .. id] then hit.shapes else {})
	end
	for id in pairs(colliders) do
		local col, list = doc.map.collision[id], {}
		if col.enabled ~= false and index.shown["collider/" .. id] then
			local g = col.geometry
			table.insert(
				list,
				if g.shape == "circle"
					then { shape = "circle", x = g.offset.x, y = g.offset.y, r = g.radius }
					else {
						shape = "rect",
						x = g.offset.x,
						y = g.offset.y,
						w = g.size.w,
						h = g.size.h,
						rotation = g.rotation,
					}
			)
		end
		replace("collider/" .. id, id, col.kind, list)
	end
	for id, exit in pairs(doc.map.exits) do
		if ids[exit.objectId] or exit.requires and ids[exit.requires.objectId] then
			local list = {}
			if Collision.exitOpen(doc, exit) then
				table.insert(list, {
					shape = "rect",
					x = (exit.u + exit.w / 2) * c,
					y = (exit.v + exit.h / 2) * c,
					w = exit.w * c,
					h = exit.h * c,
				})
			end
			replace("exit/" .. id, id, "open", list)
		end
	end
	return previous:patch(changes)
end
return Collision
