-- The turn order, a column at the left edge (other turn-based games put theirs there): the unit that acts now in the
-- largest card, under a NOW tab, with its name on a dark plate fixed to the card's right edge, then the turns to come,
-- top to bottom (the order is the position: no numbers). A small mark on the card's corner rivet tells the side by
-- shape as well as the card's ground tells it by colour (a plain diamond for the party, a four-point star for foes; XAG
-- 102), and a gold rule with NEXT ROUND on it marks where the next round begins. Each round every living unit acts
-- once, so the first key that comes again in the timeline starts the next round. The column ends above REACH_SHARE of
-- the screen's height: on a short screen it shows fewer turns, never smaller cards; on a compact one (UiKit.compact: a
-- phone) it ends COMPACT_FOOT units over the screen's foot, clear of the Dodge and Parry pad under it (DefendPads).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local BattleConstants = require(ReplicatedStorage.GameShared.Battle.Constants)
local BattleTypes = require(ReplicatedStorage.GameShared.Battle.Types)
local Constants = require(script.Constants)
local UiKit = require(script.Parent.UiKit)

local TurnOrder = {}

-- A card of the column. Only the NOW card has a tab, and the unit's name on a plate over a rule; `whole` says that it
-- shows the whole figure.
type Card = {
	frame: ImageLabel,
	portrait: ImageLabel,
	badge: ImageLabel,
	name: TextLabel?,
	namePlate: Frame?,
	nameRule: Frame?,
	tab: ImageLabel?,
	tabScale: UIScale?,
	size: number,
	whole: boolean,
}

-- A timeline as TurnOrder.show takes it.
type Shown = { state: BattleTypes.State, timeline: { string } }

local SIDES = BattleConstants.SIDES

TurnOrder.SLOTS = Constants.SLOTS

local SIZE = UiKit.SIZE
local LEFT = SIZE.MARGIN
local TOP = SIZE.TOP
local NOW_SIZE = SIZE.PORTRAIT_TURN_NOW
local NEXT_SIZE = SIZE.PORTRAIT_TURN
local GAP = SIZE.GAP_ROW
-- The NEXT ROUND rule's height in the column, the NOW tab's and the name's plate's.
local DIVIDER = SIZE.TEXT_LABEL + 14
local TAB_H = SIZE.TEXT_LABEL + 14
local NAME_H = SIZE.TEXT_NAME + 16

-- The holder that fills the frame (the HUD's entrance slides it), the column of cards in it and its scale.
local column: Frame? = nil
local stack: Frame? = nil
local fitScale: UIScale? = nil
local cards: { Card } = {}
local divider: Frame? = nil
local lastFirst: string? = nil
-- The scaled frame the column stands in, and the last timeline shown (shown again when the screen changes).
local frameRoot: GuiObject? = nil
local last: Shown? = nil

-- The column's room in units and where it starts under the frame's top: from TOP_EDGE under it (on a compact screen
-- COMPACT_TAB) down to REACH_SHARE of the screen's height (the frame's origin stands under the top bar), or on a
-- compact screen to COMPACT_FOOT over the frame's foot.
local function room(): (number, number)
	local camera = workspace.CurrentCamera
	if not (frameRoot and camera) then
		return math.huge, TOP
	end
	if UiKit.compact(frameRoot) then
		return UiKit.units(frameRoot).Y - Constants.COMPACT_FOOT - Constants.COMPACT_TAB, Constants.COMPACT_TAB
	end
	local origin = UiKit.area(frameRoot)
	return (Constants.REACH_SHARE * camera.ViewportSize.Y - origin.Y) / UiKit.scale - Constants.TOP_EDGE,
		Constants.TOP_EDGE
end

