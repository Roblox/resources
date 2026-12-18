local ClientConstants = require(script.Parent.Parent.Constants)
local UiKitConstants = require(script.Parent.Parent.UiKit.Constants)
local Types = require(script.Parent.Types)

-- The judgements that have a word (the `kind` of Judgements.show and Judgements.size).
local KINDS = {
	PERFECT = "perfect",
	FLAWLESS = "flawless",
	BREAK = "break",
	PARRY = "parry",
	COUNTER = "counter",
	EVADE = "evade",
	WEAK = "weak",
	GOOD = "good",
}

local GOLD_TOP = Color3.fromRGB(255, 252, 228)
local GOLD_BOTTOM = Color3.fromRGB(255, 170, 40)
local GOLD_STROKE = Color3.fromRGB(58, 22, 4)
local STYLES: { [string]: Types.Style } = {
	[KINDS.PERFECT] = {
		word = "PERFECT",
		top = GOLD_TOP,
		bottom = GOLD_BOTTOM,
		stroke = GOLD_STROKE,
		hold = 0.9,
		tilt = -4,
		slam = true,
		centre = false,
		glow = Color3.fromRGB(255, 200, 90),
	},
	[KINDS.FLAWLESS] = {
		word = "FLAWLESS",
		top = Color3.fromRGB(255, 255, 240),
		bottom = Color3.fromRGB(255, 196, 60),
		stroke = GOLD_STROKE,
		hold = 0.9,
		tilt = 0,
		slam = true,
		centre = false,
		glow = Color3.fromRGB(255, 226, 140),
	},
	-- BREAK: a dark steel-blue fill in a white halo about 5 thick, in small capitals (its B's cap 91 and the rest's 68
	-- at 1080 rows: TEXT_BREAK's cap is 66), across the broken foe. A periwinkle fill in a dark stroke at the screen's
	-- centre is this turned inside out, and points at none of three foes.
	[KINDS.BREAK] = {
		word = "BREAK",
		top = Color3.fromRGB(104, 138, 186),
		bottom = Color3.fromRGB(22, 36, 72),
		stroke = Color3.fromRGB(8, 14, 34),
		hold = 0.7,
		tilt = 0,
		slam = false,
		centre = false,
		glow = Color3.fromRGB(226, 238, 255),
		smallCaps = true,
		halo = Color3.new(1, 1, 1),
	},
	[KINDS.PARRY] = {
		word = "PARRY",
		top = Color3.fromRGB(255, 255, 255),
		bottom = Color3.fromRGB(140, 214, 255),
		stroke = Color3.fromRGB(8, 22, 52),
		hold = 0.6,
		tilt = -4,
		slam = false,
		centre = false,
		glow = Color3.fromRGB(150, 210, 255),
	},
	[KINDS.COUNTER] = {
		word = "COUNTER",
		top = Color3.fromRGB(255, 250, 230),
		bottom = Color3.fromRGB(255, 140, 60),
		stroke = Color3.fromRGB(48, 14, 4),
		hold = 0.6,
		tilt = 3,
		slam = false,
		centre = false,
		glow = nil,
	},
	[KINDS.EVADE] = {
		word = "EVADE",
		top = Color3.fromRGB(240, 250, 255),
		bottom = Color3.fromRGB(150, 200, 240),
		stroke = Color3.fromRGB(10, 24, 46),
		hold = 0.45,
		tilt = 0,
		slam = false,
		centre = false,
		glow = nil,
	},
	[KINDS.WEAK] = {
		word = "WEAK",
		top = Color3.fromRGB(255, 214, 220),
		bottom = Color3.fromRGB(226, 48, 80),
		stroke = Color3.fromRGB(44, 6, 14),
		hold = 0.45,
		tilt = 0,
		slam = false,
		centre = false,
		glow = nil,
	},
	[KINDS.GOOD] = {
		word = "GOOD",
		top = Color3.fromRGB(255, 255, 255),
		bottom = Color3.fromRGB(200, 204, 210),
		stroke = Color3.fromRGB(22, 20, 18),
		hold = 0.35,
		tilt = 0,
		slam = false,
		centre = false,
		glow = nil,
	},
}

local Constants = {
	KINDS = KINDS,
	STYLES = STYLES,

	-- The DisplayOrder of the words' own layer, over the world and the UI.
	DISPLAY_ORDER = 30,

	-- The heights in units of the words that have their own; the others stand at UiKit's text sizes (FLAWLESS and
	-- BREAK at TEXT_BREAK; EVADE, WEAK and GOOD at TEXT_CALLOUT). A chain grows PERFECT to PERFECT_MOST_SIZE at most
	-- (PERFECT x4 stays under it).
	PERFECT_SIZE = 90,
	PERFECT_MOST_SIZE = 100,
	-- 0.08 of 1080 rows.
	PARRY_SIZE = 86,
	-- 0.075 of 1080 rows.
	COUNTER_SIZE = 81,
	-- A chain's count after its word, as "PERFECT x3".
	CHAIN_FORMAT = " x%d",

	-- The safe area: words stay SAFE_SHARE of the screen inside its top and bottom edges, and SIDE_ROOM units inside
	-- its left and right (clear of the turn column and the party panel).
	SAFE_SHARE = 0.08,
	SIDE_ROOM = 240,
	-- A word stamps in from this many times its size (a Perfect's and a FLAWLESS's from further).
	STAMP_SCALE = 1.5,
	SLAM_SCALE = 1.8,
	-- A word's width as a share of its height a letter (Merriweather's Heavy Italic capitals, with room).
	LETTER_WIDTH = 0.72,
	-- Small capitals' height over the capital's (BREAK's: 68 over 91), and a halo's thickness in units outside
	-- the word's own dark stroke (its STROKE_THICKNESS, thinner than strokeBig, so the halo carries the edge).
	SMALL_CAPS_SHARE = 0.75,
	HALO_THICKNESS = 5,
	STROKE_THICKNESS = 2,
	-- A word's baseline stands HEAD_STUDS over the point it is given (a unit's anchor: its head), and Merriweather's
	-- baseline lies BASELINE_SHARE of the word's height under its box's middle.
	HEAD_STUDS = ClientConstants.HEAD_STUDS,
	BASELINE_SHARE = 0.28,
	-- The soft glow behind a word that has one (UiKit.image).
	GLOW_IMAGE = UiKitConstants.IMAGES.GLOW_SOFT,

	-- A word let go when the turn passes (Judgements.release) stays up at least MIN_UP_SECONDS from its stamp, then
	-- fades over RELEASE_FADE_SECONDS.
	MIN_UP_SECONDS = 0.45,
	RELEASE_FADE_SECONDS = 0.15,
	-- The fade's lift: half the word's height over this long.
	OUT_SECONDS = 0.26,
}

return Constants
