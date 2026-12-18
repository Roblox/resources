-- Battle data v1 for the battle slice: units, skills, items, the encounter, levels, timing windows, damage
-- modifiers, enemy AI weights and presentation cues. Pure data,
-- frozen at the end.
local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local CUE_PLACES = Constants.CUE_PLACES
local DAMAGE_TYPES = Constants.DAMAGE_TYPES
local JUDGEMENTS = Constants.JUDGEMENTS
local RESTORES = Constants.RESTORES
local SKILL_KINDS = Constants.SKILL_KINDS
local STATS = Constants.STATS
local TARGETS = Constants.TARGETS

local BattleData = {} :: Types.Data

BattleData.version = 1

-- Defence windows and attack beats, in seconds either side of a hit's time (Timing.luau judges with them).
local WINDOWS: Types.Windows = { dodge = 0.18, parry = 0.09 }
local BEATS: Types.Beats = { perfect = 0.06, good = 0.14 }

BattleData.timing = {
	windows = WINDOWS,
	beats = BEATS,
	-- A counter's hit lands this long after the last parried hit.
	counterAt = 0.35,
}

BattleData.damage = {
	-- The 20 in power * A * 20 / (20 + D).
	scale = 20,
	-- A hero hit's multiplier by its beat.
	beat = { [JUDGEMENTS.PERFECT] = 1.3, [JUDGEMENTS.GOOD] = 1.1, [JUDGEMENTS.MISS] = 1 },
	-- Shield hits that a Perfect beat adds to a hit of a type the target is weak to.
	perfectShields = 1,
	-- The multiplier on the damage that a Broken unit takes.
	broken = 1.5,
}

BattleData.ai = {
	-- The weight of the skill that a unit used on its previous turn is multiplied by this.
	repeatWeight = 0.5,
	-- A unit's single target among its living foes, by weight: base, plus hurt times the share of max HP that the
	-- foe has lost, plus lastAttacker for the foe whose hit last landed on the unit.
	target = { base = 1, hurt = 1, lastAttacker = 0.5 },
}

