--!strict
-- Starts every server system in a fixed order, so nothing depends on the order Roblox happens to run scripts in

local ServerScriptService = game:GetService("ServerScriptService")

local CarveServer = require(ServerScriptService.CarveServer)
local ContactPirouette = require(ServerScriptService.ContactPirouette)
local PlayerSettings = require(ServerScriptService.PlayerSettings)
local ShootingStars = require(ServerScriptService.ShootingStars)
local StationServer = require(ServerScriptService.StationServer)
local WorldStreamer = require(ServerScriptService.WorldStreamer)

-- The world first: ice tiles, wraps and fast travel's Relocate, which the rest build on
WorldStreamer.start()
CarveServer.start()
StationServer.start()
PlayerSettings.start()
ContactPirouette.start()
ShootingStars.start()
