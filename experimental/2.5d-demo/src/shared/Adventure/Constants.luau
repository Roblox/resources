-- The codes, the names and the copy of the adventure modules: what they return and compare, and what the server and
-- the client that call them send each other. Pure.
local Types = require(script.Parent.Types)

-- A refusal for want of a material is this prefix and the material's id: "not enough iron_ore" (Bag.spend).
local NOT_ENOUGH_PREFIX = "not enough "

local CLASS_IDS = {
	WARRIOR = "warrior",
	CLERIC = "cleric",
	WIZARD = "wizard",
	ARCHER = "archer",
}

-- start: a player picks a class; asked: Rowan asks for his tome; has_tome: the players took it from the goblins'
-- cache; has_letter: Rowan took it back and gave a letter with its sealed last page; delivered: Garrick read the
-- letter, and the forge opens; crafted: after the first piece made, Garrick gave back the last page; revealed: the
-- page was read at the arena's lectern, and the world turned to the storybook look.
local QUEST_STEPS = {
	START = "start",
	ASKED = "asked",
	HAS_TOME = "has_tome",
	HAS_LETTER = "has_letter",
	DELIVERED = "delivered",
	CRAFTED = "crafted",
	REVEALED = "revealed",
}

-- The key items the players hold together (KeyItems).
local KEY_ITEMS = {
	TOME = "tome",
	LETTER = "letter",
	LAST_PAGE = "last_page",
}

-- The speakers of QuestText.json that the story's chain names (an Interactable's Npc).
local SPEAKERS = {
	ROWAN = "rowan",
	TOME_CACHE = "tome_cache",
	GARRICK = "garrick",
	FORGE = "forge",
	LECTERN = "lectern",
}

local INTERACTABLE_KINDS = {
	TALK = "talk",
	SIGN = "sign",
	PICKUP = "pickup",
	CHEST = "chest",
	SPARKLE = "sparkle",
	CRAFT = "craft",
	GUILD = "guild",
	REVEAL = "reveal",
}

