-- The reader for a PNG that has no metadata file. It makes the same slice, tile and clip records
-- as the readers for Aseprite JSON and for kits.
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local Facts = require(S.Facts)
local Hash = require(S.SHA256)
local PNG = require(script.Parent.PixelPNG)
local Pixel = require(script.Parent.PixelReader)
local Raw = {}

function Raw.savedAnimation(previous, member, rects)
	local frames, clips = {}, {}
	for key, target in pairs(previous.names) do
		local source, record = Facts.parse(key), Facts.parse(target)
		if source[2] == member and source[3] == "frame" then
			local ordinal = tonumber(source[5]) and tonumber(source[5]) + 1
			if rects then
				local pixels = previous.base[Facts.key("slice", record[2], { "pixels" })]
				ordinal = nil
				if pixels and pixels.present and pixels.value.kind == "crop" then
					local crop = pixels.value.rect
					for i, r in ipairs(rects) do
						if
							r.role == "animation"
							and r.x == crop.x
							and r.y == crop.y
							and r.w == crop.w
							and r.h == crop.h
						then
							assert(not ordinal, "Ambiguous duplicate frame cuts; review animation order")
							ordinal = i
						end
					end
				end
			end
			frames[record[2]] = ordinal
		end
	end
	for key, target in pairs(previous.names) do
		local source, record = Facts.parse(key), Facts.parse(target)
		if source[2] == member and source[3] == "tag" and record[1] == "slice" then
			local gone = previous.base[Facts.key("slice", record[2], { "removed" })]
			local track = previous.base[Facts.key("slice", record[2], { "clip", "frames" })]
			local loop = previous.base[Facts.key("slice", record[2], { "clip", "loop" })]
			if track and track.present and not (gone and gone.present and gone.value) then
				local clip = { name = source[5], order = {}, durations = {}, loop = loop and loop.value or "loop" }
				local valid = true
				for _, frame in ipairs(track.value) do
					if not frames[frame.slice] then
						valid = false
						break
					end
					table.insert(clip.order, frames[frame.slice])
					table.insert(clip.durations, frame.ms)
				end
				if valid then
					clips[source[4]] = clip
				end
			end
		end
	end
	return clips
end

local function gridRects(header, grid)
	assert(grid, "Choose frame or tile dimensions")
	U.fields(grid, U.set("w h marginX marginY spacingX spacingY"), "Import grid")
	assert(U.integer(grid.w, 1, 1024) and U.integer(grid.h, 1, 1024), "Grid dimensions must be 1–1024 whole pixels")
	for _, key in ipairs({ "marginX", "marginY", "spacingX", "spacingY" }) do
		assert(grid[key] == nil or U.integer(grid[key], 0, 8192), "Invalid grid " .. key)
	end
	local cols =
		math.floor((header.width - (grid.marginX or 0) + (grid.spacingX or 0)) / (grid.w + (grid.spacingX or 0)))
	local rows =
		math.floor((header.height - (grid.marginY or 0) + (grid.spacingY or 0)) / (grid.h + (grid.spacingY or 0)))
	assert(cols > 0 and rows > 0 and cols * rows <= 4096, "Grid must have 1–4096 positions")
	local rects = {}
	for row = 0, rows - 1 do
		for col = 0, cols - 1 do
			table.insert(rects, {
				x = (grid.marginX or 0) + col * (grid.w + (grid.spacingX or 0)),
				y = (grid.marginY or 0) + row * (grid.h + (grid.spacingY or 0)),
				w = grid.w,
				h = grid.h,
			})
		end
	end
	return rects, cols, rows
end
Raw.gridRects = gridRects

