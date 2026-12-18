local ClientConstants = require(script.Parent.Parent.Constants)

-- Lengths are in UiKit's units unless they say otherwise.
local Constants = {
	-- The level's width at the right of the name's line, and its words.
	LEVEL_WIDTH = 70,
	LEVEL_FORMAT = "Lv %s",
	-- The lines' tops in a row: the name and level, the HP numbers and the bar (the row's quick read of HP, as long as
	-- the text is wide: 232 units), as much room over the name as under the bar (rather than 7 pixels over the name's
	-- cap against 17 of empty band under the bar). A row with buffs stands its lines BUFFED_LIFT higher and the buffs
	-- under the bar, all inside the frame's rule.
	NAME_Y = 10,
	NUMBERS_Y = 36,
	BAR_Y = 80,
	BUFFS_Y = 84,
	BUFFED_LIFT = 6,
	-- The HP numbers: the current value, then the maximum at the smaller size (rich text).
	HP_FORMAT = '%d<font size="%d">/%d</font>',
	-- A buff's stat and its multiplier, the guard of Defend, and the room between two buffs on the line.
	BUFF_FORMAT = "%s x%.1f",
	GUARD_TEXT = "GUARD",
	BUFF_SEPARATOR = "   ",
	-- A member's name with its owner's after it, at the label size and in UiKit.DIM (rich text).
	OWNER_FORMAT = '%s  <font size="%d" color="#%s">%s</font>',

	-- The frame's art stands this far past the row's left, so its left rule lies in the faded part and never shows.
	ART_EDGE = 16,
	-- The acting member's row stands ACTIVE_STEP left of the others, and the gold rule inside its frame: its inset
	-- from the frame's edges (inside the art's rule) and its thickness. An inset of 12 runs the rule through the top
	-- of the gold name; at 4 it hugs the frame's own rule.
	ACTIVE_STEP = 28,
	ACTIVE_INSET = 4,
	ACTIVE_RULE = 2,
	-- The other rows' frames while one acts.
	DIM_TRANSPARENCY = 0.3,
	-- A row's frame and portrait while a party sprite stands under its opaque part, and how fast they move there (a
	-- share a second).
	UNDER_TRANSPARENCY = 0.55,
	UNDER_EASE = 8,
	-- A sprite's screen box: its idle figure's box in its frame (UiKit.figureBox, Portraits.json), as TargetFocus
	-- closes its brackets round it, so a robe's hem counts (otherwise the cleric's hem stands under its row, which
	-- does not fade); without a record, its width a share of its height (the body, not the weapon), from its feet to
	-- HEAD_STUDS over its anchor.
	BODY_WIDTH_SHARE = 0.4,
	HEAD_STUDS = ClientConstants.HEAD_STUDS,
	-- The room between the rearmost party member's right edge and the rows' left edge at rest (clearLine).
	CLEAR_ROOM = 40,
	-- The room under the last row on a screen the column is shrunk to fit.
	FOOT_ROOM = 12,
}

return Constants
