-- The battle's sounds: each cue name (BattleData.cueNames, plus hit, hurt, parry, dodge, break, heal,
-- victory and the music) plays its Sound from GameShared.BattleAudio (licensed Creator Store audio). The
-- Sounds are made once, under SoundService, and loaded at client start. A name with no entry plays nothing.
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage.GameShared
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local BattleAudio = require(Shared.BattleAudio) :: SharedTypes.BattleAudio
local ClientConstants = require(script.Parent.Constants)
local Constants = require(script.Constants)

local BattleSounds = {}

local folder: Folder? = nil
local playing: Sound? = nil

local function sounds(): Folder
	if folder then
		return folder
	end
	local made = Instance.new("Folder")
	made.Name = "BattleAudio"
	for name, entry in BattleAudio.sounds do
		local sound = Instance.new("Sound")
		sound.Name = name
		sound.SoundId = SharedConstants.ASSET_URI_PREFIX .. tostring(entry.id)
		sound.Volume = entry.volume or Constants.DEFAULT_VOLUME
		sound.Parent = made
	end
	made.Parent = SoundService
	folder = made
	return made
end

-- Makes the Sounds and asks for their audio, so the first swing of a battle is heard.
function BattleSounds.preload()
	task.spawn(function()
		ContentProvider:PreloadAsync(sounds():GetChildren())
	end)
end

function BattleSounds.play(name: string)
	local sound = sounds():FindFirstChild(name)
	if sound and sound:IsA("Sound") then
		SoundService:PlayLocalSound(sound)
	end
end

-- The battle music: on at the opening, off at the end.
function BattleSounds.music(on: boolean)
	if playing then
		playing:Stop()
		playing:Destroy()
		playing = nil
	end
	local source = on and sounds():FindFirstChild(ClientConstants.SOUNDS.MUSIC)
	if source and source:IsA("Sound") then
		local music = source:Clone()
		music.Looped = true
		music.Parent = SoundService
		music:Play()
		playing = music
	end
end

return BattleSounds
