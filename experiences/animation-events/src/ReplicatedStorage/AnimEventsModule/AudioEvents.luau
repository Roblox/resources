--!strict

local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local AudioConfig = require(script.Parent.AudioConfig)
local DebugOutput = require(script.Parent.DebugOutput).new("[AudioEvents]")
local ReverbTemplates = AudioConfig.ReverbTemplates
local Types = require(script.Parent.Types)

local MIN_MOVE_SPEED = 2 -- Character movement speed below which to skip audio events
local AUDIBILITY_THRESHOLD = 0.006

local audioListener: AudioListener? = nil
local random = Random.new()

type CustomAudioClip = Types.CustomAudioClip
type ReverbTemplate = Types.ReverbTemplate

local AudioEvents = {}

local function checkClipLoaded(audioPlayer: AudioPlayer, clip: CustomAudioClip)
	if not audioPlayer.IsReady then
		audioPlayer:GetPropertyChangedSignal("IsReady"):Wait() -- Also fires when the load fails
	end
	if audioPlayer.IsReady then return end
	local status = ContentProvider:GetAssetFetchStatus(clip.assetID)
	warn(string.format("[AudioEvents] %s audio asset (%s) did not load (%s)", table.concat(clip.names, "|"), clip.assetID, status.Name))
end

local audioLibrary: { [string]: { AudioPlayer } } = {}
if RunService:IsClient() then
	local folder = Instance.new("Folder")
	folder.Name = "AnimEventAudio"
	for _, clip in AudioConfig.EventClips do
		local audioPlayer = Instance.new("AudioPlayer")
		audioPlayer.Name = table.concat(clip.names, "|")
		audioPlayer.Asset = clip.assetID
		audioPlayer.Volume = clip.volume or 1
		if clip.playbackRange then
			audioPlayer.PlaybackRegion = clip.playbackRange
		end
		audioPlayer.Parent = folder
		for _, name in clip.names do
			local variants = audioLibrary[name] or {}
			audioLibrary[name] = variants
			table.insert(variants, audioPlayer)
		end
		task.spawn(checkClipLoaded, audioPlayer, clip)
	end
	folder.Parent = SoundService
end

local function getAudioListener(): AudioListener?
	local camera = workspace.CurrentCamera
	if audioListener and audioListener.Parent == camera then
		return audioListener
	end
	audioListener = if camera then camera:FindFirstChildWhichIsA("AudioListener") else nil
	if audioListener then
		audioListener.AcousticSimulationEnabled = true
	end
	return audioListener
end

-- Function to measure edge of the water surface above a position
-- Only air ends the scan, so water under rock reads as deep, not shallow
local function measureSurfaceY(position: Vector3): number
	local columnMin = (position / 4):Floor() * 4
	local region = Region3.new(columnMin, columnMin + Vector3.new(4, 64, 4))
	local materials = workspace.Terrain:ReadVoxels(region, 4)
	local cells = 0
	for y = 1, 16 do
		if materials[1][y][1] == Enum.Material.Air then break end
		cells = y
	end
	return columnMin.Y + cells * 4
end

