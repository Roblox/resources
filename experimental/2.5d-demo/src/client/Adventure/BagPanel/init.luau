-- The bag: the key items the players hold together (the workspace's KeyItems, named by Quest.itemName) and this
-- player's materials (Materials, named by BattleData.loot), each on a row with its icon and its count at the right,
-- then its gold on a foot row of its own under a gold rule (the coin, and the sum at TEXT_NUMBER), and the key that
-- closes it ([B] Close, as every other panel shows its keys). A Bag plate at the top right, beside the settings gear (a
-- [B] key cap and the word), or the B key opens and shuts it; it hides during a battle.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.GameShared
local BattleData = require(Shared.Battle.BattleData)
local Bag = require(Shared.Adventure.Bag)
local Quest = require(Shared.Adventure.Quest)
local SharedConstants = require(Shared.Constants)
local UiKit = require(script.Parent.Parent.Battle.UiKit)
local Constants = require(script.Constants)

local BagPanel = {}

type Line = { text: string, heading: boolean?, icon: string?, count: string? }

local SIZE = UiKit.SIZE
local PAD = SIZE.PAD
-- The Bag plate's right edge, left of the gear (BUTTON_H square), and the panel's top under the plate; the title's
-- band, a row's pitch and a heading's.
local BUTTON_RIGHT = SIZE.MARGIN + SIZE.BUTTON_H + 14
local PANEL_Y = Constants.BUTTON_Y + SIZE.BUTTON_H + 12
local TITLE_H = SIZE.TEXT_TITLE + 18
local ROW = SIZE.TEXT_BODY + 14
local HEADING = SIZE.TEXT_NAME + 12
-- The gold's foot row: its height, and the keys' band under it.
local GOLD_ROW = SIZE.TEXT_NUMBER + 14
local KEYS_H = SIZE.PROMPT_KEY + 24

local function decode(value: unknown): unknown
	if type(value) ~= "string" then
		return nil
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, value)
	return if ok then decoded else nil
end

-- The bag's lines in order: headings, and rows with an icon and a count (a plain number: "x1" in Merriweather's
-- old-style 1 read as "xl").
local function lines(player: Player): { Line }
	local out: { Line } = { { text = Constants.KEY_ITEMS_HEADING_TEXT, heading = true } }
	local held = Quest.applyItems(decode(workspace:GetAttribute(SharedConstants.KEY_ITEMS_ATTRIBUTE)), {})
	for _, item in held do
		table.insert(out, { text = Quest.itemName(item) or item, icon = item })
	end
	if #held == 0 then
		table.insert(out, { text = Constants.EMPTY_TEXT })
	end
	table.insert(out, { text = Constants.MATERIALS_HEADING_TEXT, heading = true })
	local materials = Bag.list(decode(player:GetAttribute(SharedConstants.MATERIALS_ATTRIBUTE)))
	for _, entry in materials do
		local loot = BattleData.loot[entry.item]
		table.insert(
			out,
			{ text = if loot then loot.name else entry.item, icon = entry.item, count = tostring(entry.count) }
		)
	end
	if #materials == 0 then
		table.insert(out, { text = Constants.EMPTY_TEXT })
	end
	return out
end

