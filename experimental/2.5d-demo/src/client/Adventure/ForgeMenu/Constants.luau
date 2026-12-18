-- The forge menu's words and its sizes in UiKit's units.
local InteractionsConstants = require(script.Parent.Parent.Parent.Interactions.Constants)

local Constants = {
	DISPLAY_ORDER = 30,

	-- The menu closes when the player's character is farther than this from its craft station, as the dialogue box
	-- that opened it does.
	REACH_STUDS = InteractionsConstants.REACH_STUDS,

	-- A recipe's row, the first row's top and the room under the rows for the note and the Close button; the Make
	-- button's width.
	ROW_HEIGHT = 76,
	ROWS_Y = 66,
	FOOT_HEIGHT = 84,
	MAKE_BUTTON_WIDTH = 100,

	TITLE_TEXT = "The Forge",
	-- Under a piece's name: the class whose member it goes on.
	FOR_CLASS_FORMAT = "for the %s",
	-- A recipe's costs in one line: each material's name with what the player has over what the recipe takes, then the
	-- gold, with COST_SEPARATOR between them.
	MATERIAL_COST_FORMAT = "%s %d/%d",
	GOLD_COST_FORMAT = "Gold %d/%d",
	COST_SEPARATOR = "   ",
	MAKE_TEXT = "Make",
	MADE_TEXT = "Made",
	CLOSE_TEXT = "Close",

	-- The note after a craft: the piece's name.
	MADE_NOTE_FORMAT = "%s: made, and it is yours.",
	-- What a refusal means to the player: the name of the material the player is short of, or the piece made before.
	NOT_ENOUGH_TEXT_FORMAT = "Not enough %s.",
	ALREADY_MADE_TEXT = "You have made that piece already.",
}

return Constants
