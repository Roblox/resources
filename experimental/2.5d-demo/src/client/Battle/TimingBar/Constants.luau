-- The timing bar's pace and colours. Its sizes are the UI kit's (UiKit.TIMING).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BattleConstants = require(ReplicatedStorage.GameShared.Battle.Constants)
local UiKitConstants = require(script.Parent.Parent.UiKit.Constants)

local JUDGEMENTS = BattleConstants.JUDGEMENTS

-- A line sweeps the track end to end in this long.
local SWEEP_SECONDS = 1.2
local GOLD = Color3.fromRGB(214, 186, 120)

local Constants = {
	SWEEP_SECONDS = SWEEP_SECONDS,
	-- A line's speed along the track, in units a second.
	LINE_SPEED = UiKitConstants.TIMING.TRACK / SWEEP_SECONDS,
	-- A pressed line fades out over this long.
	FADE_SECONDS = 0.45,

	-- The gold zone's gradient, top to bottom, and its light top edge; the wider zones' blue (the party's) and how
	-- clear it is; a line's fill and edge.
	ZONE_TOP_COLOUR = Color3.fromRGB(255, 226, 140),
	ZONE_BOTTOM_COLOUR = Color3.fromRGB(196, 146, 60),
	ZONE_EDGE_COLOUR = Color3.fromRGB(255, 246, 214),
	OUTER_ZONE_COLOUR = UiKitConstants.PARTY,
	OUTER_ZONE_TRANSPARENCY = 0.2,
	LINE_COLOUR = UiKitConstants.CREAM,
	LINE_EDGE_COLOUR = UiKitConstants.INK,

	-- A stopped line's colour, by the judgement its press earned.
	GRADE_COLOURS = {
		[JUDGEMENTS.PERFECT] = GOLD,
		[JUDGEMENTS.PARRY] = GOLD,
		[JUDGEMENTS.GOOD] = Color3.fromRGB(255, 250, 235),
		[JUDGEMENTS.DODGE] = Color3.fromRGB(170, 215, 255),
		[JUDGEMENTS.MISS] = Color3.fromRGB(230, 96, 84),
	},
}

return Constants