function BagPanel.start()
	local player = Players.LocalPlayer
	local gui = UiKit.screen("Bag", Constants.DISPLAY_ORDER)
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	local root = UiKit.scaled(gui)
	-- The plate: a [B] key cap and the word (the word alone on a touch screen, where the plate is the key).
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

	local function draw()
		if panel then
			panel:Destroy()
			panel = nil
		end
		local list = lines(player)
		local keys = UserInputService.KeyboardEnabled
		local height = PAD + TITLE_H
		for _, line in list do
			height += if line.heading then HEADING else ROW
		end
		height += Constants.GOLD_GAP + GOLD_ROW + (if keys then KEYS_H else 0) + PAD
		local made = UiKit.panel(
			root,
			UDim2.fromOffset(Constants.PANEL_WIDTH, height),
			UDim2.new(1, -SIZE.MARGIN, 0, PANEL_Y),
			Vector2.new(1, 0)
		)
		made.Name = "Contents"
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
		for _, line in list do
			if line.heading then
				-- A heading in gold, a step out from its rows.
				UiKit.text(made, line.text, SIZE.TEXT_NAME, UiKit.STRONG, UiKit.GOLD, {
					Position = UDim2.fromOffset(PAD + 8, y + 4),
					Size = UDim2.new(1, -2 * PAD - 16, 0, SIZE.TEXT_NAME + 4),
					ZIndex = UiKit.Z.ui,
				})
				y += HEADING
				continue
			end
			local left = PAD + 16
			if line.icon then
				local icon = UiKit.itemIcon(made, line.icon, Constants.ICON_SIZE)
				icon.AnchorPoint = Vector2.new(0, 0.5)
				icon.Position = UDim2.fromOffset(left, y + ROW / 2)
				left += Constants.ICON_SIZE + 10
			end
			UiKit.text(made, line.text, SIZE.TEXT_BODY, UiKit.BODY, if line.icon then UiKit.TEXT else UiKit.DIM, {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromOffset(left, y + ROW / 2),
				Size = UDim2.new(1, -left - PAD - Constants.COUNT_WIDTH - 8, 0, SIZE.TEXT_BODY + 6),
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = UiKit.Z.ui,
			})
			if line.count then
				UiKit.text(made, line.count, SIZE.TEXT_BODY, UiKit.STRONG, UiKit.CREAM, {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -PAD - 10, 0, y + ROW / 2),
					Size = UDim2.fromOffset(Constants.COUNT_WIDTH, SIZE.TEXT_BODY + 6),
					TextXAlignment = Enum.TextXAlignment.Right,
					ZIndex = UiKit.Z.ui,
				})
			end
			y += ROW
		end
		-- The gold: a foot row of its own under a gold rule, the sum at the right in the numbers' size.
		y += Constants.GOLD_GAP
		UiKit.make("Frame", {
			Parent = made,
			Position = UDim2.fromOffset(PAD + 8, y),
			Size = UDim2.new(1, -2 * PAD - 16, 0, 1),
			BackgroundColor3 = UiKit.GOLD,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
		})
		local coin = UiKit.itemIcon(made, Constants.GOLD_ICON, Constants.ICON_SIZE)
		coin.AnchorPoint = Vector2.new(0, 0.5)
		coin.Position = UDim2.fromOffset(PAD + 16, y + GOLD_ROW / 2)
		UiKit.text(made, Constants.GOLD_TEXT, SIZE.TEXT_BODY, UiKit.BODY, UiKit.TEXT, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromOffset(PAD + 16 + Constants.ICON_SIZE + 10, y + GOLD_ROW / 2),
			Size = UDim2.fromOffset(120, SIZE.TEXT_BODY + 6),
			ZIndex = UiKit.Z.ui,
		})
		local gold = player:GetAttribute(SharedConstants.GOLD_ATTRIBUTE)
		UiKit.text(
			made,
			tostring(if type(gold) == "number" then gold else 0),
			SIZE.TEXT_NUMBER,
			UiKit.STRONG,
			UiKit.CREAM,
			{
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -PAD - 10, 0, y + GOLD_ROW / 2),
				Size = UDim2.fromOffset(Constants.COUNT_WIDTH + 60, SIZE.TEXT_NUMBER + 4),
				TextXAlignment = Enum.TextXAlignment.Right,
				ZIndex = UiKit.Z.ui,
			}
		)
		y += GOLD_ROW
		-- The key that closes it, centred at the foot.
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
			panel:Destroy()
			panel = nil
		elseif not player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
			draw()
		end
	end
	local function refresh()
		if panel then
			draw()
		end
	end

	button.Activated:Connect(toggle)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Constants.TOGGLE_KEY then
			toggle()
		end
	end)
	for _, name in { SharedConstants.MATERIALS_ATTRIBUTE, SharedConstants.GOLD_ATTRIBUTE } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
	workspace:GetAttributeChangedSignal(SharedConstants.KEY_ITEMS_ATTRIBUTE):Connect(refresh)
	local function battle()
		local fighting = player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) == true
		button.Visible = not fighting
		if fighting and panel then
			panel:Destroy()
			panel = nil
		end
	end
	player:GetAttributeChangedSignal(SharedConstants.IN_BATTLE_ATTRIBUTE):Connect(battle)
	battle()
end

return BagPanel
