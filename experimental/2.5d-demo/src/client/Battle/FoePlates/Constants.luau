local BattleConstants = require(game:GetService("ReplicatedStorage").GameShared.Battle.Constants)
local UiKitConstants = require(script.Parent.Parent.UiKit.Constants)

local DAMAGE_TYPES = BattleConstants.DAMAGE_TYPES
local IMAGES = UiKitConstants.IMAGES

-- Lengths are in UiKit's units unless they say otherwise.
local Constants = {
	-- A revealed weakness's glyph (light, in an ink outline), GLYPH_ART art pixels square at a whole step.
	WEAK_ICONS = {
		[DAMAGE_TYPES.MELEE] = IMAGES.ICON_SWORD,
		[DAMAGE_TYPES.RANGED] = IMAGES.ICON_BOW,
		[DAMAGE_TYPES.MAGIC] = IMAGES.ICON_STAFF,
	},
	GLYPH_ART = UiKitConstants.ICON_ART,
	-- A weakness box shows this until a hit reveals its weakness.
	UNKNOWN_TEXT = "?",
	-- The marks' state on Break, across the boxes.
	BROKEN_TEXT = "BREAK",

	-- The marks' top sits PLATE_GAP under a foe's feet; marks that would overlap stand APART from each other, moving
	-- aside by NUDGE at most from under their foe, then down a row under the marks they meet, and only then further
	-- aside.
	PLATE_GAP = 8,
	APART = 4,
	NUDGE = 40,
	-- A foe further than AWAY_STUDS from its home slot is away (a hit's recoil moves it 1.1 at most), and its marks
	-- fade over AWAY_FADE_SECONDS.
	AWAY_STUDS = 1.6,
	AWAY_FADE_SECONDS = 0.1,
	-- The marks keep their size beside the foe: the foes' size follows the screen's height, and the UI's scale stops
	-- at a least size, so on a short screen (a phone) marks at the UI's scale lay over the foes beside theirs. At
	-- FOE_ROWS pixels of height for each unit of UI scale they are full size; under it they shrink with the foes, to
	-- FOE_LEAST_SCALE. The foe aimed at has its marks LIFT_SCALE larger.
	FOE_ROWS = 920,
	FOE_LEAST_SCALE = 0.5,
	LIFT_SCALE = 1.12,

	-- The shield's art inside its image (SHIELD_IMAGE, 144 pixels square): the visible shield's box, so the shield
	-- draws UiKit's ICON_SHIELD tall and its width follows.
	SHIELD_IMAGE = IMAGES.ICON_SHIELD,
	SHIELD_ART = Rect.new(32, 16, 112, 124),
	-- The row: the boxes start BOX_GAP right of the shield at a pitch of a box and 4, centred on the shield's upper
	-- part (BOXES_Y under the marks' top); the bar under them. The marks' width is the shield, the gap and the boxes
	-- (the shield's width + BOX_GAP + n x pitch - 4).
	-- A box is UiKit's BOX_WEAK, or at a scale where the glyph's whole step is larger, the glyph and a unit round it
	-- (FoePlates.build).
	BOX_GAP = 8,
	BOXES_Y = 8,
	-- The soft dark shadow round the marks (SHADOW_IMAGE) reaches this far past them, at this transparency.
	SHADOW_IMAGE = IMAGES.GLOW_SOFT,
	SHADOW_REACH = 26,
	SHADOW_TRANSPARENCY = 0.5,
}

return Constants