-- A card: the NOW card shows the whole figure, a card for a turn to come the head and shoulders (UiKit.setPortrait).
local function card(parent: Instance, index: number): Card
	local now = index == 1
	local size = if now then NOW_SIZE else NEXT_SIZE
	local frame = UiKit.panel(parent, UDim2.fromOffset(size, size), UDim2.fromOffset(0, 0))
	frame.Name = "Turn" .. index
	frame.Visible = false
	local portrait: ImageLabel = UiKit.make("ImageLabel", {
		Name = "Portrait",
		Parent = frame,
		Size = UDim2.new(1, -2 * Constants.PORTRAIT_INSET, 1, -2 * Constants.PORTRAIT_INSET),
		Position = UDim2.fromOffset(Constants.PORTRAIT_INSET, Constants.PORTRAIT_INSET),
		BackgroundColor3 = Color3.fromRGB(22, 36, 52),
		BorderSizePixel = 0,
		ResampleMode = Enum.ResamplerMode.Pixelated,
		ZIndex = UiKit.Z.ui,
	})
	-- On the card's corner rivet, at a whole art pixel whatever the scale.
	local badge = UiKit.piece(frame, Constants.ALLY_MARK_IMAGE, Constants.MARK_ART, Constants.MARK_ART)
	badge.Name = "Badge"
	badge.AnchorPoint = Vector2.new(0.5, 0.5)
	local function tuck()
		local inset = Constants.RIVET_ART * UiKit.artUnits()
		badge.Position = UDim2.new(1, -inset, 1, -inset)
	end
	tuck()
	badge.Destroying:Once(UiKit.onScale(tuck))
	local name: TextLabel? = nil
	local namePlate: Frame? = nil
	local nameRule: Frame? = nil
	local tab: ImageLabel? = nil
	local tabScale: UIScale? = nil
	if now then
		tab = UiKit.plate(
			frame,
			UDim2.fromOffset(Constants.TAB_WIDTH, TAB_H),
			UDim2.new(0.5, 0, 0, 2),
			Vector2.new(0.5, 1)
		)
		-- The tab keeps its height where the column shrinks (TurnOrder.show): its art's edges are whole art pixels,
		-- and on a tab drawn smaller they covered the word.
		tabScale = UiKit.make("UIScale", { Parent = tab })
		UiKit.text(tab :: ImageLabel, Constants.NOW_TEXT, SIZE.TEXT_LABEL, UiKit.STRONG, UiKit.GOLD, {
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = UiKit.Z.ui,
		})
		-- The name on a dark plate fixed to the card's right edge, over a rule in its side's colour.
		namePlate = UiKit.make("Frame", {
			Name = "NamePlate",
			Parent = frame,
			Position = UDim2.new(1, -2, 0, Constants.NAME_TOP),
			Size = UDim2.fromOffset(160, NAME_H),
			BackgroundColor3 = UiKit.PANEL,
			BackgroundTransparency = 0.1,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
		}, {
			UiKit.make("UIStroke", {
				Color = UiKit.GOLD,
				Thickness = 1,
				Transparency = 0.35,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			}),
		})
		nameRule = UiKit.make("Frame", {
			Name = "Rule",
			Parent = namePlate,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, Constants.NAME_RULE),
			BackgroundColor3 = UiKit.PARTY,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
		})
		name = UiKit.text(namePlate :: Frame, "", SIZE.TEXT_NAME, UiKit.STRONG, UiKit.TEXT, {
			Name = "Name",
			Position = UDim2.fromOffset(Constants.NAME_PAD, 0),
			Size = UDim2.new(1, -2 * Constants.NAME_PAD, 1, -Constants.NAME_RULE),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = UiKit.Z.ui,
		})
	end
	return {
		frame = frame,
		portrait = portrait,
		badge = badge,
		name = name,
		namePlate = namePlate,
		nameRule = nameRule,
		tab = tab,
		tabScale = tabScale,
		size = size,
		whole = now,
	}
end

