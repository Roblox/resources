-- Loops an effect book on every part tagged FxLoop, named by the part's Book attribute (a lantern's
-- flame), for as long as the part stays in the world.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)
local FxLibrary = require(script.Parent.FxLibrary)

local WorldFx = {}

local handles: { [Instance]: FxLibrary.Handle } = {}

local function add(part: Instance)
	local book = part:GetAttribute(SharedConstants.BOOK_ATTRIBUTE)
	if (part:IsA("BasePart") or part:IsA("Attachment")) and typeof(book) == "string" and not handles[part] then
		handles[part] = FxLibrary.loop(book, part :: BasePart | Attachment)
	end
end

local function remove(part: Instance)
	local handle = handles[part]
	if handle then
		handle:Stop()
		handles[part] = nil
	end
end

function WorldFx.start()
	CollectionService:GetInstanceAddedSignal(SharedConstants.FX_LOOP_TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(SharedConstants.FX_LOOP_TAG):Connect(remove)
	for _, part in CollectionService:GetTagged(SharedConstants.FX_LOOP_TAG) do
		add(part)
	end
end

return WorldFx
