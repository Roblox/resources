local ClientConstants = require(script.Parent.Parent.Constants)

-- A number's look. `scale` is its share of the numbers' text size (UiKit's TEXT_DAMAGE; a word's is of TEXT_CALLOUT);
-- a big look pops from further and holds longer.
type Look = { scale: number, big: boolean, top: Color3, bottom: Color3, stroke: Color3 }

-- The looks a number pops in (Callouts.pop's `style`).
local STYLES = {
	DAMAGE = "damage",
	WEAK = "weak",
	CRIT = "crit",
	HEAL = "heal",
	HERO = "hero",
	WORD = "word",
}

local DARK = Color3.fromRGB(24, 14, 8)
local LOOKS: { [string]: Look } = {
	-- Damage to a foe: a pink-white fill in a dark red outline.
	[STYLES.DAMAGE] = {
		scale = 1,
		big = false,
		top = Color3.fromRGB(255, 236, 240),
		bottom = Color3.fromRGB(255, 200, 210),
		stroke = Color3.fromRGB(90, 12, 24),
	},
	-- A weakness hit's number is red-pink.
	[STYLES.WEAK] = {
		scale = 1.1,
		big = true,
		top = Color3.fromRGB(255, 232, 236),
		bottom = Color3.fromRGB(255, 88, 118),
		stroke = DARK,
	},
	[STYLES.CRIT] = {
		scale = 1.25,
		big = true,
		top = Color3.fromRGB(255, 252, 230),
		bottom = Color3.fromRGB(255, 170, 40),
		stroke = DARK,
	},
	[STYLES.HEAL] = {
		scale = 1,
		big = false,
		top = Color3.fromRGB(226, 255, 226),
		bottom = Color3.fromRGB(110, 226, 120),
		stroke = Color3.fromRGB(6, 30, 10),
	},
	[STYLES.HERO] = {
		scale = 1.05,
		big = false,
		top = Color3.fromRGB(255, 226, 214),
		bottom = Color3.fromRGB(240, 84, 64),
		stroke = Color3.fromRGB(40, 4, 2),
	},
	[STYLES.WORD] = {
		scale = 1,
		big = false,
		top = Color3.new(1, 1, 1),
		bottom = Color3.fromRGB(220, 220, 220),
		stroke = DARK,
	},
}

local Constants = {
	STYLES = STYLES,
	LOOKS = LOOKS,

	-- A unit's cascade: a new number within CASCADE_SECONDS of the last on the same unit steps CASCADE_ACROSS of its
	-- size to the right and CASCADE_DOWN of it lower (screen units), up to CASCADE_STEPS steps before it starts again
	-- under the first, and every older number of that unit fades over SUPERSEDE_SECONDS, so only one stands at full
	-- (otherwise a multi-hit stacks "15" over "15", and "19" with a fading "5" reads "195"). With a word on the hit
	-- the number keeps its place over the word (the new word has taken the old one's place) and the older fades under
	-- its pop: a step across over a word would leave the old digits beside the new ("15" and a fading "5" read
	-- "155").
	CASCADE_SECONDS = 0.8,
	CASCADE_ACROSS = 0.35,
	CASCADE_DOWN = 0.55,
	CASCADE_STEPS = 3,
	SUPERSEDE_SECONDS = 0.12,
	-- A number with no word rises this many studs as it pops and then fades in place, a pop and settle; a number
	-- over a word does not rise at all (a rise of 1 to 1.3 studs leaves a 70 to 90 pixel gap over the word, and a crit
	-- hanging 160 pixels over its goblin once the word has gone).
	RISE_STUDS = 0.3,
	-- A number let go when the turn passes (Callouts.release) stays up at least this long from its pop.
	MIN_UP_SECONDS = 0.45,

	-- How far over the unit's head a number's middle stands over a word of height `clear` units (Judgements.size),
	-- whose baseline stands at the head (HEAD_STUDS over the anchor): its foot LIFT_GAP units over the word's capitals
	-- and their stroke, in screen pixels, as the word is placed (Judgements follows the same head point every frame),
	-- so the gap holds while the camera moves. Merriweather's Heavy Italic capitals stand WORD_CAP of the TextSize
	-- over the baseline (0.58 to 0.6 in captures); a number's foot stands its baseline's 0.28 of its size under its
	-- middle, or 0.42 when one of its figures is an old-style 3, 4, 5, 7 or 9, which drop 0.14 under the baseline; and
	-- its stroke. A number with no word stands BASE_STUDS over the anchor.
	BASE_STUDS = 2.1,
	HEAD_STUDS = ClientConstants.HEAD_STUDS,
	WORD_CAP = 0.6,
	LIFT_GAP = 8,
	-- How far toward the camera a number stands from its point, in studs.
	NEARER_STUDS = 3.5,
}

return Constants
