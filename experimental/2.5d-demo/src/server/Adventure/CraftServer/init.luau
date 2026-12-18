-- The forge: a player makes a piece of gear at a craft station (an Interactable of Kind
-- craft) once Garrick has read Rowan's letter (Quest.craftOpen), from its Materials and Gold, and the piece goes into
-- its Gear (Adventure/Crafting). The first piece anyone makes moves the story on: Garrick gives
-- back the last page, and his lines go to the player who made it (Quest.interact with the forge). The forge's menu
-- (src/client/Adventure/ForgeMenu) asks through ReplicatedStorage.AdventureNet.Craft, a RemoteFunction: (station,
-- recipe id) in; { ok, reason?, made?, key? } out.
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local AdventureConstants = require(Shared.Adventure.Constants)
local AdventureTypes = require(Shared.Adventure.Types)
local Bag = require(Shared.Adventure.Bag)
local Crafting = require(Shared.Adventure.Crafting)
local Quest = require(Shared.Adventure.Quest)
local SharedConstants = require(Shared.Constants)
local QuestServer = require(script.Parent.QuestServer)
local Interactions = require(script.Parent.Parent.Interactions)
local Constants = require(script.Constants)

local REASONS = AdventureConstants.REASONS
local SPEAKERS = AdventureConstants.SPEAKERS

local CraftServer = {}

local function decode(value: unknown): unknown
	if typeof(value) ~= "string" then
		return nil
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, value)
	return if ok then decoded else nil
end

-- A player's Gear attribute as { [member key] = gear id }.
local function gearOf(player: Player): AdventureTypes.Gear
	local saved = decode(player:GetAttribute(SharedConstants.GEAR_ATTRIBUTE))
	local gear: AdventureTypes.Gear = {}
	if type(saved) == "table" then
		for key, id in saved do
			if type(key) == "string" and type(id) == "string" then
				gear[key] = id
			end
		end
	end
	return gear
end

-- The player makes `recipeId` at `station`: { ok = true, made, key } (the gear id and the member that wears it), or {
-- ok = false, reason } ("not at the forge", "the forge is not open yet", or Crafting.canCraft's reason).
function CraftServer.craft(player: Player, station: unknown, recipeId: unknown): AdventureTypes.CraftReply
	if not Interactions.near(player, station, AdventureConstants.INTERACTABLE_KINDS.CRAFT) then
		return { ok = false, reason = REASONS.NOT_AT_FORGE }
	end
	if not QuestServer.craftOpen() then
		return { ok = false, reason = REASONS.FORGE_NOT_OPEN }
	end
	local gold = player:GetAttribute(SharedConstants.GOLD_ATTRIBUTE)
	local made, reason = Crafting.craft(
		recipeId,
		Bag.clean(decode(player:GetAttribute(SharedConstants.MATERIALS_ATTRIBUTE))),
		if type(gold) == "number" then gold else 0,
		gearOf(player)
	)
	if not made then
		return { ok = false, reason = reason }
	end
	player:SetAttribute(SharedConstants.MATERIALS_ATTRIBUTE, HttpService:JSONEncode(made.materials))
	player:SetAttribute(SharedConstants.GOLD_ATTRIBUTE, made.gold)
	player:SetAttribute(SharedConstants.GEAR_ATTRIBUTE, HttpService:JSONEncode(made.gear))
	-- The story's forge speaks only at its step, after the first piece: elsewhere it says nothing and changes nothing.
	local pages = QuestServer.interact(SPEAKERS.FORGE)
	if #pages > 0 then
		local title = Quest.speaker(SPEAKERS.FORGE) or Constants.FORGE_TITLE
		-- Interactions.near lets only a BasePart through.
		Interactions.say(player, station :: BasePart, { title = title, pages = pages })
	end
	return { ok = true, made = made.made, key = made.key }
end

function CraftServer.start(net: Folder)
	local remote = Instance.new("RemoteFunction")
	remote.Name = SharedConstants.CRAFT_REMOTE_NAME
	remote.OnServerInvoke = function(player: Player, station: unknown, recipeId: unknown)
		return CraftServer.craft(player, station, recipeId)
	end
	remote.Parent = net
end

return CraftServer
