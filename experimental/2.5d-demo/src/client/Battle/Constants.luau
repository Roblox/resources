-- The names that the battle's client modules share: what BattleInput hands to whoever listens, the sounds of
-- GameShared.BattleAudio that the code plays by name, and the screens and frames one module makes and another finds.
-- Also the measures that several of them place a unit's marks by.
local Constants = {
	-- What a key, a button or a tap means while the menu is up (BattleInput to CommandMenu and BattleClient).
	MENU_ACTIONS = {
		CONFIRM = "confirm",
		BACK = "back",
		UP = "up",
		DOWN = "down",
		LEFT = "left",
		RIGHT = "right",
	},

	-- Which hint line BattleInput.hint gives: the stage, where a target is picked, or the command list.
	HINT_CONTEXTS = {
		PICK = "pick",
		MENU = "menu",
	},

	-- The sounds that play at a moment of the battle and not from a skill's cue.
	SOUNDS = {
		HIT = "hit",
		HURT = "hurt",
		PARRY = "parry",
		DODGE = "dodge",
		COUNTER = "counter",
		BREAK = "break",
		HEAL = "heal",
		VICTORY = "victory",
		MUSIC = "battle_music",
	},

	-- The battle's ScreenGuis in PlayerGui.
	UI_SCREEN_NAME = "BattleUI",
	TIMING_SCREEN_NAME = "BattleTiming",
	FOCUS_LAYER_NAME = "BattleFocus",
	FOCUS_MARKS_LAYER_NAME = "BattleFocusMarks",

	-- The target focus's veil in FOCUS_LAYER_NAME, and the stage's dim in Lighting.
	TARGET_VEIL_NAME = "TargetVeil",
	STAGE_DIM_NAME = "BattleStageDim",
	-- The ZIndex on FOCUS_LAYER_NAME of a sprite's screen copy (SpriteCutout): the target's and the lifted unit's
	-- stand together over the veil (1).
	CUTOUT_Z_INDEX = 2,

	-- A foe's marks under UI_SCREEN_NAME: FOE_PLATE_NAME_PREFIX and the unit's key, with its marks inside.
	FOE_PLATE_NAME_PREFIX = "Plate_",
	FOE_MARKS_NAME = "Marks",

	-- A unit's head stands this many studs over its anchor (BattleActors.anchor): a sprite's screen box runs from its
	-- feet to there, and a judgement's word stands on it.
	HEAD_STUDS = 2.4,
}

return Constants
