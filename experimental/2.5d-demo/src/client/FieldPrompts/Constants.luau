-- The field prompts' sizes: studs in the world, and UiKit's units on the screen.
local Constants = {
	DISPLAY_ORDER = 15,

	-- The plate's foot stands RISE_STUDS over its part's top, and LIFT units over that point on the screen.
	RISE_STUDS = 1.2,
	LIFT = 6,

	-- The room between the key cap and the verb, and between the verb and the name; the plate's width until its
	-- words are measured.
	KEY_GAP = 10,
	NAME_GAP = 12,
	GUESS_WIDTH = 300,
}

return Constants
