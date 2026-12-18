-- The field's enemies on this client. A foe that notices the player (its Alert attribute, the server time, set by
-- src/server/FieldFoes) shows a large "!" over its head that follows it, as visible enemies
-- do in turn-based games; while it chases (its Chasing attribute) it kicks up dust and trails speed lines. A field
-- enemy is any Model with an Encounter attribute.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)
local FxLibrary = require(script.Parent.FxLibrary)
local Constants = require(script.Constants)

local FieldEnemies = {}

FieldEnemies.BOOKS = Constants.BOOKS

-- How long a new foe's root part is waited for; a foe without one is left unwatched.
local ROOT_WAIT_SECONDS = 10

local watched: { [Model]: boolean } = {}

local function watch(model: Instance)
	if not (model:IsA("Model") and model:GetAttribute(SharedConstants.ENCOUNTER_ATTRIBUTE)) or watched[model] then
		return
	end
	local root = model:WaitForChild("HumanoidRootPart", ROOT_WAIT_SECONDS) :: BasePart?
	if not root then
		return
	end
	watched[model] = true
	local feetBelow = root.Position.Y - model:GetPivot().Position.Y
	local head = Instance.new("Attachment")
	head.Name = "AlertPoint"
	head.Position = Vector3.new(0, Constants.HEAD_STUDS - feetBelow, 0)
	head.Parent = root
	local feet = Instance.new("Attachment")
	feet.Name = "ChaseFeet"
	feet.Position = Vector3.new(0, -feetBelow, 0)
	feet.Parent = root
	model:GetAttributeChangedSignal(SharedConstants.ALERT_ATTRIBUTE):Connect(function()
		FxLibrary.play(
			FieldEnemies.BOOKS.alert,
			head,
			{ scale = Constants.ALERT_SCALE, front = true, tint = Constants.ALERT_TINT }
		)
	end)
	local trail: { FxLibrary.Handle } = {}
	model:GetAttributeChangedSignal(SharedConstants.CHASING_ATTRIBUTE):Connect(function()
		for _, handle in trail do
			handle:Stop()
		end
		trail = {}
		if model:GetAttribute(SharedConstants.CHASING_ATTRIBUTE) then
			table.insert(trail, FxLibrary.loop(FieldEnemies.BOOKS.dust, feet, { back = Constants.CHASE_BACK_STUDS }))
			table.insert(trail, FxLibrary.loop(FieldEnemies.BOOKS.lines, feet, { back = Constants.CHASE_BACK_STUDS }))
		end
	end)
	model.Destroying:Connect(function()
		watched[model] = nil
	end)
end

function FieldEnemies.start()
	CollectionService:GetInstanceAddedSignal(SharedConstants.SPRITE_CHARACTER_TAG):Connect(function(model)
		task.spawn(watch, model)
	end)
	for _, model in CollectionService:GetTagged(SharedConstants.SPRITE_CHARACTER_TAG) do
		task.spawn(watch, model)
	end
end

return FieldEnemies
