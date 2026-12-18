-- The parts that every Hollowmere HUD panel is made from, and the fades that show and hide them.
local TweenService = game:GetService("TweenService")

local FONT_FAMILY = "rbxasset://fonts/families/PressStart2P.json"
-- Transparency values: a panel lets a little of the game show through.
local OPAQUE = 0
local PANEL_TRANSPARENCY = 0.15
local INVISIBLE = 1

local UI = {}

UI.font = Font.new(FONT_FAMILY)
-- The font is drawn on a grid of 8 pixels, so it is sharp only at multiples of 8.
UI.textSize = { small = 8, normal = 16, large = 24 }
-- The thickness of the line around a panel, in pixels.
UI.borderThickness = 2
UI.color = {
	panel = Color3.fromRGB(27, 29, 38),
	border = Color3.fromRGB(214, 218, 230),
	text = Color3.fromRGB(255, 255, 255),
	gold = Color3.fromRGB(255, 204, 72),
	red = Color3.fromRGB(232, 72, 72),
	xp = Color3.fromRGB(96, 196, 255),
	track = Color3.fromRGB(58, 44, 52),
}

-- The properties that a fade changes, by class.
local FADED = {
	Frame = { "BackgroundTransparency" },
	TextLabel = { "BackgroundTransparency", "TextTransparency" },
	TextButton = { "BackgroundTransparency", "TextTransparency" },
	UIStroke = { "Transparency" },
}
-- The value that each faded property has when its instance is fully shown.
-- Strong keys: Roblox can collect an Instance's Lua handle while the Instance still exists,
-- which would silently drop entries from a weak-keyed table.
local resting = {}

function UI.make(className, parent, props)
	local instance = Instance.new(className)
	if instance:IsA("GuiObject") then
		instance.BorderSizePixel = 0
		instance.BackgroundTransparency = INVISIBLE
		-- The size Instance.new gives would act as a minimum under AutomaticSize.
		if props.AutomaticSize then
			instance.Size = UDim2.new()
		end
	end
	if instance:IsA("TextLabel") or instance:IsA("TextButton") then
		instance.FontFace = UI.font
		instance.TextSize = UI.textSize.normal
		instance.TextColor3 = UI.color.text
		instance.Text = ""
	end
	if instance:IsA("TextButton") then
		instance.AutoButtonColor = false
	end
	for key, value in props do
		instance[key] = value
	end
	if FADED[className] then
		local values = {}
		for _, name in FADED[className] do
			values[name] = instance[name]
		end
		resting[instance] = values
		instance.Destroying:Connect(function()
			resting[instance] = nil
		end)
	end
	instance.Parent = parent
	return instance
end

function UI.label(parent, props)
	return UI.make("TextLabel", parent, props)
end

function UI.line(parent, size, props, className)
	props.TextSize = size
	props.Size = UDim2.fromOffset(0, size)
	props.AutomaticSize = Enum.AutomaticSize.X
	return UI.make(className or "TextLabel", parent, props)
end

function UI.solid(parent, color, props)
	props.BackgroundColor3 = color
	props.BackgroundTransparency = OPAQUE
	return UI.make("Frame", parent, props)
end

function UI.bar(parent, color, props)
	return UI.solid(UI.solid(parent, UI.color.track, props), color, { Size = UDim2.fromScale(0, 1) })
end

function UI.panel(className, parent, props, padding)
	props.BackgroundColor3 = UI.color.panel
	props.BackgroundTransparency = PANEL_TRANSPARENCY
	local panel = UI.make(className, parent, props)
	UI.make("UIStroke", panel, {
		Color = UI.color.border,
		Thickness = UI.borderThickness,
		LineJoinMode = Enum.LineJoinMode.Miter,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
	local pad = UDim.new(0, padding)
	UI.make("UIPadding", panel, { PaddingTop = pad, PaddingBottom = pad, PaddingLeft = pad, PaddingRight = pad })
	return panel
end

function UI.list(parent, direction, gap, align, valign)
	return UI.make("UIListLayout", parent, {
		FillDirection = direction,
		Padding = UDim.new(0, gap),
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
		VerticalAlignment = valign or Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	})
end

function UI.sprite(parent, rows, palette, pixel, order)
	local size = UDim2.fromOffset(#rows[1] * pixel, #rows * pixel)
	local sprite = UI.make("Frame", parent, { Size = size, LayoutOrder = order })
	local square = UDim2.fromOffset(pixel, pixel)
	local cells = {}
	for y, row in rows do
		for x = 1, #row do
			local key = string.sub(row, x, x)
			if palette[key] then
				local position = UDim2.fromOffset((x - 1) * pixel, (y - 1) * pixel)
				local frame = UI.solid(sprite, palette[key], { Position = position, Size = square })
				table.insert(cells, { key = key, x = x, frame = frame })
			end
		end
	end
	return sprite, cells
end

local function eachFaded(root, visit)
	local parts = root:GetDescendants()
	table.insert(parts, root)
	for _, part in parts do
		if resting[part] then
			visit(part, resting[part])
		end
	end
end

function UI.fadeIn(root, seconds)
	root.Visible = true
	eachFaded(root, function(part, values)
		for name in values do
			part[name] = INVISIBLE
		end
		TweenService:Create(part, TweenInfo.new(seconds), values):Play()
	end)
end

function UI.fadeOut(root, seconds, current)
	eachFaded(root, function(part, values)
		local goal = {}
		for name in values do
			goal[name] = INVISIBLE
		end
		TweenService:Create(part, TweenInfo.new(seconds), goal):Play()
	end)
	task.delay(seconds, function()
		if not current or current() then
			root.Visible = false
		end
	end)
end

-- Returns a function that starts a new turn. Each turn is a function that says whether it is
-- still the latest turn, so a delayed step can tell that something newer replaced it.
function UI.serial()
	local latest = 0
	return function()
		latest += 1
		local mine = latest
		return function()
			return latest == mine
		end
	end
end

return UI
