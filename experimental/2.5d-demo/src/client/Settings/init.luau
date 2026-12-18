-- The player's comfort settings (XAG 117 asks that shake can go to off, the Game Accessibility
-- Guidelines to turn off chromatic effects): a
-- gear at the top right opens a small panel, and each choice is an attribute on the local player that the
-- effects read: ShakeScale (1, 0.5 or 0; BattleCamera), ReduceFlashes (BattleScreen), CameraMoves (BattleCamera's
-- leans and zooms) and ColourSplit (BattleScreen.split). They last for the session. Sizes are UiKit's units,
-- drawn at UiKit.scale.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")

local UiKit = require(script.Parent.Battle.UiKit)
local Constants = require(script.Constants)
local Types = require(script.Types)

local Settings = {}

local CHOICES = Constants.CHOICES
local SIZE = UiKit.SIZE
local GOLD = UiKit.GOLD
local CREAM = UiKit.CREAM
-- A row's pitch.
local PITCH = SIZE.ROW_COMMAND + 4

local function current(choice: Types.Choice): number
	local value = Players.LocalPlayer:GetAttribute(choice.attribute)
	for i, v in choice.values do
		if v == value then
			return i
		end
	end
	return 1
end

function Settings.start()
	local player = Players.LocalPlayer
	for _, choice in CHOICES do
		if player:GetAttribute(choice.attribute) == nil then
			player:SetAttribute(choice.attribute, choice.values[1])
		end
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "ComfortSettings"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = Constants.DISPLAY_ORDER
	local root = UiKit.scaled(gui)
	local gear = Instance.new("TextButton")
	gear.Name = "Gear"
	gear.AnchorPoint = Vector2.new(1, 0)
	gear.Position = UDim2.new(1, -SIZE.MARGIN, 0, Constants.GEAR_Y)
	gear.Size = UDim2.fromOffset(SIZE.BUTTON_H, SIZE.BUTTON_H)
	gear.BackgroundColor3 = UiKit.PANEL
	gear.BackgroundTransparency = 0.1
	gear.Text = Constants.GEAR_TEXT
	gear.TextSize = SIZE.TEXT_MENU
	gear.TextColor3 = GOLD
	gear.Parent = root
	local ring = Instance.new("UIStroke")
	ring.Color = GOLD
	ring.Thickness = 2
	ring.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	ring.Parent = gear
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = gear
	-- UiKit's gilded panel, whose frame keeps whole screen pixels an art pixel at any scale.
	local panel = UiKit.panel(
		root,
		UDim2.fromOffset(Constants.PANEL_WIDTH, 2 * SIZE.PAD + 2 + #CHOICES * PITCH),
		UDim2.new(1, -SIZE.MARGIN, 0, Constants.PANEL_Y),
		Vector2.new(1, 0)
	)
	panel.Name = "Panel"
	panel.Visible = false
	panel.ZIndex = 2
	for i, choice in CHOICES do
		local row = Instance.new("TextButton")
		row.Name = choice.attribute
		row.Position = UDim2.fromOffset(SIZE.PAD + 4, SIZE.PAD + 3 + (i - 1) * PITCH)
		row.Size = UDim2.new(1, -2 * SIZE.PAD - 8, 0, SIZE.ROW_COMMAND)
		row.BackgroundTransparency = 1
		row.FontFace = UiKit.BODY
		row.TextSize = SIZE.TEXT_MENU
		row.TextColor3 = CREAM
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.ZIndex = 3
		row.Parent = panel
		local function show()
			row.Text = string.format(Constants.ROW_FORMAT, choice.label, choice.names[current(choice)])
		end
		show()
		row.MouseButton1Click:Connect(function()
			local index = current(choice) % #choice.values + 1
			player:SetAttribute(choice.attribute, choice.values[index])
			show()
		end)
	end
	gear.MouseButton1Click:Connect(function()
		panel.Visible = not panel.Visible
	end)
	gui.Parent = player:WaitForChild("PlayerGui")
	-- On a compact screen (a phone) the gear stands in the top bar's free strip, over the frame, so the battle's
	-- right column can start at the frame's top.
	local function stand()
		local bar = GuiService.TopbarInset.Height / UiKit.scale
		local inBar = UiKit.compact(root) and bar >= SIZE.BUTTON_H
		gear.Position = UDim2.new(1, -SIZE.MARGIN, 0, if inBar then -(bar + SIZE.BUTTON_H) / 2 else Constants.GEAR_Y)
	end
	stand()
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(stand)
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(stand)
end

return Settings
