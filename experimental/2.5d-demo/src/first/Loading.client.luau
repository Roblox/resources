-- Cover before StarterPlayerScripts require their modules. Scene entry adopts this same GUI.
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")

-- The cover and its veil, as scene entry finds them (PortalFade's COVER_SCREEN_NAME and VEIL_NAME), and the player
-- attribute that says a scene is being made ready (the shared SCENE_PREPARING_ATTRIBUTE). This script runs before
-- those modules arrive, so it names them itself, and each must match its twin.
local COVER_SCREEN_NAME = "PortalFade"
local VEIL_NAME = "Veil"
local SCENE_PREPARING_ATTRIBUTE = "ScenePreparing"

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
if playerGui:FindFirstChild(COVER_SCREEN_NAME) then
	return
end
player:SetAttribute(SCENE_PREPARING_ATTRIBUTE, true)
local gui = Instance.new("ScreenGui")
gui.Name = COVER_SCREEN_NAME
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 100
local veil = Instance.new("Frame")
veil.Name = VEIL_NAME
veil.BackgroundColor3 = Color3.new(0, 0, 0)
veil.BorderSizePixel = 0
veil.Size = UDim2.fromScale(1, 1)
veil.Parent = gui
gui.Parent = playerGui
ReplicatedFirst:RemoveDefaultLoadingScreen()
