-- The editor window: its panels, dialogs, tools, canvas gestures and keys. Other Plugin modules
-- (EditorChrome, Properties, TreeView and the Workflows modules) add their functions to this one.
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local T = require(Shared.Transform)
local Tree = require(Shared.Tree)
local Draw = require(Shared.DrawList)
local Library = require(Shared.Library)
local Catalog = require(Shared.Catalog)
local Shapes = require(Shared.Shapes)
local Renderer = require(script.Parent.Parent.Runtime.Renderer)

local Collision = require(Shared.Collision)
local Commands = require(Shared.Commands)
local Movement = require(Shared.Movement)
local PlayerInput = require(Shared.PlayerInput)

local CanvasTools = require(script.Parent.CanvasTools)
local CellSelection = require(script.Parent.CellSelection)
local Icons = require(script.Parent.Icons)
local InstanceCollision = require(script.Parent.InstanceCollision)
local Editor = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Editor.__index = Editor
local color = {
	bg = Color3.fromRGB(25, 28, 34),
	panel = Color3.fromRGB(32, 36, 43),
	field = Color3.fromRGB(42, 47, 56),
	line = Color3.fromRGB(55, 61, 71),
	text = Color3.fromRGB(228, 231, 237),
	muted = Color3.fromRGB(158, 167, 183),
	accent = Color3.fromRGB(88, 170, 255),
	active = Color3.fromRGB(43, 84, 125),
	red = Color3.fromRGB(236, 85, 96),
	green = Color3.fromRGB(92, 206, 151),
}
local function node(class, parent, props)
	local value = Instance.new(class)
	local ok, problem = pcall(function()
		for k, v in pairs(props or {}) do
			value[k] = v
		end
		value.Parent = parent
	end)
	if not ok then
		value:Destroy()
		error(problem, 0)
	end
	return value
end
local function frame(parent, name, pos, size, bg)
	return node("Frame", parent, {
		Name = name,
		Position = pos or UDim2.new(),
		Size = size or UDim2.fromScale(1, 1),
		BackgroundColor3 = bg or color.panel,
		BorderSizePixel = 0,
	})
