-- The marks under each foe, with no panel: the shield and its count, the weaknesses in a row ("?" until a hit reveals
-- one) and a thin HP bar under them, over a soft dark shadow so they read on the bright path. No name shows under a
-- foe; the target's name stands by the target cursor over its head (TargetFocus). Each foe's marks are a screen frame
-- placed under its feet every frame: an AlwaysOnTop billboard drew nothing in the battle view, and a depth-tested one
-- under the feet would sink into the ground. The marks keep to the foe's home slot: while the foe is away from it (a
-- dash to strike, the run home) they fade out over AWAY_FADE_SECONDS and come back once it is home (otherwise they
-- trail a dashing goblin by 110 to 200 pixels, and sit over the party's feet during a blow).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local BattleConstants = require(ReplicatedStorage.GameShared.Battle.Constants)
local BattleTypes = require(ReplicatedStorage.GameShared.Battle.Types)
local ClientConstants = require(script.Parent.Constants)
local Constants = require(script.Constants)
local UiKit = require(script.Parent.UiKit)
local BattleActors = require(script.Parent.BattleActors)

local FoePlates = {}

-- One weakness box: its frame, the weakness's glyph and the mark it shows until a hit reveals the weakness.
type Box = { frame: Frame, icon: ImageLabel, unknown: TextLabel }

-- A foe's marks: the shield and its count, the weakness boxes, the HP bar and the word across them on Break; the
-- unit's id; its three fades (the target focus's, the entrance's and the away fade's, each 0 to 1); and its scale,
-- larger while the foe is aimed at.
type Plate = {
	gui: CanvasGroup,
	count: TextLabel,
	shield: ImageLabel,
	boxes: { Box },
	hp: Frame,
	hpBack: Frame,
	broken: TextLabel,
	id: string,
	focus: number,
	entered: number,
	away: number,
	scale: UIScale,
	lifted: boolean,
}

type Placed = { gui: GuiObject, x: number, y: number, w: number, h: number, home: number, edge: number }

local DAMAGE_TYPES = BattleConstants.DAMAGE_TYPES
local SIDES = BattleConstants.SIDES

local SIZE = UiKit.SIZE
-- The shield draws ICON_SHIELD tall, and its width follows its art's box.
local SHIELD_H = SIZE.ICON_SHIELD
local SHIELD_ART = Constants.SHIELD_ART
local SHIELD_W = math.floor(SHIELD_H * SHIELD_ART.Width / SHIELD_ART.Height + 0.5)

local make = UiKit.make
local text = UiKit.text
local plates: { [string]: Plate } = {}
local frameRoot: GuiObject? = nil
local hidden = false
-- The last place's clock, for the away fade's steps.
local lastPlaced = 0
-- The weaknesses that hits have revealed, by unit id; they stay revealed for the session.
local revealed: { [string]: { [string]: boolean } } = {}

