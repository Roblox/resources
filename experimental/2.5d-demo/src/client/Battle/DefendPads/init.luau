-- By touch, while a foe's blow can be parried or dodged (BattleInput.mode "defend"), a thumb pad stands at the screen's
-- foot on the left, under the foes. It is a switch for the defence, and a tap anywhere else is the press (BattleInput):
-- the pad says Dodge (blue, the timing bar's wide zone) until the player taps it, then Parry (gold, the narrow one),
-- and back on the next tap; it goes back to Dodge when the defence ends, so the risky press is asked for each time (a
-- second pad is one too many). The pad switches as the finger comes down. It follows the mode every frame (BattleUI's
-- follow), so no path that sets the mode has to show it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BattleConstants = require(ReplicatedStorage.GameShared.Battle.Constants)
local BattleInput = require(script.Parent.BattleInput)
local Constants = require(script.Constants)
local Messages = require(script.Parent.Messages)
local UiKit = require(script.Parent.UiKit)
local UiKitConstants = require(script.Parent.UiKit.Constants)

local DefendPads = {}

local INPUT_MODES = BattleConstants.INPUT_MODES
local PRESSES = BattleConstants.PRESSES

local SIZE = UiKit.SIZE
-- The words of a button that UiKit.button makes.
local BUTTON_LABEL_NAME = UiKitConstants.BUTTON_LABEL_NAME

local holder: Frame? = nil
local root: GuiObject? = nil
local parry: TextButton? = nil

-- Shows the pad as the defence it is set to, and the hint that says what a tap does.
local function show()
	local button = parry
	local words = button and button:FindFirstChild(BUTTON_LABEL_NAME, true)
	if words and words:IsA("TextLabel") then
		local risky = BattleInput.armed == PRESSES.PARRY
		words.Text = if risky then Constants.PARRY_TEXT else Constants.DODGE_TEXT
		words.TextColor3 = if risky then UiKit.GOLD else UiKit.PARTY
	end
	if BattleInput.mode == INPUT_MODES.DEFEND and BattleInput.touch() then
		Messages.hint(BattleInput.hint(INPUT_MODES.DEFEND))
	end
end

local function pad(parent: Instance): TextButton
	local button = UiKit.button(
		parent,
		Constants.DODGE_TEXT,
		UDim2.fromOffset(Constants.PAD_WIDTH, Constants.PAD_HEIGHT),
		UDim2.new(0, SIZE.MARGIN, 1, -SIZE.MARGIN),
		Vector2.new(0, 1)
	)
	button.Name = "Defence"
	local words = button:FindFirstChild(BUTTON_LABEL_NAME, true)
	if words and words:IsA("TextLabel") then
		words.TextSize = SIZE.TEXT_TITLE
		words.FontFace = UiKit.STRONG
	end
	-- A touch may come twice, as itself and as the click it makes: the second, inside SAME_TAP_SECONDS, is the same
	-- tap.
	local switched = 0
	button.InputBegan:Connect(function(input: InputObject)
		local kindOf = input.UserInputType
		if
			input.UserInputState == Enum.UserInputState.Begin
			and (kindOf == Enum.UserInputType.Touch or kindOf == Enum.UserInputType.MouseButton1)
			and os.clock() - switched >= Constants.SAME_TAP_SECONDS
		then
			switched = os.clock()
			BattleInput.armed = if BattleInput.armed == PRESSES.PARRY then PRESSES.DODGE else PRESSES.PARRY
			show()
		end
	end)
	return button
end

-- The pad's place for the screen of the moment: the lower left, under the foes (a thumb finds it there and it covers
-- nothing). On a compact screen it stands in the corner, under the turn column, which ends over it (TurnOrder's
-- COMPACT_FOOT); elsewhere beside the column, which may reach the foot.
local function arrange()
	local frame = root
	local button = parry
	if not (frame and button) then
		return
	end
	button.AnchorPoint = Vector2.new(0, 1)
	if UiKit.compact(frame) then
		button.Size = UDim2.fromOffset(Constants.PAD_WIDTH, Constants.COMPACT_HEIGHT)
		button.Position = UDim2.new(0, Constants.COMPACT_LEFT, 1, -Constants.COMPACT_FOOT)
	else
		button.Size = UDim2.fromOffset(Constants.PAD_WIDTH, Constants.PAD_HEIGHT)
		button.Position = UDim2.new(0, SIZE.MARGIN + SIZE.PORTRAIT_TURN_NOW + Constants.COLUMN_GAP, 1, -SIZE.MARGIN)
	end
end

function DefendPads.build(parent: GuiObject)
	DefendPads.destroy()
	local made: Frame = UiKit.make("Frame", {
		Name = "DefendPads",
		Parent = parent,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = UiKit.Z.ui,
	})
	local button = pad(made)
	parry = button
	show()
	holder = made
	root = parent
	BattleInput.overPad = function(point: Vector2): boolean
		local at = button.AbsolutePosition
		local size = button.AbsoluteSize
		return made.Visible
			and point.X >= at.X
			and point.X <= at.X + size.X
			and point.Y >= at.Y
			and point.Y <= at.Y + size.Y
	end
end

-- Called every frame (BattleUI).
function DefendPads.place()
	local made = holder
	if made then
		local shown = BattleInput.mode == INPUT_MODES.DEFEND and BattleInput.touch()
		if made.Visible ~= shown then
			made.Visible = shown
			-- Each defence starts at the dodge.
			BattleInput.armed = PRESSES.DODGE
			show()
			if shown then
				arrange()
			end
		end
	end
end

function DefendPads.destroy()
	if holder then
		holder:Destroy()
		holder = nil
	end
	root = nil
	parry = nil
	BattleInput.overPad = nil
end

return DefendPads
