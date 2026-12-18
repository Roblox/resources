-- The canvas in Import review that shows a source image and its cuts. It holds only view state:
-- the selection, the zoom and the gesture in progress. The cuts that a person accepts are kept in
-- the import's settings (see ImportRecipe.luau), not here.
local RunService = game:GetService("RunService")

local U = require(script.Parent.Parent.Shared.Util)
local Adapter = require(script.Parent.IntakeAdapter)
local Jobs = require(script.Parent.ImportJobs)
local Canvas = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Canvas.__index = Canvas
local function node(class, parent, props)
	local item = Instance.new(class)
	for key, value in pairs(props or {}) do
		item[key] = value
	end
	if item:IsA("GuiObject") then
		-- Dialogs use global stacking; preserve the canvas's relative image/input layers.
		item:SetAttribute(
			"Studio2DDialogLayer",
			props and props.ZIndex or parent:GetAttribute("Studio2DDialogLayer") or 0
		)
	end
	item.Parent = parent
	return item
end
Canvas.node = node
function Canvas.new(editor, parent, action)
	local self = setmetatable(
		{ editor = editor, action = action, connections = {}, mode = "select", cuts = {}, selected = {}, zoom = 1 },
		Canvas
	)
	self.scroll = node("ScrollingFrame", parent, {
		Name = "PixelCanvas",
		Size = UDim2.fromScale(1, 1),
		CanvasSize = UDim2.new(),
		BorderSizePixel = 0,
		BackgroundColor3 = Color3.fromRGB(28, 31, 38),
		ScrollBarThickness = 6,
	})
	self.art = node(
		"ImageLabel",
		self.scroll,
		{ Name = "SourcePixels", BackgroundTransparency = 1, ResampleMode = Enum.ResamplerMode.Pixelated, ZIndex = 1 }
	)
	self.detail = node("ImageLabel", self.art, {
		Name = "ExactPixels",
		BackgroundTransparency = 1,
		ResampleMode = Enum.ResamplerMode.Pixelated,
		Visible = false,
		ZIndex = 2,
	})
	self.outlines = node("Frame", self.art, { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 3 })
	self.hit = node(
		"TextButton",
		self.art,
		{ Text = "", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 4, AutoButtonColor = false }
	)
	local function connect(event, fn)
		table.insert(self.connections, event:Connect(fn))
	end
	connect(self.hit.InputBegan, function(input)
		editor:attempt(function()
			self:begin(input)
		end, function()
			self:abortGesture()
		end)
	end)
	connect(editor.widget.WindowFocusReleased, function()
		self:endGesture()
		self:draw()
	end)
	connect(self.scroll:GetPropertyChangedSignal("CanvasPosition"), function()
		self:detailSoon()
		self:draw()
	end)
	connect(self.scroll:GetPropertyChangedSignal("AbsoluteSize"), function()
		if self.fit then
			self:setZoom("fit")
		else
			self:detailSoon()
		end
	end)
	connect(RunService.Heartbeat, function()
		if
			(self.drag or self.mode == "split-x" or self.mode == "split-y")
			and (not self.lastDragDraw or os.clock() - self.lastDragDraw > 0.025)
		then
			self.lastDragDraw = os.clock()
			editor:attempt(function()
				self:draw()
			end, function()
				self:abortGesture()
			end)
		end
		if self.detailPending and os.clock() >= self.detailPending then
			self.detailPending = nil
			editor:run(function()
				self:updateDetail()
			end)
		end
	end)
	return self
end
function Canvas:endGesture()
	local drag = self.drag
	self.drag = nil
	if self.releaseConnection then
		self.releaseConnection:Disconnect()
		self.releaseConnection = nil
	end
	return drag
end
function Canvas:setMode(mode)
	self:endGesture()
	self.mode = mode
	self:draw()
end
function Canvas:abortGesture()
	self:endGesture()
	self.mode = "select"
	-- No pointer sampling is needed to restore accepted outlines. Do not let a
	-- secondary drawing failure replace the gesture's original diagnostic.
	pcall(self.draw, self)
