-- How the field's sprites choose a clip, follow their characters and ground themselves.
local Constants = {
	-- A character moving at least this fast along the ground, in studs a second, walks; at RUN_SPEED it runs.
	WALK_SPEED = 0.5,
	RUN_SPEED = 12,
	-- A clip holds below its threshold until the speed falls past a margin (RUN_KEEP_SHARE, WALK_KEEP_SHARE of it), so
	-- a speed that wobbles at a threshold does not flip between two clips' frames.
	RUN_KEEP_SHARE = 0.75,
	WALK_KEEP_SHARE = 0.5,

	SHADOW_TRANSPARENCY = 0.45,
	-- Lit quads cast their own shadows from lamps, so the blob only grounds them.
	LIT_SHADOW_TRANSPARENCY = 0.72,

	-- Other characters move by the server's updates, which arrive in steps; their sprites follow a smoothed point
	-- (this rate per second), and their speed and facing come from it.
	SMOOTH_RATE = 18,

	-- Party canvases overlap at three-stud trail spacing. Exactly coplanar alpha quads
	-- produce black strips in the material pass; keep a tiny, stable separation by class: this many studs for each
	-- place in the classes' order. This moves only the drawing, never the trail, feet, shadow, or collision root.
	PARTY_DEPTH_STEP = 0.025,
}

return Constants