-- Kill XP changes by perLevel for each level the enemy stands above (more) or below (less) the party member, up
-- to max levels (the design document's level-gap XP, §3.3).
BattleData.xpGap = { perLevel = 0.1, max = 3 }

-- Foes grow with the party. For each party member past the first, a foe's max HP gains hp times its own, its Att
-- and Mag gain power times their own (each rounded half up), and it gains `shields` shields. The units' stats
-- below are a foe's against one party member.
BattleData.partyScale = { hp = 0.8, power = 0.7, shields = 2 }

BattleData.levels = {
	cap = 10,
	-- The total XP that each level needs.
	xp = { 0, 30, 70, 120, 180, 250, 330, 420, 520, 630 },
	-- Stats at each level, by unit.
	stats = {
		fighter = {
			{ hp = 120, att = 14, def = 10, mag = 8, res = 8, spd = 11 },
			{ hp = 135, att = 16, def = 11, mag = 9, res = 9, spd = 11 },
			{ hp = 150, att = 18, def = 12, mag = 10, res = 10, spd = 12 },
			{ hp = 165, att = 20, def = 13, mag = 11, res = 11, spd = 12 },
			{ hp = 180, att = 22, def = 14, mag = 12, res = 12, spd = 13 },
			{ hp = 195, att = 24, def = 15, mag = 13, res = 13, spd = 13 },
			{ hp = 210, att = 26, def = 16, mag = 14, res = 14, spd = 14 },
			{ hp = 225, att = 28, def = 17, mag = 15, res = 15, spd = 14 },
			{ hp = 240, att = 30, def = 18, mag = 16, res = 16, spd = 15 },
			{ hp = 260, att = 32, def = 19, mag = 17, res = 17, spd = 15 },
		},
		archer = {
			{ hp = 106, att = 13, def = 6, mag = 6, res = 8, spd = 14 },
			{ hp = 118, att = 15, def = 7, mag = 7, res = 9, spd = 14 },
			{ hp = 130, att = 17, def = 8, mag = 8, res = 10, spd = 15 },
			{ hp = 142, att = 19, def = 9, mag = 9, res = 11, spd = 15 },
			{ hp = 154, att = 21, def = 10, mag = 10, res = 12, spd = 16 },
			{ hp = 166, att = 23, def = 11, mag = 11, res = 13, spd = 16 },
			{ hp = 178, att = 25, def = 12, mag = 12, res = 14, spd = 17 },
			{ hp = 190, att = 27, def = 13, mag = 13, res = 15, spd = 17 },
			{ hp = 202, att = 29, def = 14, mag = 14, res = 16, spd = 18 },
			{ hp = 218, att = 31, def = 15, mag = 15, res = 17, spd = 18 },
		},
		mage = {
			{ hp = 85, att = 5, def = 5, mag = 18, res = 14, spd = 10 },
			{ hp = 95, att = 5, def = 6, mag = 20, res = 15, spd = 10 },
			{ hp = 105, att = 6, def = 7, mag = 22, res = 16, spd = 11 },
			{ hp = 115, att = 6, def = 8, mag = 24, res = 17, spd = 11 },
			{ hp = 125, att = 7, def = 9, mag = 26, res = 18, spd = 12 },
			{ hp = 135, att = 7, def = 10, mag = 28, res = 19, spd = 12 },
			{ hp = 145, att = 8, def = 11, mag = 30, res = 20, spd = 13 },
			{ hp = 155, att = 8, def = 12, mag = 32, res = 21, spd = 13 },
			{ hp = 165, att = 9, def = 13, mag = 34, res = 22, spd = 14 },
			{ hp = 180, att = 9, def = 14, mag = 37, res = 23, spd = 14 },
		},
		cleric = {
			{ hp = 111, att = 11, def = 9, mag = 12, res = 12, spd = 9 },
			{ hp = 123, att = 12, def = 10, mag = 14, res = 13, spd = 9 },
			{ hp = 135, att = 13, def = 11, mag = 16, res = 14, spd = 10 },
			{ hp = 147, att = 14, def = 12, mag = 18, res = 15, spd = 10 },
			{ hp = 159, att = 15, def = 13, mag = 20, res = 16, spd = 11 },
			{ hp = 171, att = 16, def = 14, mag = 22, res = 17, spd = 11 },
			{ hp = 183, att = 17, def = 15, mag = 24, res = 18, spd = 12 },
			{ hp = 195, att = 18, def = 16, mag = 26, res = 19, spd = 12 },
			{ hp = 207, att = 19, def = 17, mag = 28, res = 20, spd = 13 },
			{ hp = 222, att = 20, def = 18, mag = 30, res = 21, spd = 13 },
		},
	},
}

-- The party, in slot order: each member's key in a battle's setup, its unit, and the class a player picks to play it
-- (the player attribute Class; Adventure/Classes). The fighter keeps the key "hero" that v1 gave the party's only
-- member; on screen the fighter is the Warrior and the mage the Wizard.
BattleData.party = {
	{ key = "hero", unit = "fighter", class = "warrior" },
	{ key = "archer", unit = "archer", class = "archer" },
	{ key = "mage", unit = "mage", class = "wizard" },
	{ key = "cleric", unit = "cleric", class = "cleric" },
}

BattleData.units = {
	fighter = {
		name = "Warrior",
		sprite = "warrior",
		level = 3,
		stats = BattleData.levels.stats.fighter[3],
		shields = 0,
		weak = {},
		resist = {},
		skills = { "attack", "cleave", "dash_strike", "ember_slash", "knives", "war_cry", "defend", "flee" },
		-- The skill that fires by itself when this unit parries every hit of one enemy action.
		counter = "counter",
		ai = {},
		rewards = { xp = 0, gold = 0, drops = {} },
	},
	archer = {
		name = "Archer",
		sprite = "archer",
		level = 3,
		stats = BattleData.levels.stats.archer[3],
		shields = 0,
		weak = {},
		resist = {},
		skills = { "archer_shot", "volley", "piercing_arrow", "arrow_rain", "hawk_eye", "defend", "flee" },
		counter = "archer_counter",
		ai = {},
		rewards = { xp = 0, gold = 0, drops = {} },
	},
	mage = {
		name = "Wizard",
		sprite = "wizard",
		level = 3,
		stats = BattleData.levels.stats.mage[3],
		shields = 0,
		weak = {},
		resist = {},
		skills = { "mage_bolt", "frost_lance", "thunder", "arcane_burst", "mana_ward", "defend", "flee" },
		counter = "mage_counter",
		ai = {},
		rewards = { xp = 0, gold = 0, drops = {} },
	},
	cleric = {
		name = "Cleric",
		sprite = "cleric",
		level = 3,
		stats = BattleData.levels.stats.cleric[3],
		shields = 0,
		weak = {},
		resist = {},
		skills = { "cleric_strike", "heal", "prayer", "holy_light", "blessing", "revive", "defend", "flee" },
		counter = "cleric_counter",
		ai = {},
		rewards = { xp = 0, gold = 0, drops = {} },
	},
	goblin_melee = {
		name = "Goblin",
		sprite = "goblin_club",
		level = 2,
		stats = { hp = 80, att = 18, def = 8, mag = 4, res = 6, spd = 12 },
		shields = 3,
		weak = { DAMAGE_TYPES.MAGIC, DAMAGE_TYPES.RANGED },
		resist = {},
		skills = { "goblin_combo", "goblin_dash", "goblin_feint" },
		ai = { goblin_combo = 5, goblin_dash = 3, goblin_feint = 2 },
		rewards = { xp = 22, gold = 12, drops = { { item = "goblin_crest", chance = 0.5 } } },
	},
	goblin_mage = {
		name = "Goblin Mage",
		sprite = "goblin_mage",
		level = 3,
		stats = { hp = 100, att = 6, def = 6, mag = 21, res = 12, spd = 9 },
		shields = 2,
		weak = { DAMAGE_TYPES.MELEE },
		resist = { [DAMAGE_TYPES.MAGIC] = 0.25 },
		skills = { "mage_fireball", "mage_rainfire" },
		ai = { mage_fireball = 6, mage_rainfire = 4 },
		rewards = { xp = 30, gold = 18, drops = { { item = "herb", chance = 0.6 } } },
	},
	-- The tome thieves' bowman. It draws as the club goblin (there are no goblin_bow sheets). Like every foe skill, its
	-- arrows strike one party member.
	goblin_archer = {
		name = "Goblin Archer",
		sprite = "goblin_bow",
		level = 2,
		stats = { hp = 80, att = 18, def = 6, mag = 4, res = 8, spd = 14 },
		shields = 3,
		weak = { DAMAGE_TYPES.MELEE, DAMAGE_TYPES.MAGIC },
		resist = {},
		skills = { "goblin_arrows", "goblin_long_shot" },
		ai = { goblin_arrows = 6, goblin_long_shot = 4 },
		rewards = { xp = 22, gold = 14, drops = { { item = "goblin_crest", chance = 0.5 } } },
	},
}

-- Targets: "enemy" and "hero" are one living foe of the user ("hero" is the old name, from the enemies' side),
-- "enemies" every living foe, "self" the user, "ally" one living ally (the user included), "allies" every living
-- ally and "fallen" one KO'd ally. Each hit of a skill with `restore` restores HP instead of dealing damage:
-- "heal" gives power x the user's Mag, "revive" brings a KO'd ally back with power x its max HP. `pierce` is the
-- share of the target's Def that the skill's hits ignore. `text` is the party's one line in the command menu.
--
-- fx cues: `at` is when the book starts, in seconds from the action's start; `on` is where it plays: `actor`, or
-- `target`, on each of the plan's targets; a book `on = CUE_PLACES.BETWEEN` moves from the actor to each target over
-- `travel` seconds; `hit = k` ties a cue to the action's k-th hit, so a plan that leaves that hit out leaves the
-- cue out too; `hold` loops the book for that many seconds, `feet` plays it at the unit's feet and `behind` behind
-- the unit; `point` plays it on a named point of the unit's sprite (BattlePoses `points`: the head of a staff) in
-- place of the unit's middle, and a book that flies from the actor leaves from that point. `clips` lists every clip
-- change, and `clip` is the first. A clip with `hit = k` is the swing of the action's k-th hit, and that hit owns it:
-- on the presser's screen the unit holds the clip's wind-up (the frame before the pose's `impactAt`), and the clip
-- plays from its contact frame as the hit's outcome shows, at the press that decides it or as the timing bar's line
-- leaves the zone (BattleClient). The warrior's skills are the example. To give another unit's swing to its hit: set
-- the pose's `impactAt` to the start of its contact frame (BattlePoses), add `hit = k` to the clip, and time the clip
-- so that it starts before its hit's zone opens and after the zone of the hit before it has closed (hit.at +
-- beats.good), because a unit holds one wind-up at a time. A clip without `hit` plays on the timeline, as the
-- cleric's mace does. Camera cues: none, actor (punch in on the actor), target (punch in on the target), wide (pull
-- back to the whole stage).
BattleData.skills = {
	attack = {
		name = "Attack",
		text = "Three sword swings. Press on each beat.",
		kind = SKILL_KINDS.ATTACK,
		type = DAMAGE_TYPES.MELEE,
		target = TARGETS.ENEMY,
		cooldown = 0,
		hits = {
			{ at = 0.45, power = 0.9, shields = 1 },
			{ at = 0.87, power = 0.9, shields = 1 },
			{ at = 1.36, power = 1.2, shields = 1 },
		},
		beats = BEATS,
		cues = {
			clip = "step",
			clips = {
				{ at = 0, clip = "step" },
				{ at = 0.28, clip = "attack1", hit = 1 },
				{ at = 0.7, clip = "attack2", hit = 2 },
				{ at = 1.16, clip = "attack3", hit = 3 },
			},
			duration = 1.9,
			fx = {
				{ at = 0.4, book = "slash_1", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 0.82, book = "slash_2", on = CUE_PLACES.TARGET, hit = 2 },
				{ at = 1.31, book = "slash_3", on = CUE_PLACES.TARGET, hit = 3 },
			},
			camera = "target",
			sound = "sword_combo",
		},
	},
	cleave = {
		name = "Heavy Cleave",
		text = "One heavy two-handed blow.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MELEE,
		target = TARGETS.ENEMY,
		cooldown = 2,
		hits = { { at = 0.95, power = 3.6, shields = 2 } },
		beats = BEATS,
		cues = {
			clip = "step",
			clips = { { at = 0, clip = "step" }, { at = 0.35, clip = "heavy", hit = 1 } },
			duration = 1.6,
			fx = { { at = 0.88, book = "cleave", on = CUE_PLACES.TARGET, hit = 1 } },
			camera = "target",
			sound = "sword_heavy",
		},
	},
	dash_strike = {
		name = "Dash Strike",
		text = "Dash in and strike; the foe's next turn comes later.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MELEE,
		target = TARGETS.ENEMY,
		cooldown = 2,
		hits = { { at = 0.42, power = 2, shields = 1 } },
		beats = BEATS,
		effect = { delay = 1 },
		cues = {
			clip = "step",
			clips = { { at = 0, clip = "step" }, { at = 0.22, clip = "attack2", hit = 1 } },
			duration = 1.2,
			fx = {
				{ at = 0.05, book = "dash_streak", on = CUE_PLACES.BETWEEN, travel = 0.35 },
				{ at = 0.42, book = "dash_x", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "dash",
		},
	},
	ember_slash = {
		name = "Ember Slash",
		text = "Two fire-lit slashes that deal Magic damage.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MAGIC,
		target = TARGETS.ENEMY,
		cooldown = 2,
		hits = {
			{ at = 0.72, power = 1.5, shields = 1 },
			{ at = 1.15, power = 1.5, shields = 1 },
		},
		beats = BEATS,
		cues = {
			clip = "cast",
			clips = {
				{ at = 0, clip = "cast" },
				{ at = 0.55, clip = "attack2", hit = 1 },
				{ at = 0.98, clip = "attack3", hit = 2 },
			},
			duration = 1.7,
			fx = {
				{ at = 0.67, book = "ember_slash", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 1.1, book = "ember_slash", on = CUE_PLACES.TARGET, hit = 2 },
			},
			camera = "target",
			sound = "ember",
		},
	},
	knives = {
		name = "Throwing Knives",
		text = "Three thrown knives that deal Ranged damage.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.RANGED,
		target = TARGETS.ENEMY,
		cooldown = 2,
		hits = {
			{ at = 0.5, power = 0.6, shields = 1 },
			{ at = 0.86, power = 0.6, shields = 1 },
			{ at = 1.22, power = 0.6, shields = 1 },
		},
		beats = BEATS,
		cues = {
			clip = "throw",
			clips = { { at = 0, clip = "throw" }, { at = 0.36, clip = "throw" }, { at = 0.72, clip = "throw" } },
			duration = 1.7,
			fx = {
				{ at = 0.3, book = "knife", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 1 },
				{ at = 0.5, book = "knife_hit", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 0.66, book = "knife", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 2 },
				{ at = 0.86, book = "knife_hit", on = CUE_PLACES.TARGET, hit = 2 },
				{ at = 1.02, book = "knife", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 3 },
				{ at = 1.22, book = "knife_hit", on = CUE_PLACES.TARGET, hit = 3 },
			},
			camera = "target",
			sound = "knife_throw",
		},
	},
	war_cry = {
		name = "War Cry",
		text = "Attack x1.3 for your next 3 turns.",
		kind = SKILL_KINDS.SKILL,
		target = TARGETS.SELF,
		cooldown = 4,
		hits = {},
		effect = { buff = { stat = STATS.ATT, mult = 1.3, turns = 3 } },
		effectAt = 0.6,
		cues = {
			clip = "cast",
			clips = { { at = 0, clip = "cast" } },
			duration = 1.3,
			fx = { { at = 0.15, book = "war_cry", on = CUE_PLACES.ACTOR } },
			camera = "actor",
			sound = "war_cry",
		},
	},
	defend = {
		name = "Defend",
		text = "Halve damage until your next turn; wider parries.",
		kind = SKILL_KINDS.DEFEND,
		target = TARGETS.SELF,
		cooldown = 0,
		hits = {},
		-- Until the user's next turn: damage taken x taken, parry windows x parry.
		effect = { guard = { taken = 0.5, parry = 1.5 } },
		effectAt = 0.2,
		cues = {
			clip = "parry",
			clips = { { at = 0, clip = "parry" } },
			duration = 0.6,
			fx = {},
			camera = "none",
			sound = "guard",
		},
	},
	flee = {
		name = "Flee",
		text = "Run from the battle.",
		kind = SKILL_KINDS.FLEE,
		target = TARGETS.SELF,
		cooldown = 0,
		hits = {},
		cues = {
			clip = "dodge",
			clips = { { at = 0, clip = "dodge" } },
			duration = 1,
			fx = { { at = 0.1, book = "dodge_dust", on = CUE_PLACES.ACTOR } },
			camera = "wide",
			sound = "flee",
		},
	},
	-- Using an item: the item's own effect, with these cues.
	item = {
		name = "Item",
		kind = SKILL_KINDS.ITEM,
		target = TARGETS.SELF,
		cooldown = 0,
		hits = {},
		effectAt = 0.55,
		cues = {
			clip = "cast",
			clips = { { at = 0, clip = "cast" } },
			duration = 1.1,
			fx = { { at = 0.35, book = "potion_pop", on = CUE_PLACES.ACTOR } },
			camera = "actor",
			sound = "potion",
		},
	},
	-- Not in any menu: it fires by itself (a unit's `counter`). Its hit is untimed.
	counter = {
		name = "Counter",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MELEE,
		target = TARGETS.ENEMY,
		cooldown = 0,
		hits = { { at = 0.15, power = 1.5, shields = 1 } },
		cues = {
			clip = "attack3",
			clips = { { at = 0, clip = "attack3" } },
			duration = 0.8,
			fx = { { at = 0.1, book = "counter_slash", on = CUE_PLACES.TARGET, hit = 1 } },
			camera = "target",
			sound = "counter",
		},
	},
	goblin_combo = {
		name = "Claymore Combo",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MELEE,
		target = TARGETS.HERO,
		cooldown = 0,
		hits = {
			{ at = 0.7, power = 0.7, shields = 0 },
			{ at = 1.1, power = 0.7, shields = 0 },
			{ at = 1.75, power = 1, shields = 0 },
		},
		windows = WINDOWS,
		cues = {
			clip = "windup",
			clips = {
				{ at = 0, clip = "windup" },
				{ at = 0.62, clip = "strike" },
				{ at = 0.86, clip = "windup" },
				{ at = 1.02, clip = "strike" },
				{ at = 1.36, clip = "windup" },
				{ at = 1.67, clip = "strike" },
			},
			duration = 2.3,
			fx = {
				{ at = 0, book = "goblin_dust", on = CUE_PLACES.ACTOR },
				{ at = 0.66, book = "goblin_slash", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 1.06, book = "goblin_slash", on = CUE_PLACES.TARGET, hit = 2 },
				{ at = 1.71, book = "goblin_slash", on = CUE_PLACES.TARGET, hit = 3 },
			},
			camera = "target",
			sound = "goblin_swing",
		},
	},
	goblin_dash = {
		name = "Dash Strike",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MELEE,
		target = TARGETS.HERO,
		cooldown = 2,
		hits = { { at = 1.55, power = 2, shields = 0 } },
		windows = WINDOWS,
		cues = {
			clip = "windup",
			clips = { { at = 0, clip = "windup" }, { at = 1.4, clip = "strike" } },
			duration = 2.2,
			fx = {
				{ at = 0.95, book = "glint", on = CUE_PLACES.ACTOR },
				{ at = 1.25, book = "goblin_dust", on = CUE_PLACES.BETWEEN, travel = 0.3 },
				{ at = 1.5, book = "goblin_slash", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "goblin_dash",
		},
	},
	-- Wild Swing: a strike pose at the combo's first-hit time that stops short (the bait), then the real hit.
	goblin_feint = {
		name = "Wild Swing",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MELEE,
		target = TARGETS.HERO,
		cooldown = 2,
		hits = { { at = 1.6, power = 1.4, shields = 0 } },
		windows = WINDOWS,
		cues = {
			clip = "windup",
			clips = {
				{ at = 0, clip = "windup" },
				{ at = 0.62, clip = "strike" },
				{ at = 0.8, clip = "windup" },
				{ at = 1.52, clip = "strike" },
			},
			duration = 2.2,
			-- The false blow's time: the timing bar's line stops short of its zone then (TimingBar).
			bait = 0.62,
			fx = {
				{ at = 0.62, book = "goblin_dust", on = CUE_PLACES.ACTOR },
				{ at = 1.56, book = "goblin_slash", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "goblin_feint",
		},
	},
	mage_fireball = {
		name = "Fireball",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MAGIC,
		target = TARGETS.HERO,
		cooldown = 0,
		hits = { { at = 1.45, power = 1.5, shields = 0 } },
		windows = WINDOWS,
		cues = {
			clip = "cast",
			clips = { { at = 0, clip = "cast" }, { at = 0.8, clip = "strike" } },
			duration = 2,
			-- The casting circle, its sigil, rising runes and the gathering charge hold until the ball flies.
			fx = {
				{ at = 0, book = "summon_circle_floor", on = CUE_PLACES.ACTOR, hold = 0.9 },
				{ at = 0, book = "rune_motes", on = CUE_PLACES.ACTOR, hold = 0.9, feet = true },
				{ at = 0.05, book = "summon_sigil", on = CUE_PLACES.ACTOR, hold = 0.8, behind = true },
				{ at = 0, book = "mage_charge_big", on = CUE_PLACES.ACTOR, hold = 0.85, point = "staff" },
				{ at = 0.85, book = "fireball_big", on = CUE_PLACES.BETWEEN, travel = 0.6, hit = 1, point = "staff" },
				{ at = 1.45, book = "fire_burst_big", on = CUE_PLACES.TARGET, hit = 1, feet = true },
			},
			camera = "target",
			sound = "fire_cast",
		},
	},
	-- Rain Fire: 5 to 7 hits (the AI picks the count); the rhythm runs in pairs and a triple.
	mage_rainfire = {
		name = "Rain Fire",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MAGIC,
		target = TARGETS.HERO,
		cooldown = 3,
		hits = {
			{ at = 1.2, power = 0.45, shields = 0 },
			{ at = 1.58, power = 0.45, shields = 0 },
			{ at = 2.1, power = 0.45, shields = 0 },
			{ at = 2.48, power = 0.45, shields = 0 },
			{ at = 2.86, power = 0.45, shields = 0 },
			{ at = 3.4, power = 0.45, shields = 0 },
			{ at = 3.78, power = 0.45, shields = 0 },
		},
		hitCount = { min = 5, max = 7 },
		-- The AI does not pick it before the user's own turn number aiFromTurn.
		aiFromTurn = 2,
		windows = WINDOWS,
		cues = {
			clip = "cast",
			clips = { { at = 0, clip = "cast" } },
			duration = 4.4,
			fx = {
				{ at = 0, book = "summon_circle_floor", on = CUE_PLACES.ACTOR, hold = 4 },
				{ at = 0, book = "rune_motes", on = CUE_PLACES.ACTOR, hold = 4, feet = true },
				{ at = 0.05, book = "summon_sigil", on = CUE_PLACES.ACTOR, hold = 0.85, behind = true },
				{ at = 0, book = "mage_charge_big", on = CUE_PLACES.ACTOR, hold = 0.85, point = "staff" },
				{ at = 0.9, book = "rainfire_drop", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 1.28, book = "rainfire_drop", on = CUE_PLACES.TARGET, hit = 2 },
				{ at = 1.8, book = "rainfire_drop", on = CUE_PLACES.TARGET, hit = 3 },
				{ at = 2.18, book = "rainfire_drop", on = CUE_PLACES.TARGET, hit = 4 },
				{ at = 2.56, book = "rainfire_drop", on = CUE_PLACES.TARGET, hit = 5 },
				{ at = 3.1, book = "rainfire_drop", on = CUE_PLACES.TARGET, hit = 6 },
				{ at = 3.48, book = "rainfire_drop", on = CUE_PLACES.TARGET, hit = 7 },
			},
			camera = "wide",
			sound = "rainfire",
		},
	},
	-- The goblin archer: two quick arrows, or one heavy arrow after a long draw that a glint gives away.
	goblin_arrows = {
		name = "Rusty Arrows",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.RANGED,
		target = TARGETS.HERO,
		cooldown = 0,
		hits = {
			{ at = 0.9, power = 0.8, shields = 0 },
			{ at = 1.3, power = 0.8, shields = 0 },
		},
		windows = WINDOWS,
		cues = {
			clip = "windup",
			clips = {
				{ at = 0, clip = "windup" },
				{ at = 0.75, clip = "strike" },
				{ at = 1, clip = "windup" },
				{ at = 1.15, clip = "strike" },
			},
			duration = 1.9,
			fx = {
				{ at = 0.75, book = "arrow_shot", on = CUE_PLACES.BETWEEN, travel = 0.15, hit = 1 },
				{ at = 0.9, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 1.15, book = "arrow_shot", on = CUE_PLACES.BETWEEN, travel = 0.15, hit = 2 },
				{ at = 1.3, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 2 },
			},
			camera = "target",
			sound = "knife_throw",
		},
	},
	goblin_long_shot = {
		name = "Long Shot",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.RANGED,
		target = TARGETS.HERO,
		cooldown = 2,
		hits = { { at = 1.6, power = 2, shields = 0 } },
		windows = WINDOWS,
		cues = {
			clip = "windup",
			clips = { { at = 0, clip = "windup" }, { at = 1.4, clip = "strike" } },
			duration = 2.3,
			fx = {
				{ at = 0, book = "bow_charge", on = CUE_PLACES.ACTOR, hold = 1.2 },
				{ at = 1, book = "glint", on = CUE_PLACES.ACTOR },
				{ at = 1.4, book = "piercing_arrow", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 1 },
				{ at = 1.6, book = "pierce_burst", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "knife_throw",
		},
	},

	-- The archer: Ranged, quick hits that take shields.
	archer_shot = {
		name = "Bow Shot",
		text = "Two arrows. Press on each beat.",
		kind = SKILL_KINDS.ATTACK,
		type = DAMAGE_TYPES.RANGED,
		target = TARGETS.ENEMY,
		cooldown = 0,
		hits = {
			{ at = 0.5, power = 1, shields = 1 },
			{ at = 0.95, power = 1.2, shields = 1 },
		},
		beats = BEATS,
		cues = {
			clip = "attack1",
			clips = { { at = 0, clip = "attack1" }, { at = 0.45, clip = "attack2" } },
			duration = 1.6,
			fx = {
				{ at = 0.3, book = "arrow_shot", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 1 },
				{ at = 0.5, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 0.75, book = "arrow_shot", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 2 },
				{ at = 0.95, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 2 },
			},
			camera = "target",
			sound = "knife_throw",
		},
	},
	volley = {
		name = "Volley",
		text = "Five quick arrows at one foe.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.RANGED,
		target = TARGETS.ENEMY,
		cooldown = 2,
		hits = {
			{ at = 0.45, power = 0.45, shields = 1 },
			{ at = 0.75, power = 0.45, shields = 1 },
			{ at = 1.05, power = 0.45, shields = 1 },
			{ at = 1.35, power = 0.45, shields = 1 },
			{ at = 1.65, power = 0.45, shields = 1 },
		},
		beats = BEATS,
		cues = {
			clip = "volley",
			clips = {
				{ at = 0, clip = "volley" },
				{ at = 0.3, clip = "volley" },
				{ at = 0.6, clip = "volley" },
				{ at = 0.9, clip = "volley" },
				{ at = 1.2, clip = "volley" },
			},
			duration = 2.2,
			fx = {
				{ at = 0, book = "bow_charge", on = CUE_PLACES.ACTOR },
				{ at = 0.25, book = "volley_arrows", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 1 },
				{ at = 0.45, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 0.55, book = "volley_arrows", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 2 },
				{ at = 0.75, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 2 },
				{ at = 0.85, book = "volley_arrows", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 3 },
				{ at = 1.05, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 3 },
				{ at = 1.15, book = "volley_arrows", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 4 },
				{ at = 1.35, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 4 },
				{ at = 1.45, book = "volley_arrows", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 5 },
				{ at = 1.65, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 5 },
			},
			camera = "target",
			sound = "knife_throw",
		},
	},
	-- One heavy shot after a long draw: it ignores half of the target's Def, and its Perfect window is narrower than
	-- a normal beat's.
	piercing_arrow = {
		name = "Piercing Arrow",
		text = "One arrow that ignores half of Def. A narrow Perfect.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.RANGED,
		target = TARGETS.ENEMY,
		cooldown = 2,
		hits = { { at = 1.1, power = 3.2, shields = 1 } },
		pierce = 0.5,
		beats = { perfect = 0.035, good = BEATS.good },
		cues = {
			clip = "heavy",
			clips = { { at = 0, clip = "heavy" }, { at = 0.7, clip = "attack3" } },
			duration = 1.8,
			fx = {
				{ at = 0, book = "bow_charge", on = CUE_PLACES.ACTOR, hold = 0.8 },
				{ at = 0.85, book = "piercing_arrow", on = CUE_PLACES.BETWEEN, travel = 0.25, hit = 1 },
				{ at = 1.1, book = "pierce_burst", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "knife_throw",
		},
	},
	arrow_rain = {
		name = "Arrow Rain",
		text = "Arrows fall on every foe, three times.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.RANGED,
		target = TARGETS.ENEMIES,
		cooldown = 4,
		hits = {
			{ at = 1, power = 0.5, shields = 1 },
			{ at = 1.35, power = 0.5, shields = 1 },
			{ at = 1.7, power = 0.5, shields = 1 },
		},
		beats = BEATS,
		cues = {
			clip = "heavy",
			clips = { { at = 0, clip = "heavy" }, { at = 0.15, clip = "cast_big" } },
			duration = 2.4,
			fx = {
				{ at = 0, book = "bow_charge", on = CUE_PLACES.ACTOR, hold = 0.45 },
				{ at = 0.8, book = "arrow_rain", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 1, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 1.15, book = "arrow_rain", on = CUE_PLACES.TARGET, hit = 2 },
				{ at = 1.35, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 2 },
				{ at = 1.5, book = "arrow_rain", on = CUE_PLACES.TARGET, hit = 3 },
				{ at = 1.7, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 3 },
			},
			camera = "wide",
			sound = "knife_throw",
		},
	},
	hawk_eye = {
		name = "Hawk Eye",
		text = "Attack x1.5 for your next 2 turns.",
		kind = SKILL_KINDS.SKILL,
		target = TARGETS.SELF,
		cooldown = 4,
		hits = {},
		effect = { buff = { stat = STATS.ATT, mult = 1.5, turns = 2 } },
		effectAt = 0.6,
		cues = {
			clip = "cast",
			clips = { { at = 0, clip = "cast" } },
			duration = 1.3,
			fx = {
				{ at = 0, book = "bow_charge", on = CUE_PLACES.ACTOR, hold = 0.5 },
				{ at = 0.4, book = "hawk_eye_aura", on = CUE_PLACES.ACTOR },
			},
			camera = "actor",
			sound = "knife_throw",
		},
	},
	archer_counter = {
		name = "Counter Shot",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.RANGED,
		target = TARGETS.ENEMY,
		cooldown = 0,
		hits = { { at = 0.15, power = 1.2, shields = 1 } },
		cues = {
			clip = "counter_shot",
			clips = { { at = 0.03, clip = "counter_shot" } },
			duration = 0.8,
			fx = {
				{ at = 0.03, book = "arrow_shot", on = CUE_PLACES.BETWEEN, travel = 0.12, hit = 1 },
				{ at = 0.15, book = "arrow_hit", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "knife_throw",
		},
	},

	-- The mage: Magic on the user's high Mag.
	mage_bolt = {
		name = "Arcane Bolt",
		text = "Two arcane bolts. Press on each beat.",
		kind = SKILL_KINDS.ATTACK,
		type = DAMAGE_TYPES.MAGIC,
		target = TARGETS.ENEMY,
		cooldown = 0,
		hits = {
			{ at = 0.55, power = 0.9, shields = 1 },
			{ at = 1, power = 1.1, shields = 1 },
		},
		beats = BEATS,
		cues = {
			clip = "cast",
			clips = { { at = 0, clip = "cast" }, { at = 0.35, clip = "attack1" }, { at = 0.8, clip = "attack2" } },
			duration = 1.6,
			fx = {
				{ at = 0, book = "mage_cast_glow", on = CUE_PLACES.ACTOR, hold = 0.35 },
				{ at = 0.35, book = "arcane_bolt", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 1 },
				{ at = 0.55, book = "arcane_hit", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 0.8, book = "arcane_bolt", on = CUE_PLACES.BETWEEN, travel = 0.2, hit = 2 },
				{ at = 1, book = "arcane_hit", on = CUE_PLACES.TARGET, hit = 2 },
			},
			camera = "target",
			sound = "fire_cast",
		},
	},
	frost_lance = {
		name = "Frost Lance",
		text = "Two ice spears at one foe.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MAGIC,
		target = TARGETS.ENEMY,
		cooldown = 2,
		hits = {
			{ at = 0.8, power = 1.5, shields = 1 },
			{ at = 1.15, power = 1.5, shields = 1 },
		},
		beats = BEATS,
		cues = {
			clip = "cast",
			clips = { { at = 0, clip = "cast" }, { at = 0.55, clip = "attack1" }, { at = 0.9, clip = "attack2" } },
			duration = 1.8,
			fx = {
				{ at = 0, book = "mage_cast_glow", on = CUE_PLACES.ACTOR, hold = 0.55 },
				{ at = 0.55, book = "frost_lance", on = CUE_PLACES.BETWEEN, travel = 0.25, hit = 1 },
				{ at = 0.8, book = "frost_burst", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 0.9, book = "frost_lance", on = CUE_PLACES.BETWEEN, travel = 0.25, hit = 2 },
				{ at = 1.15, book = "frost_burst", on = CUE_PLACES.TARGET, hit = 2 },
			},
			camera = "target",
			sound = "fire_cast",
		},
	},
	thunder = {
		name = "Thunder",
		text = "Lightning strikes every foe.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MAGIC,
		target = TARGETS.ENEMIES,
		cooldown = 3,
		hits = { { at = 1.1, power = 1.6, shields = 1 } },
		beats = BEATS,
		cues = {
			clip = "cast_big",
			clips = { { at = 0, clip = "cast_big" } },
			duration = 2,
			fx = {
				{ at = 0, book = "arcane_circle_floor", on = CUE_PLACES.ACTOR, hold = 1.1 },
				{ at = 0, book = "mage_cast_glow", on = CUE_PLACES.ACTOR, hold = 0.9 },
				{ at = 0.95, book = "thunder_strike", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "wide",
			sound = "fire_cast",
		},
	},
	arcane_burst = {
		name = "Arcane Burst",
		text = "A great arcane blast that breaks two shields.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MAGIC,
		target = TARGETS.ENEMY,
		cooldown = 4,
		hits = { { at = 1.4, power = 4, shields = 2 } },
		beats = BEATS,
		cues = {
			clip = "cast_big",
			clips = { { at = 0, clip = "cast_big" }, { at = 1.15, clip = "attack3" } },
			duration = 2.2,
			fx = {
				{ at = 0, book = "arcane_circle_floor", on = CUE_PLACES.ACTOR, hold = 1.3 },
				{ at = 0, book = "mage_cast_glow", on = CUE_PLACES.ACTOR, hold = 1.15 },
				{ at = 1.15, book = "arcane_bolt", on = CUE_PLACES.BETWEEN, travel = 0.25, hit = 1 },
				{ at = 1.4, book = "arcane_hit", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "fire_cast",
		},
	},
	mana_ward = {
		name = "Mana Ward",
		text = "Res x2 for every ally for 2 turns.",
		kind = SKILL_KINDS.SKILL,
		target = TARGETS.ALLIES,
		cooldown = 4,
		hits = {},
		effect = { buff = { stat = STATS.RES, mult = 2, turns = 2 } },
		effectAt = 0.7,
		cues = {
			clip = "cast",
			clips = { { at = 0, clip = "cast" } },
			duration = 1.5,
			fx = {
				{ at = 0, book = "arcane_circle_floor", on = CUE_PLACES.ACTOR, hold = 0.8 },
				{ at = 0.55, book = "mana_ward_aura", on = CUE_PLACES.TARGET },
			},
			camera = "wide",
			sound = "fire_cast",
		},
	},
	mage_counter = {
		name = "Counter Spark",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MAGIC,
		target = TARGETS.ENEMY,
		cooldown = 0,
		hits = { { at = 0.15, power = 1.2, shields = 1 } },
		cues = {
			clip = "attack1",
			clips = { { at = 0.03, clip = "attack1" } },
			duration = 0.8,
			fx = {
				{ at = 0.03, book = "arcane_bolt", on = CUE_PLACES.BETWEEN, travel = 0.12, hit = 1 },
				{ at = 0.15, book = "arcane_hit", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "fire_cast",
		},
	},

	-- The cleric: heals and wards on the user's Mag, a mace, and Holy Light.
	cleric_strike = {
		name = "Mace Strike",
		text = "Two mace blows. Press on each beat.",
		kind = SKILL_KINDS.ATTACK,
		type = DAMAGE_TYPES.MELEE,
		target = TARGETS.ENEMY,
		cooldown = 0,
		hits = {
			{ at = 0.5, power = 1, shields = 1 },
			{ at = 0.95, power = 1.3, shields = 1 },
		},
		beats = BEATS,
		cues = {
			clip = "attack1",
			clips = { { at = 0, clip = "attack1" }, { at = 0.6, clip = "attack2" } },
			duration = 1.6,
			fx = {
				{ at = 0.45, book = "mace_hit", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 0.9, book = "mace_hit", on = CUE_PLACES.TARGET, hit = 2 },
			},
			camera = "target",
			sound = "sword_heavy",
		},
	},
	heal = {
		name = "Heal",
		text = "Restore one ally's HP. A Perfect heals more.",
		kind = SKILL_KINDS.SKILL,
		target = TARGETS.ALLY,
		cooldown = 2,
		hits = { { at = 0.95, power = 3, shields = 0 } },
		restore = RESTORES.HEAL,
		beats = BEATS,
		cues = {
			clip = "pray",
			clips = { { at = 0, clip = "pray" }, { at = 0.7, clip = "cast" } },
			duration = 1.8,
			fx = {
				{ at = 0, book = "sanctuary_floor", on = CUE_PLACES.ACTOR, hold = 0.95 },
				{ at = 0.8, book = "heal_light", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "heal",
		},
	},
	prayer = {
		name = "Prayer",
		text = "Restore every ally's HP a little.",
		kind = SKILL_KINDS.SKILL,
		target = TARGETS.ALLIES,
		cooldown = 3,
		hits = { { at = 1.1, power = 1.6, shields = 0 } },
		restore = RESTORES.HEAL,
		beats = BEATS,
		cues = {
			clip = "pray",
			clips = { { at = 0, clip = "pray" } },
			duration = 2,
			fx = {
				{ at = 0, book = "sanctuary_floor", on = CUE_PLACES.ACTOR, hold = 1.1 },
				{ at = 0.9, book = "prayer_ring_floor", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "wide",
			sound = "heal",
		},
	},
	holy_light = {
		name = "Holy Light",
		text = "A pillar of holy light on one foe.",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MAGIC,
		target = TARGETS.ENEMY,
		cooldown = 2,
		hits = { { at = 1, power = 2.6, shields = 1 } },
		beats = BEATS,
		cues = {
			clip = "cast",
			clips = { { at = 0, clip = "cast" } },
			duration = 1.8,
			fx = {
				{ at = 0.7, book = "holy_pillar", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 1, book = "holy_burst", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "heal",
		},
	},
	blessing = {
		name = "Blessing",
		text = "Def x2 for every ally for 2 turns.",
		kind = SKILL_KINDS.SKILL,
		target = TARGETS.ALLIES,
		cooldown = 4,
		hits = {},
		effect = { buff = { stat = STATS.DEF, mult = 2, turns = 2 } },
		effectAt = 0.7,
		cues = {
			clip = "pray",
			clips = { { at = 0, clip = "pray" } },
			duration = 1.5,
			fx = {
				{ at = 0, book = "sanctuary_floor", on = CUE_PLACES.ACTOR, hold = 0.8 },
				{ at = 0.55, book = "blessing_aura", on = CUE_PLACES.TARGET },
			},
			camera = "wide",
			sound = "heal",
		},
	},
	revive = {
		name = "Revive",
		text = "Raise a fallen ally with part of its HP.",
		kind = SKILL_KINDS.SKILL,
		target = TARGETS.FALLEN,
		cooldown = 3,
		hits = { { at = 1.3, power = 0.3, shields = 0 } },
		restore = RESTORES.REVIVE,
		beats = BEATS,
		cues = {
			clip = "pray",
			clips = { { at = 0, clip = "pray" }, { at = 1, clip = "cast_big" } },
			duration = 2.2,
			fx = {
				{ at = 0, book = "sanctuary_floor", on = CUE_PLACES.ACTOR, hold = 1.3 },
				{ at = 1, book = "revive_feathers", on = CUE_PLACES.TARGET, hit = 1 },
				{ at = 1.3, book = "heal_light", on = CUE_PLACES.TARGET, hit = 1 },
			},
			camera = "target",
			sound = "heal",
		},
	},
	cleric_counter = {
		name = "Counter Smite",
		kind = SKILL_KINDS.SKILL,
		type = DAMAGE_TYPES.MELEE,
		target = TARGETS.ENEMY,
		cooldown = 0,
		hits = { { at = 0.15, power = 1.4, shields = 1 } },
		cues = {
			clip = "attack3",
			clips = { { at = 0, clip = "attack3" } },
			duration = 0.8,
			fx = { { at = 0.1, book = "mace_hit", on = CUE_PLACES.TARGET, hit = 1 } },
			camera = "target",
			sound = "counter",
		},
	},
}

-- Battle items: the party's stock at the start of a battle (`count`) and the effect of one use.
BattleData.items = {
	potion = { name = "Potion", effect = { heal = 40 }, count = 3, order = 1 },
	hi_potion = { name = "Hi-Potion", effect = { heal = 100 }, count = 1, order = 2 },
}

-- Materials: what enemies drop, what the field's sparkles and chests give, and what the forge's recipes take (the
-- player attribute Materials). `guaranteed`: every participant of a victory finds at least this many, whatever the
-- drops (Adventure/Bag.victory).
BattleData.loot = {
	goblin_crest = { name = "Goblin Crest", guaranteed = 1 },
	herb = { name = "Herb" },
	iron_ore = { name = "Iron Ore" },
}

BattleData.encounters = {
	goblin_band = { "goblin_melee", "goblin_melee", "goblin_mage" },
	-- The goblins that guard the stolen tome's cache in Green Hills.
	tome_thieves = { "goblin_archer", "goblin_melee", "goblin_archer" },
}

-- Gear that the forge makes, one piece for each party unit. A member's gear (setup.party[i].gear) adds its bonus to
-- the stats of the member's level (BattleRules.new).
BattleData.gear = {
	tempered_blade = { name = "Tempered Blade", unit = "fighter", bonus = { att = 4 } },
	ashwood_bow = { name = "Ashwood Bow", unit = "archer", bonus = { att = 3, spd = 1 } },
	runed_staff = { name = "Runed Staff", unit = "mage", bonus = { mag = 4 } },
	silver_censer = { name = "Silver Censer", unit = "cleric", bonus = { mag = 3, res = 2 } },
}

-- The forge's recipes (Adventure/Crafting): each makes one piece of gear from materials (BattleData.loot ids and
-- counts) and gold. `order` is the forge menu's.
BattleData.recipes = {
	tempered_blade = {
		gear = "tempered_blade",
		materials = { goblin_crest = 2, iron_ore = 2, herb = 1 },
		gold = 30,
		order = 1,
	},
	ashwood_bow = {
		gear = "ashwood_bow",
		materials = { goblin_crest = 2, iron_ore = 2, herb = 1 },
		gold = 30,
		order = 2,
	},
	runed_staff = {
		gear = "runed_staff",
		materials = { goblin_crest = 2, iron_ore = 2, herb = 1 },
		gold = 30,
		order = 3,
	},
	silver_censer = {
		gear = "silver_censer",
		materials = { goblin_crest = 2, iron_ore = 2, herb = 1 },
		gold = 30,
		order = 4,
	},
}

-- The names that cues may use: the fighter's clips (heroClips), the clips of the party's other members
-- (partyClips), the enemies' key poses, the effect books (tools/fx), the camera moves and the sounds (each sound
-- name gets its id in GameShared.BattleAudio).
BattleData.cueNames = {
	heroClips = {
		"idle",
		"step",
		"attack1",
		"attack2",
		"attack3",
		"heavy",
		"cast",
		"throw",
		"hurt",
		"dodge",
		"parry",
		"ko",
		"victory",
	},
	partyClips = {
		"idle",
		"attack1",
		"attack2",
		"attack3",
		"volley",
		"counter_shot",
		"heavy",
		"cast",
		"cast_big",
		"pray",
		"hurt",
		"dodge",
		"parry",
		"victory",
		"ko",
	},
	enemyPoses = { "idle", "windup", "strike", "cast", "hurt", "ko" },
	books = {
		"slash_1",
		"slash_2",
		"slash_3",
		"cleave",
		"dash_x",
		"dash_streak",
		"ember_slash",
		"knife",
		"knife_hit",
		"war_cry",
		"hit_spark",
		"hit_crit",
		"parry_flash",
		"perfect_glint",
		"counter_slash",
		"dodge_dust",
		"shield_chip",
		"break_shatter",
		"goblin_slash",
		"goblin_dust",
		"glint",
		"rainfire_drop",
		"mage_charge_big",
		"summon_circle_floor",
		"summon_sigil",
		"rune_motes",
		"fireball_big",
		"fire_burst_big",
		"heal",
		"potion_pop",
		"buff_up",
		"level_up",
		"victory_stars",
		"ko_poof",
		"arrow_shot",
		"arrow_hit",
		"volley_arrows",
		"piercing_arrow",
		"pierce_burst",
		"arrow_rain",
		"bow_charge",
		"hawk_eye_aura",
		"arcane_bolt",
		"arcane_hit",
		"frost_lance",
		"frost_burst",
		"thunder_strike",
		"arcane_circle_floor",
		"mage_cast_glow",
		"mana_ward_aura",
		"mace_hit",
		"heal_light",
		"prayer_ring_floor",
		"holy_pillar",
		"holy_burst",
		"blessing_aura",
		"revive_feathers",
		"sanctuary_floor",
	},
	cameras = { "none", "actor", "target", "wide" },
	sounds = {
		"sword_combo",
		"sword_heavy",
		"dash",
		"ember",
		"knife_throw",
		"war_cry",
		"guard",
		"flee",
		"potion",
		"counter",
		"goblin_swing",
		"goblin_dash",
		"goblin_feint",
		"fire_cast",
		"rainfire",
		"heal",
	},
}

-- What the client plays for each event that BattleRules returns: a clip on the event's target and books
-- `on` the event's actor or target. `perfect` is for a damage event whose judgement is "perfect", on top
-- of `damage`; `levelUp` and `victory` are for the victory screen.
BattleData.reactions = {
	damage = { clip = "hurt", fx = { { book = "hit_spark", on = CUE_PLACES.TARGET } } },
	perfect = {
		fx = { { book = "hit_crit", on = CUE_PLACES.TARGET }, { book = "perfect_glint", on = CUE_PLACES.ACTOR } },
	},
	shield = { fx = { { book = "shield_chip", on = CUE_PLACES.TARGET } } },
	["break"] = { fx = { { book = "break_shatter", on = CUE_PLACES.TARGET } } },
	parry = { clip = "parry", fx = { { book = "parry_flash", on = CUE_PLACES.TARGET } } },
	dodge = { clip = "dodge", fx = { { book = "dodge_dust", on = CUE_PLACES.TARGET } } },
	counter = { clip = "hurt", fx = { { book = "hit_spark", on = CUE_PLACES.TARGET } } },
	ko = { clip = "ko", fx = { { book = "ko_poof", on = CUE_PLACES.TARGET } } },
	heal = { fx = { { book = "heal", on = CUE_PLACES.TARGET } } },
	revive = { clip = "idle", fx = { { book = "heal", on = CUE_PLACES.TARGET } } },
	buff = { fx = { { book = "buff_up", on = CUE_PLACES.TARGET } } },
	levelUp = { fx = { { book = "level_up", on = CUE_PLACES.TARGET } } },
	victory = { clip = "victory", fx = { { book = "victory_stars", on = CUE_PLACES.TARGET } } },
}

-- Nothing may change the data at run time: the battle state copies what it changes.
local function freeze(value)
	if type(value) == "table" and not table.isfrozen(value) then
		for _, child in value do
			freeze(child)
		end
		table.freeze(value)
	end
end
freeze(BattleData)

return BattleData
