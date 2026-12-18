-- Which class each player plays (the player attribute Class). One player at most holds each
-- class (Adventure/Classes.claim over every player in the server). A player with no class picks one anywhere (the
-- picker opens at first spawn); a player who holds one changes it only at the guild board (an Interactable of Kind
-- guild), and only while the story allows (Quest.classOpen: until the players hold Rowan's tome). A player with no
-- class cannot start a battle (BattleServer). The picker (src/client/Adventure/ClassPicker) asks through
-- ReplicatedStorage.AdventureNet.PickClass, a RemoteFunction: (class id, guild board?) in; true, or false and the
-- reason, out.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local AdventureConstants = require(Shared.Adventure.Constants)
local AdventureTypes = require(Shared.Adventure.Types)
local Classes = require(Shared.Adventure.Classes)
local SharedConstants = require(Shared.Constants)
local QuestServer = require(script.Parent.QuestServer)
local Interactions = require(script.Parent.Parent.Interactions)

local REASONS = AdventureConstants.REASONS

local ClassServer = {}

-- { [UserId] = class id } of every player in the server who holds a class.
local function classOf(): AdventureTypes.ClassOf
	local out: AdventureTypes.ClassOf = {}
	for _, player in Players:GetPlayers() do
		local class = player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE)
		if Classes.known(class) then
			-- A known class is a string: Classes.known has checked it.
			out[player.UserId] = class :: string
		end
	end
	return out
end

-- The player picks the class `id`, at `board` (the guild board, for a change of class): true, or false and the
-- reason ("unknown class", "taken", "locked", "in battle" or "not at the guild board").
function ClassServer.pick(player: Player, id: unknown, board: unknown): (boolean, string?)
	if player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
		return false, REASONS.IN_BATTLE
	end
	local after, reason = Classes.claim(classOf(), player.UserId, id, not QuestServer.classOpen())
	if not after then
		return false, reason
	end
	local current = player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE)
	if
		Classes.known(current)
		and current ~= id
		and not Interactions.near(player, board, AdventureConstants.INTERACTABLE_KINDS.GUILD)
	then
		return false, REASONS.NOT_AT_GUILD_BOARD
	end
	player:SetAttribute(SharedConstants.CLASS_ATTRIBUTE, id)
	return true, nil
end

function ClassServer.start(net: Folder)
	local remote = Instance.new("RemoteFunction")
	remote.Name = SharedConstants.PICK_CLASS_REMOTE_NAME
	remote.OnServerInvoke = function(player: Player, id: unknown, board: unknown)
		return ClassServer.pick(player, id, board)
	end
	remote.Parent = net
end

return ClassServer
