-- The screen effects' budget, timings, layers and colours.
local ClientConstants = require(script.Parent.Parent.Constants)
local FxLibraryConstants = require(script.Parent.Parent.Parent.FxLibrary.Constants)

local BOOK_NAMES = FxLibraryConstants.BOOK_NAMES

local Constants = {
	-- The most full-screen flashes in any one second (WCAG 2.3.1); an impact frame counts as two.
	FLASH_BUDGET = 3,
	-- The flashes of the second's budget that only the Break may take.
	BREAK_RESERVE = 1,
	-- The strongest flash outside the opening and the Break.
	FLASH_MOST = 0.6,

	-- An impact frame: white with black silhouettes for IMPACT_WHITE_SECONDS, then black with a white burst for
	-- IMPACT_BLACK_SECONDS (about two frames each at 60 frames a second).
	IMPACT_WHITE_SECONDS = 0.045,
	IMPACT_BLACK_SECONDS = 0.04,
	-- The burst's size, a share of the screen's height, and the middle share of the screen its centre keeps to.
	BURST_SHARE = 0.55,
	MIDDLE_SHARE = 0.6,
	-- The battle's HUD layers that step aside during an impact frame (BattleUI's and TimingBar's ScreenGuis).
	HUD_SCREEN_NAMES = { ClientConstants.UI_SCREEN_NAME, ClientConstants.TIMING_SCREEN_NAME },
	-- The impact frame's layer: over the flashes (50), the settings gear (40) and the big words (30).
	IMPACT_ORDER = 60,
	-- The layer of the books that belong to the HUD's own marks (a foe's shield cracking): over the battle UI (20),
	-- under the big words (30).
	HUD_BOOK_ORDER = 25,

	-- The fade out of the opening (fadeThrough): BattleUI brings the HUD in as it ends.
	FADE_OUT_SECONDS = 0.5,

	-- An edge flash: at most EDGE_MOST opaque, held EDGE_HOLD_SECONDS (two frames at 60 a second), then gone over
	-- EDGE_FALL_SECONDS with Quad Out. The judge_edge book itself peaks near 0.5 alpha at the screen's edge, so at 0.5
	-- the edge reaches about 0.25 and no blue shows (the parry's edge pixels stay at 0.18, 0.17, 0.06).
	EDGE_MOST = 1,
	EDGE_HOLD_SECONDS = 0.035,
	EDGE_FALL_SECONDS = 0.14,

	-- The stage dim at depth 1 (ColorCorrectionEffect), its tint, and how fast it lets go, from full to none.
	DIM_BRIGHTNESS = -0.16,
	DIM_CONTRAST = 0.08,
	DIM_SATURATION = -0.25,
	DIM_TINT = Color3.fromRGB(205, 214, 240),
	DIM_OUT_SECONDS = 0.35,
	-- The share of the light the dim's tint takes from the effect books that their brightness gives back
	-- (FxLibrary.grade): with DIM_TINT at depth 1 they draw 1.12 times as bright, under the Break's flood 1.3 times.
	DIM_KEEP = 0.5,

	-- The Break: its edge flash's ice white, and the stage's dim under it (BREAK_DEPTH deep in BREAK_TINT for
	-- BREAK_DIM_SECONDS, easing in over BREAK_RISE_SECONDS).
	BREAK_EDGE_COLOUR = Color3.fromRGB(220, 236, 255),
	BREAK_TINT = Color3.fromRGB(176, 202, 255),
	BREAK_DEPTH = 1.2,
	BREAK_DIM_SECONDS = 0.5,
	BREAK_RISE_SECONDS = 0.06,

	-- The effect books of FxArt.json that the screen plays by name.
	BOOKS = {
		BATTLE_INTRO = BOOK_NAMES.BATTLE_INTRO,
		JUDGE_EDGE = BOOK_NAMES.JUDGE_EDGE,
		IMPACT_STAR = BOOK_NAMES.IMPACT_STAR,
		FOCUS_LINES = BOOK_NAMES.FOCUS_LINES,
	},
	-- The `look` of an effect book whose pixels draw sharp (FxArt.json).
	PIXEL_LOOK = "pixel",
}

return Constants
