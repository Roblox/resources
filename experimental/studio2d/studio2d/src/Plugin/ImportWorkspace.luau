-- The import workspace: one window with the list of pages, the source canvas and an inspector for
-- the selected cut. Import review and Edit cuts both use it, on the same draft of the import.
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local S = script.Parent.Parent.Shared
local U = require(S.Util)
local Recipe = require(script.Parent.ImportRecipe)
local Pixel = require(script.Parent.PixelReader)
local PNG = require(script.Parent.PixelPNG)
local Canvas = require(script.Parent.ImportCanvas)
local Preview = require(script.Parent.ImportPreview)
local Jobs = require(script.Parent.ImportJobs)
local Library = require(S.Library)
local Facts = require(S.Facts)
local Adapter = require(script.Parent.IntakeAdapter)
local W = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
W.__index = W
local continuing = {
	paused = "Resume",
	["waiting-assets"] = "Resume",
	["storage-error"] = "Resume",
	failed = "Retry upload",
	reconcile = "Reconcile…",
}
local function nextStep(job)
	if job and not Jobs.locked(job) then
		return continuing[job.state]
	end
	return nil
end
local node = Canvas.node
local function clear(parent)
	for _, child in ipairs(parent:GetChildren()) do
		child:Destroy()
	end
end
local function panel(parent, position, size)
	return node("ScrollingFrame", parent, {
		Position = position,
		Size = size,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
	})