function AudioEvents.playAudio(character: Model, eventName: string?, eventPart: BasePart, materialName: string?)
	-- Find AudioEmitter to process audio through
	local emitterPointer = character:FindFirstChild("EmitterPointer") :: ObjectValue?
	local audioEmitter = emitterPointer and emitterPointer.Value
	if not audioEmitter or not audioEmitter:IsA("AudioEmitter") then
		DebugOutput(character.Name, "has no valid audio emitter")
		return
	end

	-- A material hit picks clips by material or override name, falling back to "Default"
	-- An event with no raycast has no material or override, so it picks clips by its own event name
	local variants: { AudioPlayer }?
	if materialName then
		variants = audioLibrary[materialName] or audioLibrary["Default"]
	elseif eventName then
		variants = audioLibrary[eventName]
	end
	if not variants then
		DebugOutput(character.Name, "found no custom audio template for", materialName or eventName)
		return
	end
	local audioPlayer = variants[random:NextInteger(1, #variants)]
	local volumeFactor, playbackSpeed, pitch = 1, 1, 1
	local useReverb: ReverbTemplate? = nil

	-- Fine-tune events by passed name
	if eventName == "FootStep" then
		-- Adjust volume by movement speed using 16 as default
		local speed = eventPart.AssemblyLinearVelocity.Magnitude
		if speed < MIN_MOVE_SPEED then return end -- Skip footstep audio at speeds below minimum
		volumeFactor = math.min((speed - MIN_MOVE_SPEED) / (16 - MIN_MOVE_SPEED), 1)

		-- Random playback speed for subtle variations in consecutive sounds
		playbackSpeed = random:NextNumber(0.96, 1.04)

	elseif eventName == "LadderGrip" then
		-- Adjust volume by climbing speed
		local speed = eventPart.AssemblyLinearVelocity.Magnitude
		if speed < MIN_MOVE_SPEED then return end -- Skip ladder grip audio at speeds below minimum
		volumeFactor = math.min(speed / 12, 1)

		-- Random playback speed for subtle variations in consecutive sounds
		local speedAdjust = math.min(speed, 12) * 0.01
		playbackSpeed = random:NextNumber(0.96 + speedAdjust, 1 + speedAdjust)

	elseif eventName == "SwimStrokeDeep" or eventName == "SwimStrokeIdle" then
		-- Get or set depth below water surface, clamped at 40 studs and measured once per character
		-- Surface is re-measured after moving 10 studs or when event part is above the stored value
		local position = eventPart.Position
		local surface = character:GetAttribute("WaterSurface")
		if typeof(surface) ~= "Vector3"
			or Vector2.new(position.X - surface.X, position.Z - surface.Z).Magnitude > 10
			or position.Y > surface.Y then
			surface = Vector3.new(position.X, measureSurfaceY(position), position.Z)
			character:SetAttribute("WaterSurface", surface)
		end
		local depthFraction = math.clamp((surface.Y - position.Y) / 40, 0, 1)

		-- Adjust volume and pitch by swimming depth and/or speed
		if eventName == "SwimStrokeIdle" then
			volumeFactor = math.lerp(1, 0.25, depthFraction)
			pitch = math.lerp(1, 0.5, depthFraction)
		elseif eventName == "SwimStrokeDeep" then
			local speed = eventPart.AssemblyLinearVelocity.Magnitude
			volumeFactor = math.min((speed / 12) * math.lerp(1, 0.25, depthFraction), 1)
			pitch = math.lerp(0.75, 0.5, depthFraction)
			if depthFraction > 0.05 then
				-- Clone reverb template and adjust by depth
				local adjustedReverb = table.clone(ReverbTemplates["UnderWater"])
				adjustedReverb.DecayTime = math.lerp(0.5, 1.5, depthFraction)
				adjustedReverb.WetLevel = math.lerp(-40, 7, depthFraction)
				adjustedReverb.DryLevel = math.lerp(0, -20, depthFraction)
				adjustedReverb.HighCutFrequency = 20000 * (500 / 20000) ^ depthFraction
				useReverb = adjustedReverb
			end
		end

		-- Randomize playback speed for subtle variations in consecutive sounds
		playbackSpeed = random:NextNumber(0.98, 1.02)

	elseif eventName == "Landed" then
		-- Calculate adjusted volume by downward velocity on landing
		local impactSpeed = math.max(-eventPart.AssemblyLinearVelocity.Y, 0)
		if impactSpeed <= 20 then return end -- Ignore impacts which are effectively small step-downs
		local t = math.clamp((impactSpeed - 20) / (100 - 20), 0, 1)
		volumeFactor = math.lerp(1.25, 3, t)
		useReverb = table.clone(ReverbTemplates["HeavyHit"])
	end

	-- Audio playback
	if volumeFactor > 0 and audioPlayer.IsReady then
		-- Move audio emitter to specific part in character's model
		audioEmitter.Parent = eventPart

		-- If resulting volume is not above an audibility threshold, as in distant characters, skip playback
		local listener = getAudioListener()
		if listener and listener:GetAudibilityFor(audioEmitter) < AUDIBILITY_THRESHOLD then return end

		-- Create temporary clone of audio player and chained effects for playback
		local clone = audioPlayer:Clone()
		clone.Volume *= volumeFactor
		clone.PlaybackSpeed = playbackSpeed
		clone.Parent = character

		-- Create reverb filter and adjust its properties
		local eventReverb = Instance.new("AudioReverb")
		eventReverb.Name = "EventReverb"
		eventReverb.Bypass = true
		if useReverb then
			for property, value in useReverb do
				(eventReverb :: any)[property] = value
			end
			eventReverb.Bypass = false
		end
		eventReverb.Parent = clone

		-- Create audio pitch shifter
		local shifter = Instance.new("AudioPitchShifter")
		shifter.Pitch = pitch
		shifter.Bypass = pitch == 1
		shifter.Parent = clone

		-- Wire clone to reverb to shifter to emitter
		local reverbWire = Instance.new("Wire")
		reverbWire.SourceInstance = clone
		reverbWire.TargetInstance = eventReverb
		reverbWire.Parent = clone
		local shifterWire = Instance.new("Wire")
		shifterWire.SourceInstance = eventReverb
		shifterWire.TargetInstance = shifter
		shifterWire.Parent = clone
		local emitterWire = Instance.new("Wire")
		emitterWire.SourceInstance = shifter
		emitterWire.TargetInstance = audioEmitter
		emitterWire.Parent = clone

		-- Play the clone and clean up afterward
		clone:Play()
		local decay = if useReverb then eventReverb.DecayTime else 0
		Debris:AddItem(clone, (audioPlayer.TimeLength / playbackSpeed) + decay + 0.5)
	end
end

return AudioEvents