-- The controls of Import review for one source file: whether it holds Tiles, Objects or Animation,
-- and the frames and playback of its animations. They change the same unsaved draft of the import
-- that the rest of the review shows.
local RunService = game:GetService("RunService")

local U = require(script.Parent.Parent.Shared.Util)
local PNG = require(script.Parent.PixelPNG)
local Raw = require(script.Parent.RawImport)
local Preview = require(script.Parent.ImportPreview)
local Library = require(script.Parent.Parent.Shared.Library)
local Controls = {}
local loops = {
	{ value = "loop", label = "Loop" },
	{ value = "once", label = "Once" },
	{ value = "pingpong", label = "Ping-pong" },
}
local function csv(value, maximum, label)
	if value:match("^%s*$") then
		return nil
	end
	local result = {}
	for _, token in ipairs(string.split(value, ",")) do
		assert(token:match("^%s*%d+%s*$"), label .. ": use whole numbers separated by commas")
		local number = tonumber(token)
		assert(U.integer(number, 1, maximum), label .. ": number outside 1–" .. maximum)
		table.insert(result, number)
		assert(#result <= 128, label .. ": at most 128 entries per clip")
	end
	return result
end
function Controls.extend(V)
	function V.playAnimation(e, draft, member, key)
		local clip
		for _, report in ipairs(draft.plan and draft.plan.report.animations[member] or {}) do
			if report.key == key then
				clip = report
			end
		end
		assert(clip, "Review valid animation cuts and timing before previewing")
		local page = V.pageId(draft, member)
		local slices = draft.plan.library.slices
		for _, frame in ipairs(clip.frames) do
			local p = assert(slices[frame.slice], "Preview frame missing").pixels
			assert(p.kind == "empty" or p.page == page, "Preview frame belongs to a different source page")
		end
		local prior = e.modal
		local source = if draft.analysis then draft.analysis:image(member) else PNG.decode(draft.members[member].bytes)
		if e.destroyed or e.modal ~= prior or e.c.importDrafts[draft.id] ~= draft then
			return
		end
		local preview = Preview.new(source, slices, clip.frames, clip.loop)
		local connection, ended = nil, false
		local function cleanup()
			if ended then
				return
			end
			ended = true
			if connection then
				connection:Disconnect()
			end
			preview:destroy()
		end
		e:dialog("Local animation · " .. clip.name, function(body)
			local scale = math.min(4, 700 / preview.width, 360 / preview.height)
			local image = Instance.new("ImageLabel")
			image.BackgroundColor3 = Color3.fromRGB(42, 45, 52)
			image.BorderSizePixel = 0
			image.ImageContent = Content.fromObject(preview.image)
			image.ResampleMode = Enum.ResamplerMode.Pixelated
			image.Position = UDim2.fromOffset(10, 0)
			image.Size = UDim2.fromOffset(preview.width * scale, preview.height * scale)
			image.Parent = body
			local y = V.label(
				body,
				"Local pixels · " .. #clip.frames .. " entries · " .. clip.loop .. " · no uploaded image required",
				preview.height * scale + 12,
				44
			)
			local running, seconds = true, 0
			local toggle
			toggle = e:button(body, "Pause", UDim2.fromOffset(10, y), UDim2.new(1, -20, 0, 28), function()
				running = not running
				toggle.Text = if running then "Pause" else "Play"
			end)
			y = e:sectionButton(body, "Restart clip", y + 34, function()
				seconds, running = 0, true
				toggle.Text = "Pause"
			end)
			e:sectionButton(body, "Back to animation settings", y, function()
				V.animation(e, draft, member)
			end)
			connection = RunService.Heartbeat:Connect(function(dt)
				if ended or not running then
					return
				end
				seconds += dt
				local ok, problem = pcall(preview.step, preview, seconds)
				if not ok then
					cleanup()
					e.c:status("Local animation preview failed: " .. tostring(problem))
				elseif clip.loop == "once" and seconds * 1000 >= Library.duration(clip.frames, clip.loop) then
					running = false
					toggle.Text = "Finished · use Restart clip"
				end
			end)
		end, 800, 650, cleanup)
	end
	function V.configure(e, draft, member)
		local current = U.copy((draft.settings.pages or {})[member] or {})
		current.mode = current.mode or draft.settings.mode or "objects"
		current.content = current.content or (if current.mode == "grid" then "tiles" else "objects")
		current.collision = current.collision
			or draft.settings.rawCollision
			or (if draft.importId then "suggested" else "none")
		current.grid = current.grid or U.copy(draft.settings.grid or { w = 16, h = 16 })
		current.gap = current.gap or draft.settings.gap or 1.5
		e:draftForm("Artwork settings · " .. member, function(f)
			f:choice("Artwork contains", current.content, {
				{ value = "tiles", label = "Tiles" },
				{ value = "objects", label = "Objects" },
				{ value = "animation", label = "Animation" },
			}, function(v)
				current.content = v
				if v == "tiles" or v == "animation" and current.mode == "objects" then
					current.mode = "grid"
				end
			end)
			local modes =
				{ { value = "grid", label = "Grid" }, { value = "page", label = "Page only (no definitions)" } }
			if current.content ~= "tiles" then
				table.insert(modes, { value = "objects", label = "Connected artwork" })
				table.insert(modes, { value = "rectangles", label = "Named / manual rectangles" })
			end
			f:choice("Slicing", current.mode, modes, function(v)
				current.mode = v
			end)
			if current.mode == "grid" then
				f:label(
					"Suggestions are guesses, not detected intent. Review the outlines. Animation keeps empty grid positions; tiles omit empty cells.",
					60
				)
				local report = draft.plan and draft.plan.report
				local proposals = report
					and (if current.content == "animation" then report.frameProposals else report.gridProposals)
				for i, proposal in ipairs(proposals and proposals[member] or {}) do
					f:action(
						"Use suggestion " .. i .. " · " .. proposal.grid.w .. " × " .. proposal.grid.h,
						function(show)
							current.grid = U.copy(proposal.grid)
							show()
						end
					)
				end
				for _, key in ipairs({ "w", "h", "marginX", "marginY", "spacingX", "spacingY" }) do
					f:field(
						({
							w = "Cell / frame width",
							h = "Cell / frame height",
							marginX = "Margin X",
							marginY = "Margin Y",
							spacingX = "Gutter X",
							spacingY = "Gutter Y",
						})[key],
						current.grid[key] or 0,
						function(v)
							current.grid[key] = v
						end,
						true
					)
				end
			elseif current.mode == "objects" then
				f:field("Join nearby pixels (gap)", current.gap, function(v)
					current.gap = v
				end, true)
			elseif current.mode == "rectangles" then
				f:label("Use Named cuts / merge / split on the review page to draw or adjust rectangles.")
			end
			if current.content ~= "tiles" then
				f:choice("Collision", current.collision, {
					{ value = "none", label = "None · decorative art" },
					{ value = "suggested", label = "Suggested · inspect before applying" },
				}, function(v)
					current.collision = v
				end)
				f:label(
					"This is the fallback for bare art. Supplied metadata, a collision PNG or manually drawn collision takes priority.",
					56
				)
			else
				f:label("Tiles start as non-colliding ground. Use objects for collision-bearing artwork.")
			end
			f:save("Review these settings", function()
				V.rebuild(e, draft, { settings = V.pageSettings(draft, member, current) })
			end)
			f:action("Back to review", function()
				V.show(e, draft)
			end)
		end, 760, 700)
	end
	function V.animation(e, draft, member)
		local config = (draft.settings.pages or {})[member] or {}
		local settings = U.copy(config.animation or {})
		settings.group, settings.ms, settings.loop =
			settings.group or "all", settings.ms or 100, settings.loop or "loop"
		settings.clips = settings.clips or {}
		local reports = draft.plan and draft.plan.report.animations[member] or {}
		for _, report in ipairs(reports) do
			if not settings.clips[report.key] then
				local clip = { name = report.name, loop = report.loop, order = {}, durations = {} }
				for _, frame in ipairs(report.frames) do
					table.insert(clip.order, frame.index)
					table.insert(clip.durations, frame.ms)
				end
				settings.clips[report.key] = clip
			end
		end
		local selected = 1
		local function count()
			if settings.group == "all" then
				return 1
			end
			local ok, _, columns, rows =
				pcall(Raw.gridRects, PNG.header(draft.members[member].bytes), config.grid or draft.settings.grid)
			return if ok then (if settings.group == "rows" then rows else columns) else 1
		end
		local textByKey = {}
		local function save()
			assert(U.integer(settings.ms, 1, 60000), "Default duration must be 1–60000 whole milliseconds")
			for key, values in pairs(textByKey) do
				local clip = settings.clips[key]
				clip.order = csv(values.order, 4096, "Frame order")
				clip.durations = csv(values.durations, 60000, "Durations")
				assert(
					not clip.order or not clip.durations or #clip.order == #clip.durations,
					"Give one duration per ordered frame"
				)
			end
			return V.rebuild(e, draft, { settings = V.pageSettings(draft, member, { animation = settings }) })
		end
		e:draftForm("Animation · " .. member, function(f)
			f:label(
				"Frames are numbered from 1 in page-cut order (grid: left to right, then top to bottom). Repeat a number to repeat a frame. Up to 128 entries per clip.",
				66
			)
			f:choice("Group frames", settings.group, {
				{ value = "all", label = "One clip" },
				{ value = "rows", label = "One clip per row" },
				{ value = "columns", label = "One clip per column" },
			}, function(v)
				if v ~= settings.group then
					settings.group, settings.clips, textByKey, selected = v, {}, {}, 1
				end
			end)
			f:label(
				"Changing grouping resets group-specific names, order and timing. Rows / columns require grid slicing.",
				48
			)
			f:field("Default duration (ms)", settings.ms, function(v)
				settings.ms = v
			end, true)
			f:choice("Default playback", settings.loop, loops, function(v)
				settings.loop = v
			end)
			local total = count()
			selected = math.clamp(selected, 1, total)
			local key = tostring(selected)
			settings.clips[key] = settings.clips[key] or {}
			local clip = settings.clips[key]
			local values = textByKey[key]
				or { order = table.concat(clip.order or {}, ", "), durations = table.concat(clip.durations or {}, ", ") }
			textByKey[key] = values
			f:heading("Clip " .. selected .. " / " .. total)
			f:field("Clip name (blank = source name)", clip.name or "", function(v)
				clip.name = if v:match("^%s*$") then nil else v
			end)
			f:field("Frame order (1-based, comma-separated)", values.order, function(v)
				values.order = v
			end)
			f:field("Durations in ms (comma-separated)", values.durations, function(v)
				values.durations = v
			end)
			f:label("Blank order uses the group order; blank durations use the default above.")
			f:choice("Clip playback", clip.loop or "default", {
				{ value = "default", label = "Use default" },
				loops[1],
				loops[2],
				loops[3],
			}, function(v)
				clip.loop = if v == "default" then nil else v
			end)
			if selected > 1 then
				f:action("Previous clip", function(show)
					selected -= 1
					show()
				end)
			end
			if selected < total then
				f:action("Next clip", function(show)
					selected += 1
					show()
				end)
			end
			f:save("Review animation", save)
			f:action("Review and preview this clip", function()
				if save() and e.c.importDrafts[draft.id] == draft and not draft.closed then
					V.playAnimation(e, draft, member, key)
				end
			end)
			f:action("Back to review", function()
				V.show(e, draft)
			end)
		end, 800, 700)
	end
end
return Controls
