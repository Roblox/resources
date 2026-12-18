local UiKitConstants = require(script.Parent.Parent.UiKit.Constants)

-- Lengths are in UiKit's units unless they say otherwise.
local Constants = {
	-- As many turns as BattleClient asks BattleRules.timeline for, at most.
	SLOTS = 8,
	-- The column's foot stays above REACH_SHARE of the screen's height; on a compact screen, COMPACT_FOOT over its
	-- foot (the pad and the room over it).
	REACH_SHARE = 0.8,
	COMPACT_FOOT = 96,
	-- On a compact screen the column stands COMPACT_LEFT from the frame's left, and its NOW tab COMPACT_TAB under the
	-- frame's top: up and out of the foes' way, who stand beside it on a phone.
	COMPACT_LEFT = 8,
	COMPACT_TAB = 4,
	-- Elsewhere the NOW tab stands TOP_EDGE under the frame's top at the least. The column shrinks to its room, to
	-- FIT_MIN of its size at the least.
	TOP_EDGE = 8,
	FIT_MIN = 0.7,

	-- The NEXT ROUND rule's width, and the room the NOW card's plate takes under it.
	DIVIDER_WIDTH = 190,
	UNDER_NOW = 12,
	-- Its label's plate: LABEL_X in from the rule's left, the words' width (LABEL_GUESS_WIDTH until TextService
	-- measures it) plus LABEL_PAD a side.
	NEXT_ROUND_TEXT = "NEXT ROUND",
	LABEL_X = 12,
	LABEL_PAD = 8,
	LABEL_GUESS_WIDTH = 150,
	-- The portrait inside a card's frame.
	PORTRAIT_INSET = 7,
	-- A card's side mark (ALLY_MARK_IMAGE, FOE_MARK_IMAGE: MARK_ART art pixels square), centred on the frame's lower
	-- right rivet, RIVET_ART art pixels in from both edges (tools/ui/paint_ui.py's panel). A 15-pixel badge covers 42
	-- percent of a card's width: the goblin mage's staff hand and the archer's body.
	ALLY_MARK_IMAGE = UiKitConstants.IMAGES.MARK_ALLY,
	FOE_MARK_IMAGE = UiKitConstants.IMAGES.MARK_FOE,
	MARK_ART = 9,
	RIVET_ART = 4,
	-- The NOW tab over the card (its word and its width), and the name's plate at the card's right edge (its top, the
	-- room round the name, its side's rule).
	NOW_TEXT = "NOW",
	TAB_WIDTH = 112,
	NAME_TOP = 14,
	NAME_PAD = 14,
	NAME_RULE = 3,
}

return Constants
