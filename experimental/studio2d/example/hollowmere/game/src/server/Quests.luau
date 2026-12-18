-- Quest progress per player, and the shared world changes that move it forward.
-- Gates, lanterns, the seal, crystals, doors and lamps are shared; steps, herbs and rewards are per player.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.RpgShared
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Protocol = require(Shared.Protocol)
local Messages = require(script.Parent.Messages)
local Monsters = require(script.Parent.Monsters)
local Net = require(script.Parent.Net)
local Stats = require(script.Parent.Stats)
local World = require(script.Parent.World)

local EFFECTS = Constants.EFFECTS
local MAIN_STEPS = Constants.MAIN_STEPS
local OBJECTS = Constants.OBJECTS
local OBJECT_PREFIXES = Constants.OBJECT_PREFIXES
local PROMPTS = Messages.PROMPTS
local SIDE_STEPS = Constants.SIDE_STEPS
local STATES = Constants.STATES
local TOASTS = Messages.TOASTS
local TONES = Constants.TONES

local VILLAGE, WOODS, CAVE = Config.maps.village, Config.maps.woods, Config.maps.cave
local tuning = Config.quest

local Quests = { progress = {} :: { [Player]: any } }

local function count(set): number
	local n = 0
	for _ in pairs(set) do
		n += 1
	end
	return n
end

local function mainText(q): string
	local step = q.main
	local text = Messages.QUEST_LOG[step] or Messages.QUEST_LOG[MAIN_STEPS.DONE]
	if step == MAIN_STEPS.SLIMES then
		return string.format(text, q.slimes, tuning.slimesNeeded)
	elseif step == MAIN_STEPS.LANTERNS then
		return string.format(text, count(World.flags.lanterns), tuning.lanterns)
	elseif step == MAIN_STEPS.CRYSTALS then
		return string.format(text, count(World.flags.crystals), tuning.crystals)
	end
	return text
end

function Quests.refresh(player: Player)
	local q = Quests.progress[player]
	if not q then
		return
	end
	local lines = { mainText(q) }
	if q.herbQuest == SIDE_STEPS.ACTIVE then
		table.insert(lines, string.format(Messages.SIDE_QUEST_LOG.HERBS, count(q.herbs), tuning.herbs))
	end
	if q.catQuest == SIDE_STEPS.ACTIVE then
		table.insert(lines, Messages.SIDE_QUEST_LOG.CAT_LOST)
	elseif q.catQuest == SIDE_STEPS.FOUND then
		table.insert(lines, Messages.SIDE_QUEST_LOG.CAT_FOUND)
	end
	player:SetAttribute(Protocol.attributes.quest, table.concat(lines, "\n"))
end

-- Skips steps that the shared world has already completed, for latecomers and for the whole party.
local function normalize(player: Player)
	local q = Quests.progress[player]
	local f = World.flags
	while true do
		local s = q.main
		if s == MAIN_STEPS.LANTERNS and f.sealOpen then
			q.main = MAIN_STEPS.CAVE
		elseif s == MAIN_STEPS.CAVE and (f.bossDoorOpen or World.TileMap.GetPlayerMap(player) == CAVE) then
			q.main = MAIN_STEPS.CRYSTALS
		elseif s == MAIN_STEPS.CRYSTALS and f.bossDoorOpen then
			q.main = MAIN_STEPS.BOSS
		elseif s == MAIN_STEPS.BOSS and f.bossDefeated then
			q.main = MAIN_STEPS.SUNSTONE
		elseif s == MAIN_STEPS.SUNSTONE and f.sunTaken then
			q.main = MAIN_STEPS.RETURN_SUN
		elseif s == MAIN_STEPS.RETURN_SUN and f.finale then
			q.main = MAIN_STEPS.DONE
		else
			break
		end
	end
end

function Quests.everyone()
	for player in pairs(Quests.progress) do
		normalize(player)
		Quests.refresh(player)
	end
end

function Quests.init(player: Player)
	Quests.progress[player] = {
		main = MAIN_STEPS.TALK_MAREN,
		slimes = 0,
		herbs = {},
		herbQuest = SIDE_STEPS.NONE,
		catQuest = SIDE_STEPS.NONE,
	}
	Quests.refresh(player)
end

function Quests.remove(player: Player)
	Quests.progress[player] = nil
end

function Quests.get(player: Player)
	return Quests.progress[player]
end

function Quests.setMain(player: Player, step: string)
	local q = Quests.progress[player]
	q.main = step
	normalize(player)
	Quests.refresh(player)
end

local function toastMap(mapId: string, text: string, tone: string?)
	for _, player in ipairs(World.playersOn(mapId)) do
		Net.toast(player, text, tone)
	end
end

local function setObjectState(mapId: string, key: string, state: string)
	local object = World.object(mapId, key)
	if object then
		World.setState(mapId, object.Id, state)
	end
