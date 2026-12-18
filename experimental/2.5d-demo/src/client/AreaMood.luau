-- One area's mood and shadow rig on this client, including moving cloud casters. Keep the sun fixed while walking.
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage").GameShared
local CameraFrame = require(Shared.CameraFrame)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local Look = require(Shared.Look) :: SharedTypes.Look
local LookApply = require(Shared.LookApply)

-- The area and the mood this client shows, how many shadow casters it knows and how many of them cast, and the
-- sun's hour (AreaMood.state).
export type State = { area: string?, mood: string?, casters: number, enabled: number, clock: number }

-- A part of this name casts its area's shadows, as one tagged SunCaster does.
local CASTER_NAME = "Caster"
-- The area the character stands in is read again this often.
local POLL_SECONDS = 0.5

local AreaMood = {}
local active: Instance? = nil
local current: string? = nil
local started = false
local casters: { [BasePart]: boolean } = {}

local function isCaster(item: Instance): boolean
	return item:IsA("BasePart")
		and (
			item.Name == CASTER_NAME
			or item:HasTag(SharedConstants.SUN_CASTER_TAG)
			or item:HasTag(SharedConstants.CLOUD_SHADOW_TAG)
		)
end

local function setCaster(part: BasePart)
	local enabled = active ~= nil and part:IsDescendantOf(active)
	if
		enabled
		and active:GetAttribute(SharedConstants.BAKED_CANOPY_ATTRIBUTE)
		and not part:HasTag(SharedConstants.CLOUD_SHADOW_TAG)
	then
		local battle = active:FindFirstChild(SharedConstants.BATTLE_STAGE_NAME)
		if not battle or not part:IsDescendantOf(battle) then
			enabled = false
		end
	end
	if part.CastShadow ~= enabled then
		part.CastShadow = enabled
	end
end

local function register(item: Instance)
	if isCaster(item) then
		local part = item :: BasePart
		casters[part] = true
		setCaster(part)
	end
end

function AreaMood.enter(area: Instance, _at: Vector3?)
	local mood = area:GetAttribute(SharedConstants.MOOD_ATTRIBUTE)
	if typeof(mood) == "string" and Look.moods[mood] and (active ~= area or current ~= mood) then
		LookApply.apply(Lighting, Look, mood)
		current = mood
	end
	if active ~= area then
		active = area
		Lighting:SetAttribute(SharedConstants.SCENE_AREA_ATTRIBUTE, area.Name)
		for part in casters do
			setCaster(part)
		end
	end
end

function AreaMood.state(): State
	local total = 0
	local enabled = 0
	for part in casters do
		total += 1
		if part.CastShadow then
			enabled += 1
		end
	end
	return {
		area = active and active.Name,
		mood = current,
		casters = total,
		enabled = enabled,
		clock = Lighting.ClockTime,
	}
end

function AreaMood.start()
	if started then
		return
	end
	started = true
	local areas = workspace:WaitForChild(SharedConstants.AREAS_FOLDER_NAME)
	local spawn = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	local _, _, home = CameraFrame.area(areas, if spawn then spawn.Position else Vector3.zero)
	if home then
		AreaMood.enter(home)
	end
	areas.DescendantAdded:Connect(register)
	areas.DescendantRemoving:Connect(function(item)
		casters[item :: BasePart] = nil
	end)
	for _, tag in { SharedConstants.SUN_CASTER_TAG, SharedConstants.CLOUD_SHADOW_TAG } do
		CollectionService:GetInstanceAddedSignal(tag):Connect(register)
	end
	for _, item in areas:GetDescendants() do
		register(item)
	end
	task.spawn(function()
		local player = Players.LocalPlayer
		while true do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if
				root
				and not player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE)
				and not player:GetAttribute(SharedConstants.TRAVELLING_ATTRIBUTE)
			then
				local _, _, area = CameraFrame.area(areas, root.Position)
				if area then
					AreaMood.enter(area)
				end
			end
			task.wait(POLL_SECONDS)
		end
	end)
end

return AreaMood
