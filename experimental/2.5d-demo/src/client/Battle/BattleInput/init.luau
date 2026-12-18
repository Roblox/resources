-- The battle's keys and buttons, in one mode at a time:
--   menu   left and right (arrows or A/D) move through the units to aim at and Space/Enter/E opens the commands for
--          the one aimed at; then up and down (arrows or W/S) move through the commands, Space/Enter/E confirms and
--          Q/Backspace goes back; a gamepad's stick and d-pad move and aim, A confirms, B goes back. A click or a tap
--          on a unit aims at it and opens its commands; one off the list closes them (CommandMenu).
--   defend F or a click (gamepad RB) parries and Space (gamepad B) dodges; by touch, the Parry and Dodge pads
--          (DefendPads).
--   beat   Space, E, F, Enter, a click or a tap (gamepad A) presses on the beat of the hero's own hits.
-- In both, the timing bar (TimingBar) shows when. On a touch screen the menu is tapped (CommandMenu: its
-- entries, its Back button and the units to aim at) and the hints name taps, not keys.
-- Bound at a high priority through ContextActionService, so Space does not make the hero jump.
local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BattleConstants = require(ReplicatedStorage.GameShared.Battle.Constants)
local ClientConstants = require(script.Parent.Constants)
local Constants = require(script.Constants)
local Types = require(script.Types)

local BattleInput = {}

export type Mode = Types.Mode
export type MenuHandler = Types.MenuHandler
export type PressHandler = Types.PressHandler
export type OverPad = Types.OverPad

-- What stands for a held key or button: the pointer's own input, or a key's device and name.
type Token = InputObject | string

-- The menu action that repeats while its key is held, and when it comes next (os.clock).
type Repeat = { action: Types.MenuAction, token: Token, at: number }

local HINT_CONTEXTS = ClientConstants.HINT_CONTEXTS
local HINTS = Constants.HINTS
local INPUT_MODES = BattleConstants.INPUT_MODES
local MENU_ACTIONS = ClientConstants.MENU_ACTIONS
local PRESSES = BattleConstants.PRESSES

local BIND_NAME = "BattleKeys"
local GAMEPAD_PATTERN = "^Gamepad"
-- The menu actions that repeat while held.
local DIRECTIONS = {
	[MENU_ACTIONS.UP] = true,
	[MENU_ACTIONS.DOWN] = true,
	[MENU_ACTIONS.LEFT] = true,
	[MENU_ACTIONS.RIGHT] = true,
}

BattleInput.mode = INPUT_MODES.NONE :: Types.Mode
local onMenu: Types.MenuHandler? = nil
local onPress: Types.PressHandler? = nil
local connections: { RBXScriptConnection } = {}
local windowFocused = true
local observedMode: Types.Mode = INPUT_MODES.NONE
local down: { [Token]: boolean } = {}
local repeating: Repeat? = nil
local stickDirection: Types.MenuAction? = nil

local function clearHeld()
	table.clear(down)
	repeating = nil
	stickDirection = nil
end

local function blocked(): boolean
	return not windowFocused or UserInputService:GetFocusedTextBox() ~= nil or GuiService.MenuIsOpen
end

local function syncMode()
	if observedMode ~= BattleInput.mode then
		observedMode = BattleInput.mode
		-- Never carry menu repeat into a timed action. A held confirm still needs release before reuse.
		repeating = nil
	end
end

local function dispatchMenu(action: Types.MenuAction, token: Token)
	if onMenu then
		onMenu(action)
		if DIRECTIONS[action] and BattleInput.mode == INPUT_MODES.MENU then
			repeating = { action = action, token = token, at = os.clock() + Constants.REPEAT_DELAY_SECONDS }
		else
			repeating = nil
		end
	end
end