end
local function text(parent, label, pos, size, fontSize)
	return node("TextLabel", parent, {
		Text = label,
		Position = pos or UDim2.new(),
		Size = size or UDim2.new(1, 0, 0, 24),
		TextColor3 = color.text,
		BackgroundTransparency = 1,
		Font = Enum.Font.SourceSans,
		TextSize = fontSize or 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
end
local function clear(parent)
	for _, child in ipairs(parent:GetChildren()) do
		child:Destroy()
	end
end
-- The editor's error boundary: runs a step now. On an error it runs cleanup, if given, then puts the error on the
-- status bar. Returns whether the step succeeded.
function Editor:attempt(callback, cleanup)
	if self.destroyed then
		return false
	end
	local ok, problem = xpcall(callback, debug.traceback)
	if not ok and not self.destroyed then
		if cleanup then
			cleanup()
		end
		self.c:status(tostring(problem):match("^[^\n]+") or tostring(problem))
	end
	return ok
end
function Editor:run(callback)
	task.spawn(function()
		self:attempt(callback)
	end)
end
function Editor:button(parent, label, pos, size, callback, active)
	local button = node("TextButton", parent, {
		Text = label,
		Position = pos or UDim2.new(),
		Size = size or UDim2.new(1, 0, 0, 28),
		TextColor3 = color.text,
		BackgroundColor3 = if active then color.active else color.field,
		BorderSizePixel = 0,
		Font = Enum.Font.SourceSans,
		TextSize = 15,
		AutoButtonColor = true,
	})
	node("UICorner", button, { CornerRadius = UDim.new(0, 4) })
	button.Activated:Connect(function()
		self:run(function()
			if button.Parent then
				callback()
			end
		end)
	end)
	return button
end
-- A button that shows only a mark drawn by Icons.luau, such as the eye, the padlock or a menu.
function Editor:iconButton(parent, icon, pos, size, callback, active, tint)
	local button = self:button(parent, "", pos, size, callback, active)
	local mark = Icons.draw(button, icon, tint or color.text, 16)
	mark.AnchorPoint = Vector2.new(0.5, 0.5)
	mark.Position = UDim2.fromScale(0.5, 0.5)
	return button
end
-- A labelled button with a drawn mark at its right end: a chevron for a list, or a menu.
function Editor:markedButton(parent, label, icon, pos, size, callback, active)
	local button = self:button(parent, label, pos, size, callback, active)
	node("UIPadding", button, { PaddingRight = UDim.new(0, 16) })
	local mark = Icons.draw(button, icon, color.muted, 12)
	mark.AnchorPoint = Vector2.new(0, 0.5)
	mark.Position = UDim2.new(1, 2, 0.5, 0)
	return button
end
function Editor:tooltip(button, caption)
	button.MouseEnter:Connect(function()
		if self.destroyed or self.modal or self.popup then
			return
		end
		if not self.tip then
			self.tip = text(self.root, "", UDim2.new(), UDim2.fromOffset(232, 42), 14)
			self.tip.BackgroundTransparency = 0
			self.tip.BackgroundColor3 = color.field
			self.tip.TextWrapped = true
			self.tip.ZIndex = 120000
			node("UIPadding", self.tip, { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) })
			node("UICorner", self.tip, { CornerRadius = UDim.new(0, 4) })
		end
		local p = button.AbsolutePosition - self.root.AbsolutePosition
		local size = self.root.AbsoluteSize
		self.tip.Position = UDim2.fromOffset(
			math.clamp(p.X + button.AbsoluteSize.X + 6, 4, math.max(4, size.X - 236)),
			math.clamp(p.Y, 4, math.max(4, size.Y - 46))
		)
		self.tip.Text = caption
		self.tip.Visible = true
		self.tipOwner = button
	end)
	local function hide()
		if self.tipOwner == button then
			self.tipOwner = nil
			if self.tip then
				self.tip.Visible = false
			end
		end
	end
	button.MouseLeave:Connect(hide)
	button.AncestryChanged:Connect(function(_, parent)
		if not parent then
			hide()
		end
	end)
end
function Editor:field(parent, label, value, y, callback)
	text(parent, label, UDim2.fromOffset(10, y), UDim2.new(0.44, -10, 0, 26), 14).TextColor3 = color.muted
	local box = node("TextBox", parent, {
		Text = tostring(value or ""),
		Position = UDim2.new(0.44, 0, 0, y),
		Size = UDim2.new(0.56, -10, 0, 26),
		TextColor3 = color.text,
		BackgroundColor3 = color.field,
		BorderSizePixel = 0,
		Font = Enum.Font.SourceSans,
		TextSize = 15,
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	node("UICorner", box, { CornerRadius = UDim.new(0, 3) })
	node("UIPadding", box, { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) })
	box.Focused:Connect(function()
		self.typing = box
	end)
	box.FocusLost:Connect(function()
		if self.typing == box then
			self.typing = nil
		end
		if box.Text ~= tostring(value or "") then
			self:run(function()
				callback(box.Text)
			end)
		end
	end)
	return y + 32, box
end
function Editor:choice(parent, label, value, choices, y, callback)
	text(parent, label, UDim2.fromOffset(10, y), UDim2.new(0.44, -10, 0, 26), 14).TextColor3 = color.muted
	local caption = tostring(value or "Choose")
	if type(choices) == "table" then
		for _, item in ipairs(choices) do
			if type(item) == "table" and item.value == value then
				caption = item.label
			end
		end
	end
	self:markedButton(parent, caption, "down", UDim2.new(0.44, 0, 0, y), UDim2.new(0.56, -10, 0, 26), function()
		self:choose(label, choices, value, callback)
	end)
	return y + 32
end
function Editor:choose(title, choices, value, callback)
	if self.destroyed then
		return
	end
	if self.popup then
		self.popup:Destroy()
	end
	local overlay = node("TextButton", self.root, {
		Name = "Choices",
		Text = "",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		ZIndex = 110000,
	})
	self.popup = overlay
	local width = math.min(440, self.root.AbsoluteSize.X - 20)
	local height = math.min(460, self.root.AbsoluteSize.Y - 20)
	local panel =
		frame(overlay, "Picker", UDim2.new(0.5, -width / 2, 0.5, -height / 2), UDim2.fromOffset(width, height))
	panel.Active = true
	panel.ZIndex = 110001
	local function close()
		if self.popup == overlay then
			self.popup = nil
		end
		overlay:Destroy()
	end
	overlay.Activated:Connect(close)
	text(panel, title, UDim2.fromOffset(12, 8), UDim2.new(1, -24, 0, 28), 20).ZIndex = 110002
	local search = node("TextBox", panel, {
		Text = "",
		PlaceholderText = "Search…",
		ClearTextOnFocus = false,
		Position = UDim2.fromOffset(12, 42),
		Size = UDim2.new(1, -24, 0, 28),
		BackgroundColor3 = color.field,
		TextColor3 = color.text,
		Font = Enum.Font.SourceSans,
		TextSize = 16,
		BorderSizePixel = 0,
		ZIndex = 110002,
	})
	local list = node("ScrollingFrame", panel, {
		Position = UDim2.fromOffset(8, 80),
		Size = UDim2.new(1, -16, 1, -122),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ZIndex = 110002,
	})
	local footer = frame(panel, "Pages", UDim2.new(0, 8, 1, -36), UDim2.new(1, -16, 0, 30))
	footer.ZIndex = 110002
	local page = 1
	local generation = 0
	local function fill()
		generation += 1
		local captured = generation
		local filtered = {}
		local query = search.Text:lower()
		local total, count
		if type(choices) == "function" then
			filtered, total, count = choices(query, page)
		else
			for _, item in ipairs(choices) do
				local label = if type(item) == "table" then item.label else tostring(item)
				if label:lower():find(query, 1, true) then
					table.insert(filtered, item)
				end
			end
			total = #filtered
			count = math.max(1, math.ceil(total / 50))
		end
		if self.popup ~= overlay or captured ~= generation then
			return
		end
		clear(list)
		clear(footer)
		page = math.clamp(page, 1, count)
		local first = if type(choices) == "function" then 1 else (page - 1) * 50 + 1
		local last = if type(choices) == "function" then #filtered else math.min(page * 50, #filtered)
		for i = first, last do
			local item = filtered[i]
			local v = if type(item) == "table" then item.value else item
			local caption = if type(item) == "table" then item.label else tostring(item)
			local button = self:button(
				list,
				caption,
				UDim2.fromOffset(4, (i - first) * 32),
				UDim2.new(1, -8, 0, 28),
				function()
					if self.popup ~= overlay then
						return
					end
					if type(item) == "table" and item.prepare then
						item.prepare()
					end
					if self.popup ~= overlay or self.destroyed then
						return
					end
					close()
					callback(v)
				end,
				v == value
			)
			button.ZIndex = 110003
		end
		local previous = self:button(footer, "‹", UDim2.new(), UDim2.fromOffset(42, 28), function()
			page = math.max(1, page - 1)
			fill()
		end)
		previous.ZIndex = 110003
		text(
			footer,
			tostring(total) .. " items · " .. page .. " / " .. count,
			UDim2.fromOffset(52, 0),
			UDim2.new(1, -104, 0, 28),
			14
		).ZIndex =
			110003
		local nextPage = self:button(footer, "›", UDim2.new(1, -42, 0, 0), UDim2.fromOffset(42, 28), function()
			page = math.min(count, page + 1)
			fill()
		end)
		nextPage.ZIndex = 110003
	end
	search:GetPropertyChangedSignal("Text"):Connect(function()
		page = 1
		generation += 1
		local captured = generation
		task.delay(0.15, function()
			if self.popup == overlay and generation == captured then
				self:run(fill)
			end
		end)
	end)
	self:run(fill)
end
function Editor:toggle(parent, label, value, y, callback)
	return self:sectionButton(parent, (if value then "☑  " else "☐  ") .. label, y, function()
		callback(not value)
	end, value)
end
function Editor:heading(parent, label, y)
	text(parent, label, UDim2.fromOffset(10, y), UDim2.new(1, -20, 0, 28), 16).Font = Enum.Font.SourceSansSemibold
	return y + 30
end
function Editor:sectionButton(parent, label, y, callback, active, icon)
	local pos, size = UDim2.fromOffset(10, y), UDim2.new(1, -20, 0, 28)
	if icon then
		self:markedButton(parent, label, icon, pos, size, callback, active)
	else
		self:button(parent, label, pos, size, callback, active)
	end
	return y + 34
end
-- A task shown across several dialogs, such as an Import review, owns the window until the window
-- closes. Replacing one of its dialogs keeps it; a dialog that interrupts it closes the window
-- with force first. owner = {changed = function, discard = function, question, yes, no}.
function Editor:own(owner)
	local previous = self.windowOwner
	self.windowOwner = owner
	if previous and previous ~= owner then
		previous.discard()
	end
end
-- Closes the window as the person asked: a changed owner asks first unless force is set.
function Editor:closeDialog(force)
	local owner = self.windowOwner
	if owner and not force and owner.changed() then
		if self.popup and self.popup == self.question then
			self:closeQuestion()
		else
			self:ask(owner.question, owner.yes, owner.no, function()
				self:closeDialog(true)
			end)
		end
		return
	end
	self.windowOwner = nil
	local released, problem = pcall(self.releaseDialog, self)
	if owner then
		owner.discard()
	end
	assert(released, problem)
end
function Editor:closeQuestion()
	if self.question then
		self.question:Destroy()
		if self.popup == self.question then
			self.popup = nil
		end
		self.question = nil
	end
end
function Editor:ask(question, yes, no, accept)
	if self.popup then
		self.popup:Destroy()
	end
	local overlay = node("TextButton", self.root, {
		Name = "Question",
		Text = "",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		ZIndex = 110000,
	})
	self.popup, self.question = overlay, overlay
	overlay.Activated:Connect(function()
		self:closeQuestion()
	end)
	local panel = frame(overlay, "Panel", UDim2.new(0.5, -170, 0.5, -55), UDim2.fromOffset(340, 110))
	panel.ZIndex = 110001
	node("UICorner", panel, { CornerRadius = UDim.new(0, 8) })
	text(panel, question, UDim2.fromOffset(16, 14), UDim2.new(1, -32, 0, 30), 19).ZIndex = 110002
	self:button(panel, no, UDim2.new(0, 16, 1, -46), UDim2.new(0.5, -22, 0, 30), function()
		self:closeQuestion()
	end).ZIndex =
		110002
	self:button(panel, yes, UDim2.new(0.5, 6, 1, -46), UDim2.new(0.5, -22, 0, 30), function()
		self:closeQuestion()
		accept()
	end).ZIndex =
		110002
end
function Editor:releaseDialog()
	local modal, cleanup = self.modal, self.modalCleanup
	self.modal, self.modalCleanup = nil, nil
	local released, problem = pcall(function()
		if modal then
			modal:Destroy()
		end
	end)
	local cleaned, cleanupProblem = pcall(function()
		if cleanup then
			cleanup()
		end
	end)
	assert(released, problem)
	assert(cleaned, cleanupProblem)
end
function Editor:dialog(title, build, width, height, cleanup)
	if self.destroyed then
		if cleanup then
			cleanup()
		end
		return
	end
	local overlay
	local registered = false
	local ok, problem = xpcall(function()
		self:releaseDialog()
		width = math.min(width or 540, math.max(300, self.root.AbsoluteSize.X - 24))
		height = math.min(height or 480, math.max(300, self.root.AbsoluteSize.Y - 24))
		overlay = frame(self.root, "Dialog", UDim2.new(), UDim2.fromScale(1, 1), Color3.new(0, 0, 0))
		self.modal, self.modalCleanup = overlay, cleanup
		registered = true
		overlay.BackgroundTransparency = 0.25
		overlay.ZIndex = 100000
		local panel =
			frame(overlay, "Panel", UDim2.new(0.5, -width / 2, 0.5, -height / 2), UDim2.fromOffset(width, height))
		panel.ZIndex = 100001
		node("UICorner", panel, { CornerRadius = UDim.new(0, 8) })
		text(panel, title, UDim2.fromOffset(20, 12), UDim2.new(1, -70, 0, 30), 22)
		self:button(panel, "×", UDim2.new(1, -45, 0, 12), UDim2.fromOffset(28, 28), function()
			self:closeDialog()
		end)
		local body = node("ScrollingFrame", panel, {
			Name = "Body",
			Position = UDim2.fromOffset(10, 54),
			Size = UDim2.new(1, -20, 1, -68),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 5,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
		})
		build(body, function()
			if self.modal == overlay then
				self:closeDialog()
			end
		end)
		if self.modal ~= overlay then
			return
		end
		local function high(n)
			if n:IsA("GuiObject") then
				n.ZIndex = 100002 + math.clamp(n:GetAttribute("Studio2DDialogLayer") or 0, 0, 8)
			end
		end
		for _, n in ipairs(panel:GetDescendants()) do
			high(n)
		end
		panel.DescendantAdded:Connect(high)
	end, debug.traceback)
	if not ok then
		if registered and self.modal == overlay then
			self:closeDialog(true)
		elseif not registered and cleanup then
			cleanup()
		end
		error(problem, 0)
	end
	return if self.modal == overlay then overlay else nil
end
function Editor:form(title, fields, accept, applyLabel)
	self:dialog(title, function(body, close)
		local values, boxes = {}, {}
		local y = 0
		for _, field in ipairs(fields) do
			values[field[1]] = field[2]
			local box
			y, box = self:field(body, field[1], field[2], y, function(v)
				values[field[1]] = v
			end)
			boxes[field[1]] = box
		end
		self:sectionButton(body, applyLabel or "Apply", y + 12, function()
			for name, box in pairs(boxes) do
				values[name] = box.Text
			end
			if self.typing then
				self.typing:ReleaseFocus()
			end
			accept(values)
			close()
		end)
	end)
end
function Editor.new(plugin, controller)
	local self = setmetatable({
		c = controller,
		connections = {},
		keys = {},
		camera = { x = 0, y = 0, scale = 2 },
		collisionMode = "select",
		collisionShape = "rect",
		sideKind = "solid",
		overlays = {},
		handles = {},
		panels = true,
		libraryWidth = 226,
		columnWidth = 226,
		brushSize = 1,
		grid = true,
		search = "",
		browserPage = 1,
		placementFolders = {},
		revealed = {},
	}, Editor)
	local ok, problem = xpcall(function()
		self:_mount(plugin)
	end, debug.traceback)
	if not ok then
		local cleaned, cleanupProblem = pcall(self.destroy, self)
		if not cleaned then
			warn("Studio2D editor cleanup: " .. tostring(cleanupProblem))
		end
		error(problem, 0)
	end
	return self
end
function Editor:_mount(plugin)
	local controller = self.c
	local widget = plugin:CreateDockWidgetPluginGui(
		"Studio2D2",
		DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Float, true, false, 1240, 800, 920, 560)
	)
	self.widget = widget
	widget.Title = "Studio2D 2.0"
	widget.ZIndexBehavior = Enum.ZIndexBehavior.Global
	widget:SetAttribute("Studio2DPlugin", true)
	widget:SetAttribute("Studio2DVersion", require(Shared.Version).editor)
	widget:SetAttribute("Studio2DSource", controller.package:GetAttribute("Studio2DSource"))
	self.root = frame(widget, "Studio2D", nil, nil, color.bg)
	self.plugin = plugin
	self.libraryWidth = self:savedColumnWidth()
	self.tools = frame(self.root, "Tools", UDim2.new(), UDim2.new(0, 40, 1, -24))
	self.library = frame(self.root, "Library", UDim2.fromOffset(42, 0))
	self.libraryEdge = node("TextButton", self.root, {
		Name = "LibraryEdge",
		Text = "",
		Size = UDim2.new(0, 8, 1, -24),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		ZIndex = 5,
	})
	frame(self.libraryEdge, "Line", UDim2.fromOffset(3, 0), UDim2.new(0, 2, 1, 0), color.line)
	self.libraryEdge.InputBegan:Connect(function(input)
		self:dragColumn(input)
	end)
	self.header = frame(self.root, "MapAndOptions")
	self.canvas = frame(self.root, "Canvas", nil, nil, color.bg)
	self:layout()
	table.insert(
		self.connections,
		self.root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			if self:layout() and not self.columnDrag and not self.columnQueued then
				self.columnQueued = true
				task.defer(function()
					self.columnQueued = false
					if not self.destroyed then
						self:libraryPanel()
					end
				end)
			end
		end)
	)
	self.canvas.ClipsDescendants = true
	self.canvas.Active = true
	self.right = frame(self.root, "Inspector", UDim2.new(1, -278, 0, 0), UDim2.new(0, 278, 1, -24))
	self.treeTabs = frame(self.right, "TreeTabs", UDim2.new(), UDim2.new(1, 0, 0, 32))
	self.layers = node("ScrollingFrame", self.right, {
		Name = "WorldTree",
		Position = UDim2.fromOffset(0, 64),
		Size = UDim2.new(1, 0, 0.42, -64),
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 4,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	})
	self.layerTitle = text(self.right, "World / Layers", UDim2.fromOffset(10, 32), UDim2.new(1, -20, 0, 32), 15)
	self.props = node("ScrollingFrame", self.right, {
		Name = "Properties",
		Position = UDim2.new(0, 0, 0.42, 36),
		Size = UDim2.new(1, 0, 0.58, -36),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 4,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	})
	self.layerActions = frame(self.right, "LayerActions", UDim2.new(0, 0, 0.42, 0), UDim2.new(1, 0, 0, 34))
	self.status = text(self.root, "Ready", UDim2.new(0, 10, 1, -24), UDim2.new(1, -20, 0, 24), 14)
	self.status.TextColor3 = color.muted
	self.renderer = Renderer.new(self.canvas)
	self.overlayRoot = frame(self.canvas, "Overlays", nil, nil)
	self.overlayRoot.BackgroundTransparency = 1
	self.overlayRoot.ZIndex = 80000
	self.context = frame(self.canvas, "SelectionActions", UDim2.new(0.5, -170, 1, -42), UDim2.fromOffset(340, 32))
	self.context.ZIndex = 90000
	self.disconnect = controller:onChange(function(_, kind)
		self:controllerChanged(kind)
	end)
	self.onReview = function(plan)
		self:reviewChanges(plan)
	end
	self.onPlay = function(playing)
		widget.Enabled = not playing
	end
	self.onOutside = function(outside)
		if outside then
			self:run(function()
				self:outsideDialog(outside)
			end)
		elseif self.modal and self.modal == self.outsideModal then
			self:closeDialog()
		end
	end
	controller.onReview = self.onReview
	controller.onPlay = self.onPlay
	controller.onOutside = self.onOutside
	if controller.mode == "Play" then
		-- Only the playtest client's plugin copy owns Set Dress, so only it registers the action.
		self.dressAction = plugin:CreatePluginAction(
			"Studio2D.ToggleSetDress",
			"Toggle Set Dress",
			"Turn Studio2D Set Dress on or off during a playtest",
			"",
			true
		)
		table.insert(
			self.connections,
			self.dressAction.Triggered:Connect(function()
				self:run(function()
					self:toggleDress()
				end)
			end)
		)
	end
	self:input()
	self:refresh()
	table.insert(
		self.connections,
		RunService.Heartbeat:Connect(function(dt)
			if self.c.lastHistory and self.measuredHistory ~= self.c.lastHistory then
				self.measuredHistory = self.c.lastHistory
				self.c.lastHistory.nextFrameMs = dt * 1000
			end
			self:gestureFrame()
			self:stepPan(dt)
			if self.walk then
				self:stepWalk(dt)
			end
			if
				self.c.mode == "Play"
				and self.c.gameGui
				and not self.drag
				and self.c:doc()
				and self.c.gameGui:GetAttribute("MapRevision") ~= self.c:doc().revision
			then
				self.c:refresh()
			end
			if widget.Enabled and not self.modal then
				self:drawFrame()
			end
		end)
	)
end
function Editor:controllerChanged(kind)
	if kind == nil or kind == "document" then
		-- Undo/state edits can change the selected copy's artwork without changing its ID.
		require(script.Parent.LibraryView).follow(self, false)
	end
	if kind == "imports" and self.c.importCollection and self.seenImportCollection ~= self.c.importCollection then
		self.seenImportCollection = self.c.importCollection
		require(script.Parent.LibraryView).revealCollection(self, self.c.importCollection)
		-- Search and scroll are not redraw inputs, so a reveal on the same tab must force one.
		self.libraryPanelInputs = nil
	end
	if kind == "selection" and self.c.tool == "place" and not self.c.selection.library then
		self:finish(true)
		self.c.tool = "move"
		self.librarySelectionGeneration = (self.librarySelectionGeneration or 0) + 1
		kind = if self:followSelection() then "tab" else "tool"
	end
	if kind == "selection" and self:followSelection() then
		kind = "tab"
	end
	self:refresh(kind, true)
