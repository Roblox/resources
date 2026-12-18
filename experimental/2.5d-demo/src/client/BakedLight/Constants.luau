-- How a baked fire lights the sprites near it and casts their shadows, and the names of the baked asset's tracks.
local Constants = {
	-- The fire's light: none beyond FIRE_FAR_STUDS, full within FIRE_NEAR_STUDS (eased, so it creeps in and warms
	-- quickly near the fire), a slow flicker of FLICKER_SHARE of it.
	FIRE_NEAR_STUDS = 3,
	FIRE_FAR_STUDS = 22,
	FLICKER_SHARE = 0.12,
	-- Seconds for the light to settle: TURN_SECONDS for the paintings' shares as the fire's side changes, EASE_SECONDS
	-- for its strength.
	TURN_SECONDS = 0.45,
	EASE_SECONDS = 0.2,
	-- The cast shadow: its length in studs is SHADOW_BASE_STUDS + SHADOW_GROWTH x the distance to the fire, at most
	-- SHADOW_MAX_STUDS; its darkness at full strength SHADOW_ALPHA, fading to nothing at its tip.
	SHADOW_BASE_STUDS = 2.5,
	SHADOW_GROWTH = 0.75,
	SHADOW_MAX_STUDS = 13,
	SHADOW_ALPHA = 0.85,
	-- The figure's height in art pixels (the reference's 37 to 43): the shadow's length is the figure's, not the
	-- frame's.
	FIGURE_PIXELS = 40,

	-- The baked assets must carry the four lights: this version of Sprites.json `baked` (tools/sprites/bake_light.py's
	-- LIGHTS).
	BAKED_VERSION = 2,
	-- A baked track is the cast's track and one of these suffixes: the clip's dark painting, and the lit paintings in
	-- drawing order, with the side of the character the fire stands on (radians round from the camera's side: 0 the
	-- fire between it and the camera, pi/2 on the screen's right).
	DARK_TRACK_SUFFIX = "_dark",
	LIT_PAINTINGS = {
		{ track = "_fire_front", angle = 0 },
		{ track = "_fire_right", angle = math.pi / 2 },
		{ track = "_fire_left", angle = -math.pi / 2 },
		{ track = "_fire_back", angle = math.pi },
	},
}

return Constants
