-- The names in the cast's AnimatedImage (tools/sprites/make_animated.py --cast) and on an AnimationPlayer.
local Constants = {
	-- The AnimationPlayer parameter that names the track to play.
	CLIP_PARAMETER = "Clip",

	-- A field character's track: its name, a clip and a facing. TRACK_CLIP_PATTERN captures the clip of such a track.
	FIELD_TRACK_FORMAT = "%s.%s_%s",
	TRACK_CLIP_PATTERN = "^[^.]+%.(%a+)_",
	-- A battle character's cell, a track of one frame: its name, the cell's row and its column.
	CELL_TRACK_FORMAT = "%s.cell_%d_%d",
	-- A battle pose's track, built at run time: the character's name and the pose's.
	POSE_TRACK_FORMAT = "%s.pose.%s",

	-- A field character's clips in Sprites.json. Every character has idle; walk and run are drawn for some.
	CLIPS = {
		IDLE = "idle",
		WALK = "walk",
		RUN = "run",
	},
}

return Constants
