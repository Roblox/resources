-- The names in the place that the showcase goes by.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)

local Constants = {
	-- The area under Workspace.Areas that holds the spawn: a request to go BACK returns to it.
	HOME_AREA_NAME = SharedConstants.AREA_NAMES.STARTER_TOWN,
	-- The arrival point that a showcase area (one with the attribute Showcase) lands on.
	SHOWCASE_ARRIVAL_NAME = "Arrive",
}

return Constants
