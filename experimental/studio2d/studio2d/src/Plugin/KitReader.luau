-- Reads a kit: a JSON file of facts about a pack's art, in the studio2d.kit.v1 format. The reader
-- turns it into proposed Library records once, at import. A game never reads the kit or the
-- source files.
local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local M = require(Shared.Model)
local Facts = require(Shared.Facts)
local Pixel = require(script.Parent.PixelReader)
local Aseprite = require(script.Parent.AsepriteJSON)
local Kit = {}
local function rectangle(value)
	assert(type(value) == "table", "Kit needs a rectangle")
	if #value > 0 then
		U.list(value, 4, 4, "Kit rectangle")
		return { x = value[1], y = value[2], w = value[3], h = value[4] }
	end
	return U.copy(value)
end
local function point(value)
	if not value then
		return nil
	end
	return if #value == 2 then { x = value[1], y = value[2] } else U.copy(value)
end
local function hit(value)
	if not value then
		return nil
	end
	if type(value[1]) == "number" then
		local r = rectangle(value)
		return { { shape = "rect", offset = { x = r.x + r.w / 2, y = r.y + r.h / 2 }, size = { w = r.w, h = r.h } } }
	end
	return U.copy(value)
end
local function hints(ctx, record, input)
	local values = {}
	for _, key in ipairs({ "kind", "collision", "playback", "sortOrigin", "center", "tags", "properties" }) do
		if input[key] ~= nil then
			values[key] = U.copy(input[key])
		end
	end
	if input.hit then
		values.hit = hit(input.hit)
	end
	if input.pivot then
		values.pivot = point(input.pivot)
	end
	ctx:hints(record, values, "kit")
