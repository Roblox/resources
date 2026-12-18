-- The names that Hollowmere's scripts compare and pass around, so that no script spells one out.
-- Object keys, tags, states and effect kinds must match the saved maps in project/, where the
-- map builders in maps/ wrote them.
local Constants = {}

-- The steps of the main quest, in order. A player's quest progress holds one of them.
Constants.MAIN_STEPS = table.freeze({
	TALK_MAREN = "talk_maren",
	SLIMES = "slimes",
	RETURN_MAREN = "return_maren",
	LANTERNS = "lanterns",
	CAVE = "cave",
	CRYSTALS = "crystals",
	BOSS = "boss",
	SUNSTONE = "sunstone",
	RETURN_SUN = "return_sun",
	DONE = "done",
})

-- The steps of a side quest: Wren's herbs and Pip's cat.
Constants.SIDE_STEPS = table.freeze({
	NONE = "none",
	ACTIVE = "active",
	FOUND = "found",
	DONE = "done",
})

-- The Sword player attribute, and the keys of Config.swords.
Constants.SWORDS = table.freeze({
	NONE = "",
	WOOD = "wood",
	STEEL = "steel",
})

-- The colour of a toast in the HUD.
Constants.TONES = table.freeze({
	INFO = "info",
	GOOD = "good",
	BAD = "bad",
})

-- The keys of Config.monsters, which a monster's `monster` property names.
Constants.MONSTERS = table.freeze({
	SLIME = "slime",
	SHROOMLING = "shroomling",
	BAT = "bat",
	SKELETON = "skeleton",
	SLIME_KING = "slime king",
})

-- The directions that the Studio2D runtime reports for a player and takes for an object.
Constants.FACINGS = table.freeze({
	DOWN = "down",
	UP = "up",
	LEFT = "left",
	RIGHT = "right",
})

-- Tags that find objects on a map.
Constants.TAGS = table.freeze({
	EFFECT = "fx",
	MONSTER = "monster",
	BOSS = "boss",
	LAMP = "lamp",
})

-- States that the scripts give to objects.
Constants.STATES = table.freeze({
	IDLE = "idle",
	WALK = "walk",
	HURT = "hurt",
	OPEN = "open",
	LIT = "lit",
})

-- Effects and pickups. Each map holds hidden objects with the key "fx-<kind>-<number>".
Constants.EFFECTS = table.freeze({
	HIT = "hit",
	POOF = "poof",
	SLASH = "slash",
	LEVEL = "level",
	FIREWORK = "firework",
	SHADOW = "shadow",
	COIN = "coin",
	HEART = "heart",
})

-- The states of the firework effect, one for each colour.
Constants.FIREWORK_COLORS = table.freeze({ "gold", "rose", "sky" })

-- The keys of the objects that a script finds by name.
Constants.OBJECTS = table.freeze({
	NPC_MAREN = "npc-maren",
	NPC_BRAM = "npc-bram",
	NPC_PIP = "npc-pip",
	NPC_WREN = "npc-wren",
	NPC_TOMAS = "npc-tomas",
	GATE_EAST = "gate-east",
	MOCHI = "mochi",
	MOCHI_HOME = "mochi-home",
	SEAL = "seal",
	BOSS_DOOR = "boss-door",
	CHEST = "chest-1",
	SUNSTONE = "sunstone",
	SUNSTONE_WELL = "sunstone-well",
})

-- Numbered objects: the key is the prefix and a number from 1, such as "lantern-2".
Constants.OBJECT_PREFIXES = table.freeze({
	LANTERN = "lantern-",
	HERB = "herb-",
	CRYSTAL = "crystal-",
})

-- The IDs of exits that the HUD names.
Constants.EXITS = table.freeze({
	DOOR_ELDER = "door-elder",
})

-- What a player can choose in Bram's shop.
Constants.SHOP_CHOICES = table.freeze({
	POTION = "potion",
	STEEL = "steel",
	BYE = "bye",
})

-- Attributes on the server script that report the cost of its tick.
Constants.TICK_ATTRIBUTES = table.freeze({
	AVERAGE = "TickMsAverage",
	WORST = "TickMsWorst",
})

return table.freeze(Constants)
