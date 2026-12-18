-- The rain field's reach round the camera's focus, its splashes and its particle images.
local Constants = {
	-- The streaks start STREAK_HEIGHT_STUDS over the focus, above the top of the field and battle cameras' views, and
	-- live until they are STREAK_BELOW_STUDS under it (the bank and the brook lie lower than the walk).
	STREAK_HEIGHT_STUDS = 19,
	STREAK_BELOW_STUDS = 7,

	-- The rain's box reaches BOX_NEAR_STUDS from the focus toward the camera and BOX_FAR_STUDS away from it, and
	-- BOX_MARGIN_STUDS past each side of the view at its far end.
	BOX_NEAR_STUDS = 20,
	BOX_FAR_STUDS = 26,
	BOX_MARGIN_STUDS = 4,

	-- The mist lies over the walk's band, MIST_LIFT_STUDS over the ground under the focus, and the wind moves it at
	-- MIST_DRIFT of its speed a second, each second.
	MIST_NEAR_STUDS = 14,
	MIST_FAR_STUDS = 10,
	MIST_LIFT_STUDS = 1.4,
	MIST_DRIFT = 0.025,

	-- A splash's ray from the camera reaches SPLASH_REACH_STUDS, and it lands only on a surface that faces up at
	-- least SPLASH_FACING_UP and is not clear (cards and barriers are clear parts).
	SPLASH_REACH_STUDS = 400,
	SPLASH_FACING_UP = 0.5,
	CLEAR_TRANSPARENCY = 0.95,
	-- The splashes that can be out at once.
	SPLASH_POOL_SIZE = 8,
	-- A splash on water leaves a ripple: water is a part of this name, or one of this MaterialVariant.
	WATER_PART_NAME = "Water",
	WATER_MATERIAL_VARIANT = "Kit_water",

	-- Rates move in steps of this share of their full rate, so a ramp does not rewrite the emitters every frame.
	RATE_STEP = 0.02,
	-- After a shower the parts stay this long, so the last mist fades out instead of vanishing.
	LINGER_SECONDS = 8,

	-- Roblox's own particle images, so the rain needs no upload.
	STREAK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds",
	PUFF_TEXTURE = "rbxasset://textures/particles/smoke_main.dds",
	RING_TEXTURE = "rbxasset://textures/particles/explosion01_shockwave_main.dds",
	WATER_COLOUR = ColorSequence.new(Color3.fromRGB(214, 226, 242)),
	MIST_COLOUR = ColorSequence.new(Color3.fromRGB(214, 222, 232)),
}

return Constants