end
function Kit.read(ctx, member, data)
	assert(data.format == "studio2d.kit.v1", "Unsupported kit format")
	local seen = {}
	local function page(spec, grid)
		if type(spec) == "string" then
			spec = { file = spec }
		end
		assert(type(spec) == "table" and type(spec.file) == "string", "Kit page needs a relative file name")
		local png = ctx:resolve(member, spec.file)
		local id = ctx:page(png, grid)
		local record = ctx.records[id]
		if spec.size then
			assert(
				spec.size[1] == record.width and spec.size[2] == record.height,
				"Kit page dimensions disagree with PNG"
			)
		end
		ctx.consumed[png] = member
		return png, id
	end
	local function slice(png, pageId, owner, index, r, logical, pivot)
		r = rectangle(r)
		local pixels =
			{ kind = "crop", page = pageId, rect = r, size = logical or { w = r.w, h = r.h }, trim = { x = 0, y = 0 } }
		local record = ctx:makeSlice(png, pixels, owner .. " · frame " .. index, pivot)
		local id = ctx:add("slice", "frame", member, owner, tostring(index), record, "kit")
		return id, record
	end
	local function tile(png, pageId, col, row)
		local id = pageId .. "." .. col .. "." .. row
		if ctx.records[id] then
			return id, ctx.records[id]
		end
		local record = { page = pageId, col = col, row = row, kind = "ground", collision = "none" }
		local r = M.tileRect({ pages = { [pageId] = ctx.records[pageId] } }, record)
		local evidence = Pixel.evidence(
			ctx:image(png),
			{ kind = "crop", page = pageId, rect = r, size = { w = r.w, h = r.h }, trim = { x = 0, y = 0 } }
		)
		record.alpha = evidence.alpha
		ctx.alpha[evidence.alpha.fingerprint] = evidence.blocks
		ctx:add("tile", "grid tile", png, "", col .. ":" .. row, record, "pixels")
		return id, record
	end
	U.list(data.sheets or {}, 0, 4096, "Kit sheets")
	for _, sheet in ipairs(data.sheets or {}) do
		local grid = sheet.grid or (sheet.cell and { w = sheet.cell, h = sheet.cell })
		local png, pageId = page(sheet, grid)
		assert(not seen[png], "Kit repeats a page")
		seen[png] = true
		if grid then
			assert(U.integer(grid.w, 1, 1024) and U.integer(grid.h, 1, 1024), "Invalid kit grid")
			local p = ctx.records[pageId]
			local cols =
				math.floor((p.width - (grid.marginX or 0) + (grid.spacingX or 0)) / (grid.w + (grid.spacingX or 0)))
			local rows =
				math.floor((p.height - (grid.marginY or 0) + (grid.spacingY or 0)) / (grid.h + (grid.spacingY or 0)))
			assert(cols > 0 and rows > 0 and cols * rows <= 4096, "Kit grid exceeds 4096 positions")
			for row = 0, rows - 1 do
				for col = 0, cols - 1 do
					local record = { page = pageId, col = col, row = row }
					local r = M.tileRect({ pages = { [pageId] = p } }, record)
					local any = false
					local image = ctx:image(png)
					for y = r.y, r.y + r.h - 1 do
						for x = r.x, r.x + r.w - 1 do
							if Pixel.at(image, x, y) > 0 then
								any = true
								break
							end
						end
						if any then
							break
						end
					end
					if any then
						tile(png, pageId, col, row)
					end
				end
			end
			for _, key in ipairs(sheet.solid or {}) do
				local col, row = U.cell(key)
				assert(col, "Invalid kit solid cell")
				local _, record = tile(png, pageId, col, row)
				record.collision = "solid"
				record.kind = "wall"
				ctx:mark(record, { "collision", "kind" }, "kit")
			end
			for key, facts in pairs(sheet.tiles or {}) do
				local col, row = U.cell(key)
				assert(col, "Kit tile facts use col:row")
				local _, record = tile(png, pageId, col, row)
				for field, value in pairs(facts) do
					assert(
						U.set("name kind collision shapes sortOrigin playback tags properties")[field],
						"Unsupported kit tile fact"
					)
					record[field] = U.copy(value)
					ctx:mark(record, { field }, "kit")
				end
			end
			for _, clip in ipairs(sheet.clips or {}) do
				U.list(clip.shifts, 1, 128, "Kit clip shifts")
				U.list(clip.durations, #clip.shifts, #clip.shifts, "Kit durations")
				for _, key in ipairs(clip.cells) do
					local col, row = U.cell(key)
					assert(col, "Invalid animated kit cell")
					local _, record = tile(png, pageId, col, row)
					local frames = {}
					for i, shift in ipairs(clip.shifts) do
						U.list(shift, 2, 2, "Kit frame shift")
						local frameId = tile(png, pageId, col + shift[1], row + shift[2])
						table.insert(frames, { tile = frameId, ms = clip.durations[i] })
					end
					record.clip = { frames = frames, loop = "loop" }
					record.playback = sheet.playback
				end
			end
			for _, source in ipairs(sheet.sources or {}) do
				U.list(source.cells, 1, 4096, "Kit source cells")
				local cells = {}
				local width, length = 0, 0
				local origin = source.origin or { 0, 0 }
				for _, position in ipairs(source.cells) do
					U.list(position, 2, 2, "Kit source cell")
					local u, v = position[1], position[2]
					assert(U.integer(u, 0, 511) and U.integer(v, 0, 511), "Kit source coordinates must be nonnegative")
					assert(not cells[U.key(u, v)], "Duplicate kit source cell")
					cells[U.key(u, v)] = { definitionId = tile(png, pageId, u + origin[1], v + origin[2]) }
					width = math.max(width, u + 1)
					length = math.max(length, v + 1)
				end
				ctx:add(
					"source",
					"source",
					member,
					sheet.file,
					source.id or source.name,
					{ name = source.name or source.id, width = width, length = length, cells = cells },
					"kit"
				)
			end
		end
		for _, s in ipairs(sheet.slices or {}) do
			local r = rectangle(s.rect)
			local pixels =
				{ kind = "crop", page = pageId, rect = r, size = { w = r.w, h = r.h }, trim = { x = 0, y = 0 } }
			local record = ctx:makeSlice(png, pixels, s.name, point(s.pivot))
			hints(ctx, record, s)
			ctx:add("slice", "slice", member, sheet.file, s.name, record, "kit")
		end
	end
	U.list(data.props or {}, 0, 65536, "Kit props")
	for _, prop in ipairs(data.props or {}) do
		local png, pageId = page(prop.sheet)
		U.list(prop.frames, 1, 4096, "Kit prop frames")
		U.list(prop.durations, #prop.frames, #prop.frames, "Kit durations")
		local ids, records = {}, {}
		for i, r in ipairs(prop.frames) do
			ids[i], records[i] = slice(png, pageId, prop.name, i - 1, r, nil, point(prop.pivot))
		end
		local owner = ctx:copyRecord(records[1])
		owner.name = prop.name
		hints(ctx, owner, prop)
		ctx:add("slice", "slice", member, prop.name, "", owner, "kit")
		local tags = prop.tags or {}
		if #tags == 0 and #ids > 1 then
			tags = { { name = "animation", from = 0, to = #ids - 1, direction = "forward" } }
		end
		for _, tag in ipairs(tags) do
			local normalized = U.copy(tag)
			if type(tag.direction) == "number" then
				normalized.direction = (
					{ [0] = "forward", [1] = "reverse", [2] = "pingpong", [3] = "pingpong_reverse" }
				)[tag.direction]
				assert(normalized.direction, "Unknown kit tag direction")
			end
			local indices, loop = Aseprite.sequence(normalized, #ids)
			local frames = {}
			for _, i in ipairs(indices) do
				table.insert(frames, { slice = ids[i], ms = prop.durations[i] })
			end
			local record = ctx:copyRecord(owner)
			record.name = prop.name .. " · " .. tag.name
			record.clip = { frames = frames, loop = loop }
			ctx:add("slice", "tag", member, prop.name, tag.name, record, "kit")
		end
	end
	U.list(data.characters or {}, 0, 4096, "Kit characters")
	for _, character in ipairs(data.characters or {}) do
		for _, tracks in pairs(character.states) do
			for _, track in pairs(tracks) do
				for _, art in pairs(track.variants) do
					local spec = art.sheet
					local file = if type(spec) == "string" then spec else spec.file
					ctx.consumed[ctx:resolve(member, file)] = member
				end
			end
		end
		local config = ((ctx.settings.kit or {}).characters or {})[character.name] or {}
		local size = { w = character.size[1], h = character.size[2] }
		local pivot = point(character.pivot) or { x = size.w / 2, y = size.h }
		local sprite = { name = character.name, size = size, pivot = pivot, clips = {} }
		local valid = true
		local aliases = { front = "down", back = "up", down = "down", up = "up", left = "left", right = "right" }
		for _, state in ipairs(U.keys(character.states)) do
			local tracks = character.states[state]
			local clipKey = U.slug(state)
			assert(
				#clipKey > 0 and #clipKey <= 64 and not sprite.clips[clipKey],
				"Kit clip names need an explicit unique mapping"
			)
			local clip = { facings = {}, loop = "loop" }
			for _, sourceFacing in ipairs(U.keys(tracks)) do
				local facing = (config.facings or {})[sourceFacing] or aliases[sourceFacing]
				if not facing then
					ctx:issue(
						"character-facing",
						"Map the kit facing " .. sourceFacing .. " for " .. character.name,
						member
					)
					valid = false
					continue
				end
				assert(not clip.facings[facing], "Two kit tracks map to one facing")
				local track = tracks[sourceFacing]
				local variants = U.keys(track.variants)
				local variant = (config.variants and config.variants[state] or {})[sourceFacing]
					or config.variant
					or (if #variants == 1 then variants[1] else nil)
				if not variant then
					ctx:issue("character-variant", "Choose a character variant for " .. character.name, member)
					valid = false
					continue
				end
				local art = assert(track.variants[variant], "Kit variant is missing")
				local png, pageId = page(art.sheet)
				U.list(art.frames, 1, 128, "Kit character frames")
				U.list(track.durations, #art.frames, #art.frames, "Kit character durations")
				local frames = {}
				for i, r in ipairs(art.frames) do
					local id =
						slice(png, pageId, U.encode({ character.name, state, sourceFacing }), i - 1, r, size, pivot)
					table.insert(frames, { slice = id, ms = track.durations[i] })
				end
				clip.facings[facing] = frames
			end
			sprite.clips[clipKey] = clip
		end
		if valid then
			local id = ctx:add("character", "character", member, character.name, "", sprite, "kit")
			for key in pairs(sprite.clips) do
				ctx.names[ctx:sourceKey("tag", member, U.encode({ "character", character.name }), key)] =
					Facts.key("character", id, { "clips", key })
			end
		end
	end
	for _, entry in ipairs(data.skipped or {}) do
		ctx:issue("source-note", tostring(entry.why), entry.file, false)
	end
end
return Kit
