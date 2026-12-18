-- The command menu's layout, timings and words. Sizes are the UI kit's units.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BattleConstants = require(ReplicatedStorage.GameShared.Battle.Constants)
local ClientConstants = require(script.Parent.Parent.Constants)
local UiKitConstants = require(script.Parent.Parent.UiKit.Constants)

local DAMAGE_TYPES = BattleConstants.DAMAGE_TYPES
local REASONS = BattleConstants.REASONS
local TARGETS = BattleConstants.TARGETS
local IMAGES = UiKitConstants.IMAGES
local SIZE = UiKitConstants.SIZE

local DESCRIPTION_PAD = 10

local Constants = {
	-- The description wraps at its box's width. Its box holds the list's tallest description, as TextService measures
	-- it (at least two lines), plus its padding; until the measure is in, three lines (Merriweather's line is about
	-- 1.26 of its TextSize). A gold rule stands RULE_GAP under the rows and over the description.
	DESCRIPTION_W = SIZE.MENU_W - 2 * SIZE.PAD - 8,
	DESCRIPTION_PAD = DESCRIPTION_PAD,
	DESCRIPTION_H = 3 * math.ceil(1.26 * SIZE.TEXT_BODY) + DESCRIPTION_PAD,
	RULE_GAP = 8,

	-- A row's cooldown or count at its right, inset COST_INSET from the row's right end (the band's right fade starts
	-- after it), its words ending COST_GAP short of the cost's own width (Merriweather's Heavy runs about COST_EM of
	-- an em a character); its icon (14 art pixels square, ICON_MENU at scale 1) at ICON_X from the row's left, and its
	-- words after it.
	COST_W = 80,
	COST_INSET = 16,
	COST_GAP = 6,
	COST_EM = 0.62,
	ICON_ART = UiKitConstants.ICON_ART,
	ICON_X = 6,
	ICON_GAP = 8,

	-- On a screen shorter than the list, it keeps this far inside the frame's top and foot. A sprite's screen box runs
	-- from its feet to HEAD_STUDS over its anchor.
	DOCK_EDGE = 8,
	HEAD_STUDS = ClientConstants.HEAD_STUDS,

	-- A tap aims at the nearest unit whose middle lies within TAP_REACH of its screen height, and at least TAP_MIN
	-- units (a far foe on a phone, under a finger). By touch, the list's Back button is BACK_W by
	-- BACK_H, GAP_ROW under the list at its right (over it, the settings gear covered it on a phone).
	TAP_REACH = 0.8,
	TAP_MIN = 64,
	BACK_W = 104,
	BACK_H = 40,

	-- The glove: its art (cursor_hand, 20 by 13 art pixels), its gap from the frame, and its bob (two steps of BOB art
	-- pixels, BOB_PERIOD_SECONDS a cycle).
	GLOVE_W = 20,
	GLOVE_H = 13,
	GLOVE_GAP = 2,
	BOB = 2,
	BOB_PERIOD_SECONDS = 0.6,

	-- The menu's art (the glove and the icons) shows once its images are in hand (UiKit.arrived), ART_WAIT_SECONDS
	-- after the menu draws at most, all of it fading in together over ART_FADE_SECONDS; until then it stands at
	-- ART_HIDDEN, unseen but drawn, so the engine still fetches it (otherwise the first battle of a session opens its
	-- menu with an empty icon column and no glove, the art still in the fetch queue).
	ART_WAIT_SECONDS = 0.3,
	ART_FADE_SECONDS = 0.12,
	ART_HIDDEN = 0.99,

	-- What the banner says when a command cannot take the unit aimed at, by the command's target kind (ASK_ANY for
	-- any other kind), for ASK_SECONDS.
	ASK = {
		[TARGETS.ENEMY] = "Pick a foe first",
		[TARGETS.HERO] = "Pick an ally first",
		[TARGETS.ALLY] = "Pick an ally first",
		[TARGETS.FALLEN] = "Pick a fallen ally first",
	},
	ASK_ANY = "Pick a target first",
	ASK_SECONDS = 1.4,
	-- The target kinds that ask the player for one unit (BattleRules: "self", "allies" and "enemies" take their
	-- units without a choice).
	CHOOSES = {
		[TARGETS.ENEMY] = true,
		[TARGETS.HERO] = true,
		[TARGETS.ALLY] = true,
		[TARGETS.FALLEN] = true,
	},
	-- Why a skill is not available, as its description says it.
	UNAVAILABLE = {
		[REASONS.NO_TARGET] = "no one to target",
		[REASONS.NONE_LEFT] = "none left",
	},
	-- A skill's icon by its damage type; a skill with none (a heal, a buff) has the star.
	SKILL_ICONS = {
		[DAMAGE_TYPES.MELEE] = IMAGES.ICON_SWORD,
		[DAMAGE_TYPES.RANGED] = IMAGES.ICON_BOW,
		[DAMAGE_TYPES.MAGIC] = IMAGES.ICON_STAFF,
	},

	-- The words on the top list's rows and on the Back button.
	LABELS = {
		ATTACK = "Attack",
		SKILLS = "Skills",
		ITEMS = "Items",
		DEFEND = "Defend",
		FLEE = "Flee",
		BACK = "Back",
	},
	-- The description of each nested list.
	SKILLS_DESCRIPTION = "Each skill has a cooldown in turns.",
	ITEMS_DESCRIPTION = "Use an item from the bag.",
	-- An item's description: what it does (its heal, or its name alone), then how many are left.
	ITEM_HEAL_FORMAT = "Heals %d HP.",
	ITEM_NAME_FORMAT = "%s.",
	ITEM_LEFT_FORMAT = "%s  %d left.",
	-- A skill's description with why it is not available.
	UNAVAILABLE_FORMAT = "%s  (%s)",
	-- A row's cost: a skill's cooldown in turns ("1 turn", "2 turns"), or READY.
	COOLDOWN_FORMAT = "%d turn%s",
	COOLDOWN_PLURAL = "s",
	READY = "Ready",
}

return Constants
