-- The screen's streaks: their layer, their sizes for a reference view, and the speed of the world's rain they lean by.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local Types = require(Shared.Types)
local WeatherConfig = require(Shared.WeatherConfig) :: Types.WeatherConfig

-- `speed` is a [least, most] pair.
type Band = { share: number, width: number, length: number, speed: { number }, transparency: number }

-- Two bands, back to front: a share of the streaks, a width and a length in pixels, a speed in pixels a second,
-- and the streak's transparency at full rain.
local BANDS: { Band } = {
	{ share = 0.7, width = 1, length = 32, speed = { 900, 1250 }, transparency = 0.82 },
	{ share = 0.3, width = 2, length = 62, speed = { 1350, 1750 }, transparency = 0.7 },
}

local Constants = {
	-- Under the vignette (-1), so the vignette darkens the streaks at the edges too, and under every battle screen.
	DISPLAY_ORDER = -2,

	-- Widths, lengths and speeds are for a view this tall in pixels, and scale with the real one.
	REFERENCE_HEIGHT_PIXELS = 720,
	-- The streaks' frame is this much larger than the view, so it still covers the view when it leans.
	SPREAD = 1.6,
	-- At no rain the streaks fall this much slower, so a fade reads as the rain easing off.
	MIN_PACE = 0.55,
	BANDS = BANDS,
	-- Streaks of one length read as bands, so each streak's length is jittered by this much.
	LENGTH_JITTER = { 0.75, 1.3 },
	STREAK_COLOUR = Color3.fromRGB(205, 224, 248),
	-- Each streak fades from clear at its top to solid near its foot.
	TRAIL_TRANSPARENCY = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.4, 0.2),
		NumberSequenceKeypoint.new(0.92, 0),
		NumberSequenceKeypoint.new(1, 0.55),
	}),

	-- The speed the world's streaks settle at, in studs a second (WeatherConfig.drop).
	FALL_SPEED = WeatherConfig.drop.gravity / WeatherConfig.drop.drag,
}

return Constants