end

local function showObject(mapId: string, key: string, visible: boolean)
	local object = World.object(mapId, key)
	if object then
		World.show(mapId, object.Id, visible)
	end
end

function Quests.openGate()
	if not World.flags.gateOpen then
		World.flags.gateOpen = true
		setObjectState(VILLAGE, OBJECTS.GATE_EAST, STATES.OPEN)
	end
end

function Quests.monsterKilled(m, player: Player)
	local q = Quests.progress[player]
	if not q or m.map ~= VILLAGE or m.kind ~= Constants.MONSTERS.SLIME or q.main ~= MAIN_STEPS.SLIMES then
		return
	end
	q.slimes += 1
	if q.slimes >= tuning.slimesNeeded then
		q.main = MAIN_STEPS.RETURN_MAREN
		Net.toast(player, TOASTS.MEADOW_SAFE, TONES.GOOD)
	else
		Net.toast(player, string.format(TOASTS.SLIMES_CLEARED, q.slimes, tuning.slimesNeeded))
	end
	Quests.refresh(player)
end

function Quests.bossDefeated(_killer: Player)
	World.flags.bossDefeated = true
	showObject(CAVE, OBJECTS.SUNSTONE, true)
	Quests.everyone()
end

local function lantern(player: Player, key: string)
	local f = World.flags
	if f.lanterns[key] then
		Net.toast(player, TOASTS.LANTERN_ALREADY_LIT)
		return
	end
	if Monsters.guardsAlive(WOODS, key) then
		Net.toast(player, TOASTS.LANTERN_GUARDED, TONES.BAD)
		return
	end
	f.lanterns[key] = true
	setObjectState(WOODS, key, STATES.LIT)
	toastMap(WOODS, string.format(TOASTS.LANTERN_LIT, count(f.lanterns), tuning.lanterns), TONES.GOOD)
	if count(f.lanterns) >= tuning.lanterns and not f.sealOpen then
		f.sealOpen = true
		setObjectState(WOODS, OBJECTS.SEAL, STATES.OPEN)
		Net.toastAll(TOASTS.SEAL_BROKEN, TONES.GOOD)
	end
	Quests.everyone()
end

local function herb(player: Player, key: string)
	local q = Quests.progress[player]
	if q.herbs[key] then
		Net.toast(player, TOASTS.HERB_ALREADY_PICKED)
		return
	end
	q.herbs[key] = true
	if q.herbQuest == SIDE_STEPS.ACTIVE then
		Net.toast(player, string.format(TOASTS.HERB_PICKED, count(q.herbs), tuning.herbs), TONES.GOOD)
	else
		Net.toast(player, TOASTS.HERB_PICKED_UNASKED, TONES.GOOD)
	end
	Quests.refresh(player)
end

local function cat(player: Player)
	local f = World.flags
	if f.catHome then
		return
	end
	f.catHome = true
	showObject(WOODS, OBJECTS.MOCHI, false)
	showObject(VILLAGE, OBJECTS.MOCHI_HOME, true)
	Net.toast(player, TOASTS.CAT_FOUND, TONES.GOOD)
	for other, q in pairs(Quests.progress) do
		if q.catQuest == SIDE_STEPS.ACTIVE or (other == player and q.catQuest == SIDE_STEPS.NONE) then
			q.catQuest = SIDE_STEPS.FOUND
			Quests.refresh(other)
		end
	end
end

local function crystal(player: Player, key: string)
	local f = World.flags
	if f.crystals[key] then
		Net.toast(player, TOASTS.CRYSTAL_ALREADY_LIT)
		return
	end
	f.crystals[key] = true
	setObjectState(CAVE, key, STATES.LIT)
	toastMap(CAVE, string.format(TOASTS.CRYSTAL_LIT, count(f.crystals), tuning.crystals), TONES.GOOD)
	if count(f.crystals) >= tuning.crystals and not f.bossDoorOpen then
		f.bossDoorOpen = true
		setObjectState(CAVE, OBJECTS.BOSS_DOOR, STATES.OPEN)
		toastMap(CAVE, TOASTS.BOSS_DOOR_OPENS, TONES.BAD)
	end
	Quests.everyone()
end

local function chest(player: Player)
	local f = World.flags
	if f.chestOpen then
		Net.toast(player, TOASTS.CHEST_EMPTY)
		return
	end
	f.chestOpen = true
	setObjectState(CAVE, OBJECTS.CHEST, STATES.OPEN)
	Stats.addGold(player, tuning.chestGold)
	Stats.addPotion(player, tuning.chestPotions)
	Net.toast(player, string.format(TOASTS.CHEST_OPENED, tuning.chestGold), TONES.GOOD)
end

