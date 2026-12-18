-- The target of the moment while the player chooses one. The stage greys and darkens a little, as a tactical pause does
-- (a ColorCorrection on the world and a black veil: ViewConfig.battle's veil, veilSaturation and veilBrightness,
-- lighter than a veil at 0.45 and grade at -0.6), and the chosen unit stands over it in full colour: a screen copy of
-- its sprite (SpriteCutout; screen GUI takes no post effect), its marks lifted, gold corner brackets that breathe round
-- the figure (its idle frames' box, Portraits.json), the menu's white glove pointing down at its face, its tip just
-- over the figure's top (it points at its target with the hand), and its name centred over the brackets (no name shows
-- under a foe; the name stands only by the target). Every panel keeps its colour. On confirm the target flashes flat
-- white. The camera holds the turn's slight push on the member who chooses (BattleCamera.turn), and that member stands
-- over the veil too (BattleActors.lift), so the chooser and the target both read. The veil and the copy draw on their
-- own full-screen layer under the battle UI; the brackets, the glove and the name on another over it
-- (MARKS_DISPLAY_ORDER), so the foe marks never cover them. Both layers are placed in screen pixels.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.GameShared
local BattleTypes = require(Shared.Battle.Types)
local SharedTypes = require(Shared.Types)
local View = require(Shared.ViewConfig) :: SharedTypes.ViewConfig

local ClientConstants = require(script.Parent.Constants)
local Constants = require(script.Constants)
local UiKit = require(script.Parent.UiKit)
local BattleActors = require(script.Parent.BattleActors)
local FoePlates = require(script.Parent.FoePlates)
local SpriteCutout = require(script.Parent.SpriteCutout)

local TargetFocus = {}

-- While a unit is chosen: the veil's transparency, and the world's saturation and brightness.
local VEIL = 1 - View.battle.veil
local SATURATION = View.battle.veilSaturation
local BRIGHTNESS = View.battle.veilBrightness
-- The corners in order (top left, top right, bottom right, bottom left), as -1 or 1 across and down.
local CORNERS = { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(1, 1), Vector2.new(-1, 1) }

local layer: ScreenGui? = nil
local marks: ScreenGui? = nil
local glove: ImageLabel? = nil
local cursorName: TextLabel? = nil
-- Each unit's name by key, for the name beside the mark, and its figure's box (UiKit.figureBox).
local names: { [string]: string } = {}
local figures: { [string]: { number } } = {}
local veil: Frame? = nil
local cutout: ImageLabel? = nil
local brackets: { ImageLabel } = {}
local grade: ColorCorrectionEffect? = nil
local focusKey: string? = nil

local function gradeEffect(): ColorCorrectionEffect
	if grade and grade.Parent then
		return grade
	end
	local made = Instance.new("ColorCorrectionEffect")
	made.Name = "TargetGrade"
	made.Enabled = true
	made.Parent = Lighting
	grade = made
	return made
end

-- A layer in screen pixels: it takes viewport points as they are. The camera's viewport is the device's safe area
-- (DeviceSafeInsets): on a phone with a notch a layer with no insets starts left of it and over it, and what it
-- places by viewport points lands that far off (the brackets stood 62 pixels left of their foe on an iPhone).
local function screenLayer(name: string, order: number): ScreenGui
	local made = Instance.new("ScreenGui")
	made.Name = name
	made.IgnoreGuiInset = true
	made.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	-- The veil alone passes the safe area (VEIL_OVERSCAN).
	made.ClipToDeviceSafeArea = false
	made.ResetOnSpawn = false
	made.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	made.DisplayOrder = order
	made.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return made
end

