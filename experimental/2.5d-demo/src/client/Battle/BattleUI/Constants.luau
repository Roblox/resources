local Constants = {
	-- The battle screen's DisplayOrder.
	DISPLAY_ORDER = 20,

	-- The HUD's entrance: it starts ENTER_START_SHARE into the opening's fade out, each part ENTER_SECONDS long and
	-- STAGGER_SECONDS after the one before; the parts slide in from SLIDE_DISTANCE units off their places.
	ENTER_START_SHARE = 0.5,
	ENTER_SECONDS = 0.2,
	STAGGER_SECONDS = 0.08,
	SLIDE_DISTANCE = 60,
}

return Constants
