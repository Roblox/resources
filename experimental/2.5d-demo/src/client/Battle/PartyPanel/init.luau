-- The party's status, a column of rows at the top right that stays put while the camera moves:
-- above the party, which stands on the right of
-- the stage, clear of the command menu beside the party and of the phone's touch controls in the bottom corners. Each
-- row: the member's portrait, then stacked at its right the name and level, the HP numbers, the HP bar across the
-- row's width, and the buffs of the moment. A row has no left edge: its left FADE_PARTY units fade
-- out. The member who acts now has its row stepped out to the left, a gold rule inside its frame and its name in gold;
-- the others are dimmer, ranked by brightness. In a shared battle each name carries its owner's, the player
-- who plays the member. Whenever a party member's sprite stands under a row's opaque part, that row's frame and
-- portrait fade (PartyPanel.place), so the panel never hides the party; its words never fade, and take a dark outline
-- while the frame behind them is faded. On a screen too short for the rows (a phone on its side: four rows are 550
-- units from the top, the screen about 430) the whole column shrinks about its top right corner until its last row
-- stands FOOT_ROOM over the screen's foot. A tap or a click on a row aims the commands at its member (keyAt,
-- CommandMenu).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local BattleConstants = require(ReplicatedStorage.GameShared.Battle.Constants)
local BattleData = require(ReplicatedStorage.GameShared.Battle.BattleData)
local BattleTypes = require(ReplicatedStorage.GameShared.Battle.Types)
local Constants = require(script.Constants)
local Types = require(script.Types)
local UiKit = require(script.Parent.UiKit)
local BattleActors = require(script.Parent.BattleActors)

local PartyPanel = {}

-- A member's row: its frame and the gilded panel behind it, the acting row's gold rule, the portrait and its rim, the
-- words and their dark outlines, the HP bar and its fill, and the member's own name and figure's box
-- (UiKit.figureBox).
type Row = {
	frame: Frame,
	back: ImageLabel,
	rule: Frame,
	portrait: ImageLabel,
	portraitRim: UIStroke?,
	outlines: { UIStroke },
	name: TextLabel,
	unitName: string,
	figure: { number }?,
	level: TextLabel,
	hp: Frame,
	numbers: TextLabel,
	bar: Frame,
	buffs: TextLabel,
	tween: Tween?,
	max: number?,
	active: boolean,
	rest: number,
	under: number,
}

local SIDES = BattleConstants.SIDES

local SIZE = UiKit.SIZE
local WIDTH = SIZE.PANEL_PARTY_W
local ROW = SIZE.ROW_PARTY
local GAP = SIZE.GAP_ROW
local TOP = SIZE.TOP
local RIGHT = SIZE.MARGIN
local PORTRAIT = SIZE.PORTRAIT_PARTY
local PAD = SIZE.PAD
local FADE = SIZE.FADE_PARTY
-- The text's left edge, right of the portrait.
local LEFT = PAD + PORTRAIT + 12

local rows: { [string]: Row } = {}
local activeKey: string? = nil
local panelRoot: GuiObject? = nil
local group: Frame? = nil
-- The column's scale (1 unless the screen is too short for its rows) and the UIScale that holds it.
local fit = 1
local fitScale: UIScale? = nil
-- The last state shown, for the levels after a victory.
local lastState: BattleTypes.State? = nil