-- Grid slots never move. Extra rectangles and manual hints are prospective;
-- accepted facts are reconstructed from the existing import bases.
function Raw.cuts(header, config, previous, member, intake)
	local rects, columns, rows = gridRects(header, config.grid)
	local count = #rects
	local savedExtras = {}
	for i, r in ipairs(rects) do
		r.role = (config.roles or {})[tostring(i)] or config.content or "tiles"
	end
	if previous then
		local old = (previous.settings.pages or {})[member] or {}
		local oldGrid = old.grid or previous.settings.grid
		for _, saved in ipairs(intake.savedCuts(previous, member, true)) do
			local slot
			if oldGrid and saved.w == oldGrid.w and saved.h == oldGrid.h then
				local col = (saved.x - (oldGrid.marginX or 0)) / (oldGrid.w + (oldGrid.spacingX or 0))
				local row = (saved.y - (oldGrid.marginY or 0)) / (oldGrid.h + (oldGrid.spacingY or 0))
				local oldColumns = math.floor(
					(header.width - (oldGrid.marginX or 0) + (oldGrid.spacingX or 0))
						/ (oldGrid.w + (oldGrid.spacingX or 0))
				)
				local ordinal = row * oldColumns + col + 1
				if
					U.integer(col, 0, oldColumns - 1)
					and U.integer(row, 0, 4095)
					and ((old.roles or {})[tostring(ordinal)] or old.content or "tiles") == saved.role
				then
					slot = ordinal
				end
			end
			if slot then
				local r = rects[slot]
				if
					r
					and r.role == saved.role
					and r.x == saved.x
					and r.y == saved.y
					and r.w == saved.w
					and r.h == saved.h
				then
					r.name, r.facts = saved.name, U.copy(saved.facts)
				end
			else
				table.insert(savedExtras, saved)
			end
		end
	end
	for ordinal, edits in pairs(config.cutEdits or {}) do
		local i = tonumber(ordinal)
		assert(
			type(ordinal) == "string" and tostring(i) == ordinal and U.integer(i, 1, count),
			"Cut edit must name a grid slot"
		)
		U.fields(edits, U.set("name pivot facts"), "Grid cut edits")
		assert(
			rects[i].role == "objects" or rects[i].role == "animation",
			"Choose Objects or Animation before editing a grid cut"
		)
		for key, value in pairs(edits) do
			rects[i][key] = U.copy(value)
		end
	end
	for _, extra in ipairs(config.rectangles or savedExtras) do
		assert(
			extra.role == "objects" or extra.role == "animation" or extra.role == "skip",
			"Choose Objects or Animation for independent cuts"
		)
		table.insert(rects, U.copy(extra))
	end
	return rects, columns, rows, count
end

