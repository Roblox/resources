--!strict
-- Starts every client system in a fixed order, so nothing depends on the order Roblox happens to run scripts in.
-- Character systems start for each character the local player gets and are stopped when it's removed.
-- ReplicatedFirst's LoadingVeil runs on its own, since it has to cover the screen before anything else arrives

local Players = game:GetService("Players")

local player = Players.LocalPlayer
local playerScripts = script.Parent
local Character = playerScripts:WaitForChild("Character")

local Aurora = require(playerScripts:WaitForChild("Aurora"))
local FilmCamera = require(playerScripts:WaitForChild("FilmCamera"))
local FrostyBreath = require(playerScripts:WaitForChild("FrostyBreath"))
local LakeReflection = require(playerScripts:WaitForChild("LakeReflection"))
local Landscape = require(playerScripts:WaitForChild("Landscape"))
local SeamDebug = require(playerScripts:WaitForChild("SeamDebug"))
local ShootingStar = require(playerScripts:WaitForChild("ShootingStar"))
local SkateCarve = require(playerScripts:WaitForChild("SkateCarve"))
local SkateHUD = require(playerScripts:WaitForChild("SkateHUD"))
local SkateSounds = require(playerScripts:WaitForChild("SkateSounds"))
local SpeedLines = require(playerScripts:WaitForChild("SpeedLines"))
local Stars = require(playerScripts:WaitForChild("Stars"))
local StationMarkers = require(playerScripts:WaitForChild("StationMarkers"))
local WinterAmbience = require(playerScripts:WaitForChild("WinterAmbience"))
local WorldWrap = require(playerScripts:WaitForChild("WorldWrap"))

type CharacterSystem = { start: (character: Model) -> () -> () }

-- In the order each character's systems start: its animations first, then how it moves and what it plays
local CHARACTER_SYSTEMS: { CharacterSystem } = {
	require(Character:WaitForChild("SkatingAnimations")) :: CharacterSystem,
	require(Character:WaitForChild("SkateGlide")) :: CharacterSystem,
	require(Character:WaitForChild("SkateSprint")) :: CharacterSystem,
	require(Character:WaitForChild("SkateJump")) :: CharacterSystem,
	require(Character:WaitForChild("Pirouette")) :: CharacterSystem,
	require(Character:WaitForChild("IdleFidgets")) :: CharacterSystem,
}

-- The camera and its overlay first, which the HUD lays itself out against; then the world, its sky and effects
FilmCamera.start()
WorldWrap.start()
LakeReflection.start()
Landscape.start()
Stars.start()
Aurora.start()
ShootingStar.start()
StationMarkers.start()
SkateCarve.start()
FrostyBreath.start()
SpeedLines.start()
SkateSounds.start()
WinterAmbience.start()
SeamDebug.start()
SkateHUD.start()

local function startCharacter(character: Model)
	local stops: { () -> () } = {}
	local removed = false
	local connection: RBXScriptConnection
	connection = player.CharacterRemoving:Connect(function(leaving)
		if leaving ~= character then
			return
		end
		removed = true
		connection:Disconnect()
		for _, stop in stops do
			stop()
		end
	end)
	for _, system in CHARACTER_SYSTEMS do
		local stop = system.start(character)
		if removed then
			stop()
		else
			table.insert(stops, stop)
		end
	end
end

player.CharacterAdded:Connect(startCharacter)
if player.Character then
	task.spawn(startCharacter, player.Character)
end
