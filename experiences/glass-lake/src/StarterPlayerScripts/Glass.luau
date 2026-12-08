--!strict
-- The smoked-glass look shared by the stop menu and the overhead view

local Glass = {}

Glass.SMOKE = Color3.fromRGB(24, 28, 48)
Glass.WHITE = Color3.fromRGB(255, 255, 255)
Glass.SOFT = Color3.fromRGB(218, 226, 246)
Glass.SHADE = Color3.fromRGB(10, 12, 28)
Glass.ICE = Color3.fromRGB(160, 225, 255)

-- Smoked glass: a dark translucent fill that keeps light text readable over the bright sky, deepest toward the
-- top-left, with a thin edge that catches the light. Gradients only affect the object they're on, so content goes in
-- children
function Glass.frost(object: GuiObject, transparency: number, radius: UDim): UIStroke
	object.BackgroundColor3 = Glass.SMOKE
	object.BackgroundTransparency = transparency
	object.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius
	corner.Parent = object
	local sheen = Instance.new("UIGradient")
	sheen.Rotation = 55
	sheen.Transparency = NumberSequence.new(0, 0.25)
	sheen.Parent = object
	local edge = Instance.new("UIStroke")
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Color = Glass.WHITE
	edge.Transparency = 0.35
	local edgeFade = Instance.new("UIGradient")
	edgeFade.Rotation = 55
	edgeFade.Transparency = NumberSequence.new(0, 0.8)
	edgeFade.Parent = edge
	edge.Parent = object
	return edge
end

function Glass.text(parent: Instance, value: string, size: number, color: Color3, font: Enum.Font): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 0, size + 4)
	label.Font = font
	label.TextSize = size
	label.TextColor3 = color
	label.TextXAlignment = Enum.TextXAlignment.Left
	-- A faint dark outline keeps text legible wherever it lands on something bright
	label.TextStrokeColor3 = Glass.SHADE
	label.TextStrokeTransparency = 0.85
	label.Text = value
	label.Parent = parent
	return label
end

function Glass.circle(parent: Instance, size: number, color: Color3, transparency: number): Frame
	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(size, size)
	dot.BackgroundColor3 = color
	dot.BackgroundTransparency = transparency
	dot.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = dot
	dot.Parent = parent
	return dot
end

-- A pill of glass with a centered label; pass a width in pixels, or leave it out to fill the parent's width
function Glass.button(parent: Instance, value: string, width: number?): (TextButton, TextLabel)
	local button = Instance.new("TextButton")
	button.Text = ""
	button.AutoButtonColor = false
	button.Size = if width then UDim2.fromOffset(width, 30) else UDim2.new(1, 0, 0, 30)
	Glass.frost(button, 0.5, UDim.new(0.5, 0))
	local label = Glass.text(button, value, 13, Glass.WHITE, Enum.Font.GothamBold)
	label.Size = UDim2.fromScale(1, 1)
	label.TextXAlignment = Enum.TextXAlignment.Center
	button.Parent = parent
	return button, label
end

-- A row of options in one pill of glass, filling the parent's width. A clicked option shows as chosen and
-- `onPick` gets its index; the returned function shows an option as chosen without calling `onPick`
function Glass.segmented(parent: Instance, labels: { string }, onPick: (number) -> ()): (Frame, (number) -> ())
	local options: { { button: TextButton, label: TextLabel } } = {}
	local function choose(index: number)
		for i, option in options do
			option.button.BackgroundTransparency = if i == index then 0.72 else 1
			option.label.TextColor3 = if i == index then Glass.WHITE else Glass.SOFT
		end
	end
	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(1, 0, 0, 28)
	Glass.frost(frame, 0.55, UDim.new(0.5, 0))
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 2)
	padding.PaddingBottom = UDim.new(0, 2)
	padding.PaddingLeft = UDim.new(0, 2)
	padding.PaddingRight = UDim.new(0, 2)
	padding.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = frame
	for i, value in labels do
		local option = Instance.new("TextButton")
		option.Name = value
		option.Text = ""
		option.AutoButtonColor = false
		option.BackgroundColor3 = Glass.WHITE
		option.BackgroundTransparency = 1
		option.BorderSizePixel = 0
		option.Size = UDim2.fromScale(1 / #labels, 1)
		option.LayoutOrder = i
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = option
		local label = Glass.text(option, value, 12, Glass.SOFT, Enum.Font.GothamBold)
		label.Size = UDim2.fromScale(1, 1)
		label.TextXAlignment = Enum.TextXAlignment.Center
		option.Activated:Connect(function()
			choose(i)
			onPick(i)
		end)
		option.Parent = frame
		table.insert(options, { button = option, label = label })
	end
	frame.Parent = parent
	return frame, choose
end

return table.freeze(Glass)
