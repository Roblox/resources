-- The dialogue box's words, its keys, its timings and its sizes in UiKit's units.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)

local Constants = {
	DISPLAY_ORDER = 25,

	-- The box closes when the player's character is farther than this from the part that speaks.
	REACH_STUDS = 12,

	-- E, Enter or the gamepad's A turns the page; Q or the gamepad's B closes the box.
	TURN_KEY = Enum.KeyCode.E,
	TURN_KEY_ALTERNATE = Enum.KeyCode.Return,
	TURN_GAMEPAD_BUTTON = Enum.KeyCode.ButtonA,
	CLOSE_KEY = Enum.KeyCode.Q,
	CLOSE_GAMEPAD_BUTTON = Enum.KeyCode.ButtonB,

	-- The buttons' words: Yes and No answer a question; on a touch screen, Next turns the page, Continue ends a
	-- dialogue that opens a panel and Close ends any other.
	CLOSE_TEXT = "Close",
	YES_TEXT = "Yes",
	NO_TEXT = "No",
	NEXT_TEXT = "Next",
	CONTINUE_TEXT = "Continue",
	-- The page counter: the page shown, then how many the dialogue has.
	PAGE_COUNTER_FORMAT = "%d / %d",

	-- The emblem (UiKit.setEmblem) of a part whose Kind has none of its own, and of a player with no portrait.
	FALLBACK_EMBLEM = "speech",

	-- Matches the name of a class's battle sheets, a Sprites.json character of their own: the class's sprite and the
	-- battle character's suffix.
	BATTLE_CHARACTER_PATTERN = SharedConstants.BATTLE_CHARACTER_SUFFIX .. "$",

	-- The box, in UiKit's units: BOX_SCREEN_SHARE of the screen's width (UiKit.SIZE gives its most), its foot
	-- BOX_BOTTOM over the screen's (room for the buttons that stand on its bottom edge); its inner margin, the
	-- reading's top under the name tab and the foot's row under the reading (the counter and the mark); the buttons'
	-- width. Every size is set in units, none by AutomaticSize: an automatic size under the frame's UIScale may count
	-- the scale twice, which would cut a long page short of its last line.
	BOX_SCREEN_SHARE = 0.9,
	BOX_BOTTOM = 44,
	BOX_MARGIN = 28,
	READING_TOP = 32,
	FOOT_HEIGHT = 38,
	BUTTON_WIDTH = 132,

	-- The page's lines stand LINE_HEIGHT apart (of the face's own line, which is its TextSize); a little room at the
	-- page's right. The window shows as many lines as the page has, LEAST_LINES to MOST_LINES; a longer page moves up
	-- through it.
	LINE_HEIGHT = 1.2,
	PAGE_RIGHT_ROOM = 10,
	LEAST_LINES = 2,
	MOST_LINES = 3,

	-- A page wraps at the narrowest width that keeps its line count (no word alone on its last line), but at
	-- WRAP_LEAST_SHARE of the window at least; unless its last line at that width would be shorter than
	-- SHORT_LAST_SHARE of its first, when it wraps at the narrowest width that keeps its line count down to
	-- WRAP_FLOOR_SHARE of the window (otherwise "... and these shelves are my / life's work." leaves about 150 pixels
	-- of the window empty).
	WRAP_LEAST_SHARE = 0.9,
	SHORT_LAST_SHARE = 0.35,
	WRAP_FLOOR_SHARE = 0.7,

	-- The name plate: how much taller it is than its name's TextSize, how far past its frame's side a plate wider than
	-- the frame starts, and the room each pointed end takes. A plate that fits over its frame stands centred on it.
	NAME_PLATE_PADDING = 16,
	NAME_PLATE_OVERHANG = 8,
	NAME_PLATE_END_ROOM = 30,

	-- The room between a portrait's frame and the reading. The veil over the side that listens, how long it takes to
	-- move, and how long the player's portrait takes to come in from SLIDE_DISTANCE to the right.
	PORTRAIT_GAP = 24,
	VEIL_TRANSPARENCY = 0.5,
	VEIL_SECONDS = 0.15,
	SLIDE_DISTANCE = 24,
	SLIDE_SECONDS = 0.18,

	-- The faces are drawn before the box opens, which waits FACE_WAIT_SECONDS at most for their images; one that comes
	-- later stays unseen until it is in hand and fades in over FACE_FADE_SECONDS (FACE_GIVE_UP_SECONDS at most), so no
	-- portrait opens empty or pops in. The faces of a prompt's speaker are asked for as its prompt shows.
	FACE_WAIT_SECONDS = 0.3,
	FACE_FADE_SECONDS = 0.12,
	FACE_GIVE_UP_SECONDS = 10,

	-- The advance mark: its side, and how far and how fast it bobs (two steps a period).
	MARK_SIZE = 16,
	BOB_DISTANCE = 4,
	BOB_PERIOD_SECONDS = 0.7,

	-- The field's prompts come back this long after the box closes, so the key that closed it does not talk again.
	PROMPTS_BACK_SECONDS = 0.2,
}

return Constants
