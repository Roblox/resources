local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FollowerTrailConstants = require(ReplicatedStorage.GameShared.FollowerTrail.Constants)
local SpriteViewConstants = require(script.Parent.Parent.SpriteView.Constants)

local Constants = {
	-- A roster that names more followers than this is not shown.
	MAX_FOLLOWERS = 3,

	-- The trail laid after a spawn or a portal is probed, and then laid, in steps this long.
	SEED_STEP_STUDS = 0.5,
	-- Each probe is a ray from this far over the feet's level down this far.
	SEED_PROBE_UP_STUDS = 1,
	SEED_PROBE_DOWN_STUDS = 2.5,
	-- Floor counts while it lies within this of the feet's level and its normal's Y is at least this.
	SEED_LEVEL_STUDS = 0.6,
	SEED_FLOOR_NORMAL_Y = 0.9,
	-- Something solid at this height over the feet blocks the trail, which ends this far short of it.
	SEED_CHEST_STUDS = 1.5,
	SEED_CLEARANCE_STUDS = 0.5,

	-- The trail starts again after a frame longer than this, or a leader's step farther than this (the trail's own
	-- measure of a discontinuity).
	LONG_FRAME_SECONDS = 0.5,
	TELEPORT_DISTANCE_STUDS = FollowerTrailConstants.TELEPORT_DISTANCE_STUDS,
	-- How fast another player's leader is followed, per second (SpriteView's smoothing of remote players).
	SMOOTH_RATE = SpriteViewConstants.SMOOTH_RATE,
}

return Constants
