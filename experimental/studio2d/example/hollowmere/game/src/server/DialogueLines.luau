-- What the villagers say. Npcs.luau decides which lines a player hears and what follows;
-- this file holds only the words, so a writer can change them without reading the logic.
-- A line with a %d takes its number from Npcs.luau, in the order given beside the lines.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.RpgShared
local Constants = require(Shared.Constants)
local Types = require(Shared.Types)

local OBJECTS = Constants.OBJECTS

local DialogueLines = {}

-- The portrait is the key of the villager's object, whose art gives the face.
DialogueLines.SPEAKERS = {
	MAREN = { name = "Elder Maren", portrait = OBJECTS.NPC_MAREN } :: Types.Speaker,
	BRAM = { name = "Bram", portrait = OBJECTS.NPC_BRAM } :: Types.Speaker,
	PIP = { name = "Pip", portrait = OBJECTS.NPC_PIP } :: Types.Speaker,
	WREN = { name = "Wren", portrait = OBJECTS.NPC_WREN } :: Types.Speaker,
	TOMAS = { name = "Tomas", portrait = OBJECTS.NPC_TOMAS } :: Types.Speaker,
}

-- Elder Maren gives the main quest. Each entry is what she says at one step of it.
DialogueLines.MAREN = {
	TALK_MAREN = {
		"Oh! A traveler. Come in, come in.",
		"Three nights ago the Slime King crept out of the Hollow and stole our Sunstone.",
		"Without it, every lamp in Hollowmere went dark.",
		"Slimes crowd the meadow south-east of the plaza now. Take my old sword and clear five of them.",
	},
	-- %d: the slimes that the player has cleared.
	SLIMES = {
		"Five slimes in the meadow, dear. You have cleared %d.",
		"The meadow is south-east of the plaza, past the lamps.",
	},
	RETURN_MAREN = {
		"You came back in one piece! The meadow is quiet again.",
		"Here is the Old Key. It opens the east gate to Whisperwood.",
		"Light the three shrine lanterns, and the seal on the Hollow will break.",
	},
	LANTERNS = {
		"The shrines stand deep in Whisperwood, east of the gate.",
		"Monsters guard each one. Clear them before you light the flame.",
	},
	-- From the broken seal until the Slime King falls.
	HOLLOW = {
		"The Hollow lies past the seal, in the north-east of the wood.",
		"Two old crystals open the King's door. Be careful in the dark.",
	},
	-- While the player holds the Sunstone.
	SUNSTONE = {
		"The Slime King is gone? Then set the Sunstone in the plaza well, and the lamps will wake!",
	},
	DONE = {
		"Look at the lamps! Hollowmere will not forget you.",
	},
}

-- Bram keeps the shop.
DialogueLines.BRAM = {
	-- %d: the player's gold.
	GREETING = {
		"Bram's Goods! Fresh potions and honest steel.",
		"You have %d gold.",
	},
	-- The answers that the shop offers. %d: the price in gold.
	CHOICES = {
		POTION = "Potion - %d gold",
		STEEL = "Steel Sword - %d gold",
		BYE = "Just looking",
	},
}

-- Pip has lost his cat, Mochi.
DialogueLines.PIP = {
	CAT_CAME_HOME = {
		"Mochi came home all by herself! Well, someone helped. Mrrp!",
	},
	ASK = {
		"Have you seen Mochi? She chased a butterfly into Whisperwood and never came back!",
		"The woods are past the east gate. Please bring her home!",
	},
	WAITING = {
		"Mochi loves sunny clearings. Please find her!",
	},
	FOUND = {
		"Mochi! You found her!",
		"Here, take this potion. And my whole allowance!",
	},
	DONE = {
		"Mochi says thank you. Mrrp!",
	},
}

-- Wren wants glowing herbs from Whisperwood.
DialogueLines.WREN = {
	DONE = {
		"My garden has never glowed so bright. Thank you!",
	},
	REWARD = {
		"Three glowing herbs! Perfect.",
		"Drink this tonic. You'll feel your heart grow stronger.",
	},
	-- %d: the herbs that the player has, then the herbs that Wren needs.
	WAITING = {
		"Still looking? You have %d of the %d herbs.",
	},
	ASK = {
		"Lantern-herbs grow only in Whisperwood. They glow at dusk.",
		"Bring me three and I'll brew you something special.",
	},
}

-- Tomas guards the east gate.
DialogueLines.TOMAS = {
	GATE_OPEN = {
		"Whisperwood is no place for a stroll.",
		"Light those lanterns and come back safe.",
	},
	GATE_LOCKED = {
		"The east gate stays locked. Only Elder Maren holds the key.",
	},
}

return DialogueLines
