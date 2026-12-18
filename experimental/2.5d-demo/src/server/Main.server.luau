local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local LookApply = require(Shared.LookApply)
local Look = require(Shared.Look)
local SharedConstants = require(Shared.Constants)
local BattleServer = require(script.Parent.BattleServer)
local Characters = require(script.Parent.Characters)
local EditMarkers = require(script.Parent.EditMarkers)
local FieldFoes = require(script.Parent.FieldFoes)
local Interactions = require(script.Parent.Interactions)
local StyleServer = require(script.Parent.StyleServer)
local WeatherServer = require(script.Parent.WeatherServer)
local Adventure = script.Parent.Adventure
local ClassServer = require(Adventure.ClassServer)
local CraftServer = require(Adventure.CraftServer)
local QuestServer = require(Adventure.QuestServer)

EditMarkers.start()
LookApply.apply(game:GetService("Lighting"), Look)
Characters.start()
require(script.Parent.FieldPartyServer).start()
require(script.Parent.Portals).start()
BattleServer.start()
FieldFoes.start()
WeatherServer.start()
QuestServer.start()
Interactions.start()
StyleServer.start()
require(script.Parent.Showcase).start()
-- The demo's remotes: the class picker's and the forge's (RemoteFunctions).
local net = Instance.new("Folder")
net.Name = SharedConstants.ADVENTURE_NET_FOLDER_NAME
ClassServer.start(net)
CraftServer.start(net)
net.Parent = ReplicatedStorage
