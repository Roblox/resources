-- What happens when a player talks to a villager: which lines the villager says, and what
-- the talk gives or changes. The words are in DialogueLines.luau.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.RpgShared
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Types = require(Shared.Types)
local Dialogue = require(script.Parent.Dialogue)
local DialogueLines = require(script.Parent.DialogueLines)
local Messages = require(script.Parent.Messages)
local Net = require(script.Parent.Net)
local Quests = require(script.Parent.Quests)
local Stats = require(script.Parent.Stats)
local World = require(script.Parent.World)

local MAIN_STEPS = Constants.MAIN_STEPS
local OBJECTS = Constants.OBJECTS
local PROMPTS = Messages.PROMPTS
local SHOP_CHOICES = Constants.SHOP_CHOICES
local SIDE_STEPS = Constants.SIDE_STEPS
local SPEAKERS = DialogueLines.SPEAKERS
local SWORDS = Constants.SWORDS
local TOASTS = Messages.TOASTS
local TONES = Constants.TONES

local Npcs = {}

local function say(player: Player, speaker: Types.Speaker, lines: { string }, onDone: (() -> ())?)
	Dialogue.open(player, speaker, lines, nil, onDone)
end

-- Copies the lines, with the values put into each line that has a %d placeholder.
local function fill(lines: { string }, ...: number): { string }
	local filled = table.create(#lines)
	for index, line in ipairs(lines) do
		filled[index] = if string.find(line, "%%d") then string.format(line, ...) else line
	end
	return filled
end

local function maren(player: Player)
	local q = Quests.get(player)
	local step = q.main
	local lines = DialogueLines.MAREN
	if step == MAIN_STEPS.TALK_MAREN then
		say(player, SPEAKERS.MAREN, lines.TALK_MAREN, function()
			if q.main ~= MAIN_STEPS.TALK_MAREN then
				return
			end
			if Stats.get(player).sword == SWORDS.NONE then
				Stats.giveSword(player, SWORDS.WOOD)
			end
			Quests.setMain(player, MAIN_STEPS.SLIMES)
			Net.toast(player, TOASTS.GOT_WOODEN_SWORD, TONES.GOOD)
		end)
	elseif step == MAIN_STEPS.SLIMES then
		say(player, SPEAKERS.MAREN, fill(lines.SLIMES, q.slimes))
	elseif step == MAIN_STEPS.RETURN_MAREN then
		say(player, SPEAKERS.MAREN, lines.RETURN_MAREN, function()
			if q.main ~= MAIN_STEPS.RETURN_MAREN then
				return
			end
			Quests.openGate()
			Quests.setMain(player, MAIN_STEPS.LANTERNS)
			Net.toast(player, TOASTS.GOT_OLD_KEY, TONES.GOOD)
		end)
	elseif step == MAIN_STEPS.LANTERNS then
		say(player, SPEAKERS.MAREN, lines.LANTERNS)
	elseif step == MAIN_STEPS.CAVE or step == MAIN_STEPS.CRYSTALS or step == MAIN_STEPS.BOSS then
		say(player, SPEAKERS.MAREN, lines.HOLLOW)
	elseif step == MAIN_STEPS.SUNSTONE or step == MAIN_STEPS.RETURN_SUN then
		say(player, SPEAKERS.MAREN, lines.SUNSTONE)
	else
		say(player, SPEAKERS.MAREN, lines.DONE)
	end
end

local function bram(player: Player)
	local d = Stats.get(player)
	local prices = Config.shop
	local lines = DialogueLines.BRAM
	local choices: { Types.Choice } =
		{ { id = SHOP_CHOICES.POTION, text = string.format(lines.CHOICES.POTION, prices.potion) } }
	if d.sword ~= SWORDS.STEEL then
		table.insert(choices, { id = SHOP_CHOICES.STEEL, text = string.format(lines.CHOICES.STEEL, prices.steel) })
	end
	table.insert(choices, { id = SHOP_CHOICES.BYE, text = lines.CHOICES.BYE })
	Dialogue.open(player, SPEAKERS.BRAM, fill(lines.GREETING, d.gold), choices, function(choice)
		if choice == SHOP_CHOICES.POTION then
			if Stats.spend(player, prices.potion) then
				Stats.addPotion(player, 1)
				Net.toast(player, TOASTS.BOUGHT_POTION, TONES.GOOD)
			else
				Net.toast(player, TOASTS.NOT_ENOUGH_GOLD, TONES.BAD)
			end
		elseif choice == SHOP_CHOICES.STEEL then
			if Stats.spend(player, prices.steel) then
				Stats.giveSword(player, SWORDS.STEEL)
				Net.toast(player, TOASTS.BOUGHT_STEEL_SWORD, TONES.GOOD)
			else
				Net.toast(player, TOASTS.NOT_ENOUGH_GOLD, TONES.BAD)
			end
		end
	end)
end

local function pip(player: Player)
	local q = Quests.get(player)
	local lines = DialogueLines.PIP
	if q.catQuest == SIDE_STEPS.NONE then
		if World.flags.catHome then
			say(player, SPEAKERS.PIP, lines.CAT_CAME_HOME)
			return
		end
		say(player, SPEAKERS.PIP, lines.ASK, function()
			if q.catQuest == SIDE_STEPS.NONE then
				q.catQuest = SIDE_STEPS.ACTIVE
				Quests.refresh(player)
			end
		end)
	elseif q.catQuest == SIDE_STEPS.ACTIVE then
		say(player, SPEAKERS.PIP, lines.WAITING)
	elseif q.catQuest == SIDE_STEPS.FOUND then
		say(player, SPEAKERS.PIP, lines.FOUND, function()
			if q.catQuest == SIDE_STEPS.FOUND then
				local reward = Config.quest
				q.catQuest = SIDE_STEPS.DONE
				Stats.addPotion(player, reward.catPotions)
				Stats.addGold(player, reward.catGold)
				Net.toast(player, string.format(TOASTS.CAT_REWARD, reward.catPotions, reward.catGold), TONES.GOOD)
				Quests.refresh(player)
			end
		end)
	else
		say(player, SPEAKERS.PIP, lines.DONE)
	end
end

local function wren(player: Player)
	local q = Quests.get(player)
	local lines = DialogueLines.WREN
	local needed = Config.quest.herbs
	local herbs = 0
	for _ in pairs(q.herbs) do
		herbs += 1
	end
	if q.herbQuest == SIDE_STEPS.DONE then
		say(player, SPEAKERS.WREN, lines.DONE)
	elseif herbs >= needed then
		say(player, SPEAKERS.WREN, lines.REWARD, function()
			if q.herbQuest ~= SIDE_STEPS.DONE then
				local hearts = Config.quest.herbHearts
				q.herbQuest = SIDE_STEPS.DONE
				Stats.addMaxHearts(player, hearts)
				Net.toast(player, string.format(TOASTS.HERB_REWARD, hearts), TONES.GOOD)
				Quests.refresh(player)
			end
		end)
	elseif q.herbQuest == SIDE_STEPS.ACTIVE then
		say(player, SPEAKERS.WREN, fill(lines.WAITING, herbs, needed))
	else
		say(player, SPEAKERS.WREN, lines.ASK, function()
			if q.herbQuest == SIDE_STEPS.NONE then
				q.herbQuest = SIDE_STEPS.ACTIVE
				Quests.refresh(player)
			end
		end)
	end
end

local function tomas(player: Player)
	local lines = DialogueLines.TOMAS
	say(player, SPEAKERS.TOMAS, if World.flags.gateOpen then lines.GATE_OPEN else lines.GATE_LOCKED)
end

function Npcs.bind()
	World.onInteract(Config.maps.house, OBJECTS.NPC_MAREN, maren, PROMPTS.TALK_TO_MAREN)
	World.onInteract(Config.maps.village, OBJECTS.NPC_BRAM, bram, PROMPTS.SHOP_WITH_BRAM)
	World.onInteract(Config.maps.village, OBJECTS.NPC_PIP, pip, PROMPTS.TALK_TO_PIP)
	World.onInteract(Config.maps.village, OBJECTS.NPC_WREN, wren, PROMPTS.TALK_TO_WREN)
	World.onInteract(Config.maps.village, OBJECTS.NPC_TOMAS, tomas, PROMPTS.TALK_TO_TOMAS)
end

return Npcs
