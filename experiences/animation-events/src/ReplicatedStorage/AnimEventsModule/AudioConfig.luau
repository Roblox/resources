--!strict

local Types = require(script.Parent.Types)

type CustomAudioClip = Types.CustomAudioClip
type ReverbTemplate = Types.ReverbTemplate

local EventClips: { CustomAudioClip } = {
	-- "names" are material names or override attribute values; the same name across entries adds randomly picked variants
	-- "assetID" is the audio ID to use for the clip; asset must be owned or gotten from the Creator Store
	-- "volume" is an optional, alternate core volume for the clip's playback
	-- "playbackRange" is an optional playback range for the clip across its length
	{ names = { "Default", "Plastic", "SmoothPlastic", "Cardboard" }, assetID = "rbxassetid://79904289505719", volume = 1 },
	{ names = { "Grass", "LeafyGrass" }, assetID = "rbxassetid://108760107967616", volume = 1 },
	{ names = { "Grass", "LeafyGrass" }, assetID = "rbxassetid://106764860248474", volume = 1 },
	{ names = { "DiamondPlate", "Metal", "CorrodedMetal" }, assetID = "rbxassetid://91959994591493", volume = 0.9 },
	{ names = { "DiamondPlate", "Metal", "CorrodedMetal" }, assetID = "rbxassetid://116595096195371", volume = 0.9 },
	{ names = { "Asphalt", "Concrete", "Pavement", "Basalt", "Brick", "Rock", "Cobblestone", "Plaster", "Sandstone", "Slate", }, assetID = "rbxassetid://138692681617592", volume = 1 },
	{ names = { "Ice", "Ground", "Pebble", "Salt", "CrackedLava" }, assetID = "rbxassetid://124012589309060", volume = 1, playbackRange = NumberRange.new(0.2, 2) },
	{ names = { "Water" }, assetID = "rbxassetid://117763105452891", volume = 1 },
	{ names = { "Water" }, assetID = "rbxassetid://103594543163549", volume = 1 },
	{ names = { "CeramicTiles", "Marble", "Limestone", "Granite" }, assetID = "rbxassetid://76506465273589", volume = 1 },
	{ names = { "Wood", "WoodPlanks" }, assetID = "rbxassetid://107226717181298", volume = 1 },
	{ names = { "Carpet", "Fabric", "Leather" }, assetID = "rbxassetid://105399368316861", volume = 0.25 },
	{ names = { "Sand" }, assetID = "rbxassetid://121306005890533", volume = 0.25 },
	{ names = { "Rubber", "RoofShingles" }, assetID = "rbxassetid://89341933581397", volume = 1 },
	{ names = { "Snow", "Glacier" }, assetID = "rbxassetid://140359155945740", volume = 1 },
	{ names = { "Foil" }, assetID = "rbxassetid://76787741706449", volume = 1 },
	{ names = { "ClayRoofTiles" }, assetID = "rbxassetid://74644796173271", volume = 1 },
	{ names = { "Glass", "Neon" }, assetID = "rbxassetid://109220172067390", volume = 1 },
	{ names = { "Mud" }, assetID = "rbxassetid://116970587673183", volume = 1 },
	{ names = { "MoltenLava", "ToxicWaste" }, assetID = "rbxassetid://83771761625402", volume = 1 },
	{ names = { "Cheese" }, assetID = "rbxassetid://72506831188173", volume = 1 },
	{ names = { "MetalClink" }, assetID = "rbxassetid://119260182163220", volume = 1 },
	{ names = { "SwimStrokeIdle", "SwimStrokeDeep" }, assetID = "rbxassetid://91865701164224", volume = 1 },
	{ names = { "SwimStrokeIdle", "SwimStrokeDeep" }, assetID = "rbxassetid://80288016185710", volume = 1 },
}

local ReverbTemplates: { [string]: ReverbTemplate } = {
	Neutral = { DecayTime = 0.5, WetLevel = -80 },
	HeavyHit = { DecayTime = 0.9, Diffusion = 0.7, ReferenceFrequency = 1500, LowShelfGain = 2.25, HighCutFrequency = 12000, WetLevel = -5.5 },
	-- Templates based on FMOD reverb environments, mapped to modern AudioReverb class properties
	GenericReverb = { HighCutFrequency = 14500, WetLevel = -8 },
	PaddedCell = { DecayTime = 0.17, HighCutFrequency = 160, WetLevel = -7.8 },
	Room = { DecayTime = 0.4, HighCutFrequency = 6050, WetLevel = -9.4 },
	Bathroom = { Density = 0.6, HighCutFrequency = 2900, WetLevel = 0.5 },
	LivingRoom = { DecayTime = 0.5, HighCutFrequency = 160, WetLevel = -19 },
	StoneRoom = { DecayTime = 2.3, HighCutFrequency = 7800, WetLevel = -8.5 },
	Auditorium = { DecayTime = 4.3, HighCutFrequency = 5850, WetLevel = -11.7 },
	ConcertHall = { DecayTime = 3.9, HighCutFrequency = 5650, WetLevel = -9.8 },
	Cave = { DecayTime = 2.9, WetLevel = -11.3 },
	Arena = { DecayTime = 7.2, HighCutFrequency = 4500, WetLevel = -9.6 },
	Hangar = { DecayTime = 10, HighCutFrequency = 3400, WetLevel = -7.4 },
	CarpettedHallway = { DecayTime = 0.3, HighCutFrequency = 500, WetLevel = -24 },
	Hallway = { HighCutFrequency = 7800, WetLevel = -5.5 },
	StoneCorridor = { DecayTime = 0.27, HighCutFrequency = 9000 },
	Alley = { HighCutFrequency = 8300, WetLevel = -9.8 },
	Forest = { Diffusion = 0.79, HighCutFrequency = 760, WetLevel = -12.3 },
	City = { Diffusion = 0.5, HighCutFrequency = 4050, WetLevel = -26 },
	Mountains = { Diffusion = 0.27, HighCutFrequency = 1220, WetLevel = -24 },
	Quarry = { HighCutFrequency = 3400, WetLevel = -5 },
	Plain = { Diffusion = 0.21, HighCutFrequency = 1670, WetLevel = -28 },
	ParkingLot = { DecayTime = 1.7, WetLevel = -19.5 },
	SewerPipe = { DecayTime = 2.8, Density = 0.6, Diffusion = 0.8, HighCutFrequency = 3400, WetLevel = 1.2 },
	UnderWater = { HighCutFrequency = 500, WetLevel = 7 },
}

return {
	EventClips = EventClips,
	ReverbTemplates = ReverbTemplates,
}