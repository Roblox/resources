local FxLibraryConstants = require(script.Parent.Parent.Parent.FxLibrary.Constants)

local BOOK_NAMES = FxLibraryConstants.BOOK_NAMES

local Constants = {
	-- The folder in Workspace that holds the actors' parts while a battle stands.
	FOLDER_NAME = "BattleActors",

	-- The effect books that BattleActors plays itself: the gold ring under the unit whose turn it is, and the lines
	-- behind a dash.
	TURN_RING_BOOK = BOOK_NAMES.TURN_RING,
	SPEED_LINES_BOOK = BOOK_NAMES.SPEED_LINES,

	-- A unit's anchor part stands this high over its feet, about its middle.
	MIDDLE_HEIGHT_STUDS = 1.8,

	-- The blob under a unit: the size of its part, how far over the unit's slot it lies, and its transparency while
	-- the unit stands.
	SHADOW_SIZE = Vector3.new(2.6, 0.05, 1.3),
	SHADOW_LIFT_STUDS = 0.04,
	SHADOW_TRANSPARENCY = 0.5,

	-- The idle breath: the feet rise and fall BREATH_STUDS, BREATH_HERTZ times a second.
	BREATH_STUDS = 0.06,
	BREATH_HERTZ = 0.7,

	-- A foe's fade on KO: it starts KO_FADE_DELAY_SECONDS after the KO and takes KO_FADE_SECONDS.
	KO_FADE_DELAY_SECONDS = 0.25,
	KO_FADE_SECONDS = 0.6,

	-- A hit's flash: the sprite lifts toward cream (no light, FLASH_BRIGHTNESS, tinted FLASH_TINT), then takes a hurt
	-- red (HURT_TINT, multiplied into its own colours at its usual brightness), then its own colours. At Brightness
	-- 60 and pure white the whole figure clips, the bloom and the warm grade make it a flat yellow silhouette, and the
	-- black phase after it leaves a black hole inside the hit's burst (a "dark star"). At 2, an estimate (not yet
	-- measured in Play), the sprite lands near 0.92 white at most, under the bloom's threshold, and its own shading
	-- still shows through.
	FLASH_BRIGHTNESS = 2,
	FLASH_TINT = Color3.fromRGB(255, 240, 214),
	HURT_TINT = Color3.fromRGB(240, 128, 112),
	-- The flash's two phases, in seconds: about two frames each at 60 a second, a little longer for a heavy hit.
	FLASH_SHORT_SECONDS = 0.035,
	FLASH_HEAVY_SECONDS = 0.05,
	-- Emissive fill preserves the hit/lift cues while the normal map still takes the stage's physical lights.
	QUAD_FLASH_FILL = 0.45,

	-- A hit's recoil: RECOIL_STUDS away from the attacker (RECOIL_HEAVY_STUDS for a heavy hit) over
	-- RECOIL_OUT_SECONDS, and RECOIL_HOLD_SECONDS after the hit the unit comes back over RECOIL_BACK_SECONDS.
	RECOIL_STUDS = 0.6,
	RECOIL_HEAVY_STUDS = 1.1,
	RECOIL_OUT_SECONDS = 0.06,
	RECOIL_HOLD_SECONDS = 0.12,
	RECOIL_BACK_SECONDS = 0.18,

	-- Hitstop: the unit that was hit trembles this far side to side when the caller gives no size, at JITTER_RATE
	-- noise samples a second.
	FREEZE_JITTER_STUDS = 0.12,
	JITTER_RATE = 70,

	-- A sprite shows SPRITE_BRIGHTNESS of its own colours unlit and takes LIGHT_INFLUENCE of the light where it stands
	-- (the sun, the turn light, an effect's flash). At 1 and 0.6 under the fields mood's sun, the sprites drew about
	-- 1.8 times as bright as an unlit effect book (a fit of captured battle frames of the cleric and a goblin, matched
	-- to their sheets pixel for pixel, against fireball_big's palette): every colour over 0.55 luma in a sheet clipped
	-- (the cleric's robe, the goblins' faces, the swords), so 1.7 percent of the stage stood over 0.9 luma in every
	-- frame, its 99th percentile 0.97 against a target of 0.85 to 0.88. At 0.4 and 0.1 a sprite draws at about 0.6 of
	-- an unlit book: a sheet's whites (0.95 luma) land near 0.86, its middle tones near their paint, and the sun gives
	-- some 40 percent of it, so an effect's light still lifts it. At those values 2.6 percent of the sprite band still
	-- read over 0.9 luma in quiet frames (p99 0.986), nearly all the cleric's robe at (255, 255, 253) and the wizard's
	-- hair, brighter than any hit's core; at 0.3 the robe should land near 0.8 (by the same arithmetic; the target is
	-- 0.85 luma or less, not yet measured in Play).
	SPRITE_BRIGHTNESS = 0.3,
	LIGHT_INFLUENCE = 0.1,

	-- An effect light's colour on a sprite (BattleActors.lit): each light moves the sprite's colour toward its own by
	-- LIT_GAIN x its brightness x the falloff ((1 - distance / range) squared), all of them LIT_MOST at most, and
	-- lifts the sprite's brightness by LIT_LIFT x that share, so the colour reads as light and not as shade.
	LIT_GAIN = 0.28,
	LIT_MOST = 0.35,
	LIT_LIFT = 0.6,

	-- A dash's afterimages: one every GHOST_GAP_SECONDS, each fading out over GHOST_LIFE_SECONDS from
	-- GHOST_TRANSPARENCY, GHOST_BEHIND_STUDS behind the unit.
	GHOST_GAP_SECONDS = 0.03,
	GHOST_LIFE_SECONDS = 0.24,
	GHOST_TRANSPARENCY = 0.35,
	GHOST_BEHIND_STUDS = 0.4,
	-- An afterimage's brightness, unlit: its tint at 1.3 clipped a white robe; at 0.9 it stays under the sprites' cap.
	GHOST_BRIGHTNESS = 0.9,

	-- A dash's afterimages go on DASH_TRAIL_EXTRA_SECONDS past its step, and its speed lines, SPEED_LINES_BACK_STUDS
	-- behind the runner, SPEED_LINES_EXTRA_SECONDS past it.
	DASH_TRAIL_EXTRA_SECONDS = 0.04,
	SPEED_LINES_EXTRA_SECONDS = 0.12,
	SPEED_LINES_BACK_STUDS = 0.3,

	-- A unit outside the moment eases to its dim brightness (and back) at DIM_RATE a second: about 0.3 s.
	DIM_RATE = 10,

	-- The lift under the stage dim: the brightness given back is what the grade takes from a sprite's middle tone
	-- (LIFT_TONE of white on the screen), at most LIFT_MOST times the sprite's own.
	LIFT_TONE = 0.35,
	LIFT_MOST = 2.5,

	-- The light under whoever acts, the unit whose turn it is: a warm pool on the ground that follows the unit's feet
	-- and fades in and out between turns. The pool is a soft lift, not a glare: at 1.6 over the bright stage it read
	-- as a white sun spot, and at 0.7 it was still the battle's brightest blurred spot.
	SPOT_BRIGHTNESS = 0.4,
	SPOT_RATE = 8,
	SPOT_RANGE_STUDS = 9,
	SPOT_COLOUR = Color3.fromRGB(255, 214, 150),
	SPOT_HEIGHT_STUDS = 1.4,

	-- The turn's ring draws this far behind the unit, so its legs cover the ring's far half.
	RING_BACK_STUDS = 0.4,
}

return Constants