local function takeSun(player: Player)
	local f = World.flags
	if not f.bossDefeated or f.sunTaken then
		return
	end
	f.sunTaken = true
	showObject(CAVE, OBJECTS.SUNSTONE, false)
	Net.toastAll(string.format(TOASTS.SUNSTONE_TAKEN, player.DisplayName), TONES.GOOD)
	Quests.everyone()
end

local function fireworks()
	local show = Config.fireworks
	local area = show.area
	local colors = Constants.FIREWORK_COLORS
	for _ = 1, show.bursts do
		for _ = 1, show.perBurst do
			World.fx(
				VILLAGE,
				EFFECTS.FIREWORK,
				area.x + math.random() * area.width,
				area.y + math.random() * area.height,
				colors[math.random(1, #colors)],
				show.life
			)
		end
		task.wait(show.interval)
	end
end

local function finale(player: Player)
	local f = World.flags
	f.finale = true
	showObject(VILLAGE, OBJECTS.SUNSTONE_WELL, true)
	for _, lamp in ipairs(World.maps[VILLAGE]:GetObjects(Constants.TAGS.LAMP)) do
		World.setState(VILLAGE, lamp.Id, STATES.LIT)
	end
	task.spawn(fireworks)
	Quests.everyone()
	local credits = table.clone(Messages.CREDITS)
	table.insert(credits, #credits - 1, string.format(Messages.CREDITS_HERO, player.DisplayName))
	table.insert(credits, #credits - 1, "")
	Net.sendAll(Protocol.events.victory, { title = Messages.VICTORY_TITLE, credits = credits })
end

local wellX, wellY

function Quests.tick(byMap)
	local f = World.flags
	if not f.sunTaken or f.finale or not wellX then
		return
	end
	for _, p in ipairs(byMap[VILLAGE] or {}) do
		local q = Quests.progress[p.player]
		local dx, dy = p.x - wellX, p.y - wellY
		if q and q.main == MAIN_STEPS.RETURN_SUN and dx * dx + dy * dy <= tuning.wellRadius * tuning.wellRadius then
			finale(p.player)
			return
		end
	end
end

function Quests.entered(player: Player, _mapId: string)
	if Quests.progress[player] then
		normalize(player)
		Quests.refresh(player)
	end
end

function Quests.bind()
	local f = World.flags
	World.onInteract(VILLAGE, OBJECTS.GATE_EAST, function(player)
		if not f.gateOpen then
			Net.toast(player, TOASTS.GATE_LOCKED, TONES.BAD)
		end
	end, function()
		return if f.gateOpen then nil else PROMPTS.TRY_GATE
	end)
	World.onInteract(VILLAGE, OBJECTS.MOCHI_HOME, function(player)
		Net.toast(player, TOASTS.CAT_AT_HOME)
	end, PROMPTS.PET_CAT)
	for i = 1, tuning.lanterns do
		local key = OBJECT_PREFIXES.LANTERN .. i
		World.onInteract(WOODS, key, function(player)
			lantern(player, key)
		end, function()
			return if f.lanterns[key] then PROMPTS.LOOK_AT_LANTERN else PROMPTS.LIGHT_LANTERN
		end)
	end
	for i = 1, tuning.herbs do
		local key = OBJECT_PREFIXES.HERB .. i
		World.onInteract(WOODS, key, function(player)
			herb(player, key)
		end, function(player)
			local q = Quests.progress[player]
			return if q and q.herbs[key] then PROMPTS.LOOK_AT_HERB else PROMPTS.PICK_HERB
		end)
	end
	World.onInteract(WOODS, OBJECTS.MOCHI, cat, function()
		return if f.catHome then nil else PROMPTS.PICK_UP_CAT
	end)
	for i = 1, tuning.crystals do
		local key = OBJECT_PREFIXES.CRYSTAL .. i
		World.onInteract(CAVE, key, function(player)
			crystal(player, key)
		end, function()
			return if f.crystals[key] then PROMPTS.LOOK_AT_CRYSTAL else PROMPTS.TOUCH_CRYSTAL
		end)
	end
	World.onInteract(CAVE, OBJECTS.BOSS_DOOR, function(player)
		if not f.bossDoorOpen then
			Net.toast(player, TOASTS.BOSS_DOOR_SHUT, TONES.BAD)
		end
	end, function()
		return if f.bossDoorOpen then nil else PROMPTS.INSPECT_DOOR
	end)
	World.onInteract(CAVE, OBJECTS.CHEST, chest, function()
		return if f.chestOpen then PROMPTS.LOOK_IN_CHEST else PROMPTS.OPEN_CHEST
	end)
	World.onInteract(CAVE, OBJECTS.SUNSTONE, takeSun, function()
		return if f.bossDefeated and not f.sunTaken then PROMPTS.TAKE_SUNSTONE else nil
	end)
	local well = World.object(VILLAGE, OBJECTS.SUNSTONE_WELL)
	if well then
		wellX, wellY = World.cells(VILLAGE, well)
	end
end

return Quests
