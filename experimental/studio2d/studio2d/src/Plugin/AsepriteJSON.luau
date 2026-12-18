-- Reads the JSON file that Aseprite exports with a sprite sheet (frames, tags and slices) and turns
-- it into proposed Library records: slices, clips and characters.
local U = require(script.Parent.Parent.Shared.Util)
local Facts = require(script.Parent.Parent.Shared.Facts)
local A = {}
function A.frames(data)
	assert(
		type(data) == "table" and type(data.meta) == "table" and type(data.frames) == "table",
		"Choose an Aseprite JSON export"
	)
	assert(tonumber(data.meta.scale or 1) == 1, "Export Aseprite at scale 1")
	local frames = {}
	if #data.frames > 0 then
		U.list(data.frames, 1, 4096, "Aseprite frames")
		frames = U.copy(data.frames)
	else
		local indexed = {}
		for name, frame in pairs(data.frames) do
			assert(type(name) == "string", "Invalid Aseprite frame name")
			local stem = name:gsub("%.[^./]+$", "")
			local index = tonumber(stem:match("(%d+)%D*$"))
			assert(
				index and not indexed[index],
				"Export JSON Array or include a unique zero-based {frame} in every filename"
			)
			indexed[index] = frame
		end
		local count = U.count(indexed)
		assert(count > 0 and count <= 4096, "Aseprite export needs 1–4096 frames")
		for i = 0, count - 1 do
			frames[i + 1] =
				U.copy(assert(indexed[i], "Frame indices have gaps; export JSON Array with Ignore Empty off"))
		end
	end
	for _, f in ipairs(frames) do
		assert(f.rotated ~= true, "Turn off rotated packing in Aseprite")
		assert(U.integer(f.duration, 1, 60000), "Aseprite frames need 1–60000 ms durations")
		local p, t, s = f.frame, f.spriteSourceSize, f.sourceSize
		assert(
			type(p) == "table" and type(t) == "table" and type(s) == "table",
			"Export sourceSize and spriteSourceSize"
		)
		assert(
			U.integer(s.w, 1, 1024) and U.integer(s.h, 1, 1024),
			"Logical Aseprite canvas must fit 1024 pixels per axis"
		)
		for _, r in ipairs({ p, t }) do
			for _, k in ipairs({ "x", "y", "w", "h" }) do
				assert(U.integer(r[k], 0, 4096), "Invalid Aseprite rectangle")
			end
		end
		assert(
			p.w == t.w and p.h == t.h and t.x + t.w <= s.w and t.y + t.h <= s.h,
			"Trim must be an unscaled translation inside sourceSize"
		)
	end
	return frames
end
function A.sequence(tag, count)
	assert(
		U.integer(tag.from, 0, count - 1) and U.integer(tag.to, tag.from, count - 1),
		"Tag is outside the exported timeline"
	)
	local direction = tag.direction or "forward"
	assert(
		({ forward = true, reverse = true, pingpong = true, pingpong_reverse = true })[direction],
		"Unsupported Aseprite tag direction"
	)
	local repeatCount = tonumber(tag.repeatCount or tag["repeat"] or 0)
	assert(U.integer(repeatCount, 0, 1000000), "Invalid Aseprite repeat count")
	local indices = {}
	for i = tag.from + 1, tag.to + 1 do
		table.insert(indices, i)
	end
	if direction == "reverse" or direction == "pingpong_reverse" then
		local reverse = {}
		for i = #indices, 1, -1 do
			table.insert(reverse, indices[i])
		end
		indices = reverse
	end
	local ping = direction == "pingpong" or direction == "pingpong_reverse"
	assert(not ping or repeatCount == 0, "Export finite ping-pong as explicit forward frames")
	local loop = if ping then "pingpong" elseif repeatCount == 0 then "loop" else "once"
	local length = #indices * math.max(1, repeatCount)
	assert(length <= 128, "Expand or split this tag to at most 128 frames; repeats cannot be truncated")
	if repeatCount > 1 then
		local initial = table.clone(indices)
		for _ = 2, repeatCount do
			for _, index in ipairs(initial) do
				table.insert(indices, index)
			end
		end
	end
	return indices, loop
end
local function bounds(key)
	local r = key and key.bounds
	if r then
		assert(
			U.integer(r.x, 0, 4096) and U.integer(r.y, 0, 4096) and U.integer(r.w, 0, 1024) and U.integer(r.h, 0, 1024),
			"Invalid slice bounds"
		)
	end
	return r