-- The verbs on the prompts (an Interactable's Action).
local ACTIONS = {
	TALK = "Talk",
	READ = "Read",
	PICK_UP = "Pick up",
	OPEN = "Open",
	GATHER = "Gather",
	FORGE = "Forge",
}

-- The picker's order and each class's actor id; the rest comes from BattleData.
local CLASS_PICKS: { Types.ClassPick } = {
	{ id = CLASS_IDS.WARRIOR, actor = "warrior" },
	{ id = CLASS_IDS.CLERIC, actor = "cleric" },
	{ id = CLASS_IDS.WIZARD, actor = "wizard" },
	{ id = CLASS_IDS.ARCHER, actor = "archer" },
}

-- The chain, by the step it moves on from: `who` moves it to the next step. `needs`: a key item the players must
-- hold; `take` and `give`: the key items it takes and gives; `confirm`: the player says yes first; `reveal`: the
-- server runs the reveal.
local QUEST_CHAIN: { [string]: Types.QuestLink } = {
	[QUEST_STEPS.START] = { who = SPEAKERS.ROWAN },
	[QUEST_STEPS.ASKED] = { who = SPEAKERS.TOME_CACHE, give = KEY_ITEMS.TOME },
	[QUEST_STEPS.HAS_TOME] = {
		who = SPEAKERS.ROWAN,
		needs = KEY_ITEMS.TOME,
		take = KEY_ITEMS.TOME,
		give = KEY_ITEMS.LETTER,
	},
	[QUEST_STEPS.HAS_LETTER] = { who = SPEAKERS.GARRICK, needs = KEY_ITEMS.LETTER, take = KEY_ITEMS.LETTER },
	[QUEST_STEPS.DELIVERED] = { who = SPEAKERS.FORGE, give = KEY_ITEMS.LAST_PAGE },
	[QUEST_STEPS.CRAFTED] = {
		who = SPEAKERS.LECTERN,
		needs = KEY_ITEMS.LAST_PAGE,
		take = KEY_ITEMS.LAST_PAGE,
		confirm = true,
		reveal = true,
	},
}

-- Each kind's verb on its prompt, when the part has no Action.
local ACTION_OF_KIND: { [string]: string } = {
	[INTERACTABLE_KINDS.TALK] = ACTIONS.TALK,
	[INTERACTABLE_KINDS.SIGN] = ACTIONS.READ,
	[INTERACTABLE_KINDS.PICKUP] = ACTIONS.PICK_UP,
	[INTERACTABLE_KINDS.CHEST] = ACTIONS.OPEN,
	[INTERACTABLE_KINDS.SPARKLE] = ACTIONS.GATHER,
	[INTERACTABLE_KINDS.CRAFT] = ACTIONS.FORGE,
	[INTERACTABLE_KINDS.GUILD] = ACTIONS.READ,
	[INTERACTABLE_KINDS.REVEAL] = ACTIONS.READ,
}

-- What a find says to a player who has taken it already.
local EMPTY_PAGE_OF_KIND: { [string]: string } = {
	[INTERACTABLE_KINDS.PICKUP] = "Nothing is left here.",
	[INTERACTABLE_KINDS.CHEST] = "The chest is empty.",
	[INTERACTABLE_KINDS.SPARKLE] = "Nothing glitters here now.",
}

-- The speaker that a story objective sends the player to, by the story's step.
local OBJECTIVE_SPEAKER_OF_STEP: { [string]: string } = {
	[QUEST_STEPS.START] = SPEAKERS.ROWAN,
	[QUEST_STEPS.ASKED] = SPEAKERS.TOME_CACHE,
	[QUEST_STEPS.HAS_TOME] = SPEAKERS.ROWAN,
	[QUEST_STEPS.HAS_LETTER] = SPEAKERS.GARRICK,
	[QUEST_STEPS.CRAFTED] = SPEAKERS.LECTERN,
}

local Constants = {
	-- Why a request was refused: the second result of Bag.spend, Crafting.canCraft and Classes.claim, and what the
	-- server answers to a pick, a craft or a use.
	REASONS = {
		UNKNOWN_RECIPE = "unknown recipe",
		ALREADY_MADE = "already made",
		NOT_ENOUGH_GOLD = "not enough gold",
		UNKNOWN_CLASS = "unknown class",
		TAKEN = "taken",
		LOCKED = "locked",
		IN_BATTLE = "in battle",
		NOT_AT_GUILD_BOARD = "not at the guild board",
		NOT_AT_FORGE = "not at the forge",
		FORGE_NOT_OPEN = "the forge is not open yet",
		NOT_NEAR = "not near",
		NOT_YET = "not yet",
		NOTHING_TO_SAY = "nothing to say",
		NOTHING_ASKED = "nothing asked",
	},
	NOT_ENOUGH_PREFIX = NOT_ENOUGH_PREFIX,
	NOT_ENOUGH_FORMAT = NOT_ENOUGH_PREFIX .. "%s",
	-- Captures the id. It takes REASONS.NOT_ENOUGH_GOLD too, with "gold" as the id.
	NOT_ENOUGH_PATTERN = "^" .. NOT_ENOUGH_PREFIX .. "(.+)$",

	CLASS_IDS = CLASS_IDS,
	CLASS_PICKS = CLASS_PICKS,

	QUEST_STEPS = QUEST_STEPS,
	QUEST_STEP_ORDER = {
		QUEST_STEPS.START,
		QUEST_STEPS.ASKED,
		QUEST_STEPS.HAS_TOME,
		QUEST_STEPS.HAS_LETTER,
		QUEST_STEPS.DELIVERED,
		QUEST_STEPS.CRAFTED,
		QUEST_STEPS.REVEALED,
	},
	KEY_ITEMS = KEY_ITEMS,
	KEY_ITEM_LIST = { KEY_ITEMS.TOME, KEY_ITEMS.LETTER, KEY_ITEMS.LAST_PAGE },
	SPEAKERS = SPEAKERS,
	QUEST_CHAIN = QUEST_CHAIN,
	-- What the server must do after a player's turn with a speaker (Quest.interact).
	QUEST_EFFECTS = {
		TAKE = "take",
		GIVE = "give",
		CONFIRM = "confirm",
		REVEAL = "reveal",
	},

	-- The attributes of an Interactable, which the place sets on the part (Interactable.read).
	KIND_ATTRIBUTE = "Kind",
	TITLE_ATTRIBUTE = "Title",
	MESSAGE_ATTRIBUTE = "Message",
	ACTION_ATTRIBUTE = "Action",
	NPC_ATTRIBUTE = "Npc",
	ITEM_ATTRIBUTE = "Item",
	COUNT_ATTRIBUTE = "Count",
	REQUIRES_ATTRIBUTE = "Requires",
	RESPAWN_ATTRIBUTE = "Respawn",

	INTERACTABLE_KINDS = INTERACTABLE_KINDS,
	INTERACTABLE_KIND_LIST = {
		INTERACTABLE_KINDS.TALK,
		INTERACTABLE_KINDS.SIGN,
		INTERACTABLE_KINDS.PICKUP,
		INTERACTABLE_KINDS.CHEST,
		INTERACTABLE_KINDS.SPARKLE,
		INTERACTABLE_KINDS.CRAFT,
		INTERACTABLE_KINDS.GUILD,
		INTERACTABLE_KINDS.REVEAL,
	},
	ACTIONS = ACTIONS,
	ACTION_OF_KIND = ACTION_OF_KIND,
	-- Seconds before a sparkle gives again to the player who gathered it, unless its Respawn says otherwise.
	SPARKLE_RESPAWN_SECONDS = 600,
	EMPTY_PAGE_OF_KIND = EMPTY_PAGE_OF_KIND,
	-- The page that says what the player takes from a find: the material's name and the count.
	FOUND_PAGE_FORMAT = "You take %s x%d.",

	-- The panel that a dialogue opens after its last page (the dialogue's `open`).
	DIALOGUE_PANELS = {
		FORGE = "forge",
		CLASSES = "classes",
	},
	-- A player's answer to a dialogue's question, sent back on the interactions remote: (part, answer).
	DIALOGUE_ANSWERS = {
		CONFIRM = "confirm",
	},

	-- What the main quest needs next of a player (QuestObjectives.plan).
	OBJECTIVE_KINDS = {
		GUILD = "guild",
		DONE = "done",
		STORY = "story",
		FORGE = "forge",
		MATERIALS = "materials",
	},
	OBJECTIVE_SPEAKER_OF_STEP = OBJECTIVE_SPEAKER_OF_STEP,
	-- The quest tracker's line for a player who holds no class.
	GUILD_GOAL = "Choose your class at the guild board.",
	-- The quest tracker's line for a player short of a recipe's cost: FORGE_GOAL_FORMAT round what is missing (each
	-- material's count and name, then the gold), joined by FORGE_GOAL_SEPARATOR.
	FORGE_GOAL_MATERIAL_FORMAT = "%d %s",
	FORGE_GOAL_GOLD_FORMAT = "%d Gold",
	FORGE_GOAL_SEPARATOR = ", ",
	FORGE_GOAL_FORMAT = "For the forge: %s.",
}

return Constants