local function handle(_action: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	syncMode()
	if state == Enum.UserInputState.Cancel then
		clearHeld()
		return if blocked() then Enum.ContextActionResult.Pass else Enum.ContextActionResult.Sink
	end
	local pointer = input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
	local token: Token = if pointer then input else input.UserInputType.Name .. ":" .. input.KeyCode.Name
	if state == Enum.UserInputState.End then
		down[token] = nil
		if repeating and repeating.token == token then
			repeating = nil
		end
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			stickDirection = nil
		end
	end
	if blocked() then
		clearHeld()
		return Enum.ContextActionResult.Pass
	end
	local mode = BattleInput.mode
	if input.KeyCode == Enum.KeyCode.Thumbstick1 then
		if mode ~= INPUT_MODES.MENU then
			repeating = nil
			stickDirection = nil
			return Enum.ContextActionResult.Sink
		end
		local position = input.Position
		local direction: Types.MenuAction? = nil
		if
			state ~= Enum.UserInputState.End
			and math.max(math.abs(position.X), math.abs(position.Y)) >= Constants.STICK_DEADZONE
		then
			direction = if math.abs(position.Y) >= math.abs(position.X)
				then (if position.Y > 0 then MENU_ACTIONS.UP else MENU_ACTIONS.DOWN)
				else (if position.X > 0 then MENU_ACTIONS.RIGHT else MENU_ACTIONS.LEFT)
		end
		if direction ~= stickDirection then
			stickDirection = direction
			if direction then
				dispatchMenu(direction, token)
			elseif repeating and repeating.token == token then
				repeating = nil
			end
		end
		return Enum.ContextActionResult.Sink
	end
	-- Pointer input belongs to clickable UI while a menu is open; it becomes a timing press only in an action. By
	-- touch a tap anywhere presses the defence the pad is set to (BattleInput.armed), and a tap on the pad switches
	-- it in any mode (DefendPads: left to it here, so it is no press).
	local onPad = BattleInput.overPad
	if pointer and onPad and onPad(Vector2.new(input.Position.X, input.Position.Y)) then
		return Enum.ContextActionResult.Pass
	end
	if pointer and mode == INPUT_MODES.DEFEND and BattleInput.touch() then
		if state == Enum.UserInputState.Begin and not down[token] then
			down[token] = true
			if onPress then
				onPress(BattleInput.armed)
			end
		end
		return Enum.ContextActionResult.Pass
	end
	local result = if pointer
			and mode ~= INPUT_MODES.DEFEND
			and mode ~= INPUT_MODES.BEAT
		then Enum.ContextActionResult.Pass
		else Enum.ContextActionResult.Sink
	if state ~= Enum.UserInputState.Begin or down[token] then
		return result
	end
	down[token] = true
	if mode == INPUT_MODES.MENU then
		for name, keys in Constants.MENU_KEYS do
			if table.find(keys, input.KeyCode) and onMenu then
				dispatchMenu(name, token)
				return Enum.ContextActionResult.Sink
			end
		end
	elseif mode == INPUT_MODES.DEFEND then
		for name, keys in Constants.DEFEND_KEYS do
			if (table.find(keys, input.KeyCode) or table.find(keys, input.UserInputType)) and onPress then
				onPress(name)
				return Enum.ContextActionResult.Sink
			end
		end
	elseif mode == INPUT_MODES.BEAT then
		local keys = Constants.BEAT_KEYS
		if (table.find(keys, input.KeyCode) or table.find(keys, input.UserInputType)) and onPress then
			onPress(PRESSES.ATTACK)
			return Enum.ContextActionResult.Sink
		end
	end
	return result
end

local function repeatMenu()
	syncMode()
	if blocked() then
		clearHeld()
		return
	end
	local held = repeating
	if held and BattleInput.mode == INPUT_MODES.MENU and onMenu and os.clock() >= held.at then
		held.at = os.clock() + Constants.REPEAT_INTERVAL_SECONDS
		onMenu(held.action)
	end
end

function BattleInput.confirmKey(): string
	return if UserInputService:GetLastInputType().Name:match(GAMEPAD_PATTERN)
		then Constants.GAMEPAD_CONFIRM_KEY
		else Constants.KEYBOARD_CONFIRM_KEY
end

-- The defence a tap presses by touch: "dodge", or "parry" once the player has switched the pad (DefendPads, which
-- puts it back to the dodge when the defence ends).
BattleInput.armed = PRESSES.DODGE

-- Whether a screen point lies on the pad (set by DefendPads while it stands): a tap there is the pad's.
BattleInput.overPad = nil :: Types.OverPad?

-- Whether the player plays by touch: the last input that says how they play was a touch. A key, a gamepad's button
-- or a mouse's button says otherwise; anything else leaves it as it was (the mouse moving, the window's focus, a
-- phone's tilt: UserInputService's last input type is Focus after a click into the window, which read as "not
-- touch" and showed the keys' hints on a phone). Until one comes, a device with a touch screen plays by touch:
-- the last input before this script ran is not asked (in Studio's device emulator it is the key or the click that
-- started the playtest).
local byTouch = UserInputService.TouchEnabled
local function noteInput(kind: Enum.UserInputType)
	if kind == Enum.UserInputType.Touch then
		byTouch = true
	elseif
		kind == Enum.UserInputType.Keyboard
		or kind == Enum.UserInputType.MouseButton1
		or kind == Enum.UserInputType.MouseButton2
		or kind == Enum.UserInputType.MouseButton3
		or kind.Name:match(GAMEPAD_PATTERN)
	then
		byTouch = false
	end
end
UserInputService.LastInputTypeChanged:Connect(noteInput)

function BattleInput.touch(): boolean
	return byTouch
end

function BattleInput.hint(context: Types.HintContext): string
	if BattleInput.touch() then
		-- The commands, Back and the Parry pad are buttons on the screen, and say what they do.
		return if context == INPUT_MODES.BEAT
			then HINTS.TOUCH_BEAT
			elseif context == INPUT_MODES.DEFEND then (if BattleInput.armed == PRESSES.PARRY
				then HINTS.TOUCH_PARRY
				else HINTS.TOUCH_DODGE)
			elseif context == HINT_CONTEXTS.PICK then HINTS.TOUCH_PICK
			else ""
	end
	local gamepad = BattleInput.confirmKey() == Constants.GAMEPAD_CONFIRM_KEY
	if context == INPUT_MODES.DEFEND then
		return if gamepad then HINTS.GAMEPAD_DEFEND else HINTS.KEYBOARD_DEFEND
	elseif context == INPUT_MODES.BEAT then
		return string.format(HINTS.BEAT_FORMAT, BattleInput.confirmKey())
	elseif gamepad then
		return if context == HINT_CONTEXTS.PICK then HINTS.GAMEPAD_PICK else HINTS.GAMEPAD_MENU
	elseif context == HINT_CONTEXTS.PICK then
		return HINTS.KEYBOARD_PICK
	end
	return HINTS.KEYBOARD_MENU
end

-- Takes the battle's keys: `menu` gets up, down, left, right, confirm and back; `press` gets parry, dodge and
-- attack.
function BattleInput.start(menu: Types.MenuHandler, press: Types.PressHandler)
	BattleInput.stop()
	onMenu = menu
	onPress = press
	windowFocused = true
	observedMode = BattleInput.mode
	local keys: { Types.Binding } = { Enum.KeyCode.Thumbstick1 }
	local seen = { [tostring(Enum.KeyCode.Thumbstick1)] = true }
	local function add(key: Types.Binding)
		local name = tostring(key)
		if not seen[name] then
			seen[name] = true
			table.insert(keys, key)
		end
	end
	for _, list in Constants.MENU_KEYS do
		for _, key in list do
			add(key)
		end
	end
	for _, list in Constants.DEFEND_KEYS do
		for _, key in list do
			add(key)
		end
	end
	for _, key in Constants.BEAT_KEYS do
		add(key)
	end
	table.insert(
		connections,
		UserInputService.WindowFocusReleased:Connect(function()
			windowFocused = false
			clearHeld()
		end)
	)
	table.insert(
		connections,
		UserInputService.WindowFocused:Connect(function()
			windowFocused = true
			clearHeld()
		end)
	)
	table.insert(connections, UserInputService.TextBoxFocused:Connect(clearHeld))
	table.insert(connections, GuiService.MenuOpened:Connect(clearHeld))
	table.insert(connections, UserInputService.GamepadDisconnected:Connect(clearHeld))
	table.insert(connections, RunService.Heartbeat:Connect(repeatMenu))
	ContextActionService:BindActionAtPriority(
		BIND_NAME,
		handle,
		false,
		Enum.ContextActionPriority.High.Value + 10,
		table.unpack(keys)
	)
end

function BattleInput.stop()
	ContextActionService:UnbindAction(BIND_NAME)
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	clearHeld()
	BattleInput.mode = INPUT_MODES.NONE
	onMenu = nil
	onPress = nil
end

return BattleInput
