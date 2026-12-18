-- The bag's key, its words and its sizes in UiKit's units.
local SettingsConstants = require(script.Parent.Parent.Parent.Settings.Constants)
local UiKitConstants = require(script.Parent.Parent.Parent.Battle.UiKit.Constants)

local Constants = {
	DISPLAY_ORDER = 22,

	-- The key that opens and shuts the bag, and the key as its cap shows it.
	TOGGLE_KEY = Enum.KeyCode.B,
	TOGGLE_KEY_TEXT = "B",

	-- The Bag plate: its top (the settings gear's) and its width; the panel's width, and an icon's side.
	BUTTON_Y = SettingsConstants.GEAR_Y,
	BUTTON_WIDTH = 150,
	PANEL_WIDTH = 400,
	ICON_SIZE = 30,
	-- The count's column at a row's right.
	COUNT_WIDTH = 90,
	-- The room over the rule of the gold's foot row.
	GOLD_GAP = 10,

	-- The coin on the gold's row, as UiKit.itemIcon names it.
	GOLD_ICON = UiKitConstants.ITEM_ICONS.GOLD,

	-- The word on the plate and at the panel's top.
	TITLE_TEXT = "Bag",
	KEY_ITEMS_HEADING_TEXT = "Key items",
	MATERIALS_HEADING_TEXT = "Materials",
	-- The one row under a heading with nothing to list.
	EMPTY_TEXT = "None",
	GOLD_TEXT = "Gold",
	CLOSE_VERB_TEXT = "Close",
}

return Constants
