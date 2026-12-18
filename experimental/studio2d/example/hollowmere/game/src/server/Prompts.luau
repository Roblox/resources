-- Tells each HUD what one interact press would do now. The runtime picks the target; this names it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.RpgShared
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Protocol = require(Shared.Protocol)
local Messages = require(script.Parent.Messages)
local Net = require(script.Parent.Net)
local World = require(script.Parent.World)

-- The runtime reports a map exit as a target of this kind.
local EXIT_KIND = "exit"
-- The prompt for each map exit that has one, by the exit's id.
local EXIT_PROMPTS = { [Constants.EXITS.DOOR_ELDER] = Messages.PROMPTS.ENTER_MAREN_HOUSE }

local Prompts = {}

local shown: { [Player]: string } = {}
local nextAt = 0

local function textFor(player: Player, target): string?
	local exit = target.exitId or (if target.kind == EXIT_KIND then target.id else nil)
	if exit and EXIT_PROMPTS[exit] then
		return EXIT_PROMPTS[exit]
	end
	local prompt = target.key and World.prompts[target.mapId] and World.prompts[target.mapId][target.key]
	if type(prompt) == "function" then
		return prompt(player)
	end
	return prompt
end

function Prompts.text(player: Player): string?
	local target = World.interactionTarget(player)
	if not target then
		return nil
	end
	local ok, text = pcall(textFor, player, target)
	return if ok and type(text) == "string" then text else nil
end

function Prompts.tick(now: number)
	if now < nextAt or not World.TileMap.GetInteractionTarget then
		return
	end
	nextAt = now + Config.promptEvery
	for _, player in ipairs(Players:GetPlayers()) do
		local text = Prompts.text(player)
		if shown[player] ~= (text or "") then
			shown[player] = text or ""
			Net.send(player, Protocol.events.prompt, if text then { text = text } else { hidden = true })
		end
	end
end

function Prompts.remove(player: Player)
	shown[player] = nil
end

return Prompts