-- A row, 112 units tall: the portrait (head and shoulders) at the left; then the name and the level, the HP numbers
-- (the current value large, the maximum smaller), the HP bar, and the buffs of the moment.
local function row(parent: Instance, unit: BattleTypes.Unit, index: number): Row
	local frame: Frame = UiKit.make("Frame", {
		Name = "Row",
		Parent = parent,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -RIGHT, 0, TOP + (index - 1) * (ROW + GAP)),
		Size = UDim2.fromOffset(WIDTH, ROW),
		BackgroundTransparency = 1,
		ZIndex = UiKit.Z.ui,
	})
	-- The gilded panel, its left side fading out over FADE units (its left rule past the row's edge, all clear).
	local back = UiKit.panel(frame, UDim2.new(1, Constants.ART_EDGE, 1, 0), UDim2.fromOffset(-Constants.ART_EDGE, 0))
	back.Name = "Back"
	UiKit.make("UIGradient", {
		Parent = back,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(Constants.ART_EDGE / (WIDTH + Constants.ART_EDGE), 1),
			NumberSequenceKeypoint.new((Constants.ART_EDGE + FADE) / (WIDTH + Constants.ART_EDGE), 0),
			NumberSequenceKeypoint.new(1, 0),
		}),
	})
	-- The acting row's gold rule inside the frame, fading out at the left as the frame does.
	local rule: Frame = UiKit.make("Frame", {
		Name = "ActiveRule",
		Parent = back,
		Position = UDim2.fromOffset(Constants.ACTIVE_INSET, Constants.ACTIVE_INSET),
		Size = UDim2.new(1, -2 * Constants.ACTIVE_INSET, 1, -2 * Constants.ACTIVE_INSET),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = UiKit.Z.ui,
	}, {
		UiKit.make("UIStroke", {
			Color = UiKit.GOLD,
			Thickness = Constants.ACTIVE_RULE,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}, {
			UiKit.make("UIGradient", {
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(math.min(0.9, (FADE + PAD) / WIDTH), 0),
					NumberSequenceKeypoint.new(1, 0),
				}),
			}),
		}),
	})
	local portrait: ImageLabel = UiKit.make("ImageLabel", {
		Parent = frame,
		Size = UDim2.fromOffset(PORTRAIT, PORTRAIT),
		Position = UDim2.fromOffset(PAD, (ROW - PORTRAIT) / 2),
		BackgroundColor3 = Color3.fromRGB(22, 36, 52),
		BorderSizePixel = 0,
		ResampleMode = Enum.ResamplerMode.Pixelated,
		ZIndex = UiKit.Z.ui,
	}, { UiKit.make("UIStroke", { Color = UiKit.GOLD, Thickness = 1, Transparency = 0.3 }) })
	UiKit.setPortrait(portrait, unit.sprite, PORTRAIT)
	local name = UiKit.text(frame, unit.name, SIZE.TEXT_NAME, UiKit.STRONG, UiKit.TEXT, {
		Position = UDim2.fromOffset(LEFT, Constants.NAME_Y),
		Size = UDim2.new(1, -LEFT - PAD - Constants.LEVEL_WIDTH, 0, SIZE.TEXT_NAME + 2),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = UiKit.Z.ui,
	})
	local level = UiKit.text(frame, "", SIZE.TEXT_LABEL, UiKit.STRONG, UiKit.GOLD, {
		Position = UDim2.new(1, -PAD - Constants.LEVEL_WIDTH, 0, Constants.NAME_Y + 3),
		Size = UDim2.fromOffset(Constants.LEVEL_WIDTH, SIZE.TEXT_NAME),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = UiKit.Z.ui,
	})
	local numbers = UiKit.text(frame, "", SIZE.TEXT_NUMBER, UiKit.STRONG, UiKit.TEXT, {
		Position = UDim2.fromOffset(LEFT, Constants.NUMBERS_Y),
		Size = UDim2.new(1, -LEFT - PAD, 0, SIZE.TEXT_NUMBER + 2),
		TextXAlignment = Enum.TextXAlignment.Right,
		RichText = true,
		ZIndex = UiKit.Z.ui,
	})
	local hpBack, hp = UiKit.bar(
		frame,
		UDim2.new(1, -LEFT - PAD, 0, SIZE.BAR_HP),
		UDim2.fromOffset(LEFT, Constants.BAR_Y),
		UiKit.hpColour(1)
	)
	local buffs = UiKit.text(frame, "", SIZE.TEXT_LABEL, UiKit.STRONG, Color3.fromRGB(255, 214, 140), {
		Position = UDim2.fromOffset(LEFT, Constants.BUFFS_Y),
		Size = UDim2.new(1, -LEFT - PAD, 0, SIZE.TEXT_LABEL + 3),
		TextTruncate = Enum.TextTruncate.AtEnd,
		Visible = false,
		ZIndex = UiKit.Z.ui,
	})
	-- The words' dark outlines, clear until the frame behind them fades.
	local outlines: { UIStroke } = {}
	for _, label in { name, level, numbers, buffs } do
		local stroke = UiKit.outline(label)
		stroke.Transparency = 1
		table.insert(outlines, stroke)
	end
	return {
		frame = frame,
		back = back,
		rule = rule,
		portrait = portrait,
		portraitRim = portrait:FindFirstChildOfClass("UIStroke"),
		outlines = outlines,
		name = name,
		unitName = unit.name,
		figure = if type(unit.sprite) == "string" then UiKit.figureBox(unit.sprite) else nil,
		level = level,
		hp = hp,
		numbers = numbers,
		bar = hpBack,
		buffs = buffs,
		-- The bar's tween and the maximum it was drawn against.
		tween = nil :: Tween?,
		max = nil :: number?,
		-- Whether the member acts now, the frame's transparency when nothing stands under it, and how far it has
		-- faded toward UNDER_TRANSPARENCY (0 to 1).
		active = false,
		rest = 0,
		under = 0,
	}
