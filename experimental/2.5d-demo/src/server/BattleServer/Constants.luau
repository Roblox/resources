-- What a battle's server side leaves to tune: how a battle starts in the field, the times it allows and waits, and
-- what happens in the field after it. Also the values it reads from a stage's slots in the place.
local Constants = {
	-- An enemy closer than this (flat studs) to a free player starts the battle, if their feet stand less than
	-- TOUCH_RISE_STUDS apart in height (the same level, not the terrace above it).
	TOUCH_STUDS = 4.5,
	TOUCH_RISE_STUDS = 2,
	-- The time between an action's message and its start, so the client has it before the first frame.
	ACTION_LEAD_SECONDS = 0.5,
	-- Presses may arrive this long after a hit's last window closes (one-way latency).
	LATE_PRESS_SECONDS = 0.25,
	-- After an action the server waits this long more before the next turn, so its last reactions can show.
	SETTLE_SECONDS = 0.6,
	-- A beaten enemy comes back this long after a victory, and only while no player stands within
	-- RESPAWN_CLEAR_STUDS.
	RESPAWN_SECONDS = 120,
	RESPAWN_CLEAR_STUDS = 60,
	-- After a flight or a defeat the enemy stays where it stood, so it starts no battle with those who fought it until
	-- each has walked this far from it.
	SPARE_STUDS = 12,
	-- ... and each of them is set back this far from it along the walk (past FieldFoes' SIGHT_STUDS), on the side it
	-- came from, on its area's Ground at its own level; up to SET_BACK_MORE_STUDS further where the ground there is
	-- missing or at another height.
	SET_BACK_STUDS = 18,
	SET_BACK_MORE_STUDS = 12,
	-- The level of a party member that a player's Party attribute does not hold yet.
	START_LEVEL = 3,
	-- How long the server waits for every participant's ready, and for the closes after a finish.
	READY_WAIT_SECONDS = 6,
	CLOSE_WAIT_SECONDS = 120,
	-- With two or more participants, a prompt left unanswered this long is answered by Defend.
	PROMPT_WAIT_SECONDS = 45,

	-- The values of a slot's Side attribute, as Studio holds them. They are not the battle's sides.
	SLOT_SIDES = {
		PARTY = "Party",
		ENEMY = "Enemy",
	},
}

return Constants