end
function A.normalize(frame, key, fallback, page)
	local s = bounds(key)
	local basis = if s and s.w > 0 and s.h > 0 then key else fallback
	local b = bounds(basis) or { x = 0, y = 0, w = frame.sourceSize.w, h = frame.sourceSize.h }
	local size = { w = b.w, h = b.h }
	local pivot = U.copy(basis and basis.pivot or { x = b.w / 2, y = b.h })
	if not s or s.w == 0 or s.h == 0 then
		return { kind = "empty", size = size }, pivot, basis and basis.center
	end
	local t, p = frame.spriteSourceSize, frame.frame
	local l, top = math.max(s.x, t.x), math.max(s.y, t.y)
	local r, bottom = math.min(s.x + s.w, t.x + t.w), math.min(s.y + s.h, t.y + t.h)
	if r <= l or bottom <= top then
		return { kind = "empty", size = size }, pivot, key.center
	end
	return {
		kind = "crop",
		page = page,
		rect = { x = p.x + l - t.x, y = p.y + top - t.y, w = r - l, h = bottom - top },
		size = size,
		trim = { x = l - s.x, y = top - s.y },
	},
		pivot,
		key.center
end
function A.samples(frames, sourceKeys, page)
	U.list(sourceKeys, 0, 4096, "Aseprite slice keys")
	local keys = U.copy(sourceKeys)
	table.sort(keys, function(a, b)
		return a.frame < b.frame
	end)
	local fallback
	for i, key in ipairs(keys) do
		assert(
			U.integer(key.frame, 0, #frames - 1) and (i == 1 or keys[i - 1].frame ~= key.frame),
			"Slice key frame is duplicated or outside the timeline"
		)
		local r = bounds(key)
		if not fallback and r and r.w > 0 and r.h > 0 then
			fallback = key
		end
	end
	local samples = {}
	local active
	local cursor = 1
	for index, frame in ipairs(frames) do
		while keys[cursor] and keys[cursor].frame <= index - 1 do
			active = keys[cursor]
			cursor += 1
			local r = bounds(active)
			if r and r.w > 0 and r.h > 0 then
				fallback = active
			end
		end
		local pixels, pivot, center = A.normalize(frame, active, fallback, page)
		table.insert(samples, { pixels = pixels, pivot = pivot, center = center, key = active })
	end
	return samples
end
function A.read(ctx, member, data)
	local frames = A.frames(data)
	local imageName = assert(data.meta.image, "Aseprite JSON does not name its PNG page")
	local png = ctx:resolve(member, imageName)
	local page = ctx:page(png)
	local image = ctx:image(png)
	if data.meta.size then
		assert(
			data.meta.size.w == image.width and data.meta.size.h == image.height,
			"Aseprite metadata and PNG dimensions differ"
		)
	end
	for _, frame in ipairs(frames) do
		assert(
			frame.frame.x + frame.frame.w <= image.width and frame.frame.y + frame.frame.h <= image.height,
			"Packed frame lies outside its PNG page"
		)
	end
	ctx.consumed[png] = member
	local slices = data.meta.slices or {}
	U.list(slices, 0, 65536, "Aseprite slices")
	if #slices == 0 then
		slices = {
			{
				name = member:match("([^/]+)%.json$") or "Sprite",
				keys = {
					{ frame = 0, bounds = { x = 0, y = 0, w = frames[1].sourceSize.w, h = frames[1].sourceSize.h } },
				},
			},
		}
	end
	local named = {}
	for _, s in ipairs(slices) do
		assert(type(s.name) == "string" and #s.name > 0 and not named[s.name], "Aseprite slice names must be unique")
		named[s.name] = s
	end
	local exported = {}
	table.sort(slices, function(a, b)
		return a.name < b.name
	end)
	for _, slice in ipairs(slices) do
		if not slice.name:match("%.hit$") then
			local samples = A.samples(frames, slice.keys, page)
			local static, records = {}, {}
			local firstNonempty
			local hit = named[slice.name .. ".hit"]
			if hit then
				local accepted
				for _, key in ipairs(hit.keys or {}) do
					if accepted then
						assert(
							U.equal(accepted, key.bounds),
							"Animated .hit geometry requires explicit states; keep hit bounds constant"
						)
					else
						accepted = key.bounds
					end
				end
			end
			for index, sample in ipairs(samples) do
				local pixels, pivot, center, active = sample.pixels, sample.pivot, sample.center, sample.key
				local record = ctx:makeSlice(png, pixels, slice.name .. " · frame " .. (index - 1), pivot)
				if center then
					record.center = U.copy(center)
				end
				if hit and hit.keys and hit.keys[1] and active and active.bounds then
					local r = hit.keys[1].bounds
					local s = active.bounds
					if r.w == 0 or r.h == 0 then
						record.collision = "none"
						record.hit = nil
					else
						record.collision = "solid"
						record.hit = {
							{
								shape = "rect",
								offset = { x = r.x - s.x + r.w / 2, y = r.y - s.y + r.h / 2 },
								size = {
									w = r.w,
									h = r.h,
								},
							},
						}
					end
					ctx:mark(record, { "collision", "hit" }, "aseprite hit slice")
				end
				ctx:hints(record, slice.studio2d or ctx:metadata(slice.data))
				local id = ctx:add("slice", "frame", member, slice.name, tostring(index - 1), record, "aseprite")
				static[index] = id
				records[index] = record
				if not firstNonempty and pixels.kind == "crop" then
					firstNonempty = index
				end
			end
			local owner = ctx:copyRecord(records[firstNonempty or 1])
			owner.name = slice.name
			ctx:add("slice", "slice", member, slice.name, "", owner, "aseprite")
			local tags = U.copy(data.meta.frameTags or {})
			U.list(tags, 0, 4096, "Aseprite tags")
			local tagNames = {}
			local clipFrames = {}
			table.sort(tags, function(a, b)
				return a.name < b.name
			end)
			for _, tag in ipairs(tags) do
				assert(
					type(tag.name) == "string" and #tag.name > 0 and not tagNames[tag.name],
					"Aseprite tag names must be unique"
				)
				tagNames[tag.name] = true
				local indices, loop = A.sequence(tag, #frames)
				local track = {}
				for _, index in ipairs(indices) do
					table.insert(track, { slice = static[index], ms = frames[index].duration })
				end
				local record = ctx:copyRecord(owner)
				record.name = ctx:label(slice.name .. " · " .. tag.name)
				record.clip = { frames = track, loop = loop }
				ctx:add("slice", "tag", member, slice.name, tag.name, record, "aseprite")
				clipFrames[tag.name] = { frames = track, loop = loop, indices = indices }
			end
			exported[slice.name] = {
				records = records,
				frames = static,
				clips = clipFrames,
				pivot = owner.pivot,
				size = owner.pixels.size,
			}
		end
	end
	-- Character creation is an explicit review mapping, with no suffix inference.
	local mappings = (ctx.settings.characters or {})[member] or {}
	U.list(mappings, 0, 4096, "Character mappings")
	for _, mapping in ipairs(mappings) do
		U.fields(mapping, U.set("slice name size pivot clips facts"), "Character mapping")
		local source = assert(exported[mapping.slice], "Choose the source slice for character mapping")
		local sprite = {
			name = mapping.name,
			size = U.copy(mapping.size or source.size),
			pivot = U.copy(mapping.pivot or source.pivot),
			clips = {},
		}
		for _, clipKey in ipairs(U.keys(mapping.clips)) do
			local facings = mapping.clips[clipKey]
			local clip = { facings = {} }
			for _, facing in ipairs(U.keys(facings)) do
				local tagName = facings[facing]
				local tag = assert(source.clips[tagName], "Character mapping names a missing tag")
				assert(not clip.loop or clip.loop == tag.loop, "Character facings need the same loop mode")
				clip.loop = tag.loop
				local normalized = {}
				for i, frame in ipairs(tag.frames) do
					local record = ctx:copyRecord(ctx.records[frame.slice])
					local oldPivot = record.pivot or { x = record.pixels.size.w / 2, y = record.pixels.size.h }
					local pixels = record.pixels
					pixels.size = U.copy(sprite.size)
					if pixels.kind == "crop" then
						pixels.trim.x += sprite.pivot.x - oldPivot.x
						pixels.trim.y += sprite.pivot.y - oldPivot.y
					end
					record = ctx:makeSlice(
						png,
						pixels,
						mapping.name .. " · frame " .. tostring(tag.indices[i] - 1),
						sprite.pivot
					)
					local id = ctx:add(
						"slice",
						"frame",
						member,
						U.encode({ "character", mapping.name }),
						U.encode({ mapping.slice, tostring(tag.indices[i] - 1) }),
						record,
						"character mapping"
					)
					table.insert(normalized, { slice = id, ms = frame.ms })
				end
				clip.facings[facing] = normalized
			end
			sprite.clips[clipKey] = clip
		end
		ctx:hints(sprite, mapping.facts)
		local characterId = ctx:add("character", "character", member, mapping.name, "", sprite, "character mapping")
		for clipKey in pairs(sprite.clips) do
			ctx.names[ctx:sourceKey("tag", member, U.encode({ "character", mapping.name }), clipKey)] =
				Facts.key("character", characterId, { "clips", clipKey })
		end
	end
	return exported
end
return A