end
function Editor:refresh(kind, fromController)
	if self.destroyed or self.refreshing then
		return
	end
	self.refreshing = true
	local started = os.clock()
	local timing = {}
	local ok, problem = xpcall(function()
		if kind == "selection" then
			if self.lastTool ~= self.c.tool or self.lastToolTab ~= self.c.tab then
				self:toolPanel()
				self:options()
			end
			self:properties()
			require(script.Parent.TreeView).highlight(self, color)
			if self.c.tool == "collision" then
				self:options()
			end
		elseif kind ~= "status" then
			self:toolPanel()
			self:options()
			local doc = self.c:doc()
			local inputs = {
				self.c.project.libraryRevision,
				self.c.mapId,
				self.c.tab,
				self.c.tool,
				self.c.mode,
				if doc then Catalog.used(doc) else {},
			}
			if not fromController or kind == "images" or not U.equal(inputs, self.libraryPanelInputs) then
				local at = os.clock()
				self:libraryPanel()
				timing.libraryMs = (os.clock() - at) * 1000
				self.libraryPanelInputs = inputs
			end
			local at = os.clock()
			self:treePanel()
			timing.treeMs = (os.clock() - at) * 1000
			at = os.clock()
			self:properties()
			timing.propertiesMs = (os.clock() - at) * 1000
		end
		if kind ~= "status" and self.libraryReveal then
			self.libraryReveal()
		end
		if self.lastStatusMessage ~= self.c.message or self.lastMessageSerial ~= self.c.messageSerial then
			self.lastStatusMessage = self.c.message
			self.lastMessageSerial = self.c.messageSerial
			self.messageUntil = os.clock() + 6
		end
		self:updateStatus()
		self:contextBar()
		self.selectionBounds = nil
	end, debug.traceback)
	self.refreshing = false
	if not ok then
		self.c.message = "Editor: " .. tostring(problem):match("^[^\n]+")
		self.status.Text = self.c.message
		warn(problem)
		return
	end
	local at = os.clock()
	self:draw()
	timing.drawMs, timing.totalMs = (os.clock() - at) * 1000, (os.clock() - started) * 1000
	self.c.editorTiming = timing
end
function Editor:toolPanel()
	self.lastTool, self.lastToolTab = self.c.tool, self.c.tab
	clear(self.tools)
	local tools = {
		{ "V", "move", "Move" },
		{ nil, "place", "Place" },
		{ "M", "select", "Select cells", true },
		{ "B", "paint", "Paint", true },
		{ "E", "erase", "Erase", true },
		{ "G", "fill", "Fill", true },
		{ "I", "sample", "Eyedropper" },
		{ "C", "collision", "Collision" },
		{ "H", "hand", "Hand" },
		{ "Z", "zoom", "Zoom" },
	}
	local i = 0
	for _, tool in ipairs(tools) do
		if tool[4] and self.c.tab ~= "Terrain" and self.c.tool ~= tool[2] then
			continue
		end
		i += 1
		local b = self:button(
			self.tools,
			"",
			UDim2.fromOffset(4, 8 + (i - 1) * 38),
			UDim2.fromOffset(32, 32),
			function()
				self:setTool(tool[2])
			end,
			self.c.tool == tool[2]
		)
		b.Name = "Tool_" .. tool[2]
		Icons.draw(b, tool[2], color.text, 24).Position = UDim2.fromOffset(4, 4)
		self:tooltip(b, tool[3] .. (if tool[1] then " (" .. tool[1] .. ")" else " · add new copies"))
	end
end
-- One active tool, shared by the toolbar and the keys. A later Library response cannot undo this choice.
function Editor:setTool(tool)
	self:finish(true)
	self.librarySelectionGeneration = (self.librarySelectionGeneration or 0) + 1
	if tool == "select" and self.c.tab ~= "Terrain" then
		tool = "move" -- Move already box-selects instances.
	end
	self.c.tool = tool
	if (tool == "paint" or tool == "erase" or tool == "fill") and self.c.tab ~= "Terrain" then
		self.c.tab = "Terrain"
		self.browserPage = 1
		self.c:select({ nodes = {} })
	end
	self:refresh()
end
-- The Collision tool and the options bar's Collision switch are one mode. Off returns to Move.
function Editor:setCollision(on)
	self:setTool(if on then "collision" else "move")
end
function Editor:shortcuts()
	self:dialog("Tools and shortcuts", function(body)
		local rows = {
			"V Move · Place adds copies · Esc returns to Move",
			"M Select cells (Terrain) · B Paint · E Erase · G Fill",
			"I Eyedropper · C Collision · H Hand · Z Zoom",
			"Cmd/Ctrl+Z Undo · Shift+Cmd/Ctrl+Z Redo",
			"Cmd/Ctrl+T Transform · Cmd/Ctrl+J Duplicate",
			"Cmd/Ctrl+G Group · Shift+Cmd/Ctrl+G Ungroup",
			"Cmd/Ctrl+[ / ] Move layer · Cmd/Ctrl+E Merge",
			"Delete removes the selected art or collision only",
			"Alt/Option-drag duplicates · Space-drag pans",
			"Arrow keys nudge · Shift nudges 10 pixels",
			"Cmd/Ctrl+0 Fit · Cmd/Ctrl+1 100%",
			"Cmd/Ctrl+Shift+8 Set Dress in Play · Cmd/Ctrl+S Save and Lock",
			"Typing in a field keeps normal text shortcuts",
		}
		for i, row in ipairs(rows) do
			text(body, row, UDim2.fromOffset(10, (i - 1) * 28), UDim2.new(1, -20, 0, 28), 16)
		end
	end)
end
function Editor:libraryPanel()
	require(script.Parent.LibraryView).draw(
		self,
		{ node = node, frame = frame, text = text, clear = clear, color = color }
	)
end
function Editor:pickLibrary(kind, callback, current, includeFrames)
	self:choose(
		"Choose " .. kind,
		require(script.Parent.LibraryView).choices(self, kind, false, includeFrames),
		current,
		callback
	)
end
function Editor:dropBrush(x, y)
	local doc = assert(self.c:doc(), "Create a map before placing artwork")
	local c = doc.map.cellSize
	if self.brush.kind == "source" then
		local source = self.c.project.library.sources[self.brush.id]
		return self.c:execute({
			{
				kind = "pasteCells",
				mapId = doc.id,
				layerId = self:paintLayer(),
				u = math.floor(x / c),
				v = math.floor(y / c),
				pattern = { width = source.width, length = source.length, cells = source.cells },
			},
		}, "Paint pattern")
	elseif self.brush.kind == "tile" or self.brush.kind == "terrainSet" then
		return self.c:execute({
			{
				kind = "paint",
				mapId = doc.id,
				layerId = self:paintLayer(),
				cells = { { u = math.floor(x / c), v = math.floor(y / c), ref = self:brushReference() } },
			},
		}, "Paint tile")
	end
	local px, py = self:placementPoint(x, y)
	return self:placeInstances({ { x = px, y = py } })
end
function Editor:placementFootprint()
	local doc = self.c:doc()
	return CanvasTools.footprint(self.c.project.library, doc.map.view, doc.map.cellSize, self:placementArt())
end
function Editor:placementPoint(x, y)
	local doc = self.c:doc()
	return CanvasTools.placeAnchor(doc.map.view, doc.map.cellSize, self:placementFootprint(), x, y, self.c.snap)
end
-- The folder that receives placed instances, shared by the preview, a click, a drag stroke and a Library drop.
-- Nil means the next placement creates Objects. The second value says why a locked or hidden target refuses.
function Editor:placementFolder(doc)
	local active = self.placementFolders[doc.id]
	local cached = self.folderCache
	if not cached or cached.doc ~= doc or cached.active ~= active then
		local folder = CanvasTools.placementFolder(doc, active)
		local problem = CanvasTools.placementBlock(doc, folder or Tree.index(doc).world)
		cached = { doc = doc, active = active, folder = folder, problem = problem }
		self.folderCache = cached
	end
	return cached.folder, cached.problem
end
-- The active folder is session state for each map, like the paint layer, and is never saved.
-- Returns true when the selection switched the tab.
function Editor:followSelection()
	local doc = self.c:doc()
	local folder = doc and CanvasTools.selectedFolder(doc, (self.c.selection.nodes or {})[1])
	if folder then
		self.placementFolders[doc.id] = folder
	end
	local tab = require(script.Parent.TreeView).follow(self)
	require(script.Parent.LibraryView).follow(self)
	return tab
end
function Editor:placementTaken(doc)
	local art = self:placementArt()
	local library = self.c.project.library
	local cached = self.taken
	if cached and cached.doc == doc and cached.library == library and U.equal(cached.art, art) then
		return cached.bounds
	end
	local taken = {}
	for _, object in pairs(doc.tileObjects) do
		if U.equal(object.states[object.state].art, art) then
			local b = CanvasTools.drawnBounds(library, doc.map.view, doc.map.cellSize, object)
			table.insert(taken, { l = b[1], t = b[2], r = b[3], b = b[4] })
		end
	end
	self.taken = { doc = doc, library = library, art = art, bounds = taken }
	return taken
end
function Editor:placementGhost(project, doc)
	if self.c.tool ~= "place" or not self.brush or self.playCanvas or self.walk or self.modal or self.popup then
		return nil
	end
	local d = self.drag
	if d and d.kind ~= "place" then
		return nil
	end
	local ok, art = pcall(self.placementArt, self)
	if not ok then
		return nil
	end
	local folder, problem = self:placementFolder(doc)
	if problem then
		return nil
	end
	local points = d and d.stamps
	if not points then
		local point = self:pointer()
		local size = self.canvas.AbsoluteSize
		if point.X < 0 or point.Y < 0 or point.X >= size.X or point.Y >= size.Y then
			return nil
		end
		local x, y = self:placementPoint(self:world(point))
		points = {}
		if not CanvasTools.stamp(points, self:placementFootprint(), x, y, self:placementTaken(doc)) then
			return nil
		end
	end
	local key = {}
	for _, point in ipairs(points) do
		table.insert(key, point.x .. "," .. point.y)
	end
	key = table.concat(key, " ")
	local ghost = self.ghost
	if
		not ghost
		or ghost.base ~= doc
		or ghost.folder ~= folder
		or ghost.library ~= project.library
		or ghost.key ~= key
		or not U.equal(ghost.art, art)
	then
		-- A new Objects folder goes last in World, so copies placed last in World draw in the same order.
		local copy, ids = CanvasTools.ghost(doc, art, points, folder or Tree.index(doc).world)
		ghost = { base = doc, folder = folder, library = project.library, key = key, art = art, doc = copy, ids = ids }
		self.ghost = ghost
	end
	return ghost
end
function Editor:placeInstances(points)
	local doc = self.c:doc()
	local art = self:placementArt()
	local name = (if self.brush.kind == "slice"
		then self.c.project.library.slices
		else self.c.project.library.characters)[self.brush.id].name
	local parent, problem = self:placementFolder(doc)
	assert(not problem, problem)
	local ops = {}
	if not parent then
		local id = "fld-" .. HttpService:GenerateGUID(false)
		parent = "folder/" .. id
		table.insert(
			ops,
			{ kind = "addFolder", mapId = doc.id, id = id, name = "Objects", parent = Tree.index(doc).world }
		)
		table.insert(ops, { kind = "setNode", mapId = doc.id, key = parent, patch = { collapsed = true } })
	end
	for _, point in ipairs(points) do
		table.insert(ops, {
			kind = "createInstance",
			mapId = doc.id,
			name = name,
			art = art,
			x = point.x,
			y = point.y,
			parent = parent,
		})
	end
	local result = self.c:execute(ops, "Place " .. name)
	self.placementFolders[doc.id] = parent
	local keys = {}
	for _, created in ipairs(result.report and result.report.created or {}) do
		if created.kind == "object" then
			table.insert(keys, "object/" .. created.id)
		end
	end
	if #keys > 0 then
		self.c:select({ nodes = keys })
	end
	return result
end
function Editor:treePanel()
	require(script.Parent.TreeView).draw(
		self,
		{ node = node, frame = frame, text = text, clear = clear, color = color }
	)
end
function Editor:parentDialog()
	local doc = self.c:doc()
	self:dialog("Move into / follow", function(body, close)
		local y = self:sectionButton(body, "Top level", 0, function()
			self.c:execute({ { kind = "moveNodes", mapId = doc.id, keys = self.c.selection.nodes } }, "Move layers")
			close()
		end)
		for _, key in ipairs(Tree.index(doc).order) do
			local n = doc.map.tree[key]
			if n.kind == "folder" or n.kind == "object" then
				local name = n.name or doc.tileObjects[n.id].name
				y = self:sectionButton(body, (if n.kind == "object" then "Follow " else "Into ") .. name, y, function()
					self.c:execute(
						{ { kind = "moveNodes", mapId = doc.id, keys = self.c.selection.nodes, parent = key } },
						"Reparent layers"
					)
					close()
				end)
			end
		end
	end)
