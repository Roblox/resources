-- The quest tracker's header, its timing and its sizes in UiKit's units.
local Constants = {
	DISPLAY_ORDER = 21,

	-- The tracker's top in the safe area, the room round its words on the band, and the band's soft top and foot.
	BAND_Y = 12,
	BAND_INSET = 14,
	BAND_FADE = 6,

	-- A new goal comes in over ARRIVE_SECONDS. A step of the story waits STEP_WAIT_SECONDS before it shows: the server
	-- writes the step before it sends the speaker's lines, so the dialogue that brought the step opens just after it.
	ARRIVE_SECONDS = 0.25,
	STEP_WAIT_SECONDS = 0.35,

	HEADER_TEXT = "Main Quest",
}

return Constants
