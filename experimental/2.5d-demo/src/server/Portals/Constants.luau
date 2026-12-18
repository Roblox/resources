-- The portals' timings and reaches, why the server gives up an entry, and what it says of a portal that leads nowhere.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)

local Constants = {
	-- How often the server looks for players in portals, in seconds.
	CHECK_SECONDS = 0.1,
	-- The client's fade to black, in seconds; the server waits for its "dark" this much longer at most.
	FADE_SECONDS = SharedConstants.PORTAL_FADE_SECONDS,
	DARK_SLACK_SECONDS = 1,
	-- The arrival's surroundings may take this long to stream in before the character moves there, in seconds.
	STREAM_WAIT_SECONDS = 5,
	-- After an arrival the server waits this long for the client's "ready", in seconds, and after its "release" for
	-- the client's "visible" this much longer than the fade back.
	READY_WAIT_SECONDS = 30,
	VISIBLE_SLACK_SECONDS = 2,
	-- After an arrival no portal takes the player for this long, in seconds.
	GRACE_SECONDS = 1,
	-- A root this far outside a portal's box (studs, along each of the box's axes) stands in it.
	REACH_STUDS = 0.25,
	-- The floor under an arrival point is found by a ray from this high over it, down this far.
	FLOOR_RAY_UP_STUDS = 2.5,
	FLOOR_RAY_DOWN_STUDS = 6,
	-- Feet set down this much over the floor, so the character never starts inside it.
	FEET_LIFT_STUDS = 0.05,

	-- A new character's root part and its Humanoid are each waited for this long, in seconds.
	CHARACTER_PARTS_WAIT_SECONDS = 10,
	-- A new character has this long to stand at a spawn point inside an area, in seconds.
	SPAWN_PLACEMENT_WAIT_SECONDS = 10,
	-- A root stands at a spawn point within half the pad's diagonal, its own height over the feet and this much more,
	-- in studs.
	SPAWN_REACH_SLACK_STUDS = 2,

	-- Why the server gave up an entry: the `reason` of a "cancel".
	CANCEL_REASONS = {
		CHARACTER_CHANGED = "character_changed",
		ENTRY_TIMEOUT = "entry_timeout",
		REVEAL_TIMEOUT = "reveal_timeout",
		DESTINATION_CHANGED = "destination_changed",
		RESPAWN = "respawn",
		SPAWN_PLACEMENT_MISSING = "spawn_placement_missing",
	},

	-- What is wrong with a portal that leads nowhere (the third result of Portals.resolve); the server's warning says
	-- it after the portal's full name. TARGET_NOT_AREA_PROBLEM_FORMAT takes the portal's Target; the two formats
	-- about arrival points take its Arrive, then its Target.
	PROBLEMS = {
		NO_TARGET = "has no Target",
		NO_ARRIVE = "has no Arrive",
		LEADS_NOWHERE = "leads nowhere",
	},
	TARGET_NOT_AREA_PROBLEM_FORMAT = "has Target %s, which is not an area",
	TWO_ARRIVALS_PROBLEM_FORMAT = "has Arrive %s, which names two arrival points in %s",
	NO_ARRIVAL_PROBLEM_FORMAT = "has Arrive %s, which names no arrival point in %s",
}

return Constants
