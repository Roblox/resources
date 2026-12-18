local FxLibraryConstants = require(script.Parent.Parent.Parent.FxLibrary.Constants)

local BOOK_NAMES = FxLibraryConstants.BOOK_NAMES

-- The element of a party member's blows, as the suffix of its element's hit books (hit_spark_arrow, hit_heavy_holy): by
-- the skill when it names one, else by the unit; "" is steel.
local ELEMENT_BY_UNIT: { [string]: string } = { fighter = "", archer = "_arrow", mage = "_arcane", cleric = "_holy" }
local ELEMENT_BY_SKILL: { [string]: string } = { ember_slash = "_fire", knives = "", frost_lance = "", thunder = "" }

local Constants = {
	-- Hitstop in seconds: about 20 ms on a normal hit (Nijman's "sleep"), longer for bigger moments (Sakurai).
	HITSTOP_SECONDS = {
		HIT = 0.03,
		WEAK = 0.045,
		PERFECT = 0.11,
		CHAIN_STEP = 0.03,
		PARRY = 0.09,
		COUNTER = 0.12,
		BROKEN = 0.16,
	},
	-- Camera trauma (BattleCamera: the shake is trauma squared).
	TRAUMA = {
		HIT = 0.22,
		HEAVY = 0.32,
		WEAK = 0.32,
		PERFECT = 0.5,
		CHAIN_STEP = 0.12,
		PARRY = 0.42,
		HURT = 0.4,
		BROKEN = 0.95,
	},

	-- The effect books (FxArt.json) that the code plays itself; every other book comes from a skill's cues.
	-- GENERIC_FOE, GENERIC_WEAK and GENERIC_HERO are the generic impact books, for a hit whose skill puts none of its
	-- own on the target, and COUNTER the counter's. DODGE_FEET is a dodge's dust, its own book at the dodger's feet on
	-- the dodge's clock (books.js), when the sheet has it.
	BOOKS = {
		GENERIC_FOE = BOOK_NAMES.HIT_SPARK,
		GENERIC_WEAK = BOOK_NAMES.HIT_HEAVY,
		GENERIC_HERO = BOOK_NAMES.HIT_FOE,
		COUNTER = BOOK_NAMES.COUNTER_BIG,
		PERFECT_BURST = BOOK_NAMES.PERFECT_BURST,
		PERFECT_RING = BOOK_NAMES.PERFECT_RING_FLOOR,
		SHIELD_CHIP = BOOK_NAMES.SHIELD_CHIP,
		BREAK_BURST = BOOK_NAMES.BREAK_BURST,
		BREAK_SHATTER = BOOK_NAMES.BREAK_SHATTER,
		KO = BOOK_NAMES.KO_POOF,
		PARRY_BURST = BOOK_NAMES.PARRY_BURST,
		PARRY_FLASH = BOOK_NAMES.PARRY_FLASH,
		PARRY_RING = BOOK_NAMES.PARRY_RING_FLOOR,
		DODGE = BOOK_NAMES.DODGE_DUST,
		DODGE_FEET = BOOK_NAMES.DODGE_DUST_FEET,
		HEAL = BOOK_NAMES.HEAL,
		BUFF = BOOK_NAMES.BUFF_UP,
	},
	-- A Weak hit's GENERIC_WEAK plays at this scale over the skill's own book.
	WEAK_SCALE = 0.85,

	ELEMENT_BY_UNIT = ELEMENT_BY_UNIT,
	ELEMENT_BY_SKILL = ELEMENT_BY_SKILL,

	-- The counterer's own counter book follows BOOKS.COUNTER by this many seconds (both at once read as one blob).
	COUNTER_ACCENT_SECONDS = 0.12,
	-- A counter lands no sooner than this after its parry showed (and its hitstop let go): once parry_burst's ring
	-- has peaked, and the parry's books stop as it lands, so the cyan dome and the counter's gold disc never share a
	-- frame.
	COUNTER_AFTER_PARRY_SECONDS = 0.25,
	-- A skill's cue on its target counts as the hit's impact (BattleFeedback.claim) when it starts at most this many
	-- seconds before its hit; it plays from that many seconds in.
	CLAIM_LEAD_SECONDS = 0.1,
	-- The Break's burst starts this far in, on its third frame where it bursts (books.js), so the Break's hitstop
	-- holds it open and not on its thin first core.
	BREAK_BURST_START_SECONDS = 0.08,
	-- The shield's chip and the Break's shards play over the foe's shield mark at MARK_SCALE: drawn over the HUD, the
	-- size a world book of that scale draws at the foe's depth (as a world book they would hide under the mark, a
	-- screen frame). Without a mark on screen, they play in the world MARK_LIFT_STUDS over the foe's feet.
	MARK_SCALE = 0.6,
	MARK_LIFT_STUDS = 0.6,

	-- A heal's number, and a revive's: the amount it gives back.
	RESTORE_FORMAT = "+%s",

	-- A parry's edge flash: the parry's cyan white, at full strength (at 0.4 no blue reached the screen's edge).
	PARRY_EDGE_COLOUR = Color3.fromRGB(170, 226, 255),
	PARRY_EDGE_STRENGTH = 1,
	-- The stage dim: a big hit's moment (DIM_HIT_SECONDS, eased in over DIM_HIT_RISE_SECONDS), a Weak hit's depth, and
	-- a spell's: from the action's start to DIM_AFTER_SECONDS past its last hit (or DIM_AFTER_SECONDS before its end,
	-- without hits), eased in over DIM_CAST_RISE_SECONDS; a party's weapon skill dims PHYSICAL_DEPTH deep.
	DIM_HIT_SECONDS = 0.35,
	DIM_HIT_RISE_SECONDS = 0.05,
	DIM_WEAK_DEPTH = 0.7,
	DIM_AFTER_SECONDS = 0.3,
	DIM_CAST_RISE_SECONDS = 0.25,
	PHYSICAL_DEPTH = 0.6,
}

return Constants
