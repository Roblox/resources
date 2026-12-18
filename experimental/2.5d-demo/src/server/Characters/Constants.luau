-- How the players' characters stand and move in the field.
local Constants = {
	-- The collision group of every part of a player's character. Its parts do not collide with each other.
	PLAYER_COLLISION_GROUP = "PlayerCharacters",
	-- The steepest slope a character walks up: more than a stair (36 degrees) or a ramp (22).
	MAX_SLOPE_DEGREES = 45,
	-- Every player stands at this HipHeight, whatever its avatar, so a ledge of 1.5 studs or more stops all of them.
	HIP_HEIGHT_STUDS = 1.2,
}

return Constants
