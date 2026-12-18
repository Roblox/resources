local FxLibraryConstants = require(script.Parent.Parent.Parent.FxLibrary.Constants)
local TurnOrderConstants = require(script.Parent.Parent.TurnOrder.Constants)

local BOOK_NAMES = FxLibraryConstants.BOOK_NAMES

local Constants = {
	-- A hit's outcome shows on the presser's screen once it is final (BattleClient's `final`): at the press that
	-- decides it, or as its widest window closes with none, so a late dodge shows EVADE and a late beat GOOD, and a
	-- blow left alone lands as the timing bar's line leaves the zone. Never sooner than this after the hit's time:
	-- the party's hits after their Perfect window, the foes' after the parry window. A party's hit that owns its
	-- swing (a clip cue with `hit` in BattleData) does not wait: the press inside its zone swings the weapon.
	SHOW_HERO_SECONDS = 0.06,
	SHOW_FOE_SECONDS = 0.09,
	-- An action without hits shows its outcome this far into it, or at its end if that comes sooner.
	SHOW_PLAIN_SECONDS = 0.6,

	-- How long the hero holds a parry or dodge pose after a press.
	GUARD_POSE_SECONDS = 0.3,
	-- A dodge sways the member DODGE_SWAY from where it stands over DODGE_OUT_SECONDS, and back over
	-- DODGE_BACK_SECONDS when the pose ends.
	DODGE_SWAY = Vector3.new(1.4, 0, 0),
	DODGE_OUT_SECONDS = 0.08,
	DODGE_BACK_SECONDS = 0.15,

	-- The afterimages that a dash leaves: the goblins' in their own green, the hero's pale.
	FOE_GHOST_COLOUR = Color3.fromRGB(120, 200, 90),
	HERO_GHOST_COLOUR = Color3.fromRGB(200, 230, 255),
	-- A dash stops this far short of its target and takes this long: the dash of a `step` clip, and of a foe's melee
	-- blow.
	HERO_DASH_GAP_STUDS = 3.2,
	HERO_DASH_SECONDS = 0.25,
	FOE_DASH_GAP_STUDS = 3.6,
	FOE_DASH_SECONDS = 0.3,

	-- How long a member takes to step out of the line and to come home.
	STEP_SECONDS = 0.25,

	-- An effect that flies between units takes this long when its cue gives no `travel`, and rises FLIGHT_ARC_STUDS
	-- at the middle of its way.
	FLIGHT_SECONDS = 0.5,
	FLIGHT_ARC_STUDS = 1.2,
	-- A `behind` cue draws this far behind its unit.
	BEHIND_STUDS = 0.6,

	-- How long the move's name stays on its plate.
	BANNER_SECONDS = 1.4,
	-- How many turns of the order the turn column is given: as many as it has slots.
	TIMELINE_TURNS = TurnOrderConstants.SLOTS,

	-- The battle's end waits this long before the victory poses and the results board.
	FINISH_PAUSE_SECONDS = 0.8,
	-- The books over each member that stands at a victory, and over one that gained a level.
	VICTORY_BOOK = BOOK_NAMES.VICTORY_STARS,
	LEVEL_UP_BOOK = BOOK_NAMES.LEVEL_UP,

	-- A player the client does not know by name.
	UNKNOWN_PLAYER_NAME = "An ally",
	-- What the others read while one player presses or chooses; each takes that player's name.
	PRESSES_HINT_FORMAT = "%s presses",
	CHOOSING_HINT_FORMAT = "%s is choosing",
}

return Constants