end

-- A row's frame and portrait at its fade (`parts.under`), over its resting look; its words' outlines come in with it.
local function shade(parts: Row)
	local under = parts.under
	parts.back.ImageTransparency = parts.rest
		+ (math.max(Constants.UNDER_TRANSPARENCY, parts.rest) - parts.rest) * under
	parts.portrait.BackgroundTransparency = Constants.UNDER_TRANSPARENCY * under
	UiKit.portraitTransparency(parts.portrait, Constants.UNDER_TRANSPARENCY * under)
	if parts.portraitRim then
		parts.portraitRim.Transparency = 0.3 + 0.7 * Constants.UNDER_TRANSPARENCY * under
	end
	for _, stroke in parts.outlines do
		stroke.Transparency = 1 - under
	end
end

-- A row's HP numbers and bar against maximum `max`: at once when the maximum is new (a level up), else in a tween.
local function drawHp(parts: Row, hp: number, max: number)
	local share = math.clamp(hp / math.max(max, 1), 0, 1)
	if parts.tween then
		parts.tween:Cancel()
		parts.tween = nil
	end
	if parts.max ~= nil and parts.max ~= max then
		parts.hp.Size = UDim2.fromScale(share, 1)
		parts.hp.BackgroundColor3 = UiKit.hpColour(share)
	else
		local tween = TweenService:Create(parts.hp, TweenInfo.new(0.25), {
			Size = UDim2.fromScale(share, 1),
			BackgroundColor3 = UiKit.hpColour(share),
		})
		parts.tween = tween
		tween:Play()
	end
	parts.max = max
	parts.numbers.Text = string.format(Constants.HP_FORMAT, hp, SIZE.TEXT_NUMBER_SMALL, max)
	parts.numbers.TextColor3 = if hp <= 0 then UiKit.FOE else UiKit.TEXT
end

local function escape(value: string): string
	return (value:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

-- Shrinks the column to the screen's height: the rows by `fit`, their top UiKit.top under the frame's (TOP, or
-- higher on a compact screen).
local function fitRows(count: number)
	local holder = group
	local held = fitScale
	local frame = panelRoot
	if not (holder and held and frame) then
		return
	end
	local tall = count * (ROW + GAP) - GAP
	-- The rows' size is as for a top at TOP: higher up they keep it (wider rows would push the party, and the foes
	-- with it, further left: clearLine).
	fit = math.clamp((UiKit.units(frame).Y - TOP - Constants.FOOT_ROOM) / tall, 0.5, 1)
	held.Scale = fit
	-- At the middle of the frame's height, no higher than UiKit.top.
	local top = math.max(UiKit.top(frame), (UiKit.units(frame).Y - tall * fit) / 2)
	holder.Position = UDim2.new(1, 0, 0, top - TOP * fit)