end
function Editor:reorder(direction)
	local doc = self.c:doc()
	local key = (self.c.selection.nodes or {})[1]
	assert(key, "Select a layer")
	local nodeRecord = doc.map.tree[key]
	local siblings = Tree.index(doc).children[nodeRecord.parent or ""]
	local i = table.find(siblings, key)
	local target = if direction > 0 then siblings[i + 2] else siblings[i - 1]
	if (direction > 0 and i == #siblings) or (direction < 0 and i == 1) then
		return
	end
	self.c:execute(
		{ { kind = "moveNodes", mapId = doc.id, keys = { key }, parent = nodeRecord.parent, before = target } },
		"Reorder layer"
	)
end
function Editor:group()
	local doc = self.c:doc()
	self.c:execute({ { kind = "groupNodes", mapId = doc.id, keys = self.c.selection.nodes } }, "Group selection")
end
function Editor:ungroup()
	local doc = self.c:doc()
	self.c:execute({ { kind = "ungroupFolder", mapId = doc.id, key = (self.c.selection.nodes or {})[1] } }, "Ungroup")
end
function Editor:merge()
	local doc = self.c:doc()
	local index = Tree.index(doc)
	local keys = U.copy(self.c.selection.nodes or {})
	table.sort(keys, function(a, b)
		return index.rank[a] < index.rank[b]
	end)
	local ids = {}
	for _, key in ipairs(keys) do
		assert(doc.map.tree[key].kind == "layer", "Select adjacent tile layers")
		table.insert(ids, doc.map.tree[key].id)
	end
	self.c:execute({ { kind = "mergeTileLayers", mapId = doc.id, ids = ids } }, "Merge tile layers")
end
function Editor:duplicate(dx, dy)
	local doc = self.c:doc()
	assert(doc, "Open a map")
	if self.c.selection.cells then
		self:cellAction({ copy = true, newLayerName = "Selection copy" })
		return
	end
	local result = self.c:execute(
		{ { kind = "duplicateNodes", mapId = doc.id, keys = self.c.selection.nodes, dx = dx or 8, dy = dy or 8 } },
		"Duplicate selection"
	)
	if result.report then
		local keys = {}
		for _, created in ipairs(result.report.created or {}) do
			table.insert(keys, created.kind .. "/" .. created.id)
		end
		self.c:select({ nodes = keys })
	end
end
function Editor:cellAction(values, selection)
	selection = selection or assert(self.c.selection.cells, "Select cells first")
	local doc = self.c:doc()
	return self.c:execute(CellSelection.operations(doc, selection, values), "Edit selected cells")
end
function Editor:copyCells(cut)
	local selection = assert(self.c.selection.cells, "Select cells first")
	local doc = self.c:doc()
	local clipboard = CellSelection.capture(doc, selection)
	if cut then
		self:delete()
	end
	self.clipboard = clipboard
	self.c:status("Copied " .. CellSelection.count(selection) .. " cells on " .. #clipboard.layers .. " layer(s)")
end
function Editor:pasteCells(inPlace)
	assert(self.clipboard, "Copy a cell selection first")
	local doc = self.c:doc()
	local x, y = self:world(self:pointer())
	assert(
		doc and self.clipboard.width <= doc.map.width and self.clipboard.length <= doc.map.length,
		"The copied selection is larger than this map"
	)
	local u, v =
		math.clamp(math.floor(x / doc.map.cellSize), 0, doc.map.width - self.clipboard.width),
		math.clamp(math.floor(y / doc.map.cellSize), 0, doc.map.length - self.clipboard.length)
	if inPlace then
		u, v = self.clipboard.origin.u, self.clipboard.origin.v
	end
	local ops = {}
	if #self.clipboard.layers == 1 then
		table.insert(ops, {
			kind = "pasteCells",
			mapId = doc.id,
			layerId = self:paintLayer(),
			u = u,
			v = v,
			pattern = self.clipboard.layers[1].pattern,
		})
	else
		for _, layer in ipairs(self.clipboard.layers) do
			if self.clipboard.mapId ~= doc.id or not doc.map.layers[layer.id] then
				self:pasteLayersDialog(self.clipboard, u, v)
				return
			end
			table.insert(
				ops,
				{ kind = "pasteCells", mapId = doc.id, layerId = layer.id, u = u, v = v, pattern = layer.pattern }
			)
		end
	end
	return self.c:execute(ops, "Paste cells")
end
function Editor:localHit(selection)
	local doc = self.c:doc()
	local object = doc.tileObjects[selection.objectId]
	return object, (InstanceCollision.choice(self.c.project.library, object, "top"))
end
function Editor:delete()
	local doc = self.c:doc()
	assert(doc, "Open a map")
	local selected = self.c.selection
	if selected.collision then
		local object, choice = self:localHit(selected.collision)
		table.remove(choice.shapes, selected.collision.index)
		if #choice.shapes == 0 then
			choice = { mode = "off" }
		end
		self.c:execute(
			{ { kind = "setInstance", mapId = doc.id, id = object.id, patch = { collision = choice } } },
			"Delete collision shape"
		)
		self.c:select({ nodes = {} })
	elseif selected.cells then
		local ops = {}
		for _, id in ipairs(CellSelection.layers(doc, selected.cells)) do
			local cells = {}
			for key in pairs(selected.cells[id]) do
				local u, v = U.cell(key)
				table.insert(cells, { u = u, v = v })
			end
			table.insert(ops, { kind = "paint", mapId = doc.id, layerId = id, cells = cells })
		end
		self.c:execute(ops, "Delete cells")
		self.c:select({ nodes = {} })
	elseif #(selected.nodes or {}) > 0 then
		local roots = table.clone(selected.nodes)
		local index = Tree.index(doc)
		local children = false
		for _, key in ipairs(roots) do
			if index.children[key] then
				children = true
			end
		end
		local function remove(cascade)
			local result = self.c:execute({
				{
					kind = "removeNodes",
					mapId = doc.id,
					keys = roots,
					children = cascade,
					-- The shared command requires review before removing links.
					removeReferences = true,
				},
			}, "Delete selection")
			if not (result and result.review) then
				self.c:select({ nodes = {} })
			end
		end
		if children then
			self:dialog("Delete selection", function(body, close)
				self:sectionButton(body, "Delete with children and linked bindings", 10, function()
					remove("cascade")
					close()
				end)
				self:sectionButton(body, "Keep children at their current positions", 48, function()
					remove("detach")
					close()
				end)
			end)
		else
			remove(nil)
		end
	end
end
function Editor:fit()
	local doc = self.c:doc()
	if not doc then
		return
	end
	local size = self.canvas.AbsoluteSize
	local width, height = doc.map.width * doc.map.cellSize, doc.map.length * doc.map.cellSize
	self.camera.scale = math.clamp(math.min((size.X - 40) / width, (size.Y - 40) / height), 0.1, 32)
	self.camera.x = -(size.X / self.camera.scale - width) / 2
	self.camera.y = -(size.Y / self.camera.scale - height) / 2
	self:syncCamera()
end
function Editor:focusSelection()
	local doc = self.c:doc()
	if not doc then
		return
	end
	local selection = self.c.selection
	if #(selection.nodes or {}) == 0 and not selection.cells then
		local x, y = self:world(self:pointer())
		local item = Draw.pick(self.drawList or {}, self.c.project.library, doc.map.cellSize, x, y)
		if item then
			self.c:select({ nodes = { item.nodeKey } })
			selection = self.c.selection
		end
	end
	local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
	if selection.cells then
		local b, c = CellSelection.bounds(selection.cells), doc.map.cellSize
		left, top, right, bottom = b.u * c, b.v * c, (b.u + b.width) * c, (b.v + b.length) * c
	else
		local selected = {}
		for _, key in ipairs(Tree.descendants(doc, selection.nodes or {}, true)) do
			selected[key] = true
		end
		-- The visible draw list cannot frame an offscreen selection or a whole folder.
		for _, draw in ipairs(Draw.build(self.c.project.library, doc, workspace:GetServerTimeNow(), { editor = true })) do
			if selected[draw.nodeKey] then
				local b = draw.bounds
				left = math.min(left, b[1])
				top = math.min(top, b[2])
				right = math.max(right, b[3])
				bottom = math.max(bottom, b[4])
			end
		end
	end
	if left == math.huge then
		self:fit()
		return
	end
	local size = self.canvas.AbsoluteSize
	self.camera.scale = math.clamp(
		math.min(size.X * 0.5 / math.max(right - left, 1), size.Y * 0.5 / math.max(bottom - top, 1)),
		0.1,
		32
	)
	self.camera.x = (left + right) / 2 - size.X / self.camera.scale / 2
	self.camera.y = (top + bottom) / 2 - size.Y / self.camera.scale / 2
	self:syncCamera()
end
function Editor:togglePanels()
	self.panels = not self.panels
	self.library.Visible = self.panels
	self.right.Visible = self.panels
	self:layout()
end
-- The tool strip ends at 42 pixels and Layers/Properties take the last 278; regions keep 2-pixel gaps.
-- The column never narrows the canvas below 320 pixels, so a small window keeps every region.
Editor.column = { min = 226, max = 720, canvas = 320, setting = "Studio2DLibraryWidth" }
function Editor:layout()
	local bounds = Editor.column
	local room = self.root.AbsoluteSize.X - 44 - 280 - bounds.canvas
	-- A whole width keeps the canvas on a whole screen pixel, where its art is drawn.
	local column =
		math.floor(math.clamp(self.libraryWidth, bounds.min, math.max(bounds.min, math.min(bounds.max, room))))
	local resized = column ~= self.columnWidth
	self.columnWidth = column
	local left = if self.panels then 44 + column else 42
	local padding = if self.panels then left + 280 else 44
	self.library.Size = UDim2.new(0, column, 1, -24)
	if self.libraryEdge then
		self.libraryEdge.Position = UDim2.fromOffset(39 + column, 0)
		self.libraryEdge.Visible = self.panels
	end
	self.header.Position = UDim2.fromOffset(left, 0)
	self.header.Size = UDim2.new(1, -padding, 0, 70)
	self.canvas.Position = UDim2.fromOffset(left, 72)
	self.canvas.Size = UDim2.new(1, -padding, 1, -98)
	return resized
end
function Editor:savedColumnWidth()
	local saved = self.plugin:GetSetting(Editor.column.setting)
	return if U.finite(saved) then math.clamp(saved, Editor.column.min, Editor.column.max) else self.libraryWidth
end
function Editor:dragColumn(input)
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end
	self:endColumnDrag()
	local start, width = self.widget:GetRelativeMousePosition().X, self.columnWidth
	local drag = { preference = self.libraryWidth }
	drag.follow = RunService.Heartbeat:Connect(function()
		self.libraryWidth =
			math.clamp(width + self.widget:GetRelativeMousePosition().X - start, Editor.column.min, Editor.column.max)
		self:layout()
	end)
	drag.finish = input.Changed:Connect(function()
		if input.UserInputState == Enum.UserInputState.End then
			self:endColumnDrag(true)
		elseif input.UserInputState == Enum.UserInputState.Cancel then
			self:endColumnDrag()
		end
	end)
	self.columnDrag = drag
end
-- Ending without keep is a cancel, such as focus loss: the column returns to its width before the drag.
function Editor:endColumnDrag(keep)
	local drag = self.columnDrag
	if not drag then
		return
	end
	self.columnDrag = nil
	drag.follow:Disconnect()
	drag.finish:Disconnect()
	if self.destroyed then
		return
	end
	self.libraryWidth = if keep then self.columnWidth else drag.preference
	self:layout()
	if keep then
		self.plugin:SetSetting(Editor.column.setting, self.libraryWidth)
	end
	self:libraryPanel()
end
function Editor:pointer()
	return self.widget:GetRelativeMousePosition() - (self.canvas.AbsolutePosition - self.root.AbsolutePosition)
end
function Editor:world(point)
	local camera = self.camera
	return point.X / camera.scale + camera.x, point.Y / camera.scale + camera.y
end
function Editor:modifier(kind, input)
	-- Pointer gestures must not inherit an Alt press whose keyboard release missed the widget.
	if input and input.IsModifierKeyDown then
		if kind == "command" then
			return input:IsModifierKeyDown(Enum.ModifierKey.Ctrl) or input:IsModifierKeyDown(Enum.ModifierKey.Meta)
		end
		return input:IsModifierKeyDown(if kind == "shift" then Enum.ModifierKey.Shift else Enum.ModifierKey.Alt)
	end
	local names = if kind == "command"
		then { "LeftControl", "RightControl", "LeftMeta", "RightMeta", "LeftSuper", "RightSuper" }
		elseif kind == "shift" then { "LeftShift", "RightShift" }
		else { "LeftAlt", "RightAlt" }
	for _, name in ipairs(names) do
		if self.keys[name] then
			return true
		end
	end
	return false
end
function Editor:paintLayer()
	local doc = self.c:doc()
	if self.layerId and doc.map.layers[self.layerId] then
		return self.layerId
	end
	self.layerId = U.keys(doc.map.layers)[1]
	return self.layerId
end
function Editor:pickCollision(x, y)
	local doc = self.c:doc()
	local index = Tree.index(doc)
	for i = #index.order, 1, -1 do
		local key = index.order[i]
		local n = doc.map.tree[key]
		if index.locked[key] or not index.shown[key] then
			continue
		end
		if n.kind == "collider" then
			local g = doc.map.collision[n.id].geometry
			local shape = if g.shape == "circle"
				then { shape = "circle", x = g.offset.x, y = g.offset.y, r = g.radius }
				else {
					shape = "rect",
					x = g.offset.x,
					y = g.offset.y,
					w = g.size.w,
					h = g.size.h,
					rotation = g.rotation,
				}
			if Shapes.contains(shape, x, y, true) then
				return { nodes = { key } }
			end
		elseif n.kind == "object" then
			local o = doc.tileObjects[n.id]
			local hit = Library.collision(self.c.project.library, o, "top")
			if hit.enabled then
				for at, g in ipairs(hit.shapes or {}) do
					if Shapes.contains(T.shape(g, o, doc.map.cellSize, hit.pivot), x, y, true) then
						return { nodes = {}, collision = { objectId = o.id, index = at } }
					end
				end
			end
		end
	end
	return nil
end
function Editor:begin(point, input)
	if self.modal or self.popup or self.drag or self.walk or self.c.problem or not self.c:doc() then
		return
	end
	local doc = self.c:doc()
	local x, y = self:world(point)
	local tool = self.c.tool
	local drag = {
		start = point,
		last = point,
		x = x,
		y = y,
		doc = doc,
		project = self.c.project,
		keys = U.copy(self.c.selection.nodes or {}),
		input = input,
	}
	local hitHandle
	for _, handle in ipairs(self.gizmoHandles or {}) do
		local hx, hy = self:world(point + Vector2.new(8, 8))
		local radius = math.max(math.abs(hx - x), math.abs(hy - y))
		if (handle.x - x) ^ 2 + (handle.y - y) ^ 2 <= radius ^ 2 then
			hitHandle = handle
			break
		end
	end
	if input.UserInputType == Enum.UserInputType.MouseButton3 or self.keys.Space or tool == "hand" then
		drag.kind = "pan"
	elseif tool == "zoom" then
		self:zoom(point, if self:modifier("alt", input) then 1 / 1.25 else 1.25)
		return
	elseif hitHandle and self.gizmo and (tool == "move" or tool == "collision" and self.collisionMode == "select") then
		drag.kind = "gizmo"
		drag.target = self.gizmo
		drag.handle = hitHandle
	elseif tool == "place" then
		if not self.brush or (self.brush.kind ~= "slice" and self.brush.kind ~= "character") then
			self.c:status("Choose an object or character in the Library to place · V returns to Move")
			return
		end
		drag.kind = "place"
		drag.stamps = {}
		drag.taken = self:placementTaken(doc)
	elseif tool == "collision" then
		if doc.map.view == "side" then
			drag.kind = "sideCollision"
			drag.cells = {}
			drag.layerId = self:paintLayer()
		elseif self.collisionMode == "shape" then
			local into, refusal =
				CanvasTools.drawInto(self.c.project, doc, self.c.selection, self.c.mode, self.drawList or {}, x, y)
			if not into then
				self.c:status(refusal)
				return
			end
			drag.kind = "drawShape"
			drag.into = into
		elseif self.collisionMode ~= "select" then
			drag.kind = "newCollider"
		else
			local selected = self:pickCollision(x, y)
			self.c:select(selected or { nodes = {} })
			if not selected then
				return
			end
			drag.kind = "collision"
			drag.selection = U.copy(selected)
		end
	elseif tool == "paint" or tool == "erase" or tool == "fill" then
		if self:modifier("alt", input) then
			self:sample(x, y)
			return
		end
		assert(
			tool == "erase"
				or (
					self.brush
					and (
						self.brush.kind == "tile"
						or self.brush.kind == "terrainSet"
						or tool ~= "fill" and self.brush.kind == "source"
					)
				),
			"Choose a tile, pattern or terrain set"
		)
		drag.kind = tool
		drag.cells = {}
		drag.layerId = self:paintLayer()
	elseif tool == "sample" then
		self:sample(x, y)
		return
	elseif tool == "select" then
		drag.kind = "select"
	elseif
		CellSelection.has(
			self.c.selection.cells,
			U.key(math.floor(x / doc.map.cellSize), math.floor(y / doc.map.cellSize))
		)
	then
		drag.kind = "cells"
		drag.selection = U.copy(self.c.selection.cells)
		drag.duplicate = self:modifier("alt", input)
	else
		local item = Draw.pick(self.drawList or {}, self.c.project.library, doc.map.cellSize, x, y)
		if not item or item.cell then
			self:boxDrag(drag)
		else
			local selectedKey = item.nodeKey
			local keys = if self:modifier("shift", input) or table.find(self.c.selection.nodes or {}, selectedKey)
				then U.copy(self.c.selection.nodes or {})
				else {}
			if not table.find(keys, selectedKey) then
				table.insert(keys, selectedKey)
			end
			self.c:select({ nodes = keys })
			drag.keys = keys
			drag.kind = "move"
			drag.duplicate = self:modifier("alt", input)
			drag.origin = self:moveOrigin(doc, keys)
		end
	end
	self.drag = drag
	self.releaseConnection = input.Changed:Connect(function()
		if input.UserInputState == Enum.UserInputState.End then
			self:finish(false)
		elseif input.UserInputState == Enum.UserInputState.Cancel then
			self:finish(true)
		end
	end)
	if drag.kind == "paint" or drag.kind == "erase" or drag.kind == "sideCollision" or drag.kind == "place" then
		self:gestureStep(function()
			self:dragTo(point)
		end)
	end
end
-- The Move tool cannot move empty canvas or a tile layer, so a drag from there draws Select's
-- box and a click there clears the selection.
function Editor:boxDrag(drag)
	drag.kind = "select"
	drag.moveBox = { add = self:modifier("shift", drag.input) }
end
function Editor:moveOrigin(doc, keys)
	local moved = {}
	for _, key in ipairs(Tree.descendants(doc, keys, true)) do
		local n = doc.map.tree[key]
		moved[key] = n and (n.kind == "object" or n.kind == "reference")
	end
	local origin = {}
	for _, item in ipairs(self.drawList or {}) do
		if moved[item.nodeKey] then
			local b, s = item.bounds, origin.bounds
			origin.bounds = if s
				then { math.min(s[1], b[1]), math.min(s[2], b[2]), math.max(s[3], b[3]), math.max(s[4], b[4]) }
				else { b[1], b[2], b[3], b[4] }
		end
	end
	for _, key in ipairs(keys) do
		local n = doc.map.tree[key]
		if n and n.kind == "object" then
			local x, y = T.anchor(doc.tileObjects[n.id], doc.map.cellSize)
			origin.anchor = { x = x, y = y }
			break
		end
	end
	return origin
end
function Editor:sample(x, y)
	self.librarySelectionGeneration = (self.librarySelectionGeneration or 0) + 1
	local doc = self.c:doc()
	local list = self.drawList or {}
	if self.sampleLayer then
		local filtered = {}
		for _, draw in ipairs(list) do
			if draw.layerId == self:paintLayer() then
				table.insert(filtered, draw)
			end
		end
		list = filtered
	end
	local item = Draw.pick(list, self.c.project.library, doc.map.cellSize, x, y)
	if item and item.cell then
		self.brush =
			{ kind = "tile", id = doc.map.layers[item.layerId].tiles[U.key(item.cell.u, item.cell.v)].definitionId }
		self.c.tool = "paint"
		self.layerId = item.layerId
	elseif item and item.objectId then
		local art = doc.tileObjects[item.objectId].states[doc.tileObjects[item.objectId].state].art
		self.brush = { kind = art.kind, id = art.slice or art.sprite }
		self.c.tool = "place"
	end
	self:refresh()
end
function Editor:dragTo(point)
	local d = self.drag
	if not d then
		return
	end
	if d.sampled and d.last == point then
		return
	end
	d.sampled = true
	local x, y = self:world(point)
	d.currentX, d.currentY = x, y
	if d.kind == "pan" then
		self.camera.x -= (point.X - d.last.X) / self.camera.scale
		self.camera.y -= (point.Y - d.last.Y) / self.camera.scale
		self:syncCamera()
	elseif d.kind == "paint" or d.kind == "erase" or d.kind == "sideCollision" then
		local doc = d.doc
		local c = doc.map.cellSize
		local u, v = math.floor(x / c), math.floor(y / c)
		local prev = d.previousCell or { u, v }
		local steps = math.max(math.abs(u - prev[1]), math.abs(v - prev[2]), 1)
		for i = 0, steps do
			local a, b =
				math.floor(prev[1] + (u - prev[1]) * i / steps + 0.5),
				math.floor(prev[2] + (v - prev[2]) * i / steps + 0.5)
			local radius = math.floor((self.brushSize - 1) / 2)
			for bv = b - radius, b - radius + self.brushSize - 1 do
				for bu = a - radius, a - radius + self.brushSize - 1 do
					if bu >= 0 and bv >= 0 and bu < doc.map.width and bv < doc.map.length then
						if d.kind == "sideCollision" then
							if doc.map.layers[d.layerId].tiles[U.key(bu, bv)] then
								d.cells[U.key(bu, bv)] = { u = bu, v = bv }
							end
						elseif d.kind == "paint" and self.brush.kind == "source" then
							local source = self.c.project.library.sources[self.brush.id]
							for key, ref in pairs(source.cells) do
								local cu, cv = U.cell(key)
								local pu, pv = bu + cu, bv + cv
								if pu < doc.map.width and pv < doc.map.length then
									d.cells[U.key(pu, pv)] = { u = pu, v = pv, ref = U.copy(ref) }
								end
							end
						else
							d.cells[U.key(bu, bv)] =
								{ u = bu, v = bv, ref = if d.kind == "paint" then self:brushReference() else nil }
						end
					end
				end
			end
		end
		d.previousCell = { u, v }
	elseif d.kind == "place" then
		local footprint = self:placementFootprint()
		local step = math.max(1, math.min(footprint[3] - footprint[1], footprint[4] - footprint[2]) / 2)
		local previous = d.previousPoint or { x, y }
		local steps = math.max(1, math.ceil(math.max(math.abs(x - previous[1]), math.abs(y - previous[2])) / step))
		for i = 1, steps do
			local px, py = self:placementPoint(
				previous[1] + (x - previous[1]) * i / steps,
				previous[2] + (y - previous[2]) * i / steps
			)
			if not self.c.snap and #d.stamps > 0 then
				px, py = CanvasTools.adjacent(d.stamps[#d.stamps], footprint, px, py)
			end
			CanvasTools.stamp(d.stamps, footprint, px, py, d.taken)
		end
		d.previousPoint = { x, y }
		if #d.stamps >= 256 and not d.capped then
			d.capped = true
			self.c:status("One stroke places at most 256 copies")
		end
	end
	d.last = point
	self:previewDrag(d)
end
function Editor:brushReference()
	if self.brush.kind == "terrainSet" then
		local set = self.c.project.library.terrainSets[self.brush.id]
		return { definitionId = set.variants["0"], terrainId = self.brush.id }
	end
	assert(self.brush.kind == "tile", "Fill uses a tile or terrain set")
	return { definitionId = self.brush.id }
end
function Editor:placementArt()
	if self.brush.kind == "slice" then
		return { kind = "slice", slice = self.brush.id }
	end
	local sprite = self.c.project.library.characters[self.brush.id]
	local facing = if self.c:doc().map.view == "side" then "right" else "down"
	for _, key in ipairs(U.keys(sprite.clips)) do
		local clip = sprite.clips[key]
		if not clip.removed and clip.facings[facing] then
			return { kind = "character", sprite = self.brush.id, clip = key }
		end
	end
	error("This character needs a " .. facing .. " facing before placement in this view")
end
function Editor:strokeOps(d, x, y)
	local c = d.doc.map.cellSize
	local selection = self.c.selection.cells
	local cells = {}
	if d.kind == "fill" then
		local reference = self:brushReference()
		local u, v = math.floor(x / c), math.floor(y / c)
		if self.fillMode == "rectangle" then
			for row = math.max(0, math.floor(math.min(d.y, y) / c)), math.min(d.doc.map.length - 1, math.floor(math.max(d.y, y) / c)) do
				for col = math.max(0, math.floor(math.min(d.x, x) / c)), math.min(d.doc.map.width - 1, math.floor(math.max(d.x, x) / c)) do
					table.insert(cells, { u = col, v = row, ref = reference })
				end
			end
		elseif u < 0 or v < 0 or u >= d.doc.map.width or v >= d.doc.map.length then
			return {}, "Click a cell inside the map to fill"
		elseif self.fillMode == "matching" then
			local tiles = d.doc.map.layers[d.layerId].tiles
			local match = tiles[U.key(u, v)]
			for row = 0, d.doc.map.length - 1 do
				for col = 0, d.doc.map.width - 1 do
					if U.equal(tiles[U.key(col, row)], match) then
						table.insert(cells, { u = col, v = row, ref = reference })
					end
				end
			end
		else
			local mask = CellSelection.mask(selection, d.layerId)
			if mask and not mask[U.key(u, v)] then
				return {}
			end
			return {
				{
					kind = "fill",
					mapId = d.doc.id,
					layerId = d.layerId,
					u = u,
					v = v,
					ref = reference,
					keys = if mask then U.keys(mask) else nil,
				},
			}
		end
	else
		for _, key in ipairs(U.keys(d.cells)) do
			table.insert(cells, d.cells[key])
		end
	end
	if #cells == 0 then
		return {}
	end
	if d.kind == "sideCollision" then
		local keys = {}
		for _, cell in ipairs(CellSelection.clip(selection, d.layerId, cells)) do
			table.insert(keys, U.key(cell.u, cell.v))
		end
		if #keys == 0 then
			return {}
		end
		return {
			{
				kind = "setCellCollision",
				mapId = d.doc.id,
				layerId = d.layerId,
				keys = keys,
				collision = if self.sideKind == "inherit" then nil else self.sideKind,
				clear = if self.sideKind == "inherit" then true else nil,
			},
		}
	end
	local layers = { d.layerId }
	if d.kind == "erase" and self.eraseAll then
		layers = {}
		local index = Tree.index(d.doc)
		for _, key in ipairs(index.order) do
			local n = d.doc.map.tree[key]
			if n.kind == "layer" and not index.locked[key] then
				table.insert(layers, n.id)
			end
		end
	end
	local operations = {}
	for _, layerId in ipairs(layers) do
		local bounded = CellSelection.clip(selection, layerId, cells)
		if #bounded > 0 then
			table.insert(operations, { kind = "paint", mapId = d.doc.id, layerId = layerId, cells = bounded })
		end
	end
	return operations
end
function Editor:gesture(d)
	local c = d.doc.map.cellSize
	local x, y, dx, dy, startX, startY =
		CanvasTools.dragCoordinates(d.kind, d.x, d.y, d.currentX or d.x, d.currentY or d.y, c, self.c.snap)
	if d.kind == "move" and self.c.snap then
		-- A click must not pull an off-grid object onto the grid; Snap applies once the pointer travels.
		if CanvasTools.isClick(d.start, d.last) then
			dx, dy = 0, 0
		else
			dx, dy = CanvasTools.moveDelta(d.doc.map.view, c, d.origin or {}, dx, dy)
		end
	end
	return x, y, dx, dy, startX, startY
end
function Editor:previewDrag(d)
	local c = d.doc.map.cellSize
	local x, y, dx, dy = self:gesture(d)
	if d.kind == "move" and not d.duplicate then
		local ok, result = pcall(function()
			d.movePreview = d.movePreview or Commands.movePreview(d.project, d.doc.id, d.keys)
			local project, operations = d.movePreview:update(dx, dy)
			d.operations = operations
			Draw.refreshMoved(project.library, project.maps[d.doc.id], d.movePreview.keys)
			return project
		end)
		if ok then
			self.previewProject = result
			self.selectionBounds = nil
			d.problem = nil
		else
			d.problem = tostring(result)
			self.status.Text = d.problem
		end
		return
	end
	local ops
	if d.kind == "gizmo" then
		ops = { CanvasTools.change(d.target, d.handle, x, y, self:modifier("shift")) }
	elseif d.kind == "cells" then
		ops = CellSelection.operations(
			d.doc,
			d.selection,
			{ dx = math.floor(dx / c + 0.5), dy = math.floor(dy / c + 0.5), copy = d.duplicate }
		)
	elseif d.kind == "collision" then
		local target = CanvasTools.target(d.project, d.doc, d.selection, true)
		if target then
			local shape = U.copy(target.shape)
			shape.x += dx
			shape.y += dy
			ops = { CanvasTools.shapeCommand(target, shape) }
		end
	elseif d.kind == "paint" or d.kind == "erase" or d.kind == "fill" or d.kind == "sideCollision" then
		ops = self:strokeOps(d, x, y)
	end
	d.operations = ops
	if not ops or #ops == 0 then
		return
	end
	local ok, result = pcall(Commands.apply, d.project, ops, { previewMap = d.doc.id })
	if ok then
		self.previewProject = result
		d.problem = nil
	else
		d.problem = tostring(result)
		self.status.Text = d.problem
	end
end
function Editor:moveOps(keys, dx, dy, doc)
	return Commands.movePreview({ maps = { [doc.id] = doc } }, doc.id, keys):operations(dx, dy)
end
-- One frame of the canvas gesture and of a layer drag.
function Editor:gestureFrame()
	if self.drag then
		self:gestureStep(function()
			self:dragTo(self:pointer())
		end)
	end
	if self.treeDrag then
		self:attempt(function()
			require(script.Parent.TreeView).drag(self)
		end, function()
			self:cancelTreeDrag()
		end)
	end
end
-- One step of the canvas gesture. A failed step ends the gesture, writes nothing and says why.
function Editor:gestureStep(callback)
	return self:attempt(callback, function()
		self:endGesture()
	end)
end
-- Ends a layer drag without dropping its layers.
function Editor:cancelTreeDrag()
	local d = self.treeDrag
	self.treeDrag = nil
	if d and d.connection then
		d.connection:Disconnect()
	end
end
-- Ends the canvas gesture: releases its input listener and drops its preview. Returns the drag it ended.
function Editor:endGesture()
	local d = self.drag
	if self.releaseConnection then
		self.releaseConnection:Disconnect()
		self.releaseConnection = nil
	end
	self.drag = nil
	self.previewProject = nil
	return d
end
function Editor:finish(cancel)
	if not self.drag then
		return
	end
	if not cancel and not self:gestureStep(function()
		self:dragTo(self:pointer())
	end) then
		return
	end
	local d = self:endGesture()
	if cancel then
		self:draw()
		return
	end
	self:run(function()
		assert(
			self.c:doc()
				and self.c:doc().id == d.doc.id
				and self.c:doc().revision == d.doc.revision
				and self.c.project.libraryRevision == d.project.libraryRevision,
			"The map changed during the gesture; try again"
		)
		assert(not d.problem, d.problem)
		local doc = d.doc
		local c = doc.map.cellSize
		local x, y, dx, dy, startX, startY = self:gesture(d)
		if d.kind == "gizmo" then
			if d.operations then
				self.c:execute(d.operations, "Transform selection")
			end
		elseif d.kind == "place" then
			if #d.stamps > 0 then
				self:placeInstances(d.stamps)
			end
		elseif d.kind == "paint" or d.kind == "erase" or d.kind == "fill" or d.kind == "sideCollision" then
			local ops, refusal = self:strokeOps(d, x, y)
			if #ops > 0 then
				self.c:execute(
					ops,
					({
						paint = "Paint stroke",
						erase = "Erase stroke",
						fill = "Fill cells",
						sideCollision = "Paint cell collision",
					})[d.kind]
				)
			elseif refusal then
				self.c:status(refusal)
			end
		elseif d.kind == "newCollider" then
			if math.abs(x - startX) < 0.01 or math.abs(y - startY) < 0.01 then
				return
			end
			local drawn = CanvasTools.dragShape(self.collisionShape, startX, startY, x, y)
			local geometry = if drawn.shape == "circle"
				then { shape = "circle", offset = { x = drawn.x, y = drawn.y }, radius = drawn.r }
				else { shape = "rect", offset = { x = drawn.x, y = drawn.y }, size = { w = drawn.w, h = drawn.h } }
			local result = self.c:execute({
				{
					kind = "setCollider",
					mapId = doc.id,
					record = {
						name = if self.collisionMode == "block" then "Block" else "Open",
						kind = self.collisionMode,
						geometry = geometry,
					},
				},
			}, "Draw collision")
			if result.report and result.report.created[1] then
				self.c:select({ nodes = { "collider/" .. result.report.created[1].id } })
			end
		elseif d.kind == "drawShape" then
			if math.abs(x - startX) < 0.01 or math.abs(y - startY) < 0.01 then
				return
			end
			local drawn = CanvasTools.dragShape(self.collisionShape, startX, startY, x, y)
			if d.into.kind == "copy" then
				local operation, index = InstanceCollision.drawOnCopy(d.project.library, doc, d.into.copy, drawn)
				self.c:execute({ operation }, "Draw collision shape")
				self.c:select({ nodes = {}, collision = { objectId = d.into.copy.id, index = index } })
			else
				self.c:execute(
					{ InstanceCollision.drawOnDefinition(d.project.library, doc, d.into.copy, drawn) },
					"Draw collision shape on all copies"
				)
			end
		elseif d.kind == "collision" and (math.abs(dx) + math.abs(dy) > 0.001) then
			if d.selection.collision then
				local object, choice = self:localHit(d.selection.collision)
				local sx, sy = T.vector(T.inverse(T.matrix(object)), dx, dy)
				local shape = choice.shapes[d.selection.collision.index]
				shape.offset.x += sx
				shape.offset.y += sy
				self.c:execute(
					{ { kind = "setInstance", mapId = doc.id, id = object.id, patch = { collision = choice } } },
					"Move collision shape"
				)
			else
				self.c:execute(self:moveOps(d.selection.nodes, dx, dy, doc), "Move collider")
			end
		elseif d.kind == "move" and (math.abs(dx) + math.abs(dy) > 0.001) then
			if d.duplicate then
				self:duplicate(dx, dy)
			else
				local ops = self:moveOps(d.keys, dx, dy, doc)
				if #ops > 0 then
					self.c:execute(ops, "Move selection")
				end
			end
		elseif d.kind == "cells" and (math.abs(dx) + math.abs(dy) > 0.001) then
			self:cellAction(
				{ dx = math.floor(dx / c + 0.5), dy = math.floor(dy / c + 0.5), copy = d.duplicate },
				d.selection
			)
		elseif d.kind == "select" and d.moveBox and CanvasTools.isClick(d.start, d.last) then
			self.c:select({ nodes = {} })
		elseif d.kind == "select" then
			local left, top, right, bottom = math.min(x, d.x), math.min(y, d.y), math.max(x, d.x), math.max(y, d.y)
			if self.c.tab == "Terrain" and not d.moveBox then
				local l, t = math.max(0, math.floor(left / c)), math.max(0, math.floor(top / c))
				local r, b =
					math.min(doc.map.width, math.floor(right / c) + 1),
					math.min(doc.map.length, math.floor(bottom / c) + 1)
				local cells = if r > l and b > t
					then CellSelection.region(
						doc,
						self:paintLayer(),
						self.selectAll,
						{ u = l, v = t, width = r - l, length = b - t }
					)
					else nil
				self.c:select({ nodes = {}, cells = cells })
			else
				local kept = if d.moveBox and d.moveBox.add then d.keys else {}
				self.c:select({ nodes = CanvasTools.boxNodes(self.drawList or {}, left, top, right, bottom, kept) })
			end
		end
		self:draw()
	end)
end
function Editor:zoom(point, factor)
	local x, y = self:world(point)
	self.camera.scale = math.clamp(self.camera.scale * factor, 0.1, 32)
	self.camera.x = x - point.X / self.camera.scale
	self.camera.y = y - point.Y / self.camera.scale
	self:syncCamera()
	self:draw()
end
function Editor:syncCamera()
	if self.playCanvas and self.c.gameGui then
		self.c.gameGui.Studio2DControl:Invoke("camera", self.camera)
	end
end
-- Session navigation only. Text, modal tools, Walk and command shortcuts own their keys.
function Editor:stepPan(dt)
	if
		not self.widget.Enabled
		or self.walk
		or self.drag
		or self.modal
		or self.popup
		or self.typing and self.typing.Parent
		or self.c.mode == "Play" and not self.c.activeDress
		or self:modifier("command")
		or self:modifier("alt")
	then
		return
	end
	local x = (if self.keys.D then 1 else 0) - (if self.keys.A then 1 else 0)
	local y = (if self.keys.S then 1 else 0) - (if self.keys.W then 1 else 0)
	local length = math.sqrt(x * x + y * y)
	if length == 0 then
		return
	end
	local distance = 600 * math.clamp(dt, 0, 1 / 15) * (if self:modifier("shift") then 3 else 1)
	local scale = distance / (length * self.camera.scale)
	self.camera.x += x * scale
	self.camera.y += y * scale
	self:syncCamera()
end
-- A quiet static canvas needs only a low-rate image-load/status poll. Input, Walk,
-- animations, camera/viewport changes and Play continue to draw on the next frame.
function Editor:drawFrame()
	local point, size, camera = self:pointer(), self.canvas.AbsoluteSize, self.camera
	local pointerDraw = not self.c or self.c.tool == "place" or self.drag ~= nil
	local state = {
		if pointerDraw then point.X else 0,
		if pointerDraw then point.Y else 0,
		size.X,
		size.Y,
		camera.x,
		camera.y,
		camera.scale,
	}
	if not pointerDraw then
		self:updateStatus()
	end
	local now = os.clock()
	if
		self.walk
		or self.playCanvas
		or self.animated
		or not U.equal(state, self.lastCanvasFrame)
		or not self.lastCanvasAt
		or now - self.lastCanvasAt >= 0.25
	then
		self.lastCanvasFrame, self.lastCanvasAt = state, now
		self:draw()
	end
end
-- Selection owns overlays/Properties. It does not invalidate static artwork except
-- in Code mode, whose opacity depends on selection. Document/Library identities are
-- validated read views; mutable gesture previews deliberately bypass this reuse.
function Editor:artChanged(library, doc, now)
	local old, camera, size = self.artFrame, self.camera, self.canvas.AbsoluteSize
	local selection = self.c.selection
	if
		old
		and not (self.walk or self.playCanvas or self.animated or self.previewProject)
		and old.library == library
		and old.doc == doc
		and old.x == camera.x
		and old.y == camera.y
		and old.scale == camera.scale
		and old.width == size.X
		and old.height == size.Y
		and old.code == self.code
		and (not self.code or old.selection == selection and old.generation == self.c.selectionGeneration)
		and now - old.at < 0.25
	then
		return false
	end
	self.artFrame = {
		library = library,
		doc = doc,
		x = camera.x,
		y = camera.y,
		scale = camera.scale,
		width = size.X,
		height = size.Y,
		code = self.code,
		selection = selection,
		generation = self.c.selectionGeneration,
		at = now,
	}
	return true
end
function Editor:draw()
	if self.destroyed or not self.widget.Enabled then
		return
	end
	local project = self.previewProject or self.c.project
	local doc = project.maps[self.c.mapId]
	if not doc then
		self:updateStatus()
		return
	end
	local camera = self.camera
	local c = doc.map.cellSize
	local time = workspace:GetServerTimeNow()
	local selection = self.c.selection
	if self.selectedDoc ~= doc or self.selectedSelection ~= selection then
		self.selectedDoc, self.selectedSelection = doc, selection
		self.selectedNodes = {}
		if #(selection.nodes or {}) > 0 then
			local index = self.drag and self.drag.movePreview and self.drag.movePreview.index
			for _, key in ipairs(Tree.descendants(doc, selection.nodes, true, index)) do
				self.selectedNodes[key] = true
			end
		end
	end
	local selected = self.selectedNodes
	local actors, activations, playbacks = {}, {}, {}
	if self.walkBody then
		actors.preview = {
			id = "preview",
			x = self.walkBody.x,
			y = self.walkBody.y,
			motion = self.walkBody.motion,
			facing = self.walkBody.facing,
			activatedAt = self.walkBody.activatedAt,
			localActor = true,
		}
	end
	if self.playCanvas and self.c.gameGui then
		if not self.transientAt or time - self.transientAt > 0.2 then
			self.transientAt = time
			self.transient = self.c.gameGui.Studio2DControl:Invoke("renderState")
		end
		if self.transient then
			actors = self.transient.actors
			activations = self.transient.activations
			playbacks = self.transient.playbacks
		end
		self.renderer.root.Visible = self.previewProject ~= nil
		self.playCanvas.Visible = self.previewProject == nil
	end
	local options = {
		editor = true,
		selected = selected,
		code = self.code,
		actors = actors,
		activations = activations,
		playbacks = playbacks,
	}
	local ghost = self:placementGhost(project, doc)
	if ghost then
		options.ghost = ghost.ids
	end
	if not self.playCanvas or self.previewProject then
		local displayed = if ghost then ghost.doc else doc
		if self:artChanged(project.library, displayed, time) then
			self.drawList = self.renderer:draw(project.library, displayed, camera, time, options)
			if ghost then
				local picked = {}
				for _, item in ipairs(self.drawList) do
					if not ghost.ids[item.id] then
						table.insert(picked, item)
					end
				end
				self.drawList = picked
			end
		end
	else
		options.camera = camera
		options.viewport =
			{ x = self.canvas.AbsoluteSize.X / camera.scale, y = self.canvas.AbsoluteSize.Y / camera.scale }
		self.drawList = Draw.build(project.library, doc, time, options)
	end
	self.animated = false
	for _, item in ipairs(self.drawList) do
		if item.animated then
			self.animated = true
			break
		end
	end
	local overlayIndex = 0
	local originX, originY = Renderer.pixel(camera.x, camera.scale), Renderer.pixel(camera.y, camera.scale)
	local function outline(shape, tint, fill)
		local w, h =
			if shape.shape == "circle" then shape.r * 2 else shape.w,
			if shape.shape == "circle" then shape.r * 2 else shape.h
		local extent = math.max(w, h)
		if
			shape.x + extent < camera.x
			or shape.y + extent < camera.y
			or shape.x - extent > camera.x + self.canvas.AbsoluteSize.X / camera.scale
			or shape.y - extent > camera.y + self.canvas.AbsoluteSize.Y / camera.scale
		then
			return
		end
		if overlayIndex >= 4096 then
			return
		end
		overlayIndex += 1
		local f = self.overlays[overlayIndex]
		if not f then
			f = frame(self.overlayRoot, "Shape")
			node("UIStroke", f, { Thickness = 1.5, Transparency = 0.05 })
			node("UICorner", f)
			self.overlays[overlayIndex] = f
		end
		f.Visible = true
		local left, right = Renderer.span(shape.x - w / 2, shape.x + w / 2, camera.scale, originX)
		local top, bottom = Renderer.span(shape.y - h / 2, shape.y + h / 2, camera.scale, originY)
		f.Position = UDim2.fromOffset(left, top)
		f.Size = UDim2.fromOffset(right - left, bottom - top)
		f.BackgroundColor3 = tint
		f.AnchorPoint = Vector2.zero
		f.BackgroundTransparency = if fill then 0.82 else 1
		f.Rotation = shape.rotation or 0
		f.ZIndex = 80001
		f.UIStroke.Color = tint
		f.UICorner.CornerRadius = UDim.new(if shape.shape == "circle" then 1 else 0, 0)
		return f
	end
	outline({
		shape = "rect",
		x = doc.map.width * c / 2,
		y = doc.map.length * c / 2,
		w = doc.map.width * c,
		h = doc.map.length * c,
	}, color.line, false)
	if self.grid then
		local step = math.max(1, math.ceil(12 / (c * camera.scale)))
		local left, right =
			math.max(0, math.floor(camera.x / c / step) * step),
			math.min(doc.map.width, math.ceil((camera.x + self.canvas.AbsoluteSize.X / camera.scale) / c))
		local top, bottom =
			math.max(0, math.floor(camera.y / c / step) * step),
			math.min(doc.map.length, math.ceil((camera.y + self.canvas.AbsoluteSize.Y / camera.scale) / c))
		for u = left, right, step do
			outline(
				{ shape = "rect", x = u * c, y = (top + bottom) * c / 2, w = 0.01, h = (bottom - top) * c },
				color.line,
				false
			)
		end
		for v = top, bottom, step do
			outline(
				{ shape = "rect", x = (left + right) * c / 2, y = v * c, w = (right - left) * c, h = 0.01 },
				color.line,
				false
			)
		end
	end
	self.contextBounds = nil
	for _, item in ipairs(self.drawList) do
		if selected[item.nodeKey] then
			local b = item.bounds
			outline(
				{ shape = "rect", x = (b[1] + b[3]) / 2, y = (b[2] + b[4]) / 2, w = b[3] - b[1], h = b[4] - b[2] },
				color.accent,
				false
			)
			local all = self.contextBounds or { b[1], b[2], b[3], b[4] }
			all[1] = math.min(all[1], b[1])
			all[2] = math.min(all[2], b[2])
			all[3] = math.max(all[3], b[3])
			all[4] = math.max(all[4], b[4])
			self.contextBounds = all
		end
	end
	if self.c.selection.cells then
		if not self.selectionBounds then
			local b = CellSelection.bounds(self.c.selection.cells)
			self.selectionBounds = {
				shape = "rect",
				x = (b.u + b.width / 2) * c,
				y = (b.v + b.length / 2) * c,
				w = b.width * c,
				h = b.length * c,
			}
		end
		if self.selectionBounds then
			outline(self.selectionBounds, color.accent, false)
		end
	end
	if self.c.tool == "collision" then
		if self.collisionDoc ~= doc or self.collisionLibrary ~= project.library then
			self.collisionDoc = doc
			self.collisionLibrary = project.library
			self.collisionField = Collision.build(project, doc)
		end
		if doc.map.view == "top" then
			for _, shape in ipairs(self.collisionField.shapes) do
				outline(shape, if shape.kind == "open" then color.green else color.red, true)
			end
		else
			for key, kind in pairs(self.collisionField.cells) do
				local u, v = U.cell(key)
				outline(
					{ shape = "rect", x = (u + 0.5) * c, y = (v + 0.5) * c, w = c, h = c },
					if kind == "ladder" then color.green elseif kind == "platform" then color.accent else color.red,
					true
				)
			end
		end
	end
	local d = self.drag
	if d and d.currentX and (d.kind == "select" or d.kind == "newCollider" or d.kind == "drawShape") then
		local x, y, _, _, startX, startY =
			CanvasTools.dragCoordinates(d.kind, d.x, d.y, d.currentX, d.currentY, c, self.c.snap)
		outline({
			shape = if d.kind == "select" then "rect" else self.collisionShape,
			x = (x + startX) / 2,
			y = (y + startY) / 2,
			w = math.max(0.1, math.abs(x - startX)),
			h = math.max(0.1, math.abs(y - startY)),
			r = math.max(0.1, math.abs(x - startX), math.abs(y - startY)) / 2,
		}, if self.collisionMode == "open" then color.green else color.accent, true)
	end
	self.gizmo = nil
	self.gizmoHandles = {}
	if not self.walk and (self.c.tool == "move" or self.c.tool == "collision" and self.collisionMode == "select") then
		self.gizmo = CanvasTools.target(project, doc, self.c.selection, self.c.tool == "collision")
		if self.gizmo then
			outline(self.gizmo.shape, color.accent, false)
			self.gizmoHandles = CanvasTools.handles(self.gizmo, camera.scale)
		end
	end
	for i, handle in ipairs(self.gizmoHandles) do
		local f = self.handles[i]
		if not f then
			f = frame(self.overlayRoot, "TransformHandle", nil, UDim2.fromOffset(9, 9), color.text)
			f.Active = true
			f.AnchorPoint = Vector2.new(0.5, 0.5)
			f.ZIndex = 80005
			node("UICorner", f)
			node("UIStroke", f, { Color = color.accent, Thickness = 2 })
			f.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 then
					self:run(function()
						self:begin(self:pointer(), input)
					end)
				end
			end)
			self.handles[i] = f
		end
		f.Visible = true
		f.Position = UDim2.fromOffset((handle.x - camera.x) * camera.scale, (handle.y - camera.y) * camera.scale)
		f.UICorner.CornerRadius = UDim.new(if handle.kind == "rotate" or handle.kind == "depth" then 1 else 0, 0)
		f.BackgroundColor3 = if handle.kind == "depth" then Color3.fromRGB(249, 198, 82) else color.text
	end
	for i = #self.gizmoHandles + 1, #self.handles do
		self.handles[i].Visible = false
	end
	for i = overlayIndex + 1, #self.overlays do
		self.overlays[i].Visible = false
	end
	while #self.overlays > math.max(256, overlayIndex) do
		table.remove(self.overlays):Destroy()
	end
	self:positionContext()
	self:updateStatus()
end
function Editor:walkPreview()
	assert(self.c.mode == "Edit", "Walk preview is available in Edit; use Resume Play to return to the game")
	if self.walk then
		self.walk = false
		self.walkBody = nil
		self.camera = self.walkCamera or self.camera
		self:refresh()
		return
	end
	local doc = assert(self.c:doc(), "Create a map first")
	self.walkField = Collision.build(self.c.project, doc)
	self.walkDoc = doc
	local spawn = doc.map.spawns[doc.map.defaultSpawn]
		or { u = math.floor(doc.map.width / 2), v = math.floor(doc.map.length / 2) }
	local body = Movement.body(self.c.project.library, doc.map.view)
	local found
	for radius = 0, math.max(doc.map.width, doc.map.length) do
		for v = math.max(0, spawn.v - radius), math.min(doc.map.length - 1, spawn.v + radius) do
			for u = math.max(0, spawn.u - radius), math.min(doc.map.width - 1, spawn.u + radius) do
				if radius == 0 or math.max(math.abs(u - spawn.u), math.abs(v - spawn.v)) == radius then
					local x, y = Movement.arrival(doc, { u = u, v = v })
					local free = if doc.map.view == "top"
						then self.walkField:clear(
							x * doc.map.cellSize,
							y * doc.map.cellSize,
							body.radius * doc.map.cellSize
						)
						else Movement.clearSide(self.walkField, x, y, body)
					if free then
						found = Movement.new(x, y)
						break
					end
				end
			end
			if found then
				break
			end
		end
		if found then
			break
		end
	end
	assert(found, "There is no clear place for the player body")
	if doc.map.view == "side" then
		found.facing = "right"
	end
	self.walkBody = found
	self.walk = true
	self.walkCamera = U.copy(self.camera)
	self.c.tool = "move"
	self:refresh()
	self.c:status("Walk preview · WASD / arrows · Space jumps · P returns to editing")
end
function Editor:stepWalk(dt)
	if self.typing or self.modal or self.popup then
		return
	end
	local doc = self.c:doc()
	if not doc then
		self.walk = false
		self.walkBody = nil
		return
	end
	if doc ~= self.walkDoc then
		self.walkField = Collision.build(self.c.project, doc)
		self.walkDoc = doc
	end
	local input = PlayerInput.intent(self.keys)
	local body = Movement.body(self.c.project.library, doc.map.view)
	local previous = self.walkBody
	self.walkBody = if doc.map.view == "top"
		then Movement.top(self.walkField, previous, input, dt, doc.map.cellSize, body.radius)
		else Movement.side(self.walkField, previous, input, dt, body, Movement.settings(doc.map))
	self.walkBody.activatedAt = if previous.motion ~= self.walkBody.motion
		then workspace:GetServerTimeNow()
		else previous.activatedAt
	local size, scale = self.canvas.AbsoluteSize, self.camera.scale
	self.camera.x = Renderer.follow(self.walkBody.x * doc.map.cellSize, size.X, scale) / scale
	self.camera.y = Renderer.follow(self.walkBody.y * doc.map.cellSize, size.Y, scale) / scale
end
function Editor:setDress(active)
	self.c:setDress(active)
	if active then
		local canvas = self.c.gameGui:FindFirstChild("Canvas")
		assert(canvas, "Play canvas is unavailable")
		self.playCanvas = canvas
		canvas.Parent = self.canvas
		canvas.Position = UDim2.new()
		canvas.Size = UDim2.fromScale(1, 1)
		self.camera = {
			x = self.c.gameGui:GetAttribute("CameraX") or 0,
			y = self.c.gameGui:GetAttribute("CameraY") or 0,
			scale = self.c.gameGui:GetAttribute("CameraScale") or 1,
		}
		self:syncCamera()
		self.renderer.root.Visible = false
		self.widget.Enabled = true
	else
		if self.playCanvas then
			self.playCanvas.Parent = self.c.gameGui
			self.playCanvas.Visible = true
			self.playCanvas.Size = UDim2.fromScale(1, 1)
			self.playCanvas = nil
		end
		self.renderer.root.Visible = true
		self.widget.Enabled = false
	end
	self:refresh()
end
-- Cmd/Ctrl+Shift+8 turns Set Dress on and off. F8 is not used, because it is Studio's Run key and
-- the Play/Pause key on Apple keyboards.
-- The game view never records modifier keys, so the key's own InputObject is read first.
function Editor:dressKey(input)
	if input.KeyCode ~= Enum.KeyCode.Eight then
		return false
	end
	local function down(modifier)
		return input:IsModifierKeyDown(modifier)
	end
	return (down(Enum.ModifierKey.Shift) or self:modifier("shift"))
		and (down(Enum.ModifierKey.Meta) or down(Enum.ModifierKey.Ctrl) or self:modifier("command"))
end
-- One press can arrive as a bound plugin action and as a key, so a second toggle within 0.25 s is the same press.
function Editor:toggleDress()
	assert(self.c.mode == "Play", "Set Dress runs during a playtest")
	local now = os.clock()
	if self.dressToggledAt and now - self.dressToggledAt < 0.25 then
		return
	end
	self.dressToggledAt = now
	self:setDress(not self.c.activeDress)
end
function Editor:key(input)
	if not PlayerInput.press(self.keys, input) then
		return
	end
	local key = input.KeyCode.Name
	self.widget:SetAttribute("Studio2DLastKey", key)
	self.keyConnections = self.keyConnections or {}
	if not self.keyConnections[input] then
		local released
		released = input.Changed:Connect(function()
			if
				(input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel)
				and not PlayerInput.release(self.keys, input)
			then
				self.keyConnections[input] = nil
				released:Disconnect()
			end
		end)
		self.keyConnections[input] = released
	end
	if self.typing and self.typing.Parent then
		return
	end
	self.typing = nil
	if self.modal then
		if self.cutWorkspace and self.cutWorkspace.modal == self.modal and self:modifier("command") and key == "Z" then
			self:run(function()
				self.cutWorkspace:history(if self:modifier("shift") then "redo" else "undo")
			end)
			return
		end
		if key == "Escape" then
			if self.cutWorkspace and self.cutWorkspace:cancelGesture() then
				return
			end
			self:closeDialog()
		end
		return
	end
	if self.popup then
		if key == "Escape" then
			self.popup:Destroy()
			self.popup = nil
		end
		return
	end
	if self.c.mode == "Play" and self:dressKey(input) then
		self:run(function()
			self:toggleDress()
		end)
		return
	end
	if self.walk then
		if key == "P" or key == "Escape" then
			self:walkPreview()
		end
		return
	end
	if key == "Escape" then
		self:finish(true)
		if self.c.tool == "place" then
			self:setTool("move")
		end
		if self.code then
			self.code = false
			self:refresh()
		else
			self.c:select({ nodes = {} })
		end
		return
	end
	local cmd, shift = self:modifier("command"), self:modifier("shift")
	if cmd then
		if key == "Z" then
			if self.c.mode == "Play" then
				self:run(function()
					self.c:undo(shift)
				end)
			end -- Studio owns Edit Undo; do not fire it twice.
		elseif key == "Y" and self.c.mode == "Play" then
			self:run(function()
				self.c:undo(true)
			end)
		elseif key == "C" then
			self:run(function()
				self:copyCells(false)
			end)
		elseif key == "X" then
			self:run(function()
				self:copyCells(true)
			end)
		elseif key == "V" then
			self:run(function()
				self:pasteCells(shift)
			end)
		elseif key == "J" then
			self:run(function()
				if shift then
					self:cellAction({ newLayerName = "Selection" })
				else
					self:duplicate()
				end
			end)
		elseif key == "G" then
			self:run(function()
				if shift then
					self:ungroup()
				else
					self:group()
				end
			end)
		elseif key == "E" then
			self:run(function()
				self:merge()
			end)
		elseif key == "D" then
			self.c:select({ nodes = {} })
		elseif key == "T" then
			self:setTool("move")
			self.c:status("Drag a corner to scale · drag the round handle to rotate · Shift snaps rotation")
		elseif key == "Zero" then
			self:fit()
		elseif key == "One" then
			self:zoom(self.canvas.AbsoluteSize / 2, 1 / self.camera.scale)
		elseif key == "Equals" or key == "Plus" then
			self:zoom(self.canvas.AbsoluteSize / 2, 1.25)
		elseif key == "Minus" then
			self:zoom(self.canvas.AbsoluteSize / 2, 1 / 1.25)
		elseif key == "LeftBracket" or key == "RightBracket" then
			self:run(function()
				self:reorder(if key == "RightBracket" then 1 else -1)
			end)
		elseif key == "S" and self.c.mode == "Play" then
			self:run(function()
				self.c:saveDress()
			end)
		end
	elseif key == "Delete" or key == "Backspace" then
		self:run(function()
			self:delete()
		end)
	elseif key == "F" then
		self:focusSelection()
	elseif key == "P" then
		self:run(function()
			self:walkPreview()
		end)
	elseif key == "Tab" then
		self:togglePanels()
	elseif key == "LeftBracket" or key == "RightBracket" then
		self.brushSize = math.clamp(self.brushSize + (if key == "RightBracket" then 1 else -1), 1, 32)
		self:options()
	elseif ({ Left = true, Right = true, Up = true, Down = true })[key] then
		self:run(function()
			local step = if shift then 10 else 1
			local dx = if key == "Left" then -step elseif key == "Right" then step else 0
			local dy = if key == "Up" then -step elseif key == "Down" then step else 0
			self:nudge(dx, dy)
		end)
	else
		local tool = ({
			V = "move",
			M = "select",
			B = "paint",
			E = "erase",
			G = "fill",
			I = "sample",
			C = "collision",
			H = "hand",
			Z = "zoom",
		})[key]
		if tool then
			self:setTool(tool)
		end
	end
end
-- Editor keys that miss the widget run Studio's own command on Explorer's selection.
function Editor:guardStudio()
	if self.c.guardStudioSelection then
		self.c:guardStudioSelection()
	end
end
function Editor:input()
	local function connect(signal, callback)
		table.insert(self.connections, signal:Connect(callback))
	end
	local function pointer(kind)
		return kind == Enum.UserInputType.MouseButton1
			or kind == Enum.UserInputType.MouseButton2
			or kind == Enum.UserInputType.MouseButton3
	end
	connect(self.canvas.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.Keyboard then
			self:key(input)
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			self:run(function()
				self:rowMenu()
			end)
		elseif
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.MouseButton3
		then
			self:run(function()
				self:begin(self:pointer(), input)
			end)
		end
	end)
	connect(self.canvas.InputChanged, function(input)
		if input.UserInputType == Enum.UserInputType.MouseWheel then
			self:zoom(self:pointer(), if input.Position.Z > 0 then 1.12 else 1 / 1.12)
		end
	end)
	connect(self.widget.WindowFocusReleased, function()
		self.keys = {}
		self:finish(true)
		self:endColumnDrag()
		for _, connection in pairs(self.keyConnections or {}) do
			connection:Disconnect()
		end
		self.keyConnections = {}
		require(script.Parent.LibraryView).cancel(self)
		if self.treeDrag and self.treeDrag.connection then
			self.treeDrag.connection:Disconnect()
		end
		self.treeDrag = nil
	end)
	local function bind(n)
		if n:IsA("GuiObject") and not n:IsA("TextBox") then
			n.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.Keyboard then
					self:key(input)
				elseif pointer(input.UserInputType) then
					self:guardStudio()
				end
			end)
		end
	end
	bind(self.root)
	for _, n in ipairs(self.root:GetDescendants()) do
		bind(n)
	end
	connect(self.root.DescendantAdded, bind)
	if self.c.mode == "Play" then
		connect(UserInputService.InputBegan, function(input, processed)
			if not processed and not self.modal and not self.popup and self:dressKey(input) then
				self:run(function()
					self:toggleDress()
				end)
			end
		end)
	end
end
function Editor:destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true
	self:finish(true)
	self:endColumnDrag()
	self:closeDialog(true)
	if self.popup then
		self.popup:Destroy()
		self.popup = nil
	end
	if self.treeDrag and self.treeDrag.connection then
		self.treeDrag.connection:Disconnect()
	end
	require(script.Parent.LibraryView).cancel(self)
	for _, connection in pairs(self.keyConnections or {}) do
		connection:Disconnect()
	end
	self.keyConnections = {}
	if self.playCanvas and self.c.gameGui then
		self.playCanvas.Parent = self.c.gameGui
	end
	if self.disconnect then
		self.disconnect()
	end
	if self.c.onReview == self.onReview then
		self.c.onReview = nil
	end
	if self.c.onPlay == self.onPlay then
		self.c.onPlay = nil
	end
	if self.c.onOutside == self.onOutside then
		self.c.onOutside = nil
	end
	for _, connection in ipairs(self.connections) do
		connection:Disconnect()
	end
	if self.dressAction then
		self.dressAction:Destroy()
		self.dressAction = nil
	end
	if self.renderer then
		self.renderer:destroy()
	end
	if self.widget then
		self.widget:Destroy()
	end
end
local ui = { node = node, frame = frame, text = text, clear = clear, color = color }
require(script.Parent.Workflows).extend(Editor, ui)
require(script.Parent.GameWorkflows).extend(Editor, ui)
require(script.Parent.Properties).extend(Editor, ui)
require(script.Parent.EditorChrome).extend(Editor, ui)
return Editor
