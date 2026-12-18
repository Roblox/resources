local PartyPanelConstants = require(script.Parent.Parent.PartyPanel.Constants)
local UiKitConstants = require(script.Parent.Parent.UiKit.Constants)

-- Lengths are in UiKit's units unless they say otherwise.
local Constants = {
	-- The board: its width and inner margin; the headline's top and the width of the rule under it; a reward row's
	-- icon; the level tiles (UiKit's PORTRAIT_TURN square, TILE_GAP apart) and their ribbons, wider than a tile so
	-- "Lv 3 > 4" stands clear of the plate's pointed ends, which overlap the tile's foot by RIBBON_UP; and the room
	-- between the board's sections.
	BOARD_WIDTH = 560,
	INSIDE = 30,
	TOP = 18,
	RULE_WIDTH = 220,
	ICON_SIZE = 32,
	TILE_GAP = 54,
	RIBBON_WIDTH = 122,
	RIBBON_UP = 8,
	SECTION_GAP = 16,
	-- A victory board's middle, a share of the screen's width: the foes are gone, and the party stands on the right.
	VICTORY_CENTRE = 0.36,
	-- A level up's ribbon: its words and the gold arrow between them (ARROW_IMAGE, 5 by 7 art pixels), ARROW_GAP
	-- apart.
	ARROW_IMAGE = UiKitConstants.IMAGES.ARROW_GOLD,
	ARROW_ART_WIDTH = 5,
	ARROW_ART_HEIGHT = 7,
	ARROW_GAP = 6,

	-- The headline for each outcome.
	VICTORY_TEXT = "VICTORY",
	ESCAPED_TEXT = "ESCAPED",
	DEFEAT_TEXT = "DEFEAT",
	-- A victory's first two rewards: each one's icon (UiKit.itemIcon) and label.
	EXP_ICON = UiKitConstants.ITEM_ICONS.EXP,
	EXP_LABEL = "EXP",
	GOLD_ICON = UiKitConstants.ITEM_ICONS.GOLD,
	GOLD_LABEL = "Gold",
	-- A defeat's words.
	DEFEAT_LINE = "The goblins stand over the field.",
	-- A member's level on its ribbon, as the party panel writes it.
	LEVEL_FORMAT = PartyPanelConstants.LEVEL_FORMAT,
	-- The footer: the verb of the choice, or who decides when the choice is the leader's (the leader's name, or
	-- LEADER_TEXT without one), after the key that confirms.
	CONTINUE_TEXT = "Continue",
	RETRY_TEXT = "Try again",
	DECIDES_FORMAT = "%s decides",
	LEADER_TEXT = "The leader",
	KEY_FORMAT = "[%s] ",
}

return Constants