function TurnOrder.build(root: GuiObject)
	-- The holder fills the frame and slides in at the HUD's entrance; the column in it is scaled to the screen's
	-- height and stood at its middle (TurnOrder.show).
	local holder: Frame = UiKit.make("Frame", {
		Name = "TurnOrder",
		Parent = root,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = UiKit.Z.ui,
	})
	local made: Frame = UiKit.make("Frame", {
		Name = "Column",
		Parent = holder,
		Position = UDim2.fromOffset(LEFT, TOP),
		Size = UDim2.fromOffset(
			NOW_SIZE,
			NOW_SIZE + Constants.UNDER_NOW + GAP + (Constants.SLOTS - 1) * (NEXT_SIZE + GAP) + DIVIDER
		),
		BackgroundTransparency = 1,
		ZIndex = UiKit.Z.ui,
	})
	fitScale = UiKit.make("UIScale", { Parent = made })
	cards = {}
	for i = 1, Constants.SLOTS do
		cards[i] = card(made, i)
	end
	-- NEXT ROUND: a gold rule across the column, fading at its right end, with its label on it: a dark plate the text's
	-- width plus LABEL_PAD a side, LABEL_X in from the rule's left, and the rule drawn over the plate's ground at its
	-- middle and under the words, which a dark outline keeps clear of it (otherwise the plate hides all but a few
	-- pixels of the rule).
	local rule: Frame = UiKit.make("Frame", {
		Name = "NextRound",
		Parent = made,
		Size = UDim2.fromOffset(Constants.DIVIDER_WIDTH, DIVIDER),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = UiKit.Z.ui,
	})
	local labelH = SIZE.TEXT_LABEL + 8
	local plate: Frame = UiKit.make("Frame", {
		Name = "Plate",
		Parent = rule,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, Constants.LABEL_X, 0.5, 0),
		Size = UDim2.fromOffset(Constants.LABEL_GUESS_WIDTH + 2 * Constants.LABEL_PAD, labelH),
		BackgroundColor3 = UiKit.PANEL,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	})
	UiKit.make("Frame", {
		Name = "Rule",
		Parent = rule,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = UiKit.GOLD,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui + 1,
	}, {
		UiKit.make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.85, 0),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}),
	})
	local label = UiKit.text(rule, Constants.NEXT_ROUND_TEXT, SIZE.TEXT_LABEL, UiKit.STRONG, UiKit.GOLD, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, Constants.LABEL_X, 0.5, 0),
		Size = UDim2.fromOffset(Constants.LABEL_GUESS_WIDTH + 2 * Constants.LABEL_PAD, labelH),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = UiKit.Z.ui + 2,
	})
	UiKit.outline(label)
	task.spawn(function()
		local bounds = UiKit.measure(Constants.NEXT_ROUND_TEXT, SIZE.TEXT_LABEL, UiKit.STRONG, 2000)
		if bounds and label.Parent then
			local wide = UDim2.fromOffset(math.ceil(bounds.X) + 2 * Constants.LABEL_PAD, labelH)
			label.Size = wide
			plate.Size = wide
		end
	end)
	divider = rule
	column = holder
	stack = made
	lastFirst = nil
	frameRoot = root
	last = nil
	-- A new screen size, or a new scale, may fit more cards or fewer.
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if last and frameRoot == root then
			TurnOrder.show(last.state, last.timeline)
		end
	end)
end

