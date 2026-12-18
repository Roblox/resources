local BattleConstants = require(game:GetService("ReplicatedStorage").GameShared.Battle.Constants)
local ClientConstants = require(script.Parent.Parent.Constants)
local Types = require(script.Parent.Types)

local MENU_ACTIONS = ClientConstants.MENU_ACTIONS
local PRESSES = BattleConstants.PRESSES

-- The keys and buttons of each menu action.
local MENU_KEYS: { [Types.MenuAction]: { Types.Binding } } = {
	[MENU_ACTIONS.UP] = { Enum.KeyCode.W, Enum.KeyCode.Up, Enum.KeyCode.DPadUp },
	[MENU_ACTIONS.DOWN] = { Enum.KeyCode.S, Enum.KeyCode.Down, Enum.KeyCode.DPadDown },
	[MENU_ACTIONS.LEFT] = { Enum.KeyCode.A, Enum.KeyCode.Left, Enum.KeyCode.DPadLeft },
	[MENU_ACTIONS.RIGHT] = { Enum.KeyCode.D, Enum.KeyCode.Right, Enum.KeyCode.DPadRight },
	[MENU_ACTIONS.CONFIRM] = {
		Enum.KeyCode.Space,
		Enum.KeyCode.Return,
		Enum.KeyCode.E,
		Enum.KeyCode.ButtonA,
		Enum.KeyCode.KeypadEnter,
	},
	[MENU_ACTIONS.BACK] = { Enum.KeyCode.Backspace, Enum.KeyCode.Q, Enum.KeyCode.ButtonB },
}

-- The keys and buttons of each defence press.
local DEFEND_KEYS: { [string]: { Types.Binding } } = {
	[PRESSES.PARRY] = {
		Enum.KeyCode.F,
		Enum.KeyCode.ButtonR1,
		Enum.UserInputType.MouseButton1,
		Enum.UserInputType.Touch,
	},
	[PRESSES.DODGE] = { Enum.KeyCode.Space, Enum.KeyCode.ButtonB },
}

-- The keys and buttons that press on a beat.
local BEAT_KEYS: { Types.Binding } = {
	Enum.KeyCode.Space,
	Enum.KeyCode.E,
	Enum.KeyCode.F,
	Enum.KeyCode.Return,
	Enum.KeyCode.KeypadEnter,
	Enum.KeyCode.ButtonA,
	Enum.UserInputType.MouseButton1,
	Enum.UserInputType.Touch,
}

local Constants = {
	-- A held direction moves again after REPEAT_DELAY_SECONDS, and then every REPEAT_INTERVAL_SECONDS.
	REPEAT_DELAY_SECONDS = 0.32,
	REPEAT_INTERVAL_SECONDS = 0.1,
	-- How far the stick leans, of its full reach, before it gives a direction.
	STICK_DEADZONE = 0.55,

	MENU_KEYS = MENU_KEYS,
	DEFEND_KEYS = DEFEND_KEYS,
	BEAT_KEYS = BEAT_KEYS,

	-- The key that confirms, as the hints name it (BattleInput.confirmKey).
	GAMEPAD_CONFIRM_KEY = "A",
	KEYBOARD_CONFIRM_KEY = "Space",

	-- The hint lines (BattleInput.hint): by touch, with a gamepad and with the keys. A key stands in brackets
	-- (UiKit.parseKeys); BEAT_FORMAT takes the key that confirms.
	HINTS = {
		TOUCH_BEAT = "Tap as each line crosses the gold",
		TOUCH_PARRY = "Tap anywhere to parry in the gold",
		TOUCH_DODGE = "Tap anywhere to dodge in the blue",
		TOUCH_PICK = "Tap a goblin or an ally",
		GAMEPAD_DEFEND = "[RB] Parry in the gold   [B] Dodge in the blue",
		KEYBOARD_DEFEND = "[F] Parry in the gold   [Space] Dodge in the blue",
		BEAT_FORMAT = "[%s] Strike as each line crosses the gold",
		GAMEPAD_PICK = "[D-pad / Stick] Target   [A] Commands",
		GAMEPAD_MENU = "[D-pad / Stick] Choose and aim   [A] Confirm   [B] Back",
		KEYBOARD_PICK = "[Left / Right] Target   [Space] Commands",
		KEYBOARD_MENU = "[Up / Down] Choose   [Left / Right] Target   [Space] Confirm   [Q] Back",
	},
}

return Constants