local function animation(ctx, member, config, ids, columns, rows, rects)
	local settings = config.animation or {}
	U.fields(settings, U.set("group name ms loop clips"), "Animation settings")
	local group = settings.group or "all"
	assert(
		group == "all" or group == "rows" or group == "columns",
		"Group animation as one clip, by rows or by columns"
	)
	assert(group == "all" or columns and rows, "Rows and columns need a grid")
	local count = if group == "rows" then rows elseif group == "columns" then columns else 1
	if group ~= "all" then
		for i in pairs(ids) do
			assert(i <= columns * rows, "Choose One clip for off-grid animation frames")
		end
	end
	local previous = if ctx.previous then Raw.savedAnimation(ctx.previous, member, rects) else {}
	local clips = settings.clips or previous
	local reports = {}
	for index = 1, count do
		local key = tostring(index)
		local configClip = clips[key] or {}
		U.fields(configClip, U.set("name order durations loop"), "Animation clip")
		local order = configClip.order
		if not order then
			order = {}
			for _, i in ipairs(U.keys(ids)) do
				if
					group == "all"
					or group == "rows" and math.floor((i - 1) / columns) + 1 == index
					or group == "columns" and (i - 1) % columns + 1 == index
				then
					table.insert(order, i)
				end
			end
		end
		if #order == 0 then
			continue
		end
		U.list(order, 1, 128, "Animation frame order")
		if configClip.durations then
			U.list(configClip.durations, #order, #order, "Frame durations")
		end
		local track, shown = {}, {}
		for at, ordinal in ipairs(order) do
			assert(U.integer(ordinal, 1, 4096) and ids[ordinal], "Animation frame is outside the selected frame cuts")
			local ms = configClip.durations and configClip.durations[at] or settings.ms or 100
			assert(U.integer(ms, 1, 60000), "Frame duration must be 1–60000 milliseconds")
			table.insert(track, { slice = ids[ordinal], ms = ms })
			table.insert(shown, { index = ordinal, slice = ids[ordinal], ms = ms })
		end
		local name = configClip.name
			or (settings.name or (member:match("([^/]+)%.png$") or "Animation"))
				.. (if count > 1 then " " .. index else "")
		local owner = ctx:copyRecord(ctx.records[track[1].slice])
		owner.name = ctx:label(name)
		owner.clip = { frames = track, loop = configClip.loop or settings.loop or "loop" }
		ctx:mark(owner, { "name", "clip" }, "manual")
		local id = ctx:add("slice", "tag", member, key, name, owner, "manual")
		table.insert(reports, { id = id, key = key, name = owner.name, frames = shown, loop = owner.clip.loop })
	end
	ctx.animations[member] = reports
end

function Raw.read(ctx, member, intake)
	local config = (ctx.settings.pages or {})[member] or {}
	U.fields(
		config,
		U.set("mode content grid gap rectangles collision animation roles cutEdits"),
		"Page import settings"
	)
	if ctx.options.requireIntent and not ctx.previous and not (config.content or config.mode or ctx.settings.mode) then
		ctx:page(member)
		ctx:issue("intent", "Choose Tiles, Objects or Animation to begin slicing this page", member)
		return
	end
	local mode = config.mode or ctx.settings.mode or "objects"
	local content = config.content or (if mode == "grid" then "tiles" else "objects")
	assert(content == "tiles" or content == "objects" or content == "animation", "Choose Tiles, Objects or Animation")
	local header = PNG.header(ctx.files[member].bytes)
	local analysis = ctx:cached(member, "grids", {}, function()
		local grids, notes = Pixel.grids(ctx:image(member), ctx.options.step)
		return { grids = grids, notes = notes, frames = Pixel.frameGrids(ctx:image(member), ctx.options.step) }
	end)
	ctx.gridProposals[member], ctx.gridNotes[member], ctx.frameProposals[member] =
		analysis.grids, analysis.notes, analysis.frames
	local grid = config.grid or ctx.settings.grid
	assert(
		mode == "objects" or mode == "grid" or mode == "rectangles" or mode == "page",
		"Choose grid, objects or manual cuts"
	)
	local pageId = ctx:page(member, if mode == "grid" then grid else nil)
	ctx.pageKinds[member] = content
	if mode == "page" then
		return
	end
	local rects, columns, rows
	if mode == "grid" then
		local recipe = U.copy(config)
		recipe.grid, recipe.content = grid, content
		rects, columns, rows = Raw.cuts(header, recipe, ctx.previous, member, intake)
	elseif mode == "objects" then
		local gap = config.gap or ctx.settings.gap or 1.5
		rects = ctx:cached(member, "components", { gap }, function()
			return Pixel.components(ctx:image(member), gap, ctx.options.step)
		end)
	else
		rects = config.rectangles or (ctx.previous and intake.savedCuts(ctx.previous, member, true))
	end
	assert(rects, "Draw or supply rectangles for this page")
	rects = U.copy(rects)
	U.list(rects, 0, 65536, "Slice rectangles")
	if config.roles then
		assert(mode == "grid", "Resolve mixed grid roles before changing to non-grid cuts")
		for ordinal, role in pairs(config.roles) do
			assert(
				type(ordinal) == "string"
					and tostring(tonumber(ordinal)) == ordinal
					and U.integer(tonumber(ordinal), 1, columns * rows),
				"Mixed role must name a source-grid ordinal"
			)
			assert(
				U.set("tiles objects animation skip")[role],
				"Choose Tiles, Objects, Animation or Skip for selected cuts"
			)
		end
	end
	local policy = config.collision or ctx.settings.rawCollision or (if ctx.previous then "suggested" else "none")
	assert(policy == "none" or policy == "suggested", "Choose None or Suggested collision for bare art")
	local matches = {}
	local ids = {}
	for i, rect in ipairs(rects) do
		local role = rect.role or (config.roles or {})[tostring(i)] or content
		assert(U.set("tiles objects animation skip")[role], "Unknown cut use")
		rect.role = role
		if role == "skip" then
			continue
		end
		if role == "tiles" then
			assert(mode == "grid", "Tiles need a grid; choose Objects for manual cuts")
			local tile = { page = pageId, col = (i - 1) % columns, row = math.floor((i - 1) / columns) }
			local evidence = ctx:evidence(member, {
				kind = "crop",
				page = pageId,
				rect = rect,
				size = { w = grid.w, h = grid.h },
				trim = { x = 0, y = 0 },
			})
			if evidence.alpha.any then
				tile.alpha, tile.kind, tile.collision = evidence.alpha, "ground", "none"
				ctx.alpha[tile.alpha.fingerprint] = evidence.blocks
				ctx:add("tile", "grid tile", member, "", tile.col .. ":" .. tile.row, tile, "pixels")
			end
			continue
		end
		local isAnimation = role == "animation"
		local sourceKind = if isAnimation then "frame" else "slice"
		if not matches[sourceKind] then
			matches[sourceKind] = intake.matchUnnamed(ctx, member, rects, mode, grid, sourceKind)
		end
		local match = matches[sourceKind]
		assert(
			U.integer(rect.x, 0, header.width - 1)
				and U.integer(rect.y, 0, header.height - 1)
				and U.integer(rect.w, 1, header.width - rect.x)
				and U.integer(rect.h, 1, header.height - rect.y),
			"Cut is outside the page"
		)
		if rect.w > 1024 or rect.h > 1024 then
			ctx:issue("slice-size", "An object exceeds 1024 pixels; choose a grid or split its rectangle", member)
			continue
		end
		local pixels = {
			kind = "crop",
			page = pageId,
			rect = { x = rect.x, y = rect.y, w = rect.w, h = rect.h },
			size = { w = rect.w, h = rect.h },
			trim = { x = 0, y = 0 },
		}
		local pivot = rect.pivot or (isAnimation and { x = rect.w / 2, y = rect.h })
		local record = ctx:makeSlice(
			member,
			pixels,
			rect.name or ((member:match("([^/]+)%.png$") or "Object") .. " " .. i),
			pivot,
			policy
		)
		ctx:mark(record, { "pixels" }, if mode == "rectangles" then "manual" else "pixels")
		if rect.name then
			ctx:mark(record, { "name" }, "manual")
		end
		if rect.pivot then
			ctx:mark(record, { "pivot" }, "manual")
		end
		ctx:hints(record, rect.facts, "manual")
		local ownerName = if isAnimation then "" else rect.name or ""
		local localName = if isAnimation then tostring(i - 1) elseif rect.name then "" else "island-" .. i
		local sourceKey = ctx:sourceKey(sourceKind, member, ownerName, localName)
		local draftKey = sourceKey
			.. ":"
			.. Hash.hex(
				U.encode({ mode = mode, grid = grid, rect = pixels.rect, gap = config.gap or ctx.settings.gap })
			)
		local id = ctx:add(
			"slice",
			sourceKind,
			member,
			ownerName,
			localName,
			record,
			"pixels",
			if rect.name and not isAnimation
				then nil
				else match[i] or ctx.identities[draftKey] or ctx:newSliceId(record.name)
		)
		ctx.identities[draftKey] = id
		if isAnimation then
			ids[i] = id
		end
	end
	if next(ids) then
		animation(ctx, member, config, ids, columns, rows, rects)
	end
end
return Raw
