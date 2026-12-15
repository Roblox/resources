--!strict

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local AnimEventsModule = require(ReplicatedStorage.AnimEventsModule)
local AudioConfig = require(ReplicatedStorage.AnimEventsModule.AudioConfig)
local ReverbTemplates = AudioConfig.ReverbTemplates

local SILENCED = { "Running", "Landing", "Climbing", "Swimming" } -- Default character sounds to silence
local ENVIRONMENTAL_REVERB = ReverbTemplates.Neutral -- Environmental reverb applied to everything the listener hears

local selectorItems = {}
for _, name in SILENCED do
	table.insert(selectorItems, "Sound#" .. name)
	table.insert(selectorItems, "AudioPlayer#" .. name)
end
local selector = table.concat(selectorItems, ", ")

local function silence(sound: Instance)
	local volumeOwner = sound :: any
	volumeOwner.Volume = 0
	sound:GetPropertyChangedSignal("Volume"):Connect(function()
		if volumeOwner.Volume ~= 0 then
			volumeOwner.Volume = 0
		end
	end)
end

local function silenceDefaultSounds(character: Model)
	for _, sound in character:QueryDescendants(selector) do
		silence(sound)
	end
	-- Monitor default sounds added after the character is tagged
	character.DescendantAdded:Connect(function(descendant)
		local silenced = table.find(SILENCED, descendant.Name)
		if silenced and (descendant:IsA("Sound") or descendant:IsA("AudioPlayer")) then
			silence(descendant)
		end
	end)
end

local function onTaggedAdded(instance: Instance)
	if instance:IsA("Model") then
		task.spawn(silenceDefaultSounds, instance)
		AnimEventsModule.watchCharacter(instance)
	end
end

local function onTaggedRemoved(instance: Instance)
	if instance:IsA("Model") then
		AnimEventsModule.removeCharacter(instance)
	end
end

CollectionService:GetInstanceAddedSignal("AnimEventsCharacter"):Connect(onTaggedAdded)
CollectionService:GetInstanceRemovedSignal("AnimEventsCharacter"):Connect(onTaggedRemoved)
for _, instance in CollectionService:GetTagged("AnimEventsCharacter") do
	task.spawn(onTaggedAdded, instance)
end

-- Permanent reverb between the camera's listener and the audio output
local listener = workspace.CurrentCamera:WaitForChild("AudioListener", 5)
local audioOutput = SoundService:WaitForChild("AudioDeviceOutput", 5)
local listenerWire = if listener then listener:WaitForChild("Wire", 5) else nil
if listener and audioOutput and listenerWire and listenerWire:IsA("Wire") then
	local environmentReverb = Instance.new("AudioReverb")
	environmentReverb.Name = "EnvironmentReverb"
	for property, value in ENVIRONMENTAL_REVERB do
		(environmentReverb :: any)[property] = value
	end
	environmentReverb.Parent = listener
	-- Retarget the engine's default listener-to-output wire through the reverb
	listenerWire.TargetInstance = environmentReverb
	local outputWire = Instance.new("Wire")
	outputWire.SourceInstance = environmentReverb
	outputWire.TargetInstance = audioOutput
	outputWire.Parent = listener
else
	warn("[ClientAnimEvents] Environmental reverb not set up (missing AudioListener, AudioDeviceOutput, or default Wire)")
end