end

function PartyPanel.build(root: GuiObject, state: BattleTypes.State)
	rows = {}
	activeKey = nil
	panelRoot = root
	lastState = state
	-- One frame for the whole column, for the HUD's entrance; as tall as the four rows, as wide as a row with its step
	-- and its art's edge.
	local holder: Frame = UiKit.make("Frame", {
		Name = "Party",
		Parent = root,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(WIDTH + RIGHT + Constants.ACTIVE_STEP + Constants.ART_EDGE, TOP + 4 * (ROW + GAP)),
		BackgroundTransparency = 1,
		ZIndex = UiKit.Z.ui,
	})
	group = holder
	local index = 0
	for _, key in state.order do
		local unit = state.units[key]
		if unit.side == SIDES.PARTY then
			index += 1
			rows[key] = row(holder, unit, index)
		end
	end
	holder.Size = UDim2.fromOffset(
		WIDTH + RIGHT + Constants.ACTIVE_STEP + Constants.ART_EDGE,
		TOP + math.max(index, 1) * (ROW + GAP)
	)
	fitScale = UiKit.make("UIScale", { Parent = holder })
	local count = math.max(index, 1)
	fitRows(count)
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if panelRoot == root and group == holder then
			fitRows(count)
		end
	end)
end

-- Steps the rows aside (`covered`) while the command list stands in their place (CommandMenu), and brings them back.
function PartyPanel.cover(covered: boolean)
	if group and group.Visible == covered then
		group.Visible = not covered
	end
end

-- The member whose row holds `position` (screen pixels, as an InputObject gives them and AbsolutePosition counts
-- them); nil outside every row.
function PartyPanel.keyAt(position: Vector2): string?
	for key, parts in rows do
		local at = parts.frame.AbsolutePosition
		local size = parts.frame.AbsoluteSize
		if
			group ~= nil
			and group.Visible
			and position.X >= at.X
			and position.X <= at.X + size.X
			and position.Y >= at.Y
			and position.Y <= at.Y + size.Y
		then
			return key
		end
	end
	return nil
end

-- The column as a whole, for the HUD's entrance (BattleUI).
function PartyPanel.holder(): GuiObject?
	return group
end

function PartyPanel.refresh(state: BattleTypes.State)
	lastState = state
	for key, parts in rows do
		local unit = state.units[key]
		if unit then
			parts.level.Text = string.format(Constants.LEVEL_FORMAT, tostring(unit.level or ""))
			-- One tween at a time; a new maximum (a level up) sets the bar at once, against the new maximum.
			drawHp(parts, unit.hp, unit.stats.hp)
			local buffs: { string } = {}
			for _, buff in unit.buffs or {} do
				if buff.stat then
					table.insert(buffs, string.format(Constants.BUFF_FORMAT, string.upper(buff.stat), buff.mult or 1))
				end
			end
			if unit.guard then
				table.insert(buffs, Constants.GUARD_TEXT)
			end
			parts.buffs.Text = table.concat(buffs, Constants.BUFF_SEPARATOR)
			-- The buffs' line only when there are buffs: the row's lines then stand BUFFED_LIFT higher to make room.
			local buffed = #buffs > 0
			if parts.buffs.Visible ~= buffed then
				parts.buffs.Visible = buffed
				local lift = if buffed then Constants.BUFFED_LIFT else 0
				parts.name.Position = UDim2.fromOffset(LEFT, Constants.NAME_Y - lift)
				parts.level.Position = UDim2.new(1, -PAD - Constants.LEVEL_WIDTH, 0, Constants.NAME_Y + 3 - lift)
				parts.numbers.Position = UDim2.fromOffset(LEFT, Constants.NUMBERS_Y - lift)
				parts.bar.Position = UDim2.fromOffset(LEFT, Constants.BAR_Y - lift)
			end
		end
	end
