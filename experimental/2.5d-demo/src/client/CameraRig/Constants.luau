local Constants = {
	-- A focus this far from its target jumps there instead of gliding (a door, a respawn).
	JUMP_STUDS = 80,
	-- The character's feet stay this far inside the view's edge, in studs at the focus (a sprite is about 2 across).
	MARGIN_STUDS = 5,
	-- An area's closed ends are read again after this long (a gate set down or moved in Studio's Play).
	ENDS_AGE_SECONDS = 2,
	-- An area's CameraPitch replaces ViewConfig's only between 0 and this, in degrees.
	AREA_PITCH_LIMIT = 80,
	-- How long the camera waits at its start for the mood's depth of field to appear in Lighting.
	DEPTH_OF_FIELD_WAIT_SECONDS = 5,
}

return Constants
