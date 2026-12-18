local Constants = {
	-- The sweep in: the camera starts INTRO_BACK_STUDS farther back and higher, and settles over INTRO_SECONDS.
	INTRO_SECONDS = 1.1,
	INTRO_BACK_STUDS = 26,

	-- The aim stands ViewConfig.battle.lookHeight over the stage's focus, less this.
	LOOK_HEIGHT_BASE_STUDS = 2.6,

	-- Shake at trauma 1: studs across the screen plane and roll; trauma falls TRAUMA_DECAY a second; noise runs at
	-- SHAKE_FREQUENCY samples a second.
	SHAKE_MAX_OFFSET_STUDS = 0.9,
	SHAKE_MAX_ROLL = math.rad(1.8),
	TRAUMA_DECAY = 1.5,
	SHAKE_FREQUENCY = 22,

	-- The kick's spring: its stiffness (per second squared) and damping ratio, a little under critical so it
	-- overshoots once.
	KICK_STIFFNESS = 380,
	KICK_DAMPING = 0.6,

	-- The zoom punch comes in over this share of its length and goes out over the rest.
	ZOOM_IN_SHARE = 0.15,

	-- A party member's half width and height on the stage, in studs: its sprite about its feet (the body, not the
	-- weapon, as PartyPanel measures it).
	MEMBER_HALF_WIDTH_STUDS = 0.85,
	MEMBER_HEIGHT_STUDS = 4.2,

	-- The push has arrived (BattleCamera.settled) once what is left of it is under SETTLED_SHARE of its length, or
	-- under SETTLED_STUDS: the spring leaves 20 percent at about 0.63 of its ease, so the command menu rises as the
	-- push finishes.
	SETTLED_SHARE = 0.2,
	SETTLED_STUDS = 0.1,
}

return Constants
