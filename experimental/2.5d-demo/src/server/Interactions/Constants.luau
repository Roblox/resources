-- How a player uses an Interactable: from how near, by which key, and how long its question waits.
local Constants = {
	-- A part's prompt shows to a player within this many studs of it. The server lets the player use the part from this
	-- much farther.
	REACH_STUDS = 8,
	REACH_SLACK_STUDS = 1,
	-- A question (the lectern's) waits this long for the player's yes, in seconds.
	CONFIRM_WAIT_SECONDS = 60,
	-- The key and the gamepad's button that use a part.
	USE_KEY = Enum.KeyCode.E,
	USE_GAMEPAD_BUTTON = Enum.KeyCode.ButtonX,
}

return Constants
