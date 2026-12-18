local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.RpgShared
local Constants = require(Shared.Constants)
local Protocol = require(Shared.Protocol)

local TONES = Constants.TONES

local Net = {}

local action: RemoteEvent
local event: RemoteEvent

local function remote(folder: Instance, name: string): RemoteEvent
	local existing = folder:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local created = Instance.new("RemoteEvent")
	created.Name = name
	created.Parent = folder
	return created
end

function Net.init()
	local folder = ReplicatedStorage:FindFirstChild(Protocol.folder)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = Protocol.folder
	end
	action = remote(folder, Protocol.action)
	event = remote(folder, Protocol.event)
	folder.Parent = ReplicatedStorage
end

function Net.send(player: Player, kind: string, payload: any?)
	event:FireClient(player, kind, payload)
end

function Net.sendAll(kind: string, payload: any?)
	event:FireAllClients(kind, payload)
end

function Net.toast(player: Player, text: string, tone: string?, seconds: number?)
	event:FireClient(player, Protocol.events.toast, { text = text, tone = tone or TONES.INFO, seconds = seconds })
end

function Net.toastAll(text: string, tone: string?)
	event:FireAllClients(Protocol.events.toast, { text = text, tone = tone or TONES.INFO })
end

function Net.onAction(handler: (Player, string, any) -> ())
	return action.OnServerEvent:Connect(function(player, kind, payload)
		if type(kind) == "string" then
			handler(player, kind, payload)
		end
	end)
end

return Net
