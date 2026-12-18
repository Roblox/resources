local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.RpgShared
local Protocol = require(Shared.Protocol)
local Config = require(Shared.Config)

print(string.format("[Hollowmere] client %s", Config.build))

local Status = require(script.Status)
local Notices = require(script.Notices)
local Dialogue = require(script.Dialogue)
local Portraits = require(script.Portraits)
local Prompt = require(script.Prompt)
local Screens = require(script.Screens)

local player = Players.LocalPlayer

-- The HUD's two layers, with the order that Roblox draws them in.
local HUD_NAME, HUD_ORDER = "HollowmereHud", 10
local OVERLAY_NAME, OVERLAY_ORDER = "HollowmereOverlay", 11
local PLAYER_GUI = "PlayerGui"

local ENTER = { [Enum.KeyCode.Return] = true, [Enum.KeyCode.KeypadEnter] = true }
local DIGITS = {}
for number, name in { "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" } do
	DIGITS[Enum.KeyCode[name]] = number
	DIGITS[Enum.KeyCode["Keypad" .. name]] = number
end

local function screenGui(name, order, ignoreInset)
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = ignoreInset
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = order
	return gui
end
-- Panels stay clear of Roblox's top bar; the fainted and victory screens cover the whole window.
local hud = screenGui(HUD_NAME, HUD_ORDER, false)
local overlay = screenGui(OVERLAY_NAME, OVERLAY_ORDER, true)

Status.mount(hud, player, Protocol.attributes)
local notices = Notices.mount(hud)
-- Assigned once the server has created its remotes; only a dialogue event, which needs them too, can call it.
local action
local dialogue = Dialogue.mount(hud, function(id, choice)
	action:FireServer(Protocol.actions.choose, { dialogue = id, choice = choice })
end, Portraits.face)
local screens = Screens.mount(overlay)
local prompt = Prompt.mount(hud, function()
	return dialogue.isOpen() or screens.isOpen()
end)
-- The waits below are for instances that Roblox or the server makes while the game runs,
-- so this script can start before they exist.
local playerGui = player:WaitForChild(PLAYER_GUI)
hud.Parent = playerGui
overlay.Parent = playerGui

local remotes = ReplicatedStorage:WaitForChild(Protocol.folder)
action = remotes:WaitForChild(Protocol.action)
local event = remotes:WaitForChild(Protocol.event)

local handlers = {
	[Protocol.events.toast] = notices.toast,
	[Protocol.events.banner] = notices.banner,
	[Protocol.events.boss] = notices.boss,
	[Protocol.events.hit] = notices.hit,
	[Protocol.events.dialogue] = dialogue.open,
	[Protocol.events.prompt] = prompt.set,
	[Protocol.events.dead] = screens.dead,
	[Protocol.events.respawned] = screens.respawned,
	[Protocol.events.victory] = screens.victory,
}

event.OnClientEvent:Connect(function(kind, payload)
	local handler = handlers[kind]
	if handler then
		handler(if type(payload) == "table" then payload else {})
	end
end)

-- The Studio2D runtime owns W, A, S, D, the arrow keys and E, so none of them is bound here.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	local key = input.KeyCode
	if key == Enum.KeyCode.Q then
		action:FireServer(Protocol.actions.potion)
	elseif screens.isOpen() then
		if key == Enum.KeyCode.Space then
			screens.dismiss()
		end
	elseif dialogue.isOpen() then
		if key == Enum.KeyCode.Space or ENTER[key] then
			dialogue.advance()
		elseif DIGITS[key] then
			dialogue.choose(DIGITS[key])
		end
	elseif key == Enum.KeyCode.Space then
		action:FireServer(Protocol.actions.attack)
	end
end)