end
function Canvas:editable(index)
	if self.readOnly then
		return false
	end
	local cut = self.cuts[index]
	if not cut or cut.role == "tiles" then
		return false
	end
	if index <= (self.gridCount or 0) then
		local config = (self.draft.settings.pages or {})[self.member] or {}
		return ((config.roles or {})[tostring(index)] or config.content) ~= "tiles"
	end
	return true
end
function Canvas:begin(input)
	if
		input.UserInputType ~= Enum.UserInputType.MouseButton1
		or not self.draft
		or self.draft.busy
		or Jobs.locked(self.draft.job)
		or self.applying
		or self.ended
	then
		return
	end
	self:endGesture()
	local x, y = self:pointer()
	self.drag = { x = x, y = y, input = input, mode = self.mode }
	if self.mode == "select" and U.count(self.selected) == 1 then
		local index = next(self.selected)
		local r, margin = self.cuts[index], 7 / self.zoom
		if
			self:editable(index)
			and x >= r.x - margin
			and x <= r.x + r.w + margin
			and y >= r.y - margin
			and y <= r.y + r.h + margin
		then
			local mx, my = math.min(margin, r.w / 3), math.min(margin, r.h / 3)
			local edges = {
				left = math.abs(x - r.x) <= mx,
				right = math.abs(x - r.x - r.w) <= mx,
				top = math.abs(y - r.y) <= my,
				bottom = math.abs(y - r.y - r.h) <= my,
			}
			if edges.left or edges.right or edges.top or edges.bottom then
				self.drag.resize = { rect = U.copy(r), edges = edges }
			end
		end
	end
	-- A Studio widget owns this InputObject; game-wide InputEnded may never arrive.
	self.releaseConnection = input.Changed:Connect(function()
		self.editor:attempt(function()
			if input.UserInputState == Enum.UserInputState.End then
				self:finish(false)
			elseif input.UserInputState == Enum.UserInputState.Cancel then
				self:finish(true)
			end
		end, function()
			self:abortGesture()
		end)
	end)
	self:draw()
end
function Canvas:previewRect()
	if not self.drag then
		return nil
	end
	local x, y = self:pointer()
	if self.drag.resize then
		return self:resized(self.drag.resize, x, y)
	end
	return {
		x = math.min(self.drag.x, x),
		y = math.min(self.drag.y, y),
		w = math.abs(x - self.drag.x),
		h = math.abs(y - self.drag.y),
	}
end
function Canvas:finish(cancel)
	local start = self:endGesture()
	if not start or self.ended then
		return
	end
	if cancel then
		self:draw()
		return
	end
	local x, y = self:pointer()
	local r =
		{ x = math.min(start.x, x), y = math.min(start.y, y), w = math.abs(x - start.x), h = math.abs(y - start.y) }
	local mode, action, value = start.mode, nil, nil
	if start.resize then
		if (r.w + r.h) * self.zoom <= 4 then
			self:draw()
			return
		end
		action, value = "resize", self:resized(start.resize, x, y)
	elseif mode == "split-x" or mode == "split-y" then
		local cut = assert(self.cuts[next(self.selected)], "Select one cut to split")
		action, value =
			mode,
			if mode == "split-x"
				then math.clamp(x, cut.x + 1, cut.x + cut.w - 1)
				else math.clamp(y, cut.y + 1, cut.y + cut.h - 1)
	elseif mode == "draw" or mode == "collision" or mode == "resize" then
		if r.w <= 0 or r.h <= 0 then
			self:draw()
			return
		end
		action, value = mode, r
	elseif mode == "pivot" then
		action, value = "pivot", { x = x, y = y }
	else
		local selected = if self.editor:modifier("shift", start.input) then U.copy(self.selected) else {}
		if r.w * self.zoom > 4 or r.h * self.zoom > 4 then
			for i, cut in ipairs(self.cuts) do
				if cut.x < r.x + r.w and cut.x + cut.w > r.x and cut.y < r.y + r.h and cut.y + cut.h > r.y then
					selected[i] = true
				end
			end
		else
			local best, area
			for i, cut in ipairs(self.cuts) do
				if
					x >= cut.x
					and x < cut.x + cut.w
					and y >= cut.y
					and y < cut.y + cut.h
					and (not area or cut.w * cut.h < area)
				then
					best, area = i, cut.w * cut.h
				end
			end
			if best then
				selected[best] = if selected[best] then nil else true
			end
		end
		self.selected = selected
		action, value = "select", selected
	end
	self.mode, self.applying = "select", true
	self.editor:run(function()
		local ok, problem = pcall(function()
			if not self.ended then
				self.action(action, value)
				self:draw()
			end
		end)
		self.applying = nil
		if not ok then
			self:abortGesture()
		end
		if not ok and self.onError then
			self.onError(tostring(problem):match("^[^\n]+") or tostring(problem))
		end
		assert(ok, problem)
	end)
