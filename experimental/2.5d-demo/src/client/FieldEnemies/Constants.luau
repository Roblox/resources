local FxLibraryConstants = require(script.Parent.Parent.FxLibrary.Constants)

local BOOK_NAMES = FxLibraryConstants.BOOK_NAMES

-- The books a foe shows in the field: its "!" when it notices the player, and the dust and lines of its chase.
local BOOKS: { [string]: string } = {
	alert = BOOK_NAMES.GOBLIN_ALERT,
	dust = BOOK_NAMES.GOBLIN_DUST,
	lines = BOOK_NAMES.SPEED_LINES,
}

local Constants = {
	BOOKS = BOOKS,

	-- The "!" stands at the top of a foe's head, this high over its feet, at this size of its book.
	HEAD_STUDS = 3.2,
	ALERT_SCALE = 3,
	-- The "!" book is painted on a white plate (FxArt.json goblin_alert); drawn at its paint, the plate stood over
	-- the fields mood's bloom threshold (0.94) and bloomed into a white square (Green Hills at 20 and 110). At 0.8
	-- its white stays under it and the red "!" still reads.
	ALERT_TINT = Color3.new(0.8, 0.8, 0.8),
	-- The chase's dust and lines draw this far behind the foe's feet.
	CHASE_BACK_STUDS = 0.3,
}

return Constants
