-- Parts tagged EditMarker show only in Edit: a light's ball and the disc under a character's feet,
-- so a designer can see and click what has no look of its own there.
-- In the game they are hidden and no ray hits them.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)

local EditMarkers = {}

local function hide(item: Instance)
	if item:IsA("BasePart") then
		item.Transparency = 1
		item.CanQuery = false
	end
end

function EditMarkers.start()
	CollectionService:GetInstanceAddedSignal(SharedConstants.EDIT_MARKER_TAG):Connect(hide)
	for _, item in CollectionService:GetTagged(SharedConstants.EDIT_MARKER_TAG) do
		hide(item)
	end
end

return EditMarkers
