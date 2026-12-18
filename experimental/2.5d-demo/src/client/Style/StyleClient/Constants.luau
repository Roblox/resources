local UiKitConstants = require(script.Parent.Parent.Parent.Battle.UiKit.Constants)

local Constants = {
	DISPLAY_ORDER = 50,

	-- Seconds for the page to cover the screen, and to lift off it.
	COVER_SECONDS = 0.45,
	LIFT_SECONDS = 0.6,
	-- The longest the page waits for the style's images.
	HOLD_SECONDS = 6,
	-- The page's colour: UiKit's cream.
	PAGE_COLOUR = UiKitConstants.CREAM,
}

return Constants
