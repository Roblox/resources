-- The tour: a panel that reaches every part of the demo from any screen. Its Places travel to an area through the
-- showcase's request (src/server/Showcase), and its Sprite lighting rows step every sprite through the showcase's
-- modes (Showcase.setMode: a billboard, baked light, lit quads, and lit quads warmed first), best seen by the cave's
-- fire. A Tour plate at the top right, left of the Bag plate (a [T] key cap and the word, or the word alone on a touch
-- screen, where the plate is the key), or the T key opens and shuts it; it hides during a battle. On a screen too
-- short for it (a phone held sideways) the whole panel shrinks from its top right corner to end at the bottom margin.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)
local Showcase = require(script.Parent.Showcase)
local UiKit = require(script.Parent.Battle.UiKit)
local Constants = require(script.Constants)

local Tour = {}

-- Draws the panel again, or what a row does when it is picked.
type Callback = () -> ()

local SIZE = UiKit.SIZE
local PAD = SIZE.PAD
-- The plate's right edge, left of the Bag plate (BagPanel's BUTTON_RIGHT, its width and a gap), and the panel's top
-- under the plate; the title's band, a row's pitch and a heading's.
local BUTTON_RIGHT = SIZE.MARGIN + SIZE.BUTTON_H + 14 + Constants.BAG_BUTTON_WIDTH + Constants.BUTTON_GAP
local PANEL_Y = Constants.BUTTON_Y + SIZE.BUTTON_H + 12
local TITLE_H = SIZE.TEXT_TITLE + 18
local ROW = SIZE.TEXT_BODY + 18
local HEADING = SIZE.TEXT_NAME + 12
local KEYS_H = SIZE.PROMPT_KEY + 24

local function placeName(name: string): string
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	local area = areas and areas:FindFirstChild(name)
	local shown = area and area:GetAttribute(SharedConstants.DISPLAY_NAME_ATTRIBUTE)
	return if type(shown) == "string" then shown else name
end

