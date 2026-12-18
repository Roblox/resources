local CommandMenuConstants = require(script.Parent.Parent.CommandMenu.Constants)
local UiKitConstants = require(script.Parent.Parent.UiKit.Constants)

local IMAGES = UiKitConstants.IMAGES

local Constants = {
	-- The glove's tip stands GLOVE_CLEAR units over the figure's top, over its face, and bobs as the menu's does: its
	-- art (GLOVE_IMAGE, UiKit's glove that points down, its fingertip GLOVE_TIP_X art pixels from its left), two steps
	-- of BOB_ART_PIXELS, BOB_PERIOD_SECONDS a cycle. Without a figure's box the tip points CURSOR_RISE_STUDS over the
	-- unit's anchor (its head).
	CURSOR_RISE_STUDS = 2.6,
	GLOVE_IMAGE = IMAGES.CURSOR_HAND_DOWN,
	GLOVE_ART_WIDTH = UiKitConstants.GLOVE_DOWN_ART_WIDTH,
	GLOVE_ART_HEIGHT = UiKitConstants.GLOVE_DOWN_ART_HEIGHT,
	GLOVE_TIP_X = UiKitConstants.GLOVE_DOWN_TIP_X,
	GLOVE_CLEAR = 6,
	BOB_ART_PIXELS = CommandMenuConstants.BOB,
	BOB_PERIOD_SECONDS = CommandMenuConstants.BOB_PERIOD_SECONDS,
	-- The name's baseline stands NAME_GAP units over the brackets' top edge (and over the glove), centred on the
	-- target; Merriweather's baseline lies NAME_BASELINE_SHARE of the TextSize over a label's foot.
	NAME_GAP = 8,
	NAME_BASELINE_SHARE = 0.22,
	-- The layers' DisplayOrders: the veil and the copy under the battle UI (20), the brackets, the glove and the name
	-- over it.
	VEIL_DISPLAY_ORDER = 19,
	MARKS_DISPLAY_ORDER = 21,
	-- How far the veil reaches past the safe area each way, in pixels.
	VEIL_OVERSCAN = 400,
	-- The veil and the world's grade fade in and out over this long.
	FADE_SECONDS = 0.16,
	-- Confirming a target flashes it white for this long.
	CONFIRM_FLASH_SECONDS = 0.42,
	-- The brackets: their art pixels across (BRACKET_IMAGE: arms 2 art pixels of full gold in an ink outline, the
	-- gold's outer corner 1 art pixel in), each corner the art flipped (never turned: a turned image is resampled),
	-- the box they close round (the figure's, BRACKET_PAD units out) and how far they breathe past it, in units; their
	-- layer is in screen pixels (UiKit.px). A box from the copy's middle stands 70 pixels over a goblin's head and
	-- cuts it at the knees.
	BRACKET_IMAGE = IMAGES.BRACKET,
	BRACKET_ART = 12,
	BRACKET_PAD = 8,
	BRACKET_BREATHE = 3,
}

return Constants
