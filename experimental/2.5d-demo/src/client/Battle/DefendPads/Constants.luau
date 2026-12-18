-- Lengths are in UiKit's units.
local Constants = {
	-- The pad: PAD_WIDTH by PAD_HEIGHT, its word in the timing bar's colour for its zone (UiKit.GOLD for the parry's,
	-- UiKit.PARTY for the dodge's). A second tap inside SAME_TAP_SECONDS is the first one again.
	PAD_WIDTH = 190,
	PAD_HEIGHT = 110,
	SAME_TAP_SECONDS = 0.2,
	-- On a short screen: the pad's height, and its room from the screen's left and foot. Elsewhere, the gap between
	-- the turn column and the pad.
	COMPACT_HEIGHT = 68,
	COMPACT_LEFT = 8,
	COMPACT_FOOT = 12,
	COLUMN_GAP = 16,

	-- The pad's word for the defence a tap presses.
	DODGE_TEXT = "Dodge",
	PARRY_TEXT = "Parry",
}

return Constants