function FoePlates.build(root: GuiObject, state: BattleTypes.State)
	plates = {}
	frameRoot = root
	hidden = false
	-- The boxes hold a glyph at its whole step (UiKit.piece), at the scale of the battle's start.
	local BOX = math.max(SIZE.BOX_WEAK, math.ceil(Constants.GLYPH_ART * UiKit.artUnits()) + 2)
	local PITCH = BOX + 4
	local BAR_Y = Constants.BOXES_Y + BOX + 8
	for _, key in state.order do
		local unit = state.units[key]
		if unit.side == SIDES.ENEMY and BattleActors.anchor(key) then
			local count = math.max(#unit.weak, 1)
			local width = SHIELD_W + Constants.BOX_GAP + count * PITCH - 4
			-- A CanvasGroup, so the target focus fades a whole foe's marks at once.
			local plate: CanvasGroup = make("CanvasGroup", {
				Name = ClientConstants.FOE_PLATE_NAME_PREFIX .. key,
				Parent = root,
				AnchorPoint = Vector2.new(0.5, 0),
				Size = UDim2.fromOffset(width + 2 * Constants.SHADOW_REACH, SHIELD_H + 2 * Constants.SHADOW_REACH),
				BackgroundTransparency = 1,
				ZIndex = UiKit.Z.world,
			}, { make("UIScale", { Scale = 1 }) })
			make("ImageLabel", {
				Name = "Shadow",
				Parent = plate,
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Image = UiKit.image(Constants.SHADOW_IMAGE),
				ImageColor3 = Color3.new(0, 0, 0),
				ImageTransparency = Constants.SHADOW_TRANSPARENCY,
				ScaleType = Enum.ScaleType.Stretch,
			})
			local marks: Frame = make("Frame", {
				Name = ClientConstants.FOE_MARKS_NAME,
				Parent = plate,
				Position = UDim2.fromOffset(Constants.SHADOW_REACH, Constants.SHADOW_REACH),
				Size = UDim2.fromOffset(width, SHIELD_H),
				BackgroundTransparency = 1,
			})
			-- The shield and its count are the largest mark.
			local shield: ImageLabel = make("ImageLabel", {
				Parent = marks,
				Size = UDim2.fromOffset(SHIELD_W, SHIELD_H),
				BackgroundTransparency = 1,
				Image = UiKit.image(Constants.SHIELD_IMAGE),
				ImageRectOffset = SHIELD_ART.Min,
				ImageRectSize = SHIELD_ART.Max - SHIELD_ART.Min,
				ResampleMode = Enum.ResamplerMode.Pixelated,
			})
			local shieldCount = text(shield, "", SIZE.TEXT_NUMBER, UiKit.STRONG, Color3.new(1, 1, 1), {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(SHIELD_W + 20, SIZE.TEXT_NUMBER + 4),
				TextXAlignment = Enum.TextXAlignment.Center,
			})
			UiKit.outline(shieldCount)
			local boxes: { Box } = {}
			for i = 1, count do
				local box: Frame = make("Frame", {
					Parent = marks,
					Size = UDim2.fromOffset(BOX, BOX),
					Position = UDim2.fromOffset(SHIELD_W + Constants.BOX_GAP + (i - 1) * PITCH, Constants.BOXES_Y),
					BackgroundColor3 = Color3.fromRGB(10, 10, 16),
					BackgroundTransparency = 0.15,
					BorderSizePixel = 0,
				}, { make("UIStroke", { Color = UiKit.GOLD, Thickness = 1, Transparency = 0.2 }) })
				-- Any glyph gives the piece its size: FoePlates.refresh shows the weakness's own.
				local icon =
					UiKit.piece(box, Constants.WEAK_ICONS[DAMAGE_TYPES.MELEE], Constants.GLYPH_ART, Constants.GLYPH_ART)
				icon.AnchorPoint = Vector2.new(0.5, 0.5)
				icon.Position = UDim2.fromScale(0.5, 0.5)
				icon.Visible = false
				local unknown = text(box, Constants.UNKNOWN_TEXT, SIZE.TEXT_NUMBER_SMALL, UiKit.STRONG, UiKit.TEXT, {
					Size = UDim2.fromScale(1, 1),
					TextXAlignment = Enum.TextXAlignment.Center,
				})
				boxes[i] = { frame = box, icon = icon, unknown = unknown }
			end
			local hpBack, hp = UiKit.bar(
				marks,
				UDim2.fromOffset(count * PITCH - 4, SIZE.BAR_FOE),
				UDim2.fromOffset(SHIELD_W + Constants.BOX_GAP, BAR_Y),
				UiKit.hpColour(1)
			)
			-- The marks' state on Break: a callout's face across the boxes.
			local broken =
				text(marks, Constants.BROKEN_TEXT, SIZE.TEXT_NAME, UiKit.SHOUT, Color3.fromRGB(255, 150, 120), {
					Position = UDim2.fromOffset(
						SHIELD_W + Constants.BOX_GAP - 4,
						Constants.BOXES_Y + (BOX - SIZE.TEXT_NAME - 4) / 2
					),
					Size = UDim2.new(1, -SHIELD_W - Constants.BOX_GAP + 8, 0, SIZE.TEXT_NAME + 4),
					TextXAlignment = Enum.TextXAlignment.Center,
					Visible = false,
				})
			UiKit.outline(broken)
			plates[key] = {
				gui = plate,
				count = shieldCount,
				shield = shield,
				boxes = boxes,
				hp = hp,
				hpBack = hpBack,
				broken = broken,
				id = unit.id,
				focus = 0,
				entered = 0,
				away = 0,
				scale = plate:FindFirstChildOfClass("UIScale") :: UIScale,
				lifted = false,
			}
		end
	end
end

-- Reveals a foe kind's weakness to a damage type, as a hit on a weakness does.
function FoePlates.reveal(unitId: string, kind: string)
	revealed[unitId] = revealed[unitId] or {}
	revealed[unitId][kind] = true
end

function FoePlates.refresh(state: BattleTypes.State)
	for key, plate in plates do
		local unit = state.units[key]
		plate.gui.Visible = unit.hp > 0 and not hidden
		plate.count.Text = tostring(unit.shields)
		-- On Break the shield greys.
		plate.shield.ImageColor3 = if unit.broken then Color3.fromRGB(110, 110, 120) else Color3.new(1, 1, 1)
		plate.count.Visible = not unit.broken
		plate.broken.Visible = unit.broken
		for _, box in plate.boxes do
			box.frame.Visible = not unit.broken
		end
		plate.hp.Size = UDim2.fromScale(math.clamp(unit.hp / unit.stats.hp, 0, 1), 1)
		plate.hp.BackgroundColor3 = UiKit.hpColour(unit.hp / unit.stats.hp)
		local known = revealed[unit.id] or {}
		for i, box in plate.boxes do
			local kind = unit.weak[i]
			local shown = kind and known[kind]
			box.icon.Visible = shown == true
			box.icon.Image = if kind then UiKit.image(Constants.WEAK_ICONS[kind]) else ""
			box.unknown.Visible = not shown
		end
	end
end

-- A plate's transparency: the target focus's fade, the entrance's and the away fade, together.
local function fade(plate: Plate)
	plate.gui.GroupTransparency = 1 - (1 - plate.focus) * plate.entered * (1 - plate.away)
end

-- The marks fade up after `delay`, over `length` (the HUD's entrance, BattleUI).
function FoePlates.enter(delay: number, length: number)
	for _, plate in plates do
		plate.entered = 0
		fade(plate)
	end
	task.delay(delay, function()
		local value = Instance.new("NumberValue")
		value.Changed:Connect(function(share: number)
			for _, plate in plates do
				plate.entered = share
				fade(plate)
			end
		end)
		local tween = TweenService:Create(value, TweenInfo.new(length), { Value = 1 })
		tween.Completed:Connect(function()
			value:Destroy()
		end)
		tween:Play()
	end)
end

-- Hides every foe's marks (the results board).
function FoePlates.hide()
	hidden = true
	for _, plate in plates do
		plate.gui.Visible = false
	end
end

-- The first marks placed already that `p` would overlap (x is the marks' middle, y their top).
local function overlapping(p: Placed, placed: { Placed }, count: number): Placed?
	local apart = UiKit.px(Constants.APART)
	for j = 1, count do
		local q = placed[j]
		if math.abs(p.x - q.x) < (p.w + q.w) / 2 + apart and p.y < q.y + q.h + apart and p.y + p.h + apart > q.y then
			return q
		end
	end
	return nil
end

-- Puts each foe's marks under its feet, inside the battle UI's frame and above the timing bar. Marks that would
-- overlap marks placed before them move aside, but never more than NUDGE units from under their own foe; past that,
-- once, they step down a row under the marks they meet, back under their foe; and only then aside as far as it takes,
-- so no marks cover others when foes stand close. The sums are in viewport pixels over the marks' own box (the
-- shadow's margin aside), and each place goes in through UiKit.at.
function FoePlates.place(camera: Camera)
	local frame = frameRoot
	if not frame or hidden then
		return
	end
	local origin, area = UiKit.area(frame)
	local px = UiKit.px
	local timing = UiKit.TIMING
	local floor = math.min(origin.Y + area.Y, camera.ViewportSize.Y) - px(timing.BOTTOM + timing.PANEL_H + SIZE.GAP_ROW)
	local size = math.clamp(camera.ViewportSize.Y / (Constants.FOE_ROWS * UiKit.scale), Constants.FOE_LEAST_SCALE, 1)
	local margin = px(Constants.SHADOW_REACH)
	local placed: { Placed } = {}
	local now = os.clock()
	local step = math.clamp((now - lastPlaced) / Constants.AWAY_FADE_SECONDS, 0, 1)
	lastPlaced = now
	for key, plate in plates do
		local actor = BattleActors.get(key)
		-- Its home slot, and whether it is away from it.
		local feet = actor and actor.home
		local goal = if actor and actor.offset.Magnitude > Constants.AWAY_STUDS then 1 else 0
		if plate.away ~= goal then
			plate.away = if goal > plate.away
				then math.min(goal, plate.away + step)
				else math.max(goal, plate.away - step)
			fade(plate)
		end
		local grown = size * (if plate.lifted then Constants.LIFT_SCALE else 1)
		if plate.scale.Scale ~= grown then
			plate.scale.Scale = grown
		end
		if feet and plate.gui.Visible then
			local point = camera:WorldToViewportPoint(feet)
			local edge = margin * grown
			local box = plate.gui.AbsoluteSize - Vector2.new(2 * edge, 2 * edge)
			table.insert(placed, {
				gui = plate.gui,
				x = point.X,
				y = point.Y + px(Constants.PLATE_GAP) * size,
				w = box.X,
				h = box.Y,
				home = point.X,
				edge = edge,
			})
		end
	end
	table.sort(placed, function(a: Placed, b: Placed)
		return a.y < b.y
	end)
	local apart = px(Constants.APART)
	local nudge = px(Constants.NUDGE)
	local leftmost = origin.X + px(SIZE.MARGIN)
	local rightmost = origin.X + area.X - px(SIZE.MARGIN)
	local function inside(p: Placed)
		p.x = math.clamp(p.x, leftmost + p.w / 2, math.max(leftmost + p.w / 2, rightmost - p.w / 2))
	end
	for i, p in placed do
		inside(p)
		p.y = math.min(p.y, floor - p.h)
		local down = false
		-- Two steps for each marks placed before, at most: marks that have moved aside or down may meet others.
		for _ = 1, 2 * i do
			local q = overlapping(p, placed, i - 1)
			if not q then
				break
			end
			local side = if p.x >= q.x then 1 else -1
			local need = (p.w + q.w) / 2 + apart - math.abs(p.x - q.x)
			if math.abs(p.x + side * need - p.home) <= nudge then
				p.x += side * need
			elseif not down and q.y + q.h + apart + p.h <= floor then
				down = true
				p.x = p.home
				inside(p)
				p.y = q.y + q.h + apart
			else
				p.x = q.x + side * ((p.w + q.w) / 2 + apart)
			end
		end
		-- On the screen before clear of the others.
		inside(p)
		p.gui.Position = UiKit.at(frame, Vector2.new(p.x, p.y - p.edge))
	end
end

-- Lifts foe `key`'s marks a little larger over the others, and fades the others; nil puts every foe's back.
function FoePlates.focus(key: string?)
	for k, plate in plates do
		local lifted = k == key
		plate.gui.ZIndex = if lifted then UiKit.Z.lifted else UiKit.Z.world
		plate.focus = if key and not lifted then 0.55 else 0
		fade(plate)
		plate.lifted = lifted
	end
end

function FoePlates.destroy()
	plates = {}
	frameRoot = nil
	hidden = false
end

return FoePlates
