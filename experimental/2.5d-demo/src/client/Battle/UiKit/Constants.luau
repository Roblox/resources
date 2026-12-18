-- The battle UI's look as values: its colours, faces, size tokens and layers, and the names of its art and of the
-- pieces its builders make. UiKit hands the colours, faces, tokens and layers on under the same names (UiKit.GOLD,
-- UiKit.SIZE), and another module's Constants may read them here.

local FONT_FAMILY = "rbxasset://fonts/families/Merriweather.json"

local GEM_COLOURS: { [string]: Color3 } = {
	herb = Color3.fromRGB(110, 200, 96),
	iron_ore = Color3.fromRGB(150, 156, 170),
}

local Constants = {
	GOLD = Color3.fromRGB(226, 194, 120),
	TEXT = Color3.fromRGB(246, 238, 220),
	DIM = Color3.fromRGB(170, 162, 148),
	PANEL = Color3.fromRGB(16, 18, 30),
	INK = Color3.fromRGB(20, 14, 10),
	CREAM = Color3.fromRGB(246, 234, 206),
	PARTY = Color3.fromRGB(96, 196, 230),
	FOE = Color3.fromRGB(226, 82, 70),
	-- The UI art's image pixels an art pixel (tools/ui/paint_ui.py SCALE).
	PAINT = 3,

	-- The size tokens at 1080 rows. Text tokens are TextSizes: Merriweather draws a capital at about 0.60 of its
	-- TextSize (measured in Play), so TEXT_LABEL's cap is 14 and TEXT_NUMBER's 22. No TextSize is smaller than
	-- TEXT_LABEL, and no body text smaller than TEXT_BODY.
	SIZE = table.freeze({
		-- HP and level labels, NOW, NEXT ROUND, buffs, counters, key hints, costs, a foe's state.
		TEXT_LABEL = 23,
		-- Descriptions, the dialogue's body, panel lines, the quest goal, the results' lines.
		TEXT_BODY = 27,
		-- Party and foe names, the acting unit's name, class names, forge pieces.
		TEXT_NAME = 29,
		-- Command rows, list entries, buttons, settings rows.
		TEXT_MENU = 30,
		-- The maximum after an HP slash, the "?" in a weakness box.
		TEXT_NUMBER_SMALL = 30,
		-- The current HP, a shield's count, the results' values.
		TEXT_NUMBER = 37,
		-- The skill banner, panel titles, the dialogue's speaker.
		TEXT_TITLE = 35,
		-- WEAK, GOOD and EVADE.
		TEXT_CALLOUT = 59,
		-- Damage and heal numbers (a weak hit's x1.1, a Perfect's crit x1.25, the hero's hurt x1.05).
		TEXT_DAMAGE = 90,
		-- BREAK; anything above 100 goes through a UIScale (Roblox draws TextSize up to 100).
		TEXT_BREAK = 110,
		-- VICTORY, DEFEAT, ESCAPED.
		TEXT_HEADLINE = 70,
		-- Portraits: a party row's (head and shoulders), the turn column's NOW card (the whole figure) and its cards
		-- for the turns to come (head and shoulders, and the results' level tiles), and the class picker's.
		PORTRAIT_PARTY = 88,
		PORTRAIT_TURN_NOW = 120,
		PORTRAIT_TURN = 72,
		PORTRAIT_CARD = 120,
		-- The dialogue's speaker and the player: the art's window inside its gilded frame, which stands PAD round it
		-- (UiKit.framedPortrait). A drawn bust is 60 art pixels across at 3 screen pixels each at scale 1 (or 46 at
		-- 4), a field sprite's cut 20 at 9.
		PORTRAIT_DIALOGUE = 184,
		ROW_PARTY = 112,
		-- Between party rows and between turn cards.
		GAP_ROW = 10,
		PANEL_PARTY_W = 360,
		-- How far a party row's left side fades out (a row has no left edge).
		FADE_PARTY = 48,
		BAR_HP = 10,
		BAR_FOE = 6,
		ROW_COMMAND = 40,
		MENU_W = 360,
		-- A command, skill or weakness icon: a 14-art-pixel glyph at a whole step (28 at scale 1; UiKit.piece).
		ICON_MENU = 28,
		-- A foe's shield, its visible height (its width follows the art: 44).
		ICON_SHIELD = 60,
		-- A weakness box, at a pitch of BOX_WEAK + 4.
		BOX_WEAK = 30,
		BANNER_H = 60,
		BUTTON_H = 44,
		-- Inside a panel's frame.
		PAD = 14,
		-- From the screen's sides to any panel.
		MARGIN = 32,
		-- From the top to the first panel, clear of Roblox's top bar and the settings gear.
		TOP = 72,
		-- The dark outline of text up to TEXT_TITLE drawn over the world (UiKit.outline); above it, UiKit.strokeBig.
		STROKE_TEXT = 2,
		-- Screen pixels an art pixel of the UI's pixel pieces at scale 1 (UiKit.artPixels rounds it at other scales).
		ART_PIXEL = 2,
		-- The skill banner's width (its height is BANNER_H).
		BANNER_W = 540,
		-- The field panels (the class picker, the forge) at their widest.
		PANEL_FIELD_W = 720,
		-- The dialogue box at its widest, and its height at three lines of TEXT_MENU (a line is its TextSize, and the
		-- lines after the first 1.2 of it: 102) under the speaker's tab, which stands on the frame's top edge, and the
		-- page counter's row; a page of two lines or one takes the box a line shorter (Interactions).
		BOX_DIALOGUE_W = 1040,
		BOX_DIALOGUE_H = 180,
		-- A key cap (field prompts, key hints, the results' footer, the Bag button) and a field prompt's plate.
		PROMPT_H = 56,
		PROMPT_KEY = 36,
		-- The quest tracker's goal wraps at this width.
		TRACKER_W = 420,
	}),

	-- The timing bar (TimingBar), in units: the track a line sweeps, the panel around it (its corner's radius) and
	-- its foot's height over the screen's foot, the track's rule and its end ticks, the zones' height, a line before
	-- and after a press, and how far short of the zone a feint's line waits and how far it shivers there.
	TIMING = table.freeze({
		TRACK = 560,
		PANEL_W = 600,
		PANEL_H = 74,
		CORNER = 3,
		BOTTOM = 124,
		RULE = 2,
		TICK = 22,
		ZONE = 34,
		LINE_W = 4,
		LINE_H = 50,
		PRESSED_W = 6,
		PRESSED_H = 58,
		HOLD_GAP = 10,
		SHIVER = 6,
	}),

	-- The scale (UiKit.scale) is the viewport's rows over 1080, held between these so text stays readable on a phone.
	SCALE_MIN = 0.75,
	SCALE_MAX = 1.6,

	-- By use, never Regular or Light: body text, menus, descriptions and buttons; names,
	-- numbers, labels and any outlined text; damage numbers and every callout. Roblox's Heavy is weight 900 (ExtraBold
	-- is 800), the face that Merriweather.json names Black, so STRONG and SHOUT draw a face the family ships and never
	-- fall back to Bold.
	BODY = Font.new(FONT_FAMILY, Enum.FontWeight.Bold),
	STRONG = Font.new(FONT_FAMILY, Enum.FontWeight.Heavy),
	SHOUT = Font.new(FONT_FAMILY, Enum.FontWeight.Heavy, Enum.FontStyle.Italic),
	-- The words and digits whose glyphs UiKit.preload asks for in each face.
	FONT_PRELOAD_TEXT = "PERFECT BREAK 0123456789",
	-- Roblox draws TextSize up to this; a UIScale on a larger word or number carries the rest.
	MAX_TEXT_SIZE = 100,

	-- The layers of the battle's ScreenGui, as ZIndex of the children of its scaled frame: the plates under the target
	-- focus's dim, the dim, what the focus lifts over it (the chosen foe's copy, its plate, the cursor), and the panels
	-- and words, which the dim never covers.
	Z = { world = 1, dim = 2, lifted = 3, ui = 5 },

	-- A scaled frame under this many units tall is a short screen (UiKit.compact): a phone on its side is about 430
	-- to 520 at the smallest scale; a tablet or a full window is 1000 or more.
	COMPACT_ROWS = 640,
	-- Where the right column starts under the frame's top on a short screen, in units (UiKit.top).
	COMPACT_TOP = 20,

	-- A row of key hints (UiKit.keyRow), in units: a verb stands KEY_GAP after its own cap's right edge and ENTRY_GAP
	-- before the next key, and the strip runs KEY_ROW_ENDS past its first and last parts.
	KEY_GAP = 10,
	ENTRY_GAP = 44,
	KEY_ROW_ENDS = 48,

	-- A head-and-shoulders portrait shows at most this many art pixels across (22 to 29 in a party
	-- row and a turn card).
	HEAD_ART = 32,
	-- The whole figure's share of its card's height (the NOW card), at least: a figure draws at the fewest whole
	-- screen pixels an art pixel that make it this tall, and a taller one is cut at the knees.
	FIGURE_FILL = 0.8,
	-- The figure's feet stand this many art pixels over its frame's foot (the sheets' foot, 61 of 64), and the window
	-- keeps at least FIGURE_HEAD art pixels over its head.
	FEET_ART = 3,
	FIGURE_HEAD = 1,
	-- The dialogue's portraits. A bust cut from a field sprite shows at most
	-- BUST_ART art pixels across: head and chest, 20 art pixels at 9 screen pixels each in PORTRAIT_DIALOGUE at scale
	-- 1 (the crop's side, tools/portrait_crops.py BUST). An emblem takes the most whole screen pixels an art pixel
	-- that keep it within EMBLEM_FILL of the box.
	BUST_ART = 21,
	EMBLEM_FILL = 0.78,

	-- The pieces of UiArt.json that the code draws by name.
	IMAGES = {
		FRAME_PANEL = "frame_panel",
		PLATE_BANNER = "plate_banner",
		CURSOR_HAND = "cursor_hand",
		CURSOR_HAND_DOWN = "cursor_hand_down",
		BRACKET = "bracket",
		ARROW_GOLD = "arrow_gold",
		GLOW_SOFT = "glow_soft",
		BADGE_FOE = "badge_foe",
		MARK_ALLY = "mark_ally",
		MARK_FOE = "mark_foe",
		ICON_SHIELD = "icon_shield",
		ICON_SKILL = "icon_skill",
		ICON_SWORD = "icon_sword",
		ICON_BOW = "icon_bow",
		ICON_STAFF = "icon_staff",
		ICON_POTION = "icon_potion",
		ICON_DEFEND = "icon_defend",
		ICON_FLEE = "icon_flee",
	},
	-- A command, skill or weakness icon's art pixels across and down (SIZE.ICON_MENU draws it at a whole step).
	ICON_ART = 14,
	-- The glove that points down (IMAGES.CURSOR_HAND_DOWN, painted pointing down: a GUI image turned a quarter is
	-- resampled soft): its art pixels across and down, and its fingertip's from its left.
	GLOVE_DOWN_ART_WIDTH = 13,
	GLOVE_DOWN_ART_HEIGHT = 20,
	GLOVE_DOWN_TIP_X = 9,

	-- Portraits.json names a drawn bust's image and an emblem's by these and the character's or the emblem's name.
	BUST_IMAGE_PREFIX = "bust_",
	EMBLEM_IMAGE_PREFIX = "emblem_",

	-- The items that UiKit.itemIcon has a mark for (EXP's star, gold's coin, the goblin crest's badge), and the gems'
	-- colours by their item; any other item shows a key item's page.
	ITEM_ICONS = {
		EXP = "exp",
		GOLD = "gold",
		GOBLIN_CREST = "goblin_crest",
	},
	GEM_COLOURS = GEM_COLOURS,

	-- A button's plate (UiKit.button) and, inside it, its words.
	BUTTON_PLATE_NAME = "Plate",
	BUTTON_LABEL_NAME = "Label",
}

return Constants
