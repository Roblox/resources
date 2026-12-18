-- The end of the battle: VICTORY with what it gave, ESCAPED, or DEFEAT, and the one choice it offers. The headline
-- stands in gold with a dark stroke over a short gold rule; the rewards are rows with an icon, the label at the left
-- and the value at the right (EXP, gold, the materials this player found, each a plain count); the party's levels are a
-- row of portrait tiles, each with a ribbon ("Lv 3", a gold arrow and "4" in gold for a level up); the footer is a key
-- cap and its verb. The board is as tall as what it holds. A victory's stands left of the screen's middle
-- (VICTORY_CENTRE),
-- clear of the party's victory pose on the right of the stage; ESCAPED and DEFEAT stand in the middle. In a shared
-- battle, a member this player plays shows its battle level, and another member this player's own record of it
-- (progress.party); after a defeat only the leader chooses, and the others see who decides.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local BattleConstants = require(ReplicatedStorage.GameShared.Battle.Constants)
local BattleData = require(ReplicatedStorage.GameShared.Battle.BattleData)
local BattleTypes = require(ReplicatedStorage.GameShared.Battle.Types)
local Constants = require(script.Constants)
local Types = require(script.Types)
local PartyPanelTypes = require(script.Parent.PartyPanel.Types)
local UiKit = require(script.Parent.UiKit)
local Messages = require(script.Parent.Messages)
local BattleInput = require(script.Parent.BattleInput)
local BattleInputConstants = require(script.Parent.BattleInput.Constants)

local ResultsBoard = {}

-- A member's level after the battle as this player sees it, and its level up if it had one.
type MemberResult = { key: string, unit: string, level: number, up: BattleTypes.LevelUp? }

-- A reward's row: its icon (UiKit.itemIcon), its label and its value.
type RewardRow = { icon: string, label: string, value: string }

-- Takes the board's one choice.
type Choose = () -> ()

local CLOSE_CHOICES = BattleConstants.CLOSE_CHOICES
local OUTCOMES = BattleConstants.OUTCOMES

local text = UiKit.text
local SIZE = UiKit.SIZE
-- The heights that follow UiKit's sizes: the headline's band, a reward row's pitch, a level tile and its ribbon, a
-- line's pitch (a defeat's words) and the footer's band.
local HEAD_H = SIZE.TEXT_HEADLINE + 8
local REWARD = SIZE.TEXT_NUMBER + 12
local TILE = SIZE.PORTRAIT_TURN
local RIBBON_H = SIZE.TEXT_LABEL + 12
local LINE = SIZE.TEXT_BODY + 14
local FOOT = SIZE.PROMPT_KEY + 34

local root: Instance? = nil
local shown: GuiObject? = nil
local choose: Choose? = nil

function ResultsBoard.build(parent: Instance)
	root = parent
	shown = nil
	choose = nil
end

-- A member's level for a member that another player plays: this player's own record of it after the battle
-- (progress.party), and a level up when it rose past the record before (`before`, the Party attribute).
local function recordOf(
	share: BattleTypes.MemberReward,
	progress: BattleTypes.Progress?,
	before: BattleTypes.PartyProgress?
): (number, BattleTypes.LevelUp?)
	local after = progress and progress.party and progress.party[share.key]
	local was = type(before) == "table" and before[share.key]
	local level = if type(after) == "table" and type(after.level) == "number" then after.level else share.level
	local from = if type(was) == "table" and type(was.level) == "number" then was.level else level
	return level, if level > from then { from = from, to = level } else nil
end

-- Each member's level after the battle, and its level up if it had one, as this player sees them (`view`, as in show).
local function levelsOf(
	rewards: BattleTypes.Rewards?,
	progress: BattleTypes.Progress?,
	view: Types.View?
): { MemberResult }
	local out: { MemberResult } = {}
	for _, share in if rewards then rewards.members or {} else {} do
		local level = share.level
		local up = share.levelUp
		if view and view.owned and not view.owned[share.key] then
			level, up = recordOf(share, progress, view.before)
		end
		table.insert(out, { key = share.key, unit = share.unit, level = level, up = up })
	end
	return out
end

-- { [member key] = { level, maxHp } } after a victory, maxHp the level's own (BattleData.levels): the party panel shows
-- them under the board.
function ResultsBoard.levels(
	rewards: BattleTypes.Rewards?,
	progress: BattleTypes.Progress?,
	view: Types.View?
): PartyPanelTypes.Levels
	local out: PartyPanelTypes.Levels = {}
	for _, member in levelsOf(rewards, progress, view) do
		if type(member.level) == "number" then
			local rows = BattleData.levels.stats[member.unit]
			local stats = rows and rows[member.level]
			out[member.key] = { level = member.level, maxHp = stats and stats.hp }
		end
	end
	return out
end