end
local function text(parent, value, position, size)
	return node("TextLabel", parent, {
		Text = value,
		Position = position,
		Size = size,
		BackgroundTransparency = 1,
		TextColor3 = Color3.fromRGB(220, 227, 237),
		Font = Enum.Font.SourceSans,
		TextSize = 15,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
end
function W:apply(config)
	assert(not Jobs.locked(self.draft.job), "Wait for or cancel the queued import")
	self:stopPlayback()
	local settings = U.copy(self.draft.settings)
	settings.pages = settings.pages or {}
	settings.pages[self.member] = U.copy(config)
	self.V.rebuild(self.e, self.draft, { settings = settings })
end
function W:setMode(mode)
	assert(mode == "select" or not self.draft.busy and not Jobs.locked(self.draft.job), "Wait for or cancel the import")
	if mode == "draw" then
		self.selected, self.canvas.selected = {}, {}
	end
	self.canvas:setMode(mode)
	self:inspector()
end
function W:cancelGesture()
	if self.canvas and (self.canvas.drag or self.canvas.mode ~= "select") then
		self:setMode("select")
		return true
	end
	return false
end
function W:edit(action, value)
	if action == "select" then
		self.selected = value
		self.pageTitle.Text = self.pageTitle.Text:gsub("%d+ selected$", tostring(U.count(value)) .. " selected")
		self:inspector()
		self:film()
		return
	end
	if (action == "split-x" or action == "split-y") and value == nil then
		assert(U.count(self.selected) == 1, "Select one cut to split")
		local cut = self.cuts[next(self.selected)]
		assert((if action == "split-x" then cut.w else cut.h) >= 2, "This cut is too small to split")
		self:setMode(action)
		return
	end
	if self.draft.cutReview then
		local existing, chosen = {}, {}
		for i, cut in ipairs(self.cuts) do
			existing[cut.id], chosen[cut.id] = true, self.selected[i]
		end
		self.e.c:editCutReview(self.draft.id, self.selected, action, value)
		self.selected = {}
		local newPieces = action == "draw" or action == "merge" or action == "split-x" or action == "split-y"
		for i, cut in ipairs(self.draft.cutState.cuts) do
			if (newPieces and not existing[cut.id]) or (not newPieces and chosen[cut.id]) then
				self.selected[i] = true
			end
		end
		self:refresh()
		return
	end
	local config = Recipe.config(self.draft, self.member)
	assert(
		not self.draft.plan.report.structuredPages[self.member],
		"These cuts come from metadata; change the source export"
	)
	assert(config.content, "Choose this page's use first")
	config = Recipe.change(config, self.cuts, self.gridCount or 0, self.selected, action, value)
	if action == "draw" or action == "merge" then
		self.selected = { [(self.gridCount or 0) + #config.rectangles] = true }
	elseif action == "split-x" or action == "split-y" then
		local first, count = next(self.selected), U.count(self.selected)
		if (self.gridCount or 0) > 0 then
			first = self.gridCount + #config.rectangles - 2 * count + 1
		end
		self.selected = {}
		-- Split is a one-cut canvas gesture. Both new pieces remain selected.
		if count == 1 then
			self.selected[first], self.selected[first + 1] = true, true
		end
	elseif action == "resize" and (self.gridCount or 0) > 0 then
		self.selected = { [self.gridCount + #config.rectangles] = true }
	elseif action == "delete" then
		self.selected = {}
	end
	self:apply(config)
end
function W:history(action)
	if self.draft.cutReview then
		self:edit(action)
		return
	end
	assert(not Jobs.locked(self.draft.job), "Wait for or cancel the import")
	local ui = self.draft.ui
	ui.undo, ui.redo = ui.undo or {}, ui.redo or {}
	local from, to = if action == "undo" then ui.undo else ui.redo, if action == "undo" then ui.redo else ui.undo
	local state = table.remove(from)
	if not state then
		return
	end
	table.insert(
		to,
		U.copy({ settings = self.draft.settings, bindings = self.draft.bindings, choices = self.draft.choices })
	)
	ui.replaying = true
	local ok, problem = pcall(self.V.rebuild, self.e, self.draft, state)
	ui.replaying = nil
	assert(ok, problem)
end
function W:choose(content, replace)
	local draft, member = self.draft, self.member
	assert(not draft.busy and not Jobs.locked(draft.job), "Wait for the current import operation")
	local config = Recipe.config(draft, member)
	if config.content and not replace then
		if config.content == content then
			return
		end
		self.e:choose(
			"Replace this page's slicing recipe?",
			{
				{ value = "keep", label = "Keep current cuts and settings" },
				{ value = "replace", label = "Replace with " .. content .. " defaults" },
			},
			"keep",
			function(value)
				if value == "replace" then
					self:choose(content, true)
				end
			end
		)
		return
	end
	config = { collision = config.collision }
	config.content = content
	config.roles = nil
	config.collision = config.collision or "none"
	if content == "objects" then
		config.mode = "objects"
	else
		config.mode = "grid"
		local proposals = draft.analysis:get(U.encode({ draft.members[member].fingerprint, "grids", {} }), function()
			local source = draft.analysis:image(member)
			local grids, notes = Pixel.grids(source, task.wait)
			return { grids = grids, notes = notes, frames = Pixel.frameGrids(source, task.wait) }
		end)
		local suggested = (if content == "animation" then proposals.frames else proposals.grids)[1]
		config.grid = U.copy(suggested and suggested.grid or { w = 16, h = 16 })
	end
	self.selected, self.clip = {}, nil
	self:apply(config)
end
function W:inspector()
	clear(self.inspect)
	local e, draft, member, V = self.e, self.draft, self.member, self.V
	if not member or not draft.members then
		return
	end
	if draft.cutReview then
		self:cutInspector()
		return
	end
	local config = Recipe.config(draft, member)
	local y = e:heading(self.inspect, "Import settings", 0)
	local structured = draft.plan and draft.plan.report.structuredPages[member]
	if structured then
		y = V.label(
			self.inspect,
			"From " .. tostring(structured) .. ". Geometry and timing come from the source export.",
			y,
			70
		)
		y = e:sectionButton(self.inspect, "Source mappings…", y, function()
			V.details(e, draft)
		end)
	else
		for _, content in ipairs({ "tiles", "objects", "animation" }) do
			y = e:sectionButton(self.inspect, content:sub(1, 1):upper() .. content:sub(2), y, function()
				self:choose(content)
			end, config.content == content)
		end
		if config.content then
			y = e:choice(
				self.inspect,
				"Cut method",
				config.mode or "objects",
				{
					{ value = "grid", label = "Grid" },
					{ value = "objects", label = "Auto-detect" },
					{ value = "rectangles", label = "Manual rectangles" },
				},
				y,
				function(value)
					assert(config.content ~= "tiles" or value == "grid", "Tiles use a grid")
					assert(
						value ~= "objects" or not next(config.roles or {}),
						"Use Drawn cuts to retain mixed uses, or choose a new page preset"
					)
					local wasGrid = config.mode == "grid"
					config.mode = value
					if value == "rectangles" then
						config.rectangles = U.copy(self.cuts)
						for i, cut in ipairs(config.rectangles) do
							cut.role = cut.role or (config.roles or {})[tostring(i)] or config.content
							assert(
								cut.role ~= "tiles",
								"Tiles use a grid; keep the grid and edit selected Objects or Animation cuts"
							)
						end
						config.roles, config.cutEdits = nil, nil
					elseif value == "grid" and not wasGrid then
						config.rectangles = nil
					end
					config.grid = config.grid or { w = 16, h = 16 }
					self:apply(config)
				end
			)
			if config.mode == "grid" then
				y = V.label(self.inspect, "Grid guesses are editable. Check the outlines before Import.", y, 42)
				for _, key in ipairs({ "w", "h", "marginX", "marginY", "spacingX", "spacingY" }) do
					y = e:field(
						self.inspect,
						({
							w = "Width",
							h = "Height",
							marginX = "Left margin",
							marginY = "Top margin",
							spacingX = "Gap X",
							spacingY = "Gap Y",
						})[key],
						(config.grid or {})[key] or 0,
						y,
						function(value)
							local number = assert(tonumber(value), "Enter whole pixels")
							config.grid = config.grid or {}
							config.grid[key] = number
							self:apply(config)
						end
					)
				end
				local suggestions = draft.plan
						and (if config.content == "animation"
							then draft.plan.report.frameProposals
							else draft.plan.report.gridProposals)[member]
					or {}
				if #suggestions > 1 then
					local choices = {}
					for i, proposal in ipairs(suggestions) do
						table.insert(choices, { value = i, label = proposal.grid.w .. " × " .. proposal.grid.h })
					end
					y = e:choice(self.inspect, "Suggestions", nil, choices, y, function(value)
						config.grid = U.copy(suggestions[value].grid)
						self:apply(config)
					end)
				end
			end
			if config.content then
				y = e:choice(
					self.inspect,
					"Collision",
					config.collision or draft.settings.rawCollision or "none",
					{ { value = "none", label = "None" }, { value = "suggested", label = "Suggested" } },
					y,
					function(value)
						config.collision = value
						self:apply(config)
					end
				)
				y = V.label(
					self.inspect,
					"Supplied collision is preserved. Select cuts to draw or clear their collision.",
					y,
					46
				)
				y = self:cutTools(y)
			end
		end
	end
	if self.advanced and not structured and config.content and next(self.selected) then
		y = e:heading(self.inspect, "Selected use", y)
		for _, role in ipairs({ "tiles", "objects", "animation", "skip" }) do
			y = e:sectionButton(self.inspect, role:sub(1, 1):upper() .. role:sub(2), y, function()
				self:apply(Recipe.use(config, self.cuts, self.gridCount or 0, self.selected, role))
			end)
		end
	end
	if self.advanced and not structured and config.content then
		y = e:sectionButton(self.inspect, "Use settings on all bare pages", y + 6, function()
			local settings = U.copy(draft.settings)
			settings.pages = settings.pages or {}
			local collision = {}
			for _, name in pairs(settings.collisionImages or {}) do
				collision[name] = true
			end
			for name, file in pairs(draft.members) do
				if
					name:lower():match("%.png$")
					and not draft.plan.report.structuredPages[name]
					and not collision[name]
					and pcall(PNG.header, file.bytes)
				then
					settings.pages[name] = U.copy(config)
				end
			end
			V.rebuild(e, draft, { settings = settings })
		end)
	end
	if config.content == "animation" or draft.plan and #(draft.plan.report.animations[member] or {}) > 0 then
		local animation = Recipe.animation(draft, member)
		y = e:heading(self.inspect, "Animation", y)
		y = e:choice(
			self.inspect,
			"Grouping",
			animation.group,
			{
				{ value = "all", label = "One clip" },
				{ value = "rows", label = "Each row" },
				{ value = "columns", label = "Each column" },
			},
			y,
			function(value)
				animation.group, animation.clips = value, {}
				config.animation = animation
				self.clip = nil
				self:apply(config)
			end
		)
		y = e:field(self.inspect, "FPS", math.floor(100000 / animation.ms) / 100, y, function(value)
			local fps = assert(tonumber(value), "Enter frames per second")
			assert(fps > 0 and fps <= 1000, "FPS must be greater than zero and at most 1000")
			animation.ms = math.max(1, math.floor(1000 / fps + 0.5))
			for _, clip in pairs(animation.clips) do
				clip.durations = nil
			end
			config.animation = animation
			self:apply(config)
		end)
		local clips = {}
		for _, report in ipairs(draft.plan.report.animations[member] or {}) do
			table.insert(clips, { value = report.key, label = report.name })
		end
		self.clip = self.clip or clips[1] and clips[1].value
		if self.clip then
			y = e:choice(self.inspect, "Clip", self.clip, clips, y, function(value)
				self.clip = value
				self.paused, self.previewSeconds = false, 0
				self.frame = 1
				self:inspector()
				self:film()
			end)
			local clip = animation.clips[self.clip]
			if clip then
				y = e:choice(
					self.inspect,
					"Playback",
					clip.loop or animation.loop,
					{
						{ value = "loop", label = "Loop" },
						{ value = "once", label = "Once" },
						{ value = "pingpong", label = "Ping-pong" },
					},
					y,
					function(value)
						clip.loop = value
						config.animation = animation
						self:apply(config)
					end
				)
				y = e:field(self.inspect, "Clip name", clip.name, y, function(value)
					clip.name = value
					config.animation = animation
					self:apply(config)
				end)
				if self.frame then
					y = e:field(
						self.inspect,
						"Frame ms",
						clip.durations and clip.durations[self.frame] or animation.ms,
						y,
						function(value)
							clip.durations = clip.durations or {}
							for i in ipairs(clip.order) do
								clip.durations[i] = clip.durations[i] or animation.ms
							end
							clip.durations[self.frame] = assert(tonumber(value), "Enter milliseconds")
							config.animation = animation
							self:apply(config)
						end
					)
				end
			end
		end
	end
	y = e:sectionButton(self.inspect, if self.advanced then "Fewer options" else "More options…", y + 8, function()
		self.advanced = not self.advanced
		self:inspector()
	end)
	if not self.advanced then
		return
	end
	y = e:sectionButton(self.inspect, "Existing image / recovery…", y + 8, function()
		V.binding(e, draft, member)
	end)
	y = e:sectionButton(self.inspect, "Collision source…", y, function()
		V.collision(e, draft, member)
	end)
	e:sectionButton(self.inspect, "Changes and conflicts…", y, function()
		V.details(e, draft)
	end)
end
function W:cutTools(y)
	local e = self.e
	y = e:sectionButton(self.inspect, "New cut", y, function()
		self:setMode("draw")
	end, self.canvas.mode == "draw")
	if self.canvas.mode == "draw" then
		y = self.V.label(
			self.inspect,
			"Drag a box around the new piece. Release to create it; then drag its yellow handles to adjust. Esc cancels.",
			y,
			74
		)
	elseif self.canvas.mode == "split-x" or self.canvas.mode == "split-y" then
		y = self.V.label(
			self.inspect,
			"Move the divider to the cut line, then click or drag and release. Esc cancels.",
			y,
			62
		)
	end
	if not next(self.selected) then
		local count = #self.cuts
		y = e:heading(self.inspect, count .. " cuts", y)
		self.cutListPage = math.clamp(self.cutListPage or 1, 1, math.max(1, math.ceil(count / 20)))
		for i = (self.cutListPage - 1) * 20 + 1, math.min(count, self.cutListPage * 20) do
			local cut = self.cuts[i]
			y = e:sectionButton(self.inspect, i .. ". " .. (cut.name or cut.w .. " × " .. cut.h), y, function()
				self.canvas.selected = { [i] = true }
				self:edit("select", self.canvas.selected)
				self.canvas:draw()
			end)
		end
		if count > 20 then
			y = e:sectionButton(self.inspect, "More cuts…", y, function()
				self.cutListPage = self.cutListPage % math.ceil(count / 20) + 1
				self:inspector()
			end)
		end
		return y
	end
	y = e:sectionButton(self.inspect, "All cuts", y, function()
		self.canvas.selected = {}
		self:edit("select", {})
		self.canvas:draw()
	end)
	if self.draft.cutReview then
		for i in pairs(self.selected) do
			if self.cuts[i].role == "tiles" then
				return self.V.label(
					self.inspect,
					"Tiles keep their grid identity. Draw an independent object cut here; grid changes belong in source reimport.",
					y,
					70
				)
			end
		end
	end
	y = e:heading(self.inspect, "Selected cut" .. (if U.count(self.selected) > 1 then "s" else ""), y)
	local first = next(self.selected)
	if U.count(self.selected) == 1 then
		y = e:field(self.inspect, "Name", self.cuts[first].name or "", y, function(value)
			self:edit("name", value)
		end)
		for _, item in ipairs({ { "Split horizontally", "split-y" }, { "Split vertically", "split-x" } }) do
			y = e:sectionButton(self.inspect, item[1], y, function()
				self:edit(item[2])
			end, self.canvas.mode == item[2])
		end
		y = self.V.label(
			self.inspect,
			"Drag the yellow edges or corners to adjust this cut. New cut keeps this one and adds another.",
			y,
			62
		)
		y = e:sectionButton(
			self.inspect,
			if self.precision then "Hide dimensions" else "Exact dimensions…",
			y,
			function()
				self.precision = not self.precision
				self:inspector()
			end
		)
		for _, key in ipairs(if self.precision then { "x", "y", "w", "h" } else {}) do
			y = e:field(
				self.inspect,
				({ x = "Left", y = "Top", w = "Width", h = "Height" })[key],
				self.cuts[first][key],
				y,
				function(value)
					local cut = self.cuts[first]
					local r = { x = cut.x, y = cut.y, w = cut.w, h = cut.h }
					r[key] = assert(tonumber(value), "Enter whole pixels")
					self:edit("resize", r)
				end
			)
		end
	else
		y = e:sectionButton(self.inspect, "Merge cuts", y, function()
			self:edit("merge")
		end)
	end
	for _, item in ipairs({ { "Set pivot", "pivot" }, { "Draw collision", "collision" } }) do
		y = e:sectionButton(self.inspect, item[1], y, function()
			self:setMode(item[2])
		end)
	end
	y = e:sectionButton(self.inspect, "No collision", y, function()
		self:edit("none")
	end)
	y = e:sectionButton(self.inspect, "Remove cut", y, function()
		self:edit("delete")
	end)
	return y
end
function W:cutInspector()
	local y = self.e:heading(self.inspect, "Edit cuts", 0)
	y = self.V.label(self.inspect, "Saved artwork · no upload needed", y, 32)
	y = self:cutTools(y)
	if self.draft.plan.report.affectedUses > 0 then
		for _, effect in ipairs(self.draft.plan.report.affected) do
			y = self.V.label(self.inspect, effect.name .. " · updates " .. effect.uses .. " existing uses", y, 36)
		end
	end
	y = self.e:sectionButton(self.inspect, "Refresh project", y, function()
		self.e.c:refreshCutReview(self.draft.id)
		self.selected = {}
		self:refresh()
	end)
	local reports = self.draft.plan.report.animations[self.member] or {}
	if #reports > 0 then
		local choices = {}
		for _, report in ipairs(reports) do
			table.insert(choices, { value = report.key, label = report.name })
		end
		self.clip = self.clip or reports[1].key
		y = self.e:choice(self.inspect, "Preview clip", self.clip, choices, y, function(value)
			self.clip = value
			self.paused, self.previewSeconds = false, 0
			self:inspector()
			self:film()
		end)
		local clip = self.draft.plan.library.slices[self.clip].clip
		local function editClip(changed)
			for i, cut in ipairs(self.cuts) do
				if cut.id == self.clip then
					self.e.c:editCutReview(self.draft.id, { [i] = true }, "clip", changed)
					self:refresh()
					return
				end
			end
		end
		y = self.e:field(self.inspect, "FPS", math.floor(100000 / clip.frames[1].ms) / 100, y, function(value)
			local fps = assert(tonumber(value), "Enter frames per second")
			assert(fps > 0 and fps <= 1000, "FPS must be 0–1000")
			local changed = U.copy(clip)
			for _, frame in ipairs(changed.frames) do
				frame.ms = math.max(1, math.floor(1000 / fps + 0.5))
			end
			editClip(changed)
		end)
		y = self.e:choice(
			self.inspect,
			"Playback",
			clip.loop,
			{
				{ value = "loop", label = "Loop" },
				{ value = "once", label = "Once" },
				{ value = "pingpong", label = "Ping-pong" },
			},
			y,
			function(value)
				local changed = U.copy(clip)
				changed.loop = value
				editClip(changed)
			end
		)
		if self.frame and clip.frames[self.frame] then
			self.e:field(self.inspect, "Frame ms", clip.frames[self.frame].ms, y, function(value)
				local changed = U.copy(clip)
				changed.frames[self.frame].ms = assert(tonumber(value), "Enter milliseconds")
				editClip(changed)
			end)
		end
	end
end
function W:stopPlayback()
	if self.playConnection then
		self.playConnection:Disconnect()
		self.playConnection = nil
	end
	if self.playback then
		self.playback:destroy()
		self.playback = nil
	end
end
function W:film()
	self:stopPlayback()
	clear(self.filmPanel)
	local draft, member, e = self.draft, self.member, self.e
	if not draft.members or not member then
		return
	end
	local reports = draft.plan and draft.plan.report.animations[member] or {}
	local report
	for _, entry in ipairs(reports) do
		if entry.key == self.clip or not self.clip then
			report = entry
			break
		end
	end
	self.filmPanel.Visible = report ~= nil
	local findingsHeight = self.findingsHeight or 0
	self.canvasHost.Size = UDim2.new(1, 0, 1, -36 - findingsHeight - (if report then 206 else 0))
	self.filmPanel.Position = UDim2.new(0, 0, 1, -findingsHeight - 206)
	if not report then
		return
	end
	self.clip = report.key
	local strip = panel(self.filmPanel, UDim2.fromOffset(0, 72), UDim2.new(1, -186, 1, -72))
	strip.AutomaticCanvasSize = Enum.AutomaticSize.None
	strip.CanvasSize = UDim2.fromOffset(#report.frames * 64, 70)
	local animation
	if draft.cutReview then
		local order, durations = {}, {}
		for _, f in ipairs(report.frames) do
			table.insert(order, f.slice)
			table.insert(durations, f.ms)
		end
		animation = {
			ms = durations[1],
			clips = { [report.key] = { order = order, durations = durations, loop = report.loop } },
		}
	else
		animation = Recipe.animation(draft, member)
	end
	local clip = animation.clips[report.key]
	local function applyClip(changed)
		if draft.cutReview then
			local frames = {}
			for i, slice in ipairs(changed.order) do
				table.insert(frames, { slice = slice, ms = changed.durations and changed.durations[i] or animation.ms })
			end
			for i, cut in ipairs(self.cuts) do
				if cut.id == report.key then
					e.c:editCutReview(draft.id, { [i] = true }, "clip", { frames = frames, loop = changed.loop })
					self:refresh()
					return
				end
			end
			return
		end
		animation.clips[report.key] = changed
		local config = Recipe.config(draft, member)
		config.animation = animation
		self:apply(config)
	end
	local function move(to)
		local from = self.frame or 1
		to = math.clamp(to, 1, #clip.order)
		self.frame = to
		applyClip(Recipe.moveFrame(clip, from, to))
	end
	self.moveFrame, self.strip = move, strip
	local play = e:button(
		self.filmPanel,
		if self.paused then "Play" else "Pause",
		UDim2.fromOffset(0, 0),
		UDim2.fromOffset(64, 28),
		function()
			self.paused = not self.paused
			self:film()
		end
	)
	e:tooltip(play, "Preview locally before importing. No upload or scene placement.")
	local host = node("Frame", self.filmPanel, {
		Position = UDim2.new(1, -178, 0, 24),
		Size = UDim2.fromOffset(170, 170),
		BackgroundColor3 = Color3.fromRGB(34, 37, 43),
		BorderSizePixel = 0,
	})
	text(self.filmPanel, "Animation preview", UDim2.new(1, -178, 0, 0), UDim2.fromOffset(170, 24))
	local ok, preview = pcall(
		Preview.present,
		host,
		draft.plan.library.slices,
		report.frames,
		report.loop,
		function(slice)
			if draft.cutReview then
				return Library.static(draft.plan.library, slice)
			end
			local p = slice.pixels
			self.previewImages = self.previewImages or {}
			local source = self.previewImages[p.page]
			if not source then
				local sourceMember
				local record = self.V.source(draft)
				for key, pageId in pairs(record and record.pages or {}) do
					if pageId == p.page then
						sourceMember = Facts.parse(key)[2]
						break
					end
				end
				assert(sourceMember, "Preview source page is missing")
				local image, width, height =
					Adapter.preview(draft.members[sourceMember], nil, draft.analysis:image(sourceMember))
				source = { image = image, width = width, height = height }
				self.previewImages[p.page] = source
			end
			local sx, sy = source.image.Size.X / source.width, source.image.Size.Y / source.height
			return {
				content = Content.fromObject(source.image),
				rect = { x = p.rect.x * sx, y = p.rect.y * sy, w = p.rect.w * sx, h = p.rect.h * sy },
			}
		end
	)
	if ok then
		self.playback = preview
		self.previewSeconds = self.previewSeconds or 0
		preview:step(self.previewSeconds)
		self.playConnection = RunService.Heartbeat:Connect(function(dt)
			if self.paused then
				return
			end
			self.previewSeconds += dt
			local stepped, problem = pcall(preview.step, preview, self.previewSeconds)
			if not stepped then
				self:stopPlayback()
				e.c:status(tostring(problem))
			end
		end)
	else
		text(host, "Preview unavailable: " .. tostring(preview), UDim2.fromOffset(4, 4), UDim2.new(1, -8, 1, -8))
	end
	e:button(self.filmPanel, "Earlier", UDim2.fromOffset(68, 0), UDim2.fromOffset(62, 28), function()
		move((self.frame or 1) - 1)
	end)
	e:button(self.filmPanel, "Later", UDim2.fromOffset(134, 0), UDim2.fromOffset(62, 28), function()
		move((self.frame or 1) + 1)
	end)
	e:button(self.filmPanel, "Remove frame", UDim2.fromOffset(0, 36), UDim2.fromOffset(100, 28), function()
		assert(#clip.order > 1, "Keep at least one frame")
		table.remove(clip.order, self.frame or 1)
		if clip.durations then
			table.remove(clip.durations, self.frame or 1)
		end
		self.frame = 1
		applyClip(clip)
	end)
	e:button(self.filmPanel, "Add selected", UDim2.fromOffset(104, 36), UDim2.fromOffset(92, 28), function()
		local selected = U.keys(self.selected)
		table.sort(selected)
		for _, index in ipairs(selected) do
			table.insert(clip.order, if draft.cutReview then self.cuts[index].id else index)
			if clip.durations then
				table.insert(clip.durations, animation.ms)
			end
		end
		applyClip(clip)
	end)
	for i, frame in ipairs(report.frames) do
		local button = e:button(
			strip,
			tostring(i),
			UDim2.fromOffset((i - 1) * 64, 0),
			UDim2.fromOffset(60, 68),
			function()
				self.frame, self.selected = i, if frame.index then { [frame.index] = true } else {}
				self.paused = true
				self.previewSeconds = 0
				for previous = 1, i - 1 do
					self.previewSeconds += report.frames[previous].ms / 1000
				end
				if self.playback then
					self.playback:show(i)
				end
				play.Text = "Play"
				self.canvas.selected = self.selected
				self.canvas:draw()
				self:inspector()
			end,
			self.frame == i
		)
		button.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				self.frameDrag = { from = i, x = e.widget:GetRelativeMousePosition().X, move = move, strip = strip }
			end
		end)
		local cut = self.cuts[frame.index]
		if cut and self.canvas.image then
			local size = self.canvas.image.Size
			node("ImageLabel", button, {
				Position = UDim2.fromOffset(4, 2),
				Size = UDim2.fromOffset(52, 44),
				BackgroundTransparency = 1,
				ImageContent = Content.fromObject(self.canvas.image),
				ImageRectOffset = Vector2.new(cut.x * size.X / self.canvas.width, cut.y * size.Y / self.canvas.height),
				ImageRectSize = Vector2.new(cut.w * size.X / self.canvas.width, cut.h * size.Y / self.canvas.height),
				ScaleType = Enum.ScaleType.Fit,
				ResampleMode = Enum.ResamplerMode.Pixelated,
			})
		end
		text(button, frame.ms .. " ms", UDim2.fromOffset(2, 48), UDim2.fromOffset(56, 18))
	end
end
function W:saveCuts()
	local draft = self.draft
	if os.clock() - draft.plan.created > 240 then
		local report = U.copy(draft.plan.report)
		local delta = U.diff(draft.baseline.library, draft.plan.library)
		self.e.c:refreshCutReview(draft.id)
		if
			not U.equal(report, draft.plan.report)
			or not U.equal(delta, U.diff(draft.baseline.library, draft.plan.library))
		then
			self:refresh()
			self.status.Text = "Project changed. Review the updated effects, then Save cuts again."
			return false
		end
	end
	self.e.c:applyImport(draft.id, draft.plan.digest)
	return true
end
function W:job()
	local c = self.e.c
	return self.draft.job or c.importJobs and c.importJobs.entries[self.draft.id]
end
function W:progress()
	local draft, c = self.draft, self.e.c
	if draft.cutReview then
		self.import.Text = "Save cuts"
		self.import.Active = draft.plan ~= nil
		self.status.Text = if draft.plan.report.affectedUses > 0
			then "Save updates " .. draft.plan.report.affectedUses .. " existing map / animation uses."
			elseif
				draft.cutState.preserved > 0
			then "New pieces added. Existing placements and animation references stay unchanged."
			else "Edit saved cuts. No file selection or upload. Save is one Undo step."
		return
	end
	local job = self:job()
	if job and job.state == "complete" and not self.closing then
		self.closing = true
		task.defer(function()
			if not self.ended and self.e.modal == self.modal then
				self.e:closeDialog()
			end
		end)
	end
	local ready = draft.plan and draft.plan.report.upload and draft.plan.report.upload.ready
	local step = nextStep(job)
	self.import.Text = if job and job.state == "complete"
		then "Done"
		elseif Jobs.locked(job) then "Importing…"
		elseif step then step
		else if draft.importId then "Reimport" else "Import"
	self.import.Active = not Jobs.locked(job)
		and (ready == true or step ~= nil or job ~= nil and job.state == "complete")
	self.import.AutoButtonColor = self.import.Active
	self.status.Text = if job
		then string.format(
			"%s · %d / %d parts · %s",
			job.state,
			job.completed or 0,
			job.total or 0,
			job.message or ""
		)
		elseif draft.problem then draft.problem
		elseif ready then "Ready. Import publishes exact pixels, then adds the collection in one Undo step."
		else "Choose each page’s use and resolve its findings. Nothing is placed until publishing succeeds."
	if c.importJobs and not c.importJobs.entries[draft.id] and not c.importDrafts[draft.id] then
		self.status.Text = "Import finished"
	end
end
function W:refresh()
	if self.ended then
		return
	end
	self:progress()
	if not self.draft.members then
		return
	end
	clear(self.pages)
	local y = 0
	for _, member in ipairs(U.keys(self.draft.members)) do
		local excluded = (self.draft.settings.exclude or {})[member]
		local png = member:lower():match("%.png$")
		local button = self.e:button(
			self.pages,
			(if excluded then "Excluded: " else "") .. (self.draft.members[member].name or member),
			UDim2.fromOffset(4, y),
			UDim2.new(1, -8, 0, 42),
			function()
				self.member, self.selected, self.clip = member, {}, nil
				self.paused, self.previewSeconds = false, 0
				self:refresh()
			end,
			self.member == member
		)
		button.TextWrapped = true
		self.e:tooltip(button, member)
		y += 46
		if png and not self.member then
			self.member = member
		end
	end
	if not self.member then
		return
	end
	local valid, header
	if self.draft.cutReview then
		valid, header = true, self.draft.plan.library.pages[self.member]
	else
		valid, header = pcall(PNG.header, self.draft.members[self.member].bytes)
	end
	clear(self.findings)
	local yIssue = 0
	local excluded = (self.draft.settings.exclude or {})[self.member]
	if self.advanced and not self.draft.cutReview then
		self.e:sectionButton(self.findings, if excluded then "Include page" else "Exclude page", 0, function()
			local settings = U.copy(self.draft.settings)
			settings.exclude = settings.exclude or {}
			settings.exclude[self.member] = if excluded then nil else true
			self.V.rebuild(self.e, self.draft, { settings = settings })
		end)
		yIssue = 34
	end
	for _, issue in ipairs(self.draft.plan and self.draft.plan.report.issues or {}) do
		if (issue.member == self.member or not issue.member) and issue.code ~= "upload-pending" then
			yIssue = self.V.label(self.findings, issue.message, yIssue, 54)
		end
	end
	self.findingsHeight = if yIssue > 0 then math.min(100, yIssue) else 0
	self.findings.Visible = yIssue > 0
	self.findings.Position = UDim2.new(0, 0, 1, -self.findingsHeight)
	self.findings.Size = UDim2.new(1, 0, 0, self.findingsHeight)
	if not valid then
		clear(self.inspect)
		self.canvas.art.Visible = false
		text(
			self.inspect,
			"Metadata or unreadable PNG: inspect source mappings and findings.",
			UDim2.fromOffset(8, 8),
			UDim2.new(1, -16, 0, 70)
		)
		return
	end
	self.canvas.art.Visible = true
	self.cuts, self.gridCount = Recipe.cuts(self.draft, self.member)
	if self.draft.ui.focusSlice then
		for i, cut in ipairs(self.cuts) do
			if cut.id == self.draft.ui.focusSlice then
				self.selected = { [i] = true }
				break
			end
		end
		self.draft.ui.focusSlice = nil
	end
	for index in pairs(self.selected) do
		if not self.cuts[index] then
			self.selected[index] = nil
		end
	end
	self.canvas.gridCount = self.gridCount
	self.canvas:set(self.draft, self.member, self.cuts, self.selected)
	self.pageTitle.Text = (header.name or self.member)
		.. " · "
		.. header.width
		.. " × "
		.. header.height
		.. " · "
		.. #self.cuts
		.. " cuts · "
		.. U.count(self.selected)
		.. " selected"
	self:inspector()
	self:film()
end
function W.show(e, draft, V)
	if draft.ui and draft.ui.workspace and not draft.ui.workspace.ended then
		draft.ui.workspace:refresh()
		return
	end
	draft.ui = draft.ui or { page = 1 }
	V.own(e, draft)
	local self = setmetatable({ e = e, draft = draft, V = V, selected = {}, member = draft.ui.member }, W)
	draft.ui.workspace = self
	local function cleanup()
		self.ended = true
		if e.cutWorkspace == self then
			e.cutWorkspace = nil
		end
		draft.ui.member = self.member
		self:stopPlayback()
		for _, source in pairs(self.previewImages or {}) do
			source.image:Destroy()
		end
		if self.canvas then
			self.canvas:destroy()
		end
		if self.disconnect then
			self.disconnect()
		end
		if self.frameConnection then
			self.frameConnection:Disconnect()
		end
	end
	self.modal = e:dialog(
		if draft.cutReview then "Edit artwork cuts" elseif draft.importId then "Reimport artwork" else "Import artwork",
		function(body, close)
			body.AutomaticCanvasSize = Enum.AutomaticSize.None
			self.pageTitle = text(body, "Choose artwork", UDim2.fromOffset(8, 0), UDim2.new(1, -16, 0, 28))
			self.import = e:button(body, "Import", UDim2.new(1, -164, 1, -48), UDim2.fromOffset(156, 40), function()
				if draft.cutReview then
					if self:saveCuts() then
						close()
					end
					return
				end
				local job = self:job()
				if job and job.state == "complete" then
					close()
					return
				end
				if nextStep(job) then
					if job.state == "reconcile" then
						V.reconcile(e, draft)
					else
						e.c:resumeImportJob(draft.id, job.state == "failed")
						self:progress()
					end
					return
				end
				assert(
					draft.plan and draft.plan.report.upload and draft.plan.report.upload.ready,
					"Resolve the findings first"
				)
				e.c:startImportJob(draft.id, draft.plan.digest, draft.ui.creator or e.c.uploadCreator)
				self:progress()
			end)
			self.import.BackgroundColor3 = Color3.fromRGB(38, 103, 186)
			self.import.TextSize = 18
			local creator = draft.ui.creator or e.c.uploadCreator
			if not draft.cutReview then
				e:button(
					body,
					creator and ("Publish to " .. creator.type .. " " .. creator.id) or "Choose creator",
					UDim2.new(0, 8, 1, -80),
					UDim2.fromOffset(220, 26),
					function()
						e:choose(
							"Upload creator",
							{ { value = "User", label = "User" }, { value = "Group", label = "Group" } },
							creator and creator.type,
							function(kind)
								e:form(
									"Upload creator",
									{ { "Creator ID", creator and creator.id or "" } },
									function(values)
										draft.ui.creator = {
											type = kind,
											id = assert(tonumber(values["Creator ID"]), "Enter a creator ID"),
										}
										V.show(e, draft)
									end
								)
							end
						)
					end
				)
			end
			local side = if U.count(draft.members or {}) > 1 then 0.17 else 0
			self.pages = panel(body, UDim2.fromOffset(0, 36), UDim2.new(side, -6, 1, -128))
			self.pages.Visible = side > 0
			self.inspect = panel(body, UDim2.new(0.74, 6, 0, 36), UDim2.new(0.26, -6, 1, -128))
			local center = node("Frame", body, {
				Position = UDim2.new(side, 0, 0, 36),
				Size = UDim2.new(0.74 - side, 0, 1, -128),
				BackgroundTransparency = 1,
			})
			local canvasHost = node(
				"Frame",
				center,
				{ Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 1, -248), BackgroundTransparency = 1 }
			)
			self.canvasHost = canvasHost
			self.canvas = Canvas.new(e, canvasHost, function(action, value)
				self:edit(action, value)
			end)
			self.canvas.onError = function(message)
				self.status.Text = message
			end
			e:button(center, "Select", UDim2.fromOffset(0, 0), UDim2.fromOffset(64, 26), function()
				self:setMode("select")
			end)
			e:button(center, "Undo", UDim2.fromOffset(68, 0), UDim2.fromOffset(56, 26), function()
				self:history("undo")
			end)
			e:button(center, "Redo", UDim2.fromOffset(128, 0), UDim2.fromOffset(56, 26), function()
				self:history("redo")
			end)
			e:button(center, "Fit", UDim2.new(4 / 6, 0, 0, 0), UDim2.new(1 / 6, -3, 0, 26), function()
				self.canvas:setZoom("fit")
			end)
			e:button(center, "Zoom", UDim2.new(5 / 6, 0, 0, 0), UDim2.new(1 / 6, -3, 0, 26), function()
				e:choose(
					"Zoom",
					{
						{ value = 1, label = "100%" },
						{ value = 2, label = "200%" },
						{ value = 4, label = "400%" },
						{ value = 8, label = "800%" },
						{ value = 16, label = "1600%" },
					},
					self.canvas.zoom,
					function(value)
						self.canvas:setZoom(value)
					end
				)
			end)
			self.filmPanel = node(
				"Frame",
				center,
				{ Position = UDim2.new(0, 0, 1, -206), Size = UDim2.new(1, 0, 0, 206), BackgroundTransparency = 1 }
			)
			self.findings = panel(center, UDim2.new(0, 0, 1, -88), UDim2.new(1, 0, 0, 88))
			self.status = text(body, "", UDim2.new(0, 8, 1, -46), UDim2.new(1, -288, 0, 42))
			e:button(body, "Cancel", UDim2.new(1, -272, 1, -44), UDim2.fromOffset(96, 32), function()
				e.c:cancelImport(draft.id)
				close()
			end)
			self.disconnect = e.c:onChange(function(_, kind)
				if kind == "imports" and not self.ended then
					self:progress()
				end
			end)
			self.frameConnection = UserInputService.InputEnded:Connect(function(input)
				if input.UserInputType ~= Enum.UserInputType.MouseButton1 or not self.frameDrag then
					return
				end
				local drag = self.frameDrag
				self.frameDrag = nil
				local pointer = e.widget:GetRelativeMousePosition()
				if math.abs(pointer.X - drag.x) < 6 or not drag.strip.Parent then
					return
				end
				local x = pointer.X
					- (drag.strip.AbsolutePosition.X - e.root.AbsolutePosition.X)
					+ drag.strip.CanvasPosition.X
				self.frame = drag.from
				e:run(function()
					drag.move(math.floor(x / 64) + 1)
				end)
			end)
			self:refresh()
		end,
		1240,
		850,
		cleanup
	)
	if not self.ended then
		e.cutWorkspace = self
	end
end
function W.extend(V)
	V.details = V.show
	V.show = function(e, draft)
		W.show(e, draft, V)
	end
	-- An uncertain receipt may already be a Roblox asset, so it is never uploaded again blindly.
	function V.reconcile(e, draft)
		e:dialog("Reconcile uploads", function(body)
			local y =
				V.label(body, "Roblox may already hold these parts. Enter each one's image ID from Creator Hub.", 0, 42)
			for _, receipt in ipairs(draft.uploadResult and draft.uploadResult.receipts or {}) do
				if receipt.outcome == "uncertain" or receipt.outcome == "pending" then
					y = e:sectionButton(body, "Reconcile " .. receipt.member .. " · " .. receipt.part, y, function()
						e:form("Verify existing upload from Creator Hub", { { "Image asset ID", "" } }, function(values)
							local number = values["Image asset ID"]:match("^%s*(%d+)%s*$")
							assert(number, "Enter the existing image asset ID, not a new upload")
							e.c:uploadImport(
								draft.id,
								draft.plan.digest,
								draft.plan.report.upload.digest,
								draft.job.creator,
								{ reconcile = { key = receipt.key, image = "rbxassetid://" .. number } }
							)
							V.show(e, draft)
						end, "Verify source pixels")
					end)
				end
			end
			e:sectionButton(body, "Back to import review", y + 8, function()
				V.show(e, draft)
			end)
		end, 640, 420)
	end
end
return W
