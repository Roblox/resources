-- The comfort settings, their words and the panel's sizes in UiKit's units.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)
local Types = require(script.Parent.Types)

local CHOICES: { Types.Choice } = {
	{
		label = "Screen shake",
		attribute = SharedConstants.SHAKE_SCALE_ATTRIBUTE,
		values = { 1, 0.5, 0 },
		names = { "100%", "50%", "Off" },
	},
	{
		label = "Flashes",
		attribute = SharedConstants.REDUCE_FLASHES_ATTRIBUTE,
		values = { false, true },
		names = { "Full", "Reduced" },
	},
	{
		label = "Camera moves",
		attribute = SharedConstants.CAMERA_MOVES_ATTRIBUTE,
		values = { true, false },
		names = { "On", "Off" },
	},
	{
		label = "Colour split",
		attribute = SharedConstants.COLOUR_SPLIT_ATTRIBUTE,
		values = { true, false },
		names = { "On", "Off" },
	},
}

local Constants = {
	CHOICES = CHOICES,
	DISPLAY_ORDER = 40,

	-- The gear's top, the panel's top under it and its width.
	GEAR_Y = 14,
	PANEL_Y = 66,
	PANEL_WIDTH = 380,

	GEAR_TEXT = "⚙",
	-- A row: the setting's label, then the name of its value.
	ROW_FORMAT = "%s      %s",
}

return Constants
