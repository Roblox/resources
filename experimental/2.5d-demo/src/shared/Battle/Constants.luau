-- The codes of a battle: the words that the battle state, the battle data and the messages on the Battle remote
-- carry, and that the rules, the server and the client compare.

-- A defence press, the judgement it earns and the event it makes are one word, and so are a restoring hit and its
-- event.
local PARRY = "parry"
local DODGE = "dodge"
local HEAL = "heal"
local REVIVE = "revive"

local Constants = {
	SIDES = {
		PARTY = "party",
		ENEMY = "enemy",
	},

	-- What a skill's damage is made of; a unit is weak to some and resists some.
	DAMAGE_TYPES = {
		MELEE = "Melee",
		RANGED = "Ranged",
		MAGIC = "Magic",
	},

	-- Whom a skill takes. HERO is the old name of ENEMY, from the enemies' side.
	TARGETS = {
		SELF = "self",
		ALLY = "ally",
		ALLIES = "allies",
		FALLEN = "fallen",
		ENEMY = "enemy",
		HERO = "hero",
		ENEMIES = "enemies",
	},

	-- The kind of a skill, and of the command, the intent and the plan that use it.
	SKILL_KINDS = {
		ATTACK = "attack",
		SKILL = "skill",
		DEFEND = "defend",
		FLEE = "flee",
		ITEM = "item",
	},

	-- The skills that the rules name themselves: the one that every item is used through, and Defend, whose guard
	-- shows as a buff of its name.
	SKILL_IDS = {
		ITEM = "item",
		DEFEND = "defend",
	},

	-- What a hit of a skill with `restore` gives in place of damage.
	RESTORES = {
		HEAL = HEAL,
		REVIVE = REVIVE,
	},

	STATS = {
		HP = "hp",
		ATT = "att",
		DEF = "def",
		MAG = "mag",
		RES = "res",
		SPD = "spd",
	},

	-- A timed press, as the client sends it and Timing reads it.
	PRESSES = {
		ATTACK = "attack",
		PARRY = PARRY,
		DODGE = DODGE,
	},

	-- What a hit earns from the presses: a beat's grade for the party's hit, the defence that held for a foe's.
	JUDGEMENTS = {
		PERFECT = "perfect",
		GOOD = "good",
		MISS = "miss",
		PARRY = PARRY,
		DODGE = DODGE,
	},

	OUTCOMES = {
		VICTORY = "victory",
		DEFEAT = "defeat",
		FLED = "fled",
	},

	-- Why a command is not available (BattleRules.options) or a plan is refused (BattleRules.plan).
	REASONS = {
		BATTLE_OVER = "the battle is over",
		NOT_UNITS_TURN = "not this unit's turn",
		TURN_ACTED = "this turn has acted",
		UNKNOWN_SKILL = "unknown skill",
		NOT_UNITS_SKILL = "not this unit's skill",
		COOLDOWN = "cooldown",
		PARTY_ONLY_ITEMS = "only the party uses items",
		UNKNOWN_ITEM = "unknown item",
		NONE_LEFT = "none left",
		NO_TARGET = "no target",
		NOT_FALLEN_ALLY = "not a fallen ally",
		NOT_LIVING_TARGET = "not a living target",
	},

	-- The kind of each event that BattleRules.apply and BattleRules.next return.
	EVENTS = {
		ROUND = "round",
		SKIP = "skip",
		RECOVER = "recover",
		BUFF = "buff",
		DAMAGE = "damage",
		COUNTER = "counter",
		SHIELD = "shield",
		BREAK = "break",
		KO = "ko",
		HEAL = HEAL,
		REVIVE = REVIVE,
		PARRY = PARRY,
		DODGE = DODGE,
		DELAY = "delay",
	},

	-- Where an effect cue plays (its `on`): on the actor, on each target, or flying from the one to the other.
	CUE_PLACES = {
		ACTOR = "actor",
		TARGET = "target",
		BETWEEN = "between",
	},

	-- The clips that the code names itself; every other clip comes from a skill's cues.
	CLIPS = {
		IDLE = "idle",
		STEP = "step",
		ATTACK3 = "attack3",
		HURT = "hurt",
		PARRY = PARRY,
		DODGE = DODGE,
		KO = "ko",
		VICTORY = "victory",
	},

	-- The `kind` of each message on the Battle remote.
	MESSAGES = {
		-- From the server.
		START = "start",
		PROMPT = "prompt",
		ACTION = "action",
		RESULT = "result",
		OWNER = "owner",
		FINISH = "finish",
		-- From a client.
		READY = "ready",
		COMMAND = "command",
		PRESS = "press",
		CLOSE = "close",
	},

	-- A player's answer to the results board, in its close message.
	CLOSE_CHOICES = {
		CONTINUE = "continue",
		RETRY = "retry",
	},

	-- How a battle begins (the setup's `start`).
	NORMAL_START = "normal",

	-- What the player's presses do at this point of a turn (the client's BattleInput.mode).
	INPUT_MODES = {
		NONE = "none",
		MENU = "menu",
		BEAT = "beat",
		DEFEND = "defend",
	},

	-- A unit without a key in the setup gets its side's prefix and its number: "p1", "e2".
	PARTY_KEY_PREFIX = "p",
	ENEMY_KEY_PREFIX = "e",

	-- A free player joins a battle within JOIN_REACH_STUDS of its leader on X and Z, and less than JOIN_RISE_STUDS
	-- above or below it (Coop.join).
	JOIN_REACH_STUDS = 40,
	JOIN_RISE_STUDS = 6,
}

return Constants