-- Shows `timeline`, the keys of the units in the order they act.
function TurnOrder.show(state: BattleTypes.State, timeline: { string })
	last = { state = state, timeline = timeline }
	-- The column shrinks to its room, to FIT_MIN at the least: the whole height of its cards under the NOW tab, which
	-- keeps its height; then the cards that still do not fit are not shown.
	local space, edge = room()
	local count = math.min(#timeline, Constants.SLOTS)
	local whole = NOW_SIZE + Constants.UNDER_NOW + (count - 1) * (NEXT_SIZE + GAP) + (if count > 1 then DIVIDER else 0)
	local fit = math.clamp((space - TAB_H) / whole, Constants.FIT_MIN, 1)
	local reach = (space - TAB_H) / fit
	local nowTab = cards[1].tab
	local nowScale = cards[1].tabScale
	if nowTab and nowScale then
		-- As wide as the shrunk card lets it be.
		nowScale.Scale = 1 / fit
		nowTab.Size = UDim2.fromOffset(math.min(Constants.TAB_WIDTH, NOW_SIZE * fit - 8), TAB_H)
	end
	local shown = Constants.SLOTS
	local seen: { [string]: boolean } = {}
	local nextRound: number? = nil
	for i, key in timeline do
		if seen[key] and not nextRound then
			nextRound = i
		end
		seen[key] = true
	end
	local y = 0
	local tall = 0
	for i, entry in cards do
		-- The first card that does not fit ends the column: it and its NEXT ROUND rule, and every card after.
		if i > 1 and i <= shown and y + (if i == nextRound then DIVIDER else 0) + entry.size > reach then
			shown = i - 1
		end
		local key = if i <= shown then timeline[i] else nil
		local unit = key and state.units[key]
		entry.frame.Visible = unit ~= nil
		if i == nextRound and divider then
			divider.Position = UDim2.fromOffset(0, y)
			y += DIVIDER
		end
		entry.frame.Position = UDim2.fromOffset(0, y)
		if unit then
			tall = y + entry.size
		end
		y += entry.size + GAP + (if i == 1 then Constants.UNDER_NOW else 0)
		if unit then
			UiKit.setPortrait(entry.portrait, unit.sprite, entry.size - 2 * Constants.PORTRAIT_INSET, entry.whole)
			local foe = unit.side == SIDES.ENEMY
			entry.portrait.BackgroundColor3 = if foe then Color3.fromRGB(60, 22, 26) else Color3.fromRGB(22, 36, 52)
			entry.badge.Image = UiKit.image(if foe then Constants.FOE_MARK_IMAGE else Constants.ALLY_MARK_IMAGE)
			local label = entry.name
			local plate = entry.namePlate
			local rule = entry.nameRule
			if label and plate and rule then
				-- On a compact screen the plate stood over the nearest foes; the party's lit row and the card's face
				-- say whose turn it is.
				plate.Visible = not (frameRoot and UiKit.compact(frameRoot))
				label.Text = unit.name
				label.TextColor3 = if foe then Color3.fromRGB(255, 196, 186) else UiKit.CREAM
				rule.BackgroundColor3 = if foe then UiKit.FOE else UiKit.PARTY
				local function widen(textWidth: number)
					plate.Size = UDim2.fromOffset(math.ceil(textWidth) + 2 * Constants.NAME_PAD, NAME_H)
				end
				widen(#unit.name * SIZE.TEXT_NAME * 0.6)
				local named = unit.name
				task.spawn(function()
					local bounds = UiKit.measure(named, SIZE.TEXT_NAME, UiKit.STRONG, 2000)
					if bounds and label.Text == named then
						widen(bounds.X + 2)
					end
				end)
			end
		end
	end
	if divider then
		divider.Visible = nextRound ~= nil and nextRound <= shown
	end
	-- At the middle of the frame's height: its room bounds its size, and only on a compact screen its foot.
	local frame = frameRoot
	if stack and fitScale and frame and space < math.huge then
		local block = TAB_H + tall * fit
		local top = math.max(edge, (UiKit.units(frame).Y - block) / 2)
		if UiKit.compact(frame) then
			-- Inside its room.
			top = math.min(top, math.max(edge, edge + space - block))
		end
		fitScale.Scale = fit
		stack.Position = UDim2.fromOffset(if UiKit.compact(frame) then Constants.COMPACT_LEFT else LEFT, top + TAB_H)
	end
	-- When the turn passes, the new card slides in from the left.
	local first = timeline[1]
	if stack and first ~= lastFirst then
		local now = cards[1].frame
		now.Position = UDim2.fromOffset(-24, 0)
		TweenService:Create(now, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Position = UDim2.fromOffset(0, 0) })
			:Play()
	end
	lastFirst = first
end

-- The column as a whole, for the HUD's entrance (BattleUI).
function TurnOrder.holder(): GuiObject?
	return column
end

-- Hides the column (the results board).
function TurnOrder.hide()
	if column then
		column.Visible = false
	end
end

function TurnOrder.destroy()
	cards = {}
	column = nil
	stack = nil
	fitScale = nil
	divider = nil
	lastFirst = nil
	frameRoot = nil
	last = nil
end

return TurnOrder