-- A reward's row at `y`: its icon, its label at the left and its value at the right.
local function reward(board: GuiObject, y: number, icon: string, label: string, value: string)
	local mark = UiKit.itemIcon(board, icon, Constants.ICON_SIZE)
	mark.AnchorPoint = Vector2.new(0, 0.5)
	mark.Position = UDim2.fromOffset(Constants.INSIDE, y + REWARD / 2)
	text(board, label, SIZE.TEXT_BODY, UiKit.BODY, UiKit.TEXT, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(Constants.INSIDE + Constants.ICON_SIZE + 14, y + REWARD / 2),
		Size = UDim2.new(0.6, 0, 0, SIZE.TEXT_BODY + 6),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = UiKit.Z.ui,
	})
	text(board, value, SIZE.TEXT_NUMBER, UiKit.STRONG, UiKit.CREAM, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -Constants.INSIDE, 0, y + REWARD / 2),
		Size = UDim2.fromOffset(200, SIZE.TEXT_NUMBER + 4),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = UiKit.Z.ui,
	})
end

-- A member's tile at `x`, `y` (its top-left): its portrait and, under it, its level's ribbon.
local function tile(board: GuiObject, x: number, y: number, member: MemberResult)
	local unit = BattleData.units[member.unit]
	local portrait = UiKit.portrait(board, if unit then unit.sprite else "", TILE)
	portrait.Position = UDim2.fromOffset(x, y)
	portrait.ZIndex = UiKit.Z.ui
	local up = member.up
	local ribbon = UiKit.plate(
		board,
		UDim2.fromOffset(Constants.RIBBON_WIDTH, RIBBON_H),
		UDim2.fromOffset(x + TILE / 2, y + TILE - Constants.RIBBON_UP),
		Vector2.new(0.5, 0)
	)
	ribbon.Name = "Ribbon"
	if not up then
		text(
			ribbon,
			string.format(Constants.LEVEL_FORMAT, tostring(member.level)),
			SIZE.TEXT_LABEL,
			UiKit.STRONG,
			UiKit.CREAM,
			{
				Size = UDim2.fromScale(1, 1),
				TextXAlignment = Enum.TextXAlignment.Center,
				ZIndex = UiKit.Z.ui,
			}
		)
		return
	end
	-- A level up: the old level in cream, the gold arrow, the new level in gold, centred in a row as TextService
	-- measures the words.
	UiKit.make("UIListLayout", {
		Parent = ribbon,
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, Constants.ARROW_GAP),
	})
	local function word(value: string, colour: Color3, order: number)
		local label = text(ribbon, value, SIZE.TEXT_LABEL, UiKit.STRONG, colour, {
			LayoutOrder = order,
			Size = UDim2.fromOffset(math.ceil(#value * SIZE.TEXT_LABEL * 0.6), SIZE.TEXT_LABEL + 4),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = UiKit.Z.ui,
		})
		task.spawn(function()
			local bounds = UiKit.measure(value, SIZE.TEXT_LABEL, UiKit.STRONG, 2000)
			if bounds and label.Parent then
				label.Size = UDim2.fromOffset(math.ceil(bounds.X) + 2, SIZE.TEXT_LABEL + 4)
			end
		end)
	end
	word(string.format(Constants.LEVEL_FORMAT, tostring(up.from)), UiKit.CREAM, 1)
	local arrow = UiKit.piece(ribbon, Constants.ARROW_IMAGE, Constants.ARROW_ART_WIDTH, Constants.ARROW_ART_HEIGHT)
	arrow.LayoutOrder = 2
	word(tostring(up.to), UiKit.GOLD, 3)
end

-- `done` gets "continue" or "retry" (CLOSE_CHOICES), once, from confirm (ResultsBoard.confirm) or a click on the board.
-- `view` (BattleClient) may give `chooses` (false: the leader decides, named `leader`), `owned` ({ [member key] =
-- true } for the members this player plays) and `before` (this player's Party before the battle).
function ResultsBoard.show(
	outcome: BattleTypes.Outcome,
	rewards: BattleTypes.Rewards?,
	progress: BattleTypes.Progress?,
	done: Types.Done,
	view: Types.View?
)
	if not root then
		return
	end
	if shown then
		shown:Destroy()
		shown = nil
	end
	local victory = outcome == OUTCOMES.VICTORY
	local chooses = not (view and view.chooses == false)
	-- What the board holds, and so its height.
	local rewardRows: { RewardRow } = {}
	local members: { MemberResult } = {}
	if victory and rewards then
		table.insert(
			rewardRows,
			{ icon = Constants.EXP_ICON, label = Constants.EXP_LABEL, value = tostring(rewards.xp or 0) }
		)
		table.insert(
			rewardRows,
			{ icon = Constants.GOLD_ICON, label = Constants.GOLD_LABEL, value = tostring(rewards.gold or 0) }
		)
		local found = if progress and progress.found then progress.found else rewards.items or {}
		for _, drop in found do
			local loot = BattleData.loot[drop.item]
			table.insert(rewardRows, {
				icon = tostring(drop.item),
				label = if loot then loot.name else tostring(drop.item),
				-- A plain count, as EXP's and Gold's: "x1" in an old-style 1 read as "xl".
				value = tostring(drop.count),
			})
		end
		members = levelsOf(rewards, progress, view)
	end
	local lines: { string } = if outcome == OUTCOMES.DEFEAT then { Constants.DEFEAT_LINE } else {}
	local height = Constants.TOP + HEAD_H + 14
	height += #rewardRows * REWARD
	if #members > 0 then
		height += Constants.SECTION_GAP + TILE - Constants.RIBBON_UP + RIBBON_H + 6
	end
	height += #lines * LINE + Constants.SECTION_GAP + FOOT
	local board = UiKit.panel(
		root,
		UDim2.fromOffset(Constants.BOARD_WIDTH, height),
		UDim2.fromScale(if victory then Constants.VICTORY_CENTRE else 0.5, 0.45),
		Vector2.new(0.5, 0.5)
	)
	board.Name = "Results"
	shown = board
	-- The headline in gold with a dark stroke (DEFEAT and ESCAPED in cream), over a short gold rule.
	local headline = text(
		board,
		if victory
			then Constants.VICTORY_TEXT
			elseif outcome == OUTCOMES.FLED then Constants.ESCAPED_TEXT
			else Constants.DEFEAT_TEXT,
		SIZE.TEXT_HEADLINE,
		UiKit.STRONG,
		if victory then UiKit.GOLD else UiKit.CREAM,
		{
			Position = UDim2.fromOffset(0, Constants.TOP),
			Size = UDim2.new(1, 0, 0, HEAD_H),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = UiKit.Z.ui,
		}
	)
	UiKit.outline(headline, UiKit.strokeBig(SIZE.TEXT_HEADLINE))
	UiKit.make("Frame", {
		Parent = board,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, Constants.TOP + HEAD_H + 4),
		Size = UDim2.fromOffset(Constants.RULE_WIDTH, 2),
		BackgroundColor3 = UiKit.GOLD,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	}, {
		UiKit.make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.2, 0),
				NumberSequenceKeypoint.new(0.8, 0),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}),
	})
	local y = Constants.TOP + HEAD_H + 14
	for _, row in rewardRows do
		reward(board, y, row.icon, row.label, row.value)
		y += REWARD
	end
	if #members > 0 then
		y += Constants.SECTION_GAP
		local across = #members * TILE + (#members - 1) * Constants.TILE_GAP
		local x = (Constants.BOARD_WIDTH - across) / 2
		for _, member in members do
			tile(board, x, y, member)
			x += TILE + Constants.TILE_GAP
		end
		y += TILE - Constants.RIBBON_UP + RIBBON_H + 6
	end
	for _, line in lines do
		text(board, line, SIZE.TEXT_BODY, UiKit.BODY, UiKit.TEXT, {
			Position = UDim2.fromOffset(Constants.INSIDE, y),
			Size = UDim2.new(1, -2 * Constants.INSIDE, 0, SIZE.TEXT_BODY + 6),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = UiKit.Z.ui,
		})
		y += LINE
	end
	-- The footer: the key and its verb, or who decides.
	local choice = if outcome == OUTCOMES.DEFEAT then CLOSE_CHOICES.RETRY else CLOSE_CHOICES.CONTINUE
	local footer = if not chooses
		then string.format(
			Constants.DECIDES_FORMAT,
			if view and view.leader then view.leader else Constants.LEADER_TEXT
		)
		elseif choice == CLOSE_CHOICES.RETRY then Constants.RETRY_TEXT
		else Constants.CONTINUE_TEXT
	local key = if chooses
			and (
				UserInputService.KeyboardEnabled
				or BattleInput.confirmKey() == BattleInputConstants.GAMEPAD_CONFIRM_KEY
			)
		then string.format(Constants.KEY_FORMAT, BattleInput.confirmKey())
		else ""
	local row = UiKit.keyRow(board, UiKit.parseKeys(key .. footer), UDim2.new(0.5, 0, 1, -14), Vector2.new(0.5, 1))
	row.BackgroundTransparency = 1
	Messages.hint("")
	if not chooses then
		choose = nil
		return
	end
	local chosen = false
	choose = function()
		if not chosen then
			chosen = true
			done(choice)
		end
	end
	local button: TextButton = UiKit.make("TextButton", {
		Parent = board,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = UiKit.Z.ui + 1,
	})
	button.MouseButton1Click:Connect(function()
		if choose then
			choose()
		end
	end)
end

-- Confirm on the board: true when a board was there to take it.
function ResultsBoard.confirm(): boolean
	if choose then
		choose()
		return true
	end
	return false
end

function ResultsBoard.destroy()
	root = nil
	shown = nil
	choose = nil
end

return ResultsBoard
