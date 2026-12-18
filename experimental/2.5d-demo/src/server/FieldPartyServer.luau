-- One server-authored cosmetic roster. This does not form a battle or change its owners.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local FieldParty = require(Shared.FieldParty)
local SharedConstants = require(Shared.Constants)

local FieldPartyServer = {}
local started = false

function FieldPartyServer.start()
	if started then
		return
	end
	started = true
	local leader: number? = nil
	local connections: { [Player]: RBXScriptConnection } = {}
	local function publish(leaving: Player?)
		local classOf: { [number]: string } = {}
		for _, player in Players:GetPlayers() do
			if player ~= leaving then
				classOf[player.UserId] = player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE) :: string?
			end
		end
		local roster = FieldParty.roster(leader, classOf)
		leader = if roster.leader ~= 0 then roster.leader else nil
		-- One JSON attribute keeps leader and roster changes atomic for clients.
		workspace:SetAttribute(SharedConstants.FIELD_PARTY_STATE_ATTRIBUTE, HttpService:JSONEncode(roster))
	end
	local function track(player: Player)
		connections[player] = player:GetAttributeChangedSignal(SharedConstants.CLASS_ATTRIBUTE):Connect(function()
			publish()
		end)
		publish()
	end
	Players.PlayerAdded:Connect(track)
	Players.PlayerRemoving:Connect(function(player)
		if connections[player] then
			connections[player]:Disconnect()
			connections[player] = nil
		end
		publish(player)
	end)
	for _, player in Players:GetPlayers() do
		track(player)
	end
	publish()
end

return FieldPartyServer
