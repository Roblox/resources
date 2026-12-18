-- Tilt in degrees at full gust, by card; cards not named here never move.
local SWAY_DEGREES: { [string]: number } = {
	oak = 0.5,
	pine = 0.4,
	bush = 1.1,
	bush_soft = 1.1,
	grass_tuft = 3,
	grass_tuft_soft = 3,
	flowers = 2.2,
	fg_grass_soft = 2.4,
	fg_fern_soft = 1.8,
	fg_shrub_soft = 1.4,
	fg_meadow_soft = 2.4,
	fg_daisies = 2,
	fg_buttercups = 2,
	fg_clover = 2,
	fg_daisies_soft = 2,
	fg_buttercups_soft = 2,
	fg_clover_soft = 2,
}

local Constants = {
	SWAY_DEGREES = SWAY_DEGREES,
	-- A card sways while it stands within this of the camera's focus, on the level.
	RANGE_STUDS = 75,
	-- The cards near the focus are found again this often, and moved this often.
	GATHER_SECONDS = 1.5,
	STEP_SECONDS = 1 / 30,
	-- At wind 1: the swing grows by STORM_SWING times, a fast flutter adds STORM_FLUTTER of a card's sway, and the
	-- card leans STORM_LEAN of its sway downwind where the gust passes.
	STORM_SWING = 1.2,
	STORM_FLUTTER = 0.5,
	STORM_LEAN = 1,
}

return Constants
