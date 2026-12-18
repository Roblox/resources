-- Lengths are in UiKit's units.
local Constants = {
	-- The banner's top, at the top centre between the turn column and the party panel (its size is UiKit.SIZE.BANNER_W
	-- by BANNER_H), with room over it for its user's name; the keys' strip stands KEYS_RISE over the screen's foot.
	BANNER_TOP = 112,
	KEYS_RISE = 8,

	-- The user's name stands USER_GAP over the banner's plate, on a line USER_LEADING taller than its text.
	USER_GAP = 2,
	USER_LEADING = 4,

	-- How long a banner shows when the caller gives no length.
	BANNER_SECONDS = 1.6,
}

return Constants