function TargetFocus.build(_root: GuiObject, state: BattleTypes.State?)
	names = {}
	figures = {}
	for key, unit in if state then state.units else {} do
		names[key] = unit.name
		local box = type(unit.sprite) == "string" and UiKit.figureBox(unit.sprite)
		if box then
			figures[key] = box
		end
	end
	local made = screenLayer(ClientConstants.FOCUS_LAYER_NAME, Constants.VEIL_DISPLAY_ORDER)
	layer = made
	local over = screenLayer(ClientConstants.FOCUS_MARKS_LAYER_NAME, Constants.MARKS_DISPLAY_ORDER)
	marks = over
	veil = UiKit.make("Frame", {
		Name = ClientConstants.TARGET_VEIL_NAME,
		Parent = made,
		-- Past the layer's edges, over the strips beside a notch.
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 2 * Constants.VEIL_OVERSCAN, 1, 2 * Constants.VEIL_OVERSCAN),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 1,
	})
	cutout = SpriteCutout.new(made, ClientConstants.CUTOUT_Z_INDEX)
	brackets = {}
	-- The art's own pixels (UiKit.PAINT image pixels an art pixel).
	local side = Constants.BRACKET_ART * UiKit.PAINT
	for i, corner in CORNERS do
		local piece = UiKit.piece(over, Constants.BRACKET_IMAGE, Constants.BRACKET_ART, Constants.BRACKET_ART, true)
		-- Flipped across for the right corners and down for the lower ones: a negative rect flips an image.
		piece.ImageRectOffset = Vector2.new(if corner.X > 0 then side else 0, if corner.Y > 0 then side else 0)
		piece.ImageRectSize = Vector2.new(if corner.X > 0 then -side else side, if corner.Y > 0 then -side else side)
		piece.AnchorPoint = Vector2.new((corner.X + 1) / 2, (corner.Y + 1) / 2)
		piece.Visible = false
		piece.ZIndex = 3
		brackets[i] = piece
	end
	-- The glove over the face, pointing down, its fingertip at its foot GLOVE_TIP_X art pixels from its left.
	local hand = UiKit.piece(over, Constants.GLOVE_IMAGE, Constants.GLOVE_ART_WIDTH, Constants.GLOVE_ART_HEIGHT, true)
	hand.Name = "TargetGlove"
	hand.AnchorPoint = Vector2.new(Constants.GLOVE_TIP_X / Constants.GLOVE_ART_WIDTH, 1)
	hand.Visible = false
	hand.ZIndex = 4
	glove = hand
	-- The target's name, centred over the brackets, over the world.
	cursorName = UiKit.text(over, "", math.floor(UiKit.px(UiKit.SIZE.TEXT_NAME)), UiKit.STRONG, UiKit.CREAM, {
		Name = "TargetName",
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(UiKit.px(400), UiKit.px(UiKit.SIZE.TEXT_NAME)),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		Visible = false,
		ZIndex = 4,
	})
	UiKit.outline(cursorName :: TextLabel, UiKit.px(UiKit.SIZE.STROKE_TEXT))
	local effect = gradeEffect()
	effect.Saturation = 0
	effect.Brightness = 0
end

-- Focuses the unit `key`; nil ends the choice. `_home` (the member who acts) is no longer needed. `quiet` marks the
-- unit with the brackets, the glove and its name alone, with no veil, grade or copy: the unit aimed at while the
-- commands are open (CommandMenu), which stands for the whole choice, where a greyed stage would stand as long.
function TargetFocus.show(key: string?, _home: string?, quiet: boolean?)
	focusKey = key
	local veiled = key ~= nil and not quiet
	if cutout then
		cutout.ImageTransparency = if quiet then 1 else 0
	end
	if glove then
		glove.Visible = false
	end
	if cursorName then
		cursorName.Text = if key then names[key] or "" else ""
		cursorName.Visible = false
	end
	if veil then
		TweenService:Create(veil, TweenInfo.new(Constants.FADE_SECONDS), {
			BackgroundTransparency = if veiled then VEIL else 1,
		}):Play()
	end
	TweenService:Create(gradeEffect(), TweenInfo.new(Constants.FADE_SECONDS), {
		Saturation = if veiled then SATURATION else 0,
		Brightness = if veiled then BRIGHTNESS else 0,
	}):Play()
	if not key then
		if cutout then
			cutout.Visible = false
		end
		for _, piece in brackets do
			piece.Visible = false
		end
	end
	FoePlates.focus(key)
end

-- The player confirmed `key` as the target: it flashes flat white.
function TargetFocus.confirm(key: string)
	BattleActors.flash(key, Constants.CONFIRM_FLASH_SECONDS, 0)
