-- How the effect books draw and light: FxArt.json's codes, the layers' depths and the effect lights' limits.
local Constants = {
	-- How a book plays (FxArt `mode`), and how its frames are sampled (FxArt `look`).
	BOOK_MODES = {
		LOOP = "loop",
		ONESHOT = "oneshot",
	},
	BOOK_LOOKS = {
		PIXEL = "pixel",
		SOFT = "soft",
	},

	-- Billboards draw in the order of the points where they draw, so the glow draws this many studs farther
	-- from the camera than its book. Under the perspective camera, this moves the soft glow to the side by
	-- less than one art pixel.
	GLOW_BEHIND_STUDS = 0.05,
	-- A `front` book draws this far toward the camera. It keeps the depth test: an AlwaysOnTop billboard draws nothing
	-- in the battle view.
	FRONT_STUDS = 2.5,
	-- An `alongSight` book is left as it is when its adornee is less than this far past it from the camera.
	SIGHT_NEAR_STUDS = 1,
	-- The effect lights: at most this many shine at once.
	MAX_LIGHTS = 2,
	-- A new light this near (studs) one that shines takes its place, so two never stack on one target.
	LIGHT_NEAR_STUDS = 3,
	-- Seconds a light fades over when its one-shot book ends before the light has fallen dark, or a newer light
	-- takes its place (it fades under the newer one, so the handover never dips).
	LIGHT_RELEASE_SECONDS = 0.08,
	-- The books every battle's first beats show, fetched before any other (name patterns).
	FIRST_BOOK_PATTERNS = {
		"^parry_",
		"^perfect_",
		"^hit_",
		"^dodge_dust",
		"^counter_",
		"^break_",
		"^shield_chip",
		"^ko_poof",
		"^judge_edge",
		"^impact_star",
		"^focus_lines",
		"^battle_intro",
		"^turn_ring",
		"^speed_lines",
	},
	-- A pixel one-shot book's layers draw at this share of the book's brightness (FxLibrary's header).
	PIXEL_ONCE_SHARE = 0.85,

	-- The books of FxArt.json that the code plays by name; every other book comes from a skill's cues or from a part
	-- of the place. A module that plays one keeps its own table of which book it plays for what.
	BOOK_NAMES = {
		BATTLE_INTRO = "battle_intro",
		JUDGE_EDGE = "judge_edge",
		IMPACT_STAR = "impact_star",
		FOCUS_LINES = "focus_lines",
		TURN_RING = "turn_ring",
		SPEED_LINES = "speed_lines",
		VICTORY_STARS = "victory_stars",
		LEVEL_UP = "level_up",
		GOBLIN_ALERT = "goblin_alert",
		GOBLIN_DUST = "goblin_dust",
		HIT_SPARK = "hit_spark",
		HIT_HEAVY = "hit_heavy",
		HIT_FOE = "hit_foe",
		COUNTER_BIG = "counter_big",
		PERFECT_BURST = "perfect_burst",
		PERFECT_RING_FLOOR = "perfect_ring_floor",
		SHIELD_CHIP = "shield_chip",
		BREAK_BURST = "break_burst",
		BREAK_SHATTER = "break_shatter",
		KO_POOF = "ko_poof",
		PARRY_BURST = "parry_burst",
		PARRY_FLASH = "parry_flash",
		PARRY_RING_FLOOR = "parry_ring_floor",
		DODGE_DUST = "dodge_dust",
		DODGE_DUST_FEET = "dodge_dust_feet",
		HEAL = "heal",
		BUFF_UP = "buff_up",
	},
}

return Constants
