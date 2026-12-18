-- The weather's sounds on this client, from WeatherConfig.sounds (licensed Creator Store audio only): the rain's
-- loop at its volume times the rain's level, and a thunder clip every few seconds while the rain is at least
-- `from`. An id of 0 is not chosen yet and makes no Sound, so the weather is silent until the ids are filled. The
-- Sounds are made at the first shower, under SoundService, and loaded then.
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage.GameShared
local SharedConstants = require(Shared.Constants)
local Types = require(Shared.Types)
local WeatherConfig = require(Shared.WeatherConfig) :: Types.WeatherConfig

local SOUNDS = WeatherConfig.sounds
local THUNDER = SOUNDS.thunder

local WeatherSounds = {}

local made = false
local loop: Sound? = nil
local thunders: { Sound } = {}
local random = Random.new()
local untilThunder = 0

local function sound(id: number, parent: Instance): Sound
	local item = Instance.new("Sound")
	item.SoundId = SharedConstants.ASSET_URI_PREFIX .. tostring(id)
	item.Parent = parent
	return item
end

local function make()
	if made then
		return
	end
	made = true
	local folder = Instance.new("Folder")
	folder.Name = "WeatherAudio"
	if SOUNDS.rain.id ~= 0 then
		local rain = sound(SOUNDS.rain.id, folder)
		rain.Name = "rain"
		rain.Looped = true
		rain.Volume = 0
		loop = rain
	end
	for i, clip in THUNDER.clips do
		if clip.id ~= 0 then
			local thunder = sound(clip.id, folder)
			thunder.Name = "thunder" .. i
			table.insert(thunders, thunder)
		end
	end
	folder.Parent = SoundService
	untilThunder = random:NextNumber(THUNDER.every[1], THUNDER.every[2])
	if #folder:GetChildren() > 0 then
		task.spawn(function()
			ContentProvider:PreloadAsync(folder:GetChildren())
		end)
	end
end

function WeatherSounds.update(dt: number, rain: number)
	make()
	local rainLoop = loop
	if rainLoop then
		local volume = SOUNDS.rain.volume * rain
		if math.abs(rainLoop.Volume - volume) > 0.005 then
			rainLoop.Volume = volume
		end
		if rain > 0 and not rainLoop.IsPlaying then
			rainLoop:Play()
		elseif rain <= 0 and rainLoop.IsPlaying then
			rainLoop:Stop()
		end
	end
	if #thunders > 0 and rain >= THUNDER.from then
		untilThunder -= dt
		if untilThunder <= 0 then
			untilThunder = random:NextNumber(THUNDER.every[1], THUNDER.every[2])
			local thunder = thunders[random:NextInteger(1, #thunders)]
			thunder.Volume = THUNDER.volume * rain
			SoundService:PlayLocalSound(thunder)
		end
	end
end

function WeatherSounds.stop()
	if loop and loop.IsPlaying then
		loop:Stop()
	end
	untilThunder = random:NextNumber(THUNDER.every[1], THUNDER.every[2])
end

return WeatherSounds