end

function TargetFocus.place(camera: Camera)
	local key = focusKey
	if not key then
		return
	end
	local px = UiKit.px
	local each = UiKit.artPixels()
	-- The highest point the name must clear: the brackets' top edge, and the glove's top; and where the glove points.
	local clear: number? = nil
	local centreX: number? = nil
	local tip: Vector2? = nil
	if cutout and SpriteCutout.place(cutout, key, camera) then
		-- The copy's own offsets on the same layer (its middle and size), not its AbsolutePosition, which counts from
		-- under the top bar. The figure's box in it, mirrored as the unit's sprite is.
		local centre = Vector2.new(cutout.Position.X.Offset, cutout.Position.Y.Offset)
		local size = Vector2.new(cutout.Size.X.Offset, cutout.Size.Y.Offset)
		local corner = centre - size / 2
		local box = figures[key] or { 0.22, 0.16, 0.78, 0.84, 0.5 }
		local actor = BattleActors.get(key)
		local mirror = actor ~= nil and actor.mirror
		local left = if mirror then 1 - box[3] else box[1]
		local right = if mirror then 1 - box[1] else box[3]
		local face = if mirror then 1 - box[5] else box[5]
		local low = corner + Vector2.new(left, box[2]) * size
		local high = corner + Vector2.new(right, box[4]) * size
		-- The brackets close round the figure BRACKET_PAD units out and breathe a little further.
		local out = px(Constants.BRACKET_PAD) + px(Constants.BRACKET_BREATHE) * (0.5 + 0.5 * math.sin(os.clock() * 6))
		for i, piece in brackets do
			local c = CORNERS[i]
			local at = Vector2.new(
				if c.X < 0 then low.X - out else high.X + out,
				if c.Y < 0 then low.Y - out else high.Y + out
			)
			-- The gold's outer corner lies 1 art pixel inside the art's corner.
			at += c * each
			piece.Position = UDim2.fromOffset(math.round(at.X), math.round(at.Y))
			piece.Visible = true
		end
		-- The top brackets' outer edge.
		clear = low.Y - out - each
		centreX = (low.X + high.X) / 2
		tip = Vector2.new(corner.X + face * size.X, low.Y - px(Constants.GLOVE_CLEAR))
	end
	local marked = BattleActors.anchor(key)
	if not tip and marked then
		local point = camera:WorldToViewportPoint(marked.Position + Vector3.new(0, Constants.CURSOR_RISE_STUDS, 0))
		if point.Z > 0 then
			tip = Vector2.new(point.X, point.Y)
		end
	end
	if glove then
		if tip then
			-- The tip at its place, bobbing up from it.
			local step = math.floor(os.clock() / (Constants.BOB_PERIOD_SECONDS / 2)) % 2
			local foot = tip.Y - step * Constants.BOB_ART_PIXELS * each
			glove.Position = UDim2.fromOffset(math.round(tip.X), math.round(foot))
			glove.Visible = true
			clear = math.min(clear or math.huge, foot - Constants.GLOVE_ART_HEIGHT * each)
			centreX = centreX or tip.X
		else
			glove.Visible = false
		end
	end
	local label = cursorName
	if label and clear and centreX then
		local size = math.floor(px(UiKit.SIZE.TEXT_NAME))
		if label.TextSize ~= size then
			label.TextSize = size
			label.Size = UDim2.fromOffset(px(400), size)
		end
		-- The label's foot NAME_BASELINE_SHARE of its size under the baseline, which stands NAME_GAP over what it
		-- clears.
		label.Position =
			UDim2.fromOffset(centreX, clear - px(Constants.NAME_GAP) + Constants.NAME_BASELINE_SHARE * size)
		label.Visible = true
	end
end

function TargetFocus.destroy()
	if layer then
		layer:Destroy()
	end
	if marks then
		marks:Destroy()
	end
	if grade then
		grade.Saturation = 0
		grade.Brightness = 0
	end
	layer = nil
	marks = nil
	glove = nil
	veil = nil
	cutout = nil
	focusKey = nil
	cursorName = nil
	names = {}
	brackets = {}
end

return TargetFocus
