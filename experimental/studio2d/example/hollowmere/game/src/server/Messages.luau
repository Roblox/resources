-- The words that the server sends to a player's HUD, other than what the villagers say
-- (see DialogueLines.luau): toasts, the quest log, interact prompts, the boss bar and the
-- credits. A message with a % placeholder takes the values named beside it, in that order.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.RpgShared.Constants)

local MAIN_STEPS = Constants.MAIN_STEPS

local Messages = {}

-- Short notices that fade after a few seconds.
Messages.TOASTS = {
	-- Combat and items.
	NO_SWORD = "You have no sword yet. Visit Elder Maren.",
	NO_POTIONS = "No potions left. Bram sells them.",
	FULL_HEALTH = "You already feel fine.",
	DRANK_POTION = "Glug! +%d hearts", -- the hearts that a potion heals
	GOLD_PICKED_UP = "+%d gold", -- the coins
	LEVEL_UP = "Level %d!", -- the new level
	LEVEL_UP_HEART = "Level %d! +1 heart", -- the new level
	-- %s: the parts of the game that an old Studio2D runtime cannot run, such as "portraits".
	OLD_RUNTIME = "Old Studio2D runtime: no %s",

	-- Elder Maren and the main quest.
	GOT_WOODEN_SWORD = "Got the Wooden Sword! Press Space to swing.",
	GOT_OLD_KEY = "Got the Old Key! The east gate is open.",
	SLIMES_CLEARED = "Slimes cleared: %d/%d", -- the slimes cleared, the slimes needed
	MEADOW_SAFE = "The meadow is safe! Return to Elder Maren.",
	GATE_LOCKED = "The gate is locked. Elder Maren keeps the key.",
	LANTERN_ALREADY_LIT = "The lantern burns warm and bright.",
	LANTERN_GUARDED = "Guardians still haunt this shrine!",
	LANTERN_LIT = "A shrine lantern flares to life! (%d/%d)", -- the lanterns lit, the lanterns in the wood
	SEAL_BROKEN = "The seal on the Hollow breaks open!",
	CRYSTAL_ALREADY_LIT = "The crystal hums with light.",
	CRYSTAL_LIT = "A crystal blazes with light! (%d/%d)", -- the crystals lit, the crystals in the cave
	BOSS_DOOR_OPENS = "The great door grinds open...",
	BOSS_DOOR_SHUT = "Two dark crystals hold this door shut.",
	BOSS_AWAKENS = "The Slime King awakens!",
	BOSS_SUMMONS = "The Slime King calls his children!",
	BOSS_DEFEATED = "The Slime King bursts into goo!",
	SUNSTONE_TAKEN = "%s lifted the Sunstone!", -- the player's display name

	-- The shop.
	BOUGHT_POTION = "Bought a potion. Press Q to drink it.",
	BOUGHT_STEEL_SWORD = "The Steel Sword! Twice the bite.",
	NOT_ENOUGH_GOLD = "Not enough gold.",

	-- Side quests and treasure.
	CAT_REWARD = "+%d potion, +%d gold", -- the potions, the gold
	CAT_FOUND = "Mrrp! Mochi darts off toward home.",
	CAT_AT_HOME = "Mochi naps in the sun. Purrrr.",
	HERB_REWARD = "+%d heart!", -- the hearts added to the player's maximum
	HERB_ALREADY_PICKED = "You already picked this herb.",
	HERB_PICKED = "Glowing herb! (%d/%d)", -- the herbs picked, the herbs that Wren needs
	HERB_PICKED_UNASKED = "A softly glowing herb. Someone in the village might want it.",
	CHEST_EMPTY = "The chest is empty.",
	-- %d: the gold. The words assume that Config.quest.chestPotions is 1.
	CHEST_OPENED = "Found %d gold and a potion!",
}

-- The main quest's line in the quest log, by step.
Messages.QUEST_LOG = {
	[MAIN_STEPS.TALK_MAREN] = "Visit Elder Maren in the big house north of the plaza",
	[MAIN_STEPS.SLIMES] = "Clear the meadow slimes: %d/%d", -- the slimes cleared, the slimes needed
	[MAIN_STEPS.RETURN_MAREN] = "Return to Elder Maren",
	[MAIN_STEPS.LANTERNS] = "Light the shrine lanterns in Whisperwood: %d/%d", -- lit, in the wood
	[MAIN_STEPS.CAVE] = "The seal is broken. Enter the Hollow",
	[MAIN_STEPS.CRYSTALS] = "Light the cave crystals: %d/%d", -- lit, in the cave
	[MAIN_STEPS.BOSS] = "Defeat the Slime King",
	[MAIN_STEPS.SUNSTONE] = "Take the Sunstone",
	[MAIN_STEPS.RETURN_SUN] = "Bring the Sunstone to the plaza well",
	[MAIN_STEPS.DONE] = "Hollowmere shines again!",
}

-- The side quests' lines in the quest log.
Messages.SIDE_QUEST_LOG = {
	HERBS = "Herbs for Wren: %d/%d", -- the herbs picked, the herbs that Wren needs
	CAT_LOST = "Find Pip's cat, Mochi",
	CAT_FOUND = "Tell Pip that Mochi is home",
}

-- What the interact key would do now, shown beside the key in the HUD.
Messages.PROMPTS = {
	TALK_TO_MAREN = "Talk to Elder Maren",
	SHOP_WITH_BRAM = "Shop with Bram",
	TALK_TO_PIP = "Talk to Pip",
	TALK_TO_WREN = "Talk to Wren",
	TALK_TO_TOMAS = "Talk to Tomas",
	ENTER_MAREN_HOUSE = "Enter Maren's house",
	TRY_GATE = "Try the gate",
	PET_CAT = "Pet Mochi",
	PICK_UP_CAT = "Pick up Mochi",
	LIGHT_LANTERN = "Light the lantern",
	LOOK_AT_LANTERN = "Look at the lantern",
	PICK_HERB = "Pick the herb",
	LOOK_AT_HERB = "Look at the herb",
	TOUCH_CRYSTAL = "Touch the crystal",
	LOOK_AT_CRYSTAL = "Look at the crystal",
	INSPECT_DOOR = "Inspect the door",
	OPEN_CHEST = "Open the chest",
	LOOK_IN_CHEST = "Look in the chest",
	TAKE_SUNSTONE = "Take the Sunstone",
}

-- The name over the boss's health bar.
Messages.BOSS_NAME = "Slime King"

-- The victory screen. The credits scroll under the title.
Messages.VICTORY_TITLE = "The lamps of Hollowmere shine again!"
Messages.CREDITS = {
	"HOLLOWMERE",
	"",
	"A Studio2D vertical slice",
	"",
	"Art: drawn by code, imported with the Studio2D plugin",
	"Maps: authored through the Studio2D agent endpoint",
	"Game: Luau on the Studio2D public API",
	"",
	"Thanks for playing!",
}
-- This line and an empty line go in above the last two lines of the credits.
Messages.CREDITS_HERO = "The Sunstone came home with %s" -- the player's display name

return Messages