function Tour.start()
	local player = Players.LocalPlayer
	local gui = UiKit.screen("Tour", Constants.DISPLAY_ORDER)
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	local root = UiKit.scaled(gui)
	local button = UiKit.make("TextButton", {
		Name = "Open",
		Parent = root,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -BUTTON_RIGHT, 0, Constants.BUTTON_Y),
		Size = UDim2.fromOffset(Constants.BUTTON_WIDTH, SIZE.BUTTON_H),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
	})
	local plate = UiKit.plate(button, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0))
	local keyed = UserInputService.KeyboardEnabled
	if keyed then
		local cap = UiKit.keyCap(plate, Constants.TOGGLE_KEY_TEXT)
		cap.AnchorPoint = Vector2.new(0, 0.5)
		cap.Position = UDim2.new(0, 30, 0.5, 0)
	end
	UiKit.text(plate, Constants.TITLE_TEXT, SIZE.TEXT_MENU, UiKit.BODY, UiKit.CREAM, {
		Position = UDim2.fromOffset(if keyed then 30 + SIZE.PROMPT_KEY + 4 else 0, 0),
		Size = if keyed then UDim2.new(1, -30 - SIZE.PROMPT_KEY - 4 - 26, 1, 0) else UDim2.fromScale(1, 1),
		TextXAlignment = if keyed then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center,
		ZIndex = UiKit.Z.ui,
	})
	button.MouseEnter:Connect(function()
		plate.ImageColor3 = Color3.fromRGB(255, 236, 190)
	end)
	button.MouseLeave:Connect(function()
		plate.ImageColor3 = Color3.new(1, 1, 1)
	end)
	local panel: GuiObject? = nil
	local draw: Callback

	local function close()
		if panel then
			panel:Destroy()
			panel = nil
		end
	end

	draw = function()
		close()
		local keys = UserInputService.KeyboardEnabled
		local rows = 2 * HEADING + (#Constants.PLACES + #Constants.MODE_ROWS) * ROW + (if keys then KEYS_H else 0)
		local height = PAD + TITLE_H + rows + PAD
		local room = root.AbsoluteSize.Y / math.max(UiKit.scale, 1e-3) - PANEL_Y - SIZE.MARGIN
		local made = UiKit.panel(
			root,
			UDim2.fromOffset(Constants.PANEL_WIDTH, height),
			UDim2.new(1, -SIZE.MARGIN, 0, PANEL_Y),
			Vector2.new(1, 0)
		)
		made.Name = "Contents"
		if room > 0 and room < height then
			UiKit.make("UIScale", { Parent = made, Scale = room / height })
		end
		UiKit.text(made, Constants.TITLE_TEXT, SIZE.TEXT_TITLE, UiKit.STRONG, UiKit.GOLD, {
			Position = UDim2.fromOffset(PAD + 8, PAD + 4),
			Size = UDim2.new(1, -2 * PAD - 16, 0, SIZE.TEXT_TITLE + 4),
			ZIndex = UiKit.Z.ui,
		})
		UiKit.make("Frame", {
			Parent = made,
			Position = UDim2.fromOffset(PAD + 8, PAD + TITLE_H - 6),
			Size = UDim2.new(1, -2 * PAD - 16, 0, 1),
			BackgroundColor3 = UiKit.GOLD,
			BackgroundTransparency = 0.3,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
		})
		local y = PAD + TITLE_H
		local function heading(text: string)
			UiKit.text(made, text, SIZE.TEXT_NAME, UiKit.STRONG, UiKit.GOLD, {
				Position = UDim2.fromOffset(PAD + 8, y + 4),
				Size = UDim2.new(1, -2 * PAD - 16, 0, SIZE.TEXT_NAME + 4),
				ZIndex = UiKit.Z.ui,
			})
			y += HEADING
		end
		-- A row the pointer or a tap picks: its words, with the cream band under it while `chosen`.
		local function row(text: string, chosen: boolean, picked: Callback)
			if chosen then
				UiKit.band(made, UDim2.new(1, -2 * PAD - 16, 0, ROW - 4), UDim2.fromOffset(PAD + 8, y + 2))
			end
			local item = UiKit.make("TextButton", {
				Parent = made,
				Position = UDim2.fromOffset(PAD + 16, y),
				Size = UDim2.new(1, -2 * PAD - 24, 0, ROW),
				BackgroundTransparency = 1,
				AutoButtonColor = false,
				FontFace = UiKit.BODY,
				TextSize = SIZE.TEXT_BODY,
				TextColor3 = if chosen then UiKit.INK else UiKit.TEXT,
				TextXAlignment = Enum.TextXAlignment.Left,
				Text = text,
				ZIndex = UiKit.Z.ui + 1,
			})
			item.MouseEnter:Connect(function()
				if not chosen then
					item.TextColor3 = UiKit.GOLD
				end
			end)
			item.MouseLeave:Connect(function()
				if not chosen then
					item.TextColor3 = UiKit.TEXT
				end
			end)
			item.Activated:Connect(picked)
			y += ROW
		end
		heading(Constants.PLACES_HEADING_TEXT)
		for _, name in Constants.PLACES do
			row(placeName(name), false, function()
				close()
				Showcase.go(SharedConstants.SHOWCASE_REQUESTS.GO, name)
			end)
		end
		heading(Constants.MODES_HEADING_TEXT)
		for _, entry in Constants.MODE_ROWS do
			row(entry.name, Showcase.mode == entry.mode, function()
				Showcase.setMode(entry.mode)
				draw()
			end)
		end
		if keys then
			UiKit.keyRow(
				made,
				{ { key = Constants.TOGGLE_KEY_TEXT, verb = Constants.CLOSE_VERB_TEXT } },
				UDim2.new(0.5, 0, 0, y + (KEYS_H - SIZE.PROMPT_KEY - 12) / 2)
			)
		end
		panel = made
	end

	local function toggle()
		if panel then
			close()
		elseif not player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
			draw()
		end
	end
	button.Activated:Connect(toggle)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Constants.TOGGLE_KEY then
			toggle()
		end
	end)
	local function battle()
		local fighting = player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) == true
		button.Visible = not fighting
		if fighting then
			close()
		end
	end
	player:GetAttributeChangedSignal(SharedConstants.IN_BATTLE_ATTRIBUTE):Connect(battle)
	battle()
end

return Tour
