local FxLibraryConstants = require(script.Parent.Parent.FxLibrary.Constants)

local BOOK_NAMES = FxLibraryConstants.BOOK_NAMES

local Constants = {
	-- The books a battle's end plays over the party (BattleClient's results).
	RESULT_BOOKS = { BOOK_NAMES.VICTORY_STARS, BOOK_NAMES.LEVEL_UP },
	-- The battle's opening, which plays before any cover.
	BATTLE_INTRO_BOOK = BOOK_NAMES.BATTLE_INTRO,
}

return Constants
