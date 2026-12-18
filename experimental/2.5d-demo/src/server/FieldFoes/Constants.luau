-- How a field enemy behaves. Distances are flat studs and speeds are studs a second.
local Constants = {
	-- A free player this near, on the foe's own level, alerts it: it stops for the pause, then chases.
	SIGHT_STUDS = 14,
	ALERT_PAUSE_SECONDS = 0.4,
	-- The chase is faster than a player walks, and no longer than CHASE_SECONDS.
	CHASE_SPEED = 24,
	CHASE_SECONDS = 3.2,
	-- A foe gives up when its target is this far from it, or when it is this far from its post, and walks back.
	GIVE_UP_STUDS = 24,
	LEASH_STUDS = 36,
	RETURN_SPEED = 8,
	-- At rest a foe wanders this far from its post at most.
	WANDER_STUDS = 3.5,
	WANDER_SPEED = 2.5,
	-- After it gives up, a foe does not notice anyone for this long.
	COOLDOWN_SECONDS = 2.5,
}

return Constants
