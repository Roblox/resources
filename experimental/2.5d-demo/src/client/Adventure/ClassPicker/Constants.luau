-- The class picker's words, its colours and its sizes in UiKit's units.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AdventureConstants = require(ReplicatedStorage.GameShared.Adventure.Constants)
local InteractionsConstants = require(script.Parent.Parent.Parent.Interactions.Constants)
local UiKitConstants = require(script.Parent.Parent.Parent.Battle.UiKit.Constants)

local CLASS_IDS = AdventureConstants.CLASS_IDS
local REASONS = AdventureConstants.REASONS

-- What the server's refusals mean to the player.
local REFUSAL_TEXT_OF_REASON: { [string]: string } = {
	[REASONS.TAKEN] = "Another player has taken that path.",
	[REASONS.LOCKED] = "Your path is chosen: the story has moved on.",
	[REASONS.NOT_AT_GUILD_BOARD] = "Change your path at the guild board.",
	[REASONS.IN_BATTLE] = "Not during a battle.",
	[REASONS.UNKNOWN_CLASS] = "That path does not exist.",
}

-- Each class's role under its name, two balanced lines on every card ("Sword, / front line" leaves its comma alone on a
-- line, and "Bow, swift" stands one line beside three of two).
local ROLE_TEXT_OF_CLASS: { [string]: string } = {
	[CLASS_IDS.WARRIOR] = "Holds the front line",
	[CLASS_IDS.CLERIC] = "Heals and revives",
	[CLASS_IDS.WIZARD] = "Spells from afar",
	[CLASS_IDS.ARCHER] = "Swift shots at range",
}

local Constants = {
	DISPLAY_ORDER = 30,

	-- Seconds from a player's first character to the picker, for a player with no class.
	FIRST_SPAWN_WAIT_SECONDS = 1,
	-- The picker closes when the player's character is farther than this from the guild board it opened at, as the
	-- dialogue box that opened it does.
	REACH_STUDS = InteractionsConstants.REACH_STUDS,

	REFUSAL_TEXT_OF_REASON = REFUSAL_TEXT_OF_REASON,
	ROLE_TEXT_OF_CLASS = ROLE_TEXT_OF_CLASS,
	TITLE_TEXT = "Choose your path",
	-- A card's status: this player's own class, and a free class that the story no longer lets a player take.
	YOURS_TEXT = "Yours",
	CLOSED_TEXT = "Closed",
	-- The footer's keys, as UiKit.parseKeys reads them.
	KEYS_TEXT = "[Left / Right] Choose   [Enter] Pick",
	CLOSE_TEXT = "Close",

	-- The title's top (Close stands at the title's right), and the portrait's top on its card.
	TITLE_Y = 18,
	PORTRAIT_Y = 14,
	-- The role stands ROLE_GAP under the name and in a muted colour (ROLE_COLOUR, ROLE_YOURS_COLOUR on your own cream
	-- card), so a card reads as a name over its role and not as one block of three lines, as it does when the name and
	-- the role are nearly one size and one colour. ROLE_COLOUR keeps about 10:1 on the card's ink, ROLE_YOURS_COLOUR
	-- about 8:1 on its cream.
	ROLE_GAP = 10,
	ROLE_COLOUR = Color3.fromRGB(200, 190, 168),
	ROLE_YOURS_COLOUR = Color3.fromRGB(88, 66, 44),
	CLOSE_BUTTON_WIDTH = 130,

	-- The glove over the focused card (UiKit's glove that points down), its fingertip GLOVE_TIP_X art pixels from its
	-- left and GLOVE_CLEARANCE over the card's top rule; the focused card's frame and fill (the panel's ink lifted),
	-- and the veil over the others.
	GLOVE_IMAGE = UiKitConstants.IMAGES.CURSOR_HAND_DOWN,
	GLOVE_ART_WIDTH = UiKitConstants.GLOVE_DOWN_ART_WIDTH,
	GLOVE_ART_HEIGHT = UiKitConstants.GLOVE_DOWN_ART_HEIGHT,
	GLOVE_TIP_X = UiKitConstants.GLOVE_DOWN_TIP_X,
	GLOVE_CLEARANCE = 6,
	FOCUS_RIM_THICKNESS = 3,
	FOCUS_FILL_COLOUR = Color3.fromRGB(28, 30, 42),
	UNFOCUSED_VEIL_TRANSPARENCY = 0.85,
}

return Constants
