local Constants = {
	-- Studs along the trail from one follower to the next.
	SPACING_STUDS = 3,
	-- A pushed point joins the path once it lies this far from the last point kept.
	SAMPLE_DISTANCE_STUDS = 0.12,
	-- A push farther than this from the last one is a discontinuity (a portal, a respawn): the trail starts again.
	TELEPORT_DISTANCE_STUDS = 24,
	-- How much travelled path a trail keeps when Trail.new names no length.
	DEFAULT_MAX_DISTANCE_STUDS = 16,
}

return Constants
