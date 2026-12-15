--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")

if workspace:GetAttribute("AnimEventsDebugOutput") == nil then
	workspace:SetAttribute("AnimEventsDebugOutput", false)
end

SoundService.AcousticSimulationEnabled = true

local function onCharacterAdded(character: Model)
	-- Set character model to atomic in/out streaming
	character.ModelStreamingMode = Enum.ModelStreamingMode.Atomic

	if not character.PrimaryPart then
		character:GetPropertyChangedSignal("PrimaryPart"):Wait()
	end
	local root = character.PrimaryPart
	if not root then return end

	-- Create AudioEmitter to receive custom audio clip playbacks
	local audioEmitter = Instance.new("AudioEmitter")
	audioEmitter.DistanceAttenuationMode = Enum.DistanceAttenuationMode.InverseTapered
	audioEmitter.DistanceAttenuationBounds = NumberRange.new(4, 300)
	audioEmitter.AcousticSimulationEnabled = true
	audioEmitter.Parent = root

	-- Create ObjectValue as consistent pointer to the emitter
	local objectVal = Instance.new("ObjectValue")
	objectVal.Value = audioEmitter
	objectVal.Name = "EmitterPointer"
	objectVal.Parent = character

	-- IMPORTANT: Tag character model for animation event tracking
	CollectionService:AddTag(character, "AnimEventsCharacter")
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		task.spawn(onCharacterAdded, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end