end

-- The levels after a victory ({ [member key] = { level, maxHp } }, maxHp the level's own from BattleData), shown under
-- the results board: each row's level, and its HP numbers and bar against the new maximum, with the member's gear
-- bonus kept (the battle's maximum less its level's own). A level up raises the HP by what the maximum gained, so a
-- full row stays full, as the next battle starts it.
function PartyPanel.levels(levels: Types.Levels)
	local state = lastState
	for key, entry in levels do
		local parts = rows[key]
		local unit = state and state.units[key]
		if parts then
			parts.level.Text = string.format(Constants.LEVEL_FORMAT, tostring(entry.level))
			if unit and entry.maxHp then
				local stats = BattleData.levels.stats[unit.id]
				local base = stats and stats[unit.level]
				local bonus = if base then unit.stats.hp - base.hp else 0
				local max = entry.maxHp + bonus
				local hp = if unit.hp > 0 then math.clamp(unit.hp + max - unit.stats.hp, 1, max) else 0
				drawHp(parts, hp, max)
			end
		end
	end
end

-- Each member's owner's name after its own, at the label size and dim (names: { [member key] = name }); a member
-- without one shows its name alone, as in a battle of one player.
function PartyPanel.owners(names: { [string]: string })
	local hex = UiKit.DIM:ToHex()
	for key, parts in rows do
		local owner = names[key]
		if owner then
			parts.name.RichText = true
			parts.name.TextTruncate = Enum.TextTruncate.AtEnd
			parts.name.Text =
				string.format(Constants.OWNER_FORMAT, escape(parts.unitName), SIZE.TEXT_LABEL, hex, escape(owner))
		else
			parts.name.Text = parts.unitName
		end
	end
end

-- The box that the rows take on screen, in viewport pixels (WorldToViewportPoint's space), with the acting row's
-- step: its top-left and bottom-right corners; nil before the panel is built. The command menu keeps out of it.
function PartyPanel.area(): (Vector2?, Vector2?)
	if not panelRoot or next(rows) == nil then
		return nil, nil
	end
	local low = Vector2.new(math.huge, math.huge)
	local high = Vector2.new(-math.huge, -math.huge)
	for _, parts in rows do
		-- Any row may step left when its member acts: its left edge at rest, less the step.
		local at, size = UiKit.area(parts.frame)
		local step = UiKit.px(Constants.ACTIVE_STEP) * fit
		local rest = at.X + (if parts.active then step else 0)
		low = Vector2.new(math.min(low.X, rest - step), math.min(low.Y, at.Y))
		high = Vector2.new(math.max(high.X, at.X + size.X), math.max(high.Y, at.Y + size.Y))
	end
	return low, high
end

-- The screen line that the party's sprites keep left of (BattleCamera's clear line, so the cleric never stands wholly
-- under its own row): the rows' left edge at rest less CLEAR_ROOM units, and the rows' bottom, in viewport pixels; nil
-- before the panel is built. A sprite whose head stands lower than the rows needs no room.
function PartyPanel.clearLine(): (number?, number?)
	local low, high = PartyPanel.area()
	if not (low and high) then
		return nil, nil
	end
	local line = low.X + UiKit.px(Constants.ACTIVE_STEP - Constants.CLEAR_ROOM) * fit
	return line, high.Y
end

-- The party's sprite boxes on screen (viewport pixels): { left, right, top, bottom } for each member that stands in
-- front of the camera.
local function spriteBoxes(camera: Camera): { { number } }
	local boxes: { { number } } = {}
	local lens = 2 * math.tan(math.rad(camera.FieldOfView) / 2)
	for key, parts in rows do
		local actor = BattleActors.get(key)
		local figure = parts.figure
		local feet = BattleActors.feet(key)
		local anchor = BattleActors.anchor(key)
		if actor and figure then
			-- The billboard's frame where it draws (as SpriteCutout places it), and the figure's box in it, mirrored as
			-- the sprite is.
			local gui = actor.gui
			local centre = actor.foot.WorldPosition
				+ gui.StudsOffsetWorldSpace
				+ camera.CFrame:VectorToWorldSpace(gui.StudsOffset)
			local point = camera:WorldToViewportPoint(centre)
			if point.Z > 0 then
				local perStud = camera.ViewportSize.Y / (lens * point.Z)
				local w = gui.Size.X.Scale * perStud
				local h = gui.Size.Y.Scale * perStud
				local left = if actor.mirror then 1 - figure[3] else figure[1]
				local right = if actor.mirror then 1 - figure[1] else figure[3]
				local x0 = point.X - w / 2
				local y0 = point.Y - h / 2
				table.insert(boxes, { x0 + left * w, x0 + right * w, y0 + figure[2] * h, y0 + figure[4] * h })
			end
		elseif feet and anchor then
			local foot = camera:WorldToViewportPoint(feet)
			local head = camera:WorldToViewportPoint(anchor.Position + Vector3.new(0, Constants.HEAD_STUDS, 0))
			if foot.Z > 0 then
				local half = (foot.Y - head.Y) * Constants.BODY_WIDTH_SHARE / 2
				table.insert(boxes, { foot.X - half, foot.X + half, head.Y, foot.Y })
			end
		end
	end
	return boxes
end

-- Fades a row's frame and portrait toward UNDER_TRANSPARENCY while a party member's sprite meets the row's opaque part
-- on screen (the row's box right of its faded left side: its left edge plus FADE_PARTY, wherever the row stands now,
-- stepped or not), and back when none does. Only that row fades; the words never do. Called every frame (BattleUI);
-- `dt` is the frame's time.
function PartyPanel.place(camera: Camera, dt: number)
	if not group or next(rows) == nil then
		return
	end
	local boxes = spriteBoxes(camera)
	local ease = math.min(1, Constants.UNDER_EASE * dt)
	for _, parts in rows do
		local at, size = UiKit.area(parts.frame)
		local left = at.X + UiKit.px(FADE) * fit
		local right = at.X + size.X
		local top = at.Y
		local bottom = at.Y + size.Y
		local under = false
		for _, box in boxes do
			if box[2] > left and box[1] < right and box[4] > top and box[3] < bottom then
				under = true
				break
			end
		end
		local goal = if under then 1 else 0
		if parts.under ~= goal then
			parts.under += (goal - parts.under) * ease
			if math.abs(goal - parts.under) < 0.01 then
				parts.under = goal
			end
			shade(parts)
		end
	end
end

-- Marks the row of the member who acts now: stepped out to the left, a gold rule inside its frame, its name in gold;
-- the other rows' frames dim to DIM_TRANSPARENCY. nil (a foe acts) puts every row back in line at full.
function PartyPanel.setActive(key: string?)
	activeKey = key
	for k, parts in rows do
		local lit = k == activeKey
		parts.active = lit
		parts.rest = if lit or activeKey == nil then 0 else Constants.DIM_TRANSPARENCY
		parts.rule.Visible = lit
		parts.name.TextColor3 = if lit then UiKit.GOLD else UiKit.TEXT
		parts.frame.Position = UDim2.new(
			1,
			if lit then -RIGHT - Constants.ACTIVE_STEP else -RIGHT,
			parts.frame.Position.Y.Scale,
			parts.frame.Position.Y.Offset
		)
		shade(parts)
	end
end

function PartyPanel.destroy()
	rows = {}
	activeKey = nil
	panelRoot = nil
	group = nil
	lastState = nil
	fit = 1
	fitScale = nil
end

return PartyPanel