end
function Canvas:resized(handle, x, y)
	local r, edge = handle.rect, handle.edges
	local left, top, right, bottom = r.x, r.y, r.x + r.w, r.y + r.h
	if edge.left then
		left = math.min(x, right - 1)
	elseif edge.right then
		right = math.max(x, left + 1)
	end
	if edge.top then
		top = math.min(y, bottom - 1)
	elseif edge.bottom then
		bottom = math.max(y, top + 1)
	end
	return { x = left, y = top, w = right - left, h = bottom - top }
end
function Canvas:pointer()
	local p = self.editor.widget:GetRelativeMousePosition()
		- (self.art.AbsolutePosition - self.editor.root.AbsolutePosition)
	return math.clamp(math.floor(p.X / self.zoom), 0, self.width),
		math.clamp(math.floor(p.Y / self.zoom), 0, self.height)
end
function Canvas:set(draft, member, cuts, selected)
	self:endGesture()
	self.draft, self.cuts, self.selected = draft, cuts, selected or {}
	self.readOnly = not draft.cutReview and draft.plan and draft.plan.report.structuredPages[member] ~= nil
	if draft.cutReview then
		if self.member ~= member then
			self:releaseImages()
			self.member = member
			local page = draft.plan.library.pages[member]
			self.width, self.height = page.width, page.height
			self.bound = node("Frame", self.art, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
			for _, part in
				pairs(
					page.parts or { { image = page.image, rect = { x = 0, y = 0, w = page.width, h = page.height } } }
				)
			do
				local r = part.rect
				node("ImageLabel", self.bound, {
					Image = part.image or "",
					BackgroundTransparency = 1,
					Position = UDim2.fromScale(r.x / page.width, r.y / page.height),
					Size = UDim2.fromScale(r.w / page.width, r.h / page.height),
					ResampleMode = Enum.ResamplerMode.Pixelated,
				})
			end
			self:setZoom("fit")
		end
		self:draw()
		return
	end
	if self.member ~= member then
		self:releaseImages()
		self.member = member
		local source = draft.analysis:image(member)
		self.image, self.width, self.height = Adapter.preview(draft.members[member], nil, source)
		self.art.ImageContent = Content.fromObject(self.image)
		self:setZoom("fit")
	end
	self:draw()
end
function Canvas:setZoom(value)
	if not self.width then
		return
	end
	self.fit = value == "fit"
	self.zoom = if self.fit
		then math.min(
			32,
			math.max(64, self.scroll.AbsoluteSize.X - 12) / self.width,
			math.max(64, self.scroll.AbsoluteSize.Y - 12) / self.height
		)
		else math.clamp(value, 0.125, 32)
	self.art.Size = UDim2.fromOffset(self.width * self.zoom, self.height * self.zoom)
	self.scroll.CanvasSize = UDim2.fromOffset(self.width * self.zoom, self.height * self.zoom)
	self:detailSoon()
	self:draw()
end
function Canvas:detailSoon()
	self.detailPending = os.clock() + 0.12
end
function Canvas:updateDetail()
	if self.ended or not self.draft or not self.draft.members or self.draft.cutReview then
		return
	end
	if self.zoom < 1 or self.width <= 1024 and self.height <= 1024 then
		self.detail.Visible = false
		return
	end
	local p = self.scroll.CanvasPosition
	local x, y =
		math.clamp(math.floor(p.X / self.zoom), 0, self.width - 1),
		math.clamp(math.floor(p.Y / self.zoom), 0, self.height - 1)
	local rect = { x = x, y = y, w = math.min(1024, self.width - x), h = math.min(1024, self.height - y) }
	self.detail.Position = UDim2.fromOffset(x * self.zoom, y * self.zoom)
	self.detail.Size = UDim2.fromOffset(rect.w * self.zoom, rect.h * self.zoom)
	if U.equal(rect, self.detailRect) then
		self.detail.Visible = true
		return
	end
	if self.detailImage then
		self.detailImage:Destroy()
		self.detailImage = nil
	end
	self.detailRect = nil
	self.detailImage = Adapter.preview(self.draft.members[self.member], rect, self.draft.analysis:image(self.member))
	self.detail.ImageContent = Content.fromObject(self.detailImage)
	self.detail.Position = UDim2.fromOffset(x * self.zoom, y * self.zoom)
	self.detail.Size = UDim2.fromOffset(rect.w * self.zoom, rect.h * self.zoom)
	self.detail.Visible, self.detailRect = true, rect
end
function Canvas:draw()
	if self.ended or not self.width then
		return
	end
	for _, child in ipairs(self.outlines:GetChildren()) do
		child:Destroy()
	end
	local function box(r, color, thickness)
		local frame = node("Frame", self.outlines, {
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(r.x * self.zoom, r.y * self.zoom),
			Size = UDim2.fromOffset(r.w * self.zoom, r.h * self.zoom),
		})
		node("UIStroke", frame, { Color = color, Thickness = thickness or 1 })
		return frame
	end
	local shown = 0
	local preview = self:previewRect()
	local origin, viewport = self.scroll.CanvasPosition, self.scroll.AbsoluteSize
	if self.zoom >= 8 then
		for x = math.floor(origin.X / self.zoom), math.min(self.width, math.ceil((origin.X + viewport.X) / self.zoom)) do
			node("Frame", self.outlines, {
				BackgroundColor3 = Color3.fromRGB(70, 75, 84),
				BackgroundTransparency = 0.55,
				BorderSizePixel = 0,
				Position = UDim2.fromOffset(x * self.zoom, origin.Y),
				Size = UDim2.fromOffset(1, viewport.Y),
			})
		end
		for y = math.floor(origin.Y / self.zoom), math.min(self.height, math.ceil((origin.Y + viewport.Y) / self.zoom)) do
			node("Frame", self.outlines, {
				BackgroundColor3 = Color3.fromRGB(70, 75, 84),
				BackgroundTransparency = 0.55,
				BorderSizePixel = 0,
				Position = UDim2.fromOffset(origin.X, y * self.zoom),
				Size = UDim2.fromOffset(viewport.X, 1),
			})
		end
	end
	for i, cut in ipairs(self.cuts) do
		local resizing = self.drag and self.drag.resize and self.selected[i]
		if resizing then
			cut = table.clone(cut)
			cut.x, cut.y, cut.w, cut.h = preview.x, preview.y, preview.w, preview.h
		end
		if
			(cut.x + cut.w) * self.zoom < origin.X
			or cut.x * self.zoom > origin.X + viewport.X
			or (cut.y + cut.h) * self.zoom < origin.Y
			or cut.y * self.zoom > origin.Y + viewport.Y
		then
			continue
		end
		shown += 1
		if shown > 1024 and not self.selected[i] then
			continue
		end
		local selected = self.selected[i]
		local frame = box(
			cut,
			if selected then Color3.fromRGB(255, 210, 80) else Color3.fromRGB(150, 159, 170),
			if selected then 2 else 1
		)
		if cut.w * self.zoom >= 12 and cut.h * self.zoom >= 12 or selected then
			node("TextLabel", frame, {
				Text = tostring(i),
				Size = UDim2.fromOffset(math.max(16, #tostring(i) * 7), 16),
				BackgroundTransparency = 0.3,
				BackgroundColor3 = Color3.fromRGB(20, 23, 28),
				TextColor3 = Color3.new(1, 1, 1),
				TextSize = 12,
			})
		end
		if selected then
			if self:editable(i) and U.count(self.selected) == 1 then
				for _, offset in ipairs({
					{ 0, 0 },
					{ 0.5, 0 },
					{ 1, 0 },
					{ 0, 0.5 },
					{ 1, 0.5 },
					{ 0, 1 },
					{ 0.5, 1 },
					{ 1, 1 },
				}) do
					box({
						x = cut.x + cut.w * offset[1] - 4 / self.zoom,
						y = cut.y + cut.h * offset[2] - 4 / self.zoom,
						w = 8 / self.zoom,
						h = 8 / self.zoom,
					}, Color3.fromRGB(255, 210, 80), 1)
				end
			end
			if resizing then
				continue
			end
			local pivot = cut.pivot or cut.facts and cut.facts.pivot or { x = cut.w / 2, y = cut.h }
			box({
				x = cut.x + pivot.x - 3 / self.zoom,
				y = cut.y + pivot.y - 3 / self.zoom,
				w = 6 / self.zoom,
				h = 6 / self.zoom,
			}, Color3.fromRGB(255, 100, 150), 2)
			for _, shape in ipairs(cut.facts and cut.facts.hit or {}) do
				if shape.shape == "rect" then
					box({
						x = cut.x + shape.offset.x - shape.size.w / 2,
						y = cut.y + shape.offset.y - shape.size.h / 2,
						w = shape.size.w,
						h = shape.size.h,
					}, Color3.fromRGB(245, 110, 90), 2)
				end
			end
		end
	end
	if self.drag or self.mode == "split-x" or self.mode == "split-y" then
		local x, y = self:pointer()
		if self.mode == "split-x" or self.mode == "split-y" then
			for i in pairs(self.selected) do
				local r = self.cuts[i]
				if r then
					box(
						if self.mode == "split-x"
							then { x = math.clamp(x, r.x + 1, r.x + r.w - 1), y = r.y, w = 1 / self.zoom, h = r.h }
							else { x = r.x, y = math.clamp(y, r.y + 1, r.y + r.h - 1), w = r.w, h = 1 / self.zoom },
						Color3.new(1, 1, 1),
						2
					)
				end
			end
			return
		end
		local frame = box(preview, Color3.fromRGB(255, 210, 80), 2)
		frame.Name = "CutPreview"
		frame.BackgroundColor3, frame.BackgroundTransparency = Color3.fromRGB(255, 210, 80), 0.9
		node("TextLabel", frame, {
			Name = "CutPreviewDimensions",
			Text = (if self.mode == "draw" then "New cut: " else "") .. preview.w .. " × " .. preview.h .. " px",
			Size = UDim2.fromOffset(150, 22),
			Position = UDim2.fromOffset(4, 4),
			BackgroundColor3 = Color3.fromRGB(28, 31, 38),
			BackgroundTransparency = 0.1,
			TextColor3 = Color3.new(1, 1, 1),
			TextSize = 14,
		})
	end
end
function Canvas:releaseImages()
	if self.bound then
		self.bound:Destroy()
		self.bound = nil
	end
	if self.image then
		self.image:Destroy()
		self.image = nil
	end
	if self.detailImage then
		self.detailImage:Destroy()
		self.detailImage = nil
	end
	self.detailRect = nil
	self.detail.Visible = false
end
function Canvas:destroy()
	if self.ended then
		return
	end
	self.ended = true
	self:endGesture()
	for _, connection in ipairs(self.connections) do
		connection:Disconnect()
	end
	self:releaseImages()
end
return Canvas
