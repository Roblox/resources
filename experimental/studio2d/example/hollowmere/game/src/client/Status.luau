-- The panels that are always on screen: hearts, gold, potions, level and XP at the bottom
-- left, and the quest log at the top right.
local UI = require(script.Parent.UI)

-- Each icon is drawn from rows of letters. A letter names a colour in the icon's table below,
-- and a dot is an empty pixel.
local HEART = {
	".ooo.ooo.",
	"osrrorrro",
	"orrrrrrro",
	"orrrrrrro",
	".orrrrro.",
	"..orrro..",
	"...oro...",
	"....o....",
}
local COIN = { ".oooo.", "oywyyo", "oyyyyo", "oyyyyo", "oyyyyo", ".oooo." }
local POTION = { ".ccc.", "..g..", ".grg.", "grrrg", "grrrg", ".ggg." }

local FULL = Color3.fromRGB(226, 52, 64)
local SHINE = Color3.fromRGB(255, 176, 176)
local EMPTY = Color3.fromRGB(72, 52, 62)
local HEART_COLORS = { o = Color3.fromRGB(18, 12, 16), s = EMPTY, r = EMPTY }
local COIN_COLORS = { o = Color3.fromRGB(150, 96, 24), y = UI.color.gold, w = Color3.fromRGB(255, 246, 200) }
local POTION_COLORS =
	{ c = Color3.fromRGB(156, 104, 60), g = Color3.fromRGB(196, 220, 236), r = Color3.fromRGB(220, 60, 96) }
local XY = Enum.AutomaticSize.XY

-- In the heart icon, "o" is the outline and "s" is the shine. The columns up to
-- HEART_LEFT_COLUMNS are its left half, which lights for the first half heart.
local HEART_OUTLINE, HEART_SHINE = "o", "s"
local HEART_LEFT_COLUMNS = 5
local HALVES_PER_HEART = 2
-- Screen pixels for each pixel of an icon.
local HEART_PIXEL = 3
local ITEM_PIXEL = 2

local QUEST_TITLE = "QUEST"
local LEVEL_FORMAT = "LV %s" -- the player's level

-- Sizes and distances are in pixels.
local MARGIN = 12
local QUEST_TOP = 8
local QUEST_WIDTH = 320
local QUEST_LINE_HEIGHT = 1.25
local PADDING = 8
local ROW_SPACING = 8
local ITEM_SPACING = 6
-- The empty space between the gold and the potions.
local ITEM_GAP = 8
local XP_BAR_WIDTH, XP_BAR_HEIGHT = 96, 6

local Status = {}

function Status.mount(gui, player, names)
	-- Bottom left, because Roblox's chat window takes the top-left corner.
	local panel = UI.panel("Frame", gui, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, MARGIN, 1, -MARGIN),
		AutomaticSize = XY,
	}, PADDING)
	UI.list(panel, Enum.FillDirection.Vertical, ROW_SPACING)

	local function row(order)
		local frame = UI.make("Frame", panel, { AutomaticSize = XY, LayoutOrder = order })
		UI.list(frame, Enum.FillDirection.Horizontal, ITEM_SPACING)
		return frame
	end

	local function read(name, default)
		local value = player:GetAttribute(name)
		return if type(value) == "number" then value else default
	end

	local function watch(attributes, render)
		for _, name in attributes do
			player:GetAttributeChangedSignal(name):Connect(render)
		end
		render()
	end

	local heartRow = row(1)
	local hearts = {}
	watch({ names.hearts, names.maxHearts }, function()
		-- Both attributes count half hearts.
		local slots = math.ceil(math.max(read(names.maxHearts, 0), 0) / HALVES_PER_HEART)
		while #hearts < slots do
			local sprite, cells = UI.sprite(heartRow, HEART, HEART_COLORS, HEART_PIXEL, #hearts + 1)
			table.insert(hearts, { sprite = sprite, cells = cells })
		end
		while #hearts > slots do
			table.remove(hearts).sprite:Destroy()
		end
		local current = read(names.hearts, 0)
		for index, heart in hearts do
			local halves = math.clamp(current - (index - 1) * HALVES_PER_HEART, 0, HALVES_PER_HEART)
			for _, cell in heart.cells do
				if cell.key ~= HEART_OUTLINE then
					local lit = halves >= (if cell.x <= HEART_LEFT_COLUMNS then 1 else HALVES_PER_HEART)
					cell.frame.BackgroundColor3 = if not lit
						then EMPTY
						elseif cell.key == HEART_SHINE then SHINE
						else FULL
				end
			end
		end
	end)

	local itemRow = row(2)
	UI.sprite(itemRow, COIN, COIN_COLORS, ITEM_PIXEL, 1)
	local gold = UI.line(itemRow, UI.textSize.normal, { LayoutOrder = 2 })
	UI.make("Frame", itemRow, { Size = UDim2.fromOffset(ITEM_GAP, 1), LayoutOrder = 3 })
	UI.sprite(itemRow, POTION, POTION_COLORS, ITEM_PIXEL, 4)
	local potions = UI.line(itemRow, UI.textSize.normal, { LayoutOrder = 5 })
	watch({ names.gold, names.potions }, function()
		gold.Text = tostring(read(names.gold, 0))
		potions.Text = tostring(read(names.potions, 0))
	end)

	local levelRow = row(3)
	local level = UI.line(levelRow, UI.textSize.normal, { LayoutOrder = 1 })
	local xpFill = UI.bar(levelRow, UI.color.xp, {
		Size = UDim2.fromOffset(XP_BAR_WIDTH, XP_BAR_HEIGHT),
		LayoutOrder = 2,
	})
	watch({ names.level, names.xp, names.xpNext }, function()
		local goal = read(names.xpNext, 0)
		level.Text = string.format(LEVEL_FORMAT, tostring(read(names.level, 1)))
		xpFill.Size = UDim2.fromScale(if goal > 0 then math.clamp(read(names.xp, 0) / goal, 0, 1) else 0, 1)
	end)

	local quest = UI.panel("Frame", gui, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -MARGIN, 0, QUEST_TOP),
		Size = UDim2.fromOffset(QUEST_WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Visible = false,
	}, PADDING)
	UI.list(quest, Enum.FillDirection.Vertical, ROW_SPACING)
	UI.line(quest, UI.textSize.small, { Text = QUEST_TITLE, TextColor3 = UI.color.gold, LayoutOrder = 1 })
	local questText = UI.label(quest, {
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LineHeight = QUEST_LINE_HEIGHT,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2,
	})
	watch({ names.quest }, function()
		local text = player:GetAttribute(names.quest)
		quest.Visible = type(text) == "string" and text ~= ""
		questText.Text = if quest.Visible then text else ""
	end)
end

return Status
