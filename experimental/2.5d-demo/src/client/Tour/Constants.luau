-- The tour's key, its words, its rows and its sizes in UiKit's units.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)
local BagPanelConstants = require(script.Parent.Parent.Adventure.BagPanel.Constants)
local SettingsConstants = require(script.Parent.Parent.Settings.Constants)
local ShowcaseConstants = require(script.Parent.Parent.Showcase.Constants)

local AREAS = SharedConstants.AREA_NAMES
local MODES = ShowcaseConstants.MODES

local Constants = {
	DISPLAY_ORDER = 22,

	-- The key that opens and shuts the tour, and the key as its cap shows it.
	TOGGLE_KEY = Enum.KeyCode.T,
	TOGGLE_KEY_TEXT = "T",

	-- The Tour plate: its top (the settings gear's) and its width; the Bag plate's width and the gap between the two
	-- plates; the panel's width.
	BUTTON_Y = SettingsConstants.GEAR_Y,
	BUTTON_WIDTH = 150,
	BAG_BUTTON_WIDTH = BagPanelConstants.BUTTON_WIDTH,
	BUTTON_GAP = 12,
	PANEL_WIDTH = 420,

	-- The word on the plate and at the panel's top.
	TITLE_TEXT = "Tour",
	PLACES_HEADING_TEXT = "Places",
	MODES_HEADING_TEXT = "Sprite lighting",
	CLOSE_VERB_TEXT = "Close",

	-- The areas in the order the journey meets them, then the showcase scenes. Each is named by its DisplayName.
	PLACES = {
		AREAS.STARTER_TOWN,
		AREAS.GREEN_HILLS,
		AREAS.BLACKSMITH_TOWN,
		AREAS.PAINTED_STRIP,
		AREAS.BAKED_LIGHT_CAVE,
	},
	-- The Sprite lighting rows: the showcase's modes in its key's order, each with its row's words.
	MODE_ROWS = {
		{ mode = MODES.UNLIT, name = "Billboard" },
		{ mode = MODES.BAKED, name = "Baked light" },
		{ mode = MODES.QUADS, name = "Lit quads" },
		{ mode = MODES.WARMED, name = "Lit quads, warmed first" },
	},
}

return Constants
