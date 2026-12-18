-- Studio-only test hook: ServerStorage.RpgDebug, a BindableFunction that clients cannot reach.
-- It runs the same handlers an E press reaches and moves players only through TileMap.Travel.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage.RpgShared
local Constants = require(Shared.Constants)
local Protocol = require(Shared.Protocol)
local Combat = require(script.Parent.Combat)
local Dialogue = require(script.Parent.Dialogue)
local Monsters = require(script.Parent.Monsters)
local Net = require(script.Parent.Net)
local Prompts = require(script.Parent.Prompts)
local Quests = require(script.Parent.Quests)
local Stats = require(script.Parent.Stats)
local World = require(script.Parent.World)

local HOOK_NAME = "RpgDebug"
-- More damage than any monster has health, so one hit kills.
local LETHAL_DAMAGE = 999
-- The commands that run with no player in the game.
local NO_PLAYER_COMMANDS = { state = true, monsters = true, object = true }
local TICK_ATTRIBUTES = Constants.TICK_ATTRIBUTES

local Debug = {}

local function round(value: number?): number?
	return if value then math.floor(value * 10 + 0.5) / 10 else nil
end

local function summary(): string
	local flags = {}
	for name, value in pairs(World.flags) do
		if type(value) == "table" then
			local n = 0
			for _ in pairs(value) do
				n += 1
			end
			flags[name] = n
		else
			flags[name] = value
		end
	end
	local players = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local d = Stats.get(player) or {}
		local q = Quests.get(player) or {}
		local position = World.position(player)
		local open = Dialogue.peek(player)
		table.insert(players, {
			name = player.Name,
			map = position and position.mapId,
			x = round(position and position.x),
			y = round(position and position.y),
			facing = position and position.facing,
			hearts = d.hearts,
			maxHearts = d.maxHearts,
			gold = d.gold,
			xp = d.xp,
			level = d.level,
			potions = d.potions,
			sword = d.sword,
			dead = d.dead,
			main = q.main,
			slimes = q.slimes,
			herbQuest = q.herbQuest,
			catQuest = q.catQuest,
			quest = player:GetAttribute(Protocol.attributes.quest),
			dialogue = open and open.id,
		})
	end
	local monsters = {}
	for mapId, list in pairs(Monsters.byMap) do
		local alive = 0
		for _, m in ipairs(list) do
			if m.alive then
				alive += 1
			end
		end
		monsters[mapId] = string.format("%d/%d", alive, #list)
	end
	return HttpService:JSONEncode({
		flags = flags,
		players = players,
		monstersAlive = monsters,
		bossDefeated = Monsters.isBossDefeated(),
		tickMsAverage = script.Parent:GetAttribute(TICK_ATTRIBUTES.AVERAGE),
		tickMsWorst = script.Parent:GetAttribute(TICK_ATTRIBUTES.WORST),
	})
end

local commands = {}

function commands.state()
	return summary()
end

function commands.travel(player: Player, mapId: string, spawn: string?)
	return World.TileMap.Travel(player, mapId, spawn)
end

function commands.interact(player: Player, mapId: string, key: string)
	local handler = World.handlers[mapId] and World.handlers[mapId][key]
	assert(handler, "no handler for " .. mapId .. "/" .. key)
	handler(player, World.object(mapId, key))
	return "ok"
end

function commands.choose(player: Player, choice: string?)
	local open = Dialogue.peek(player)
	assert(open, "no open dialogue")
	Dialogue.choose(player, { dialogue = open.id, choice = choice })
	return "ok"
end

function commands.attack(player: Player)
	Combat.attack(player)
	return "ok"
end

function commands.prompt(player: Player)
	return HttpService:JSONEncode({ target = World.interactionTarget(player), text = Prompts.text(player) })
end

function commands.potion(player: Player)
	Stats.drinkPotion(player)
	return "ok"
end

function commands.hurt(player: Player, amount: number)
	return if Stats.damage(player, amount) then "ok" else "ignored"
end

function commands.event(player: Player, kind: string, payload)
	Net.send(player, kind, payload)
	return "ok"
end

function commands.gold(player: Player, amount: number)
	Stats.addGold(player, amount)
	return "ok"
end

function commands.kill(player: Player, mapId: string, key: string)
	for _, m in ipairs(Monsters.byMap[mapId] or {}) do
		if m.key == key then
			Monsters.hit(m, LETHAL_DAMAGE, m.x, m.y - 1, player, os.clock())
			return if m.alive then "still alive" else "ok"
		end
	end
	error("no monster " .. key)
end

function commands.object(_player: Player, mapId: string, key: string)
	local object = World.object(mapId, key)
	assert(object, "no object " .. key)
	local record = object:Get()
	local x, y = World.cells(mapId, object)
	return string.format(
		"%s state=%s hidden=%s facing=%s at (%.1f,%.1f)",
		key,
		tostring(record.state),
		tostring(record.hidden == true),
		tostring(record.facing),
		x,
		y
	)
end

function commands.monsters(_player: Player, mapId: string)
	local rows = {}
	for _, m in ipairs(Monsters.byMap[mapId] or {}) do
		table.insert(
			rows,
			string.format(
				"%s %s hp=%d %s (%.1f,%.1f) %s",
				m.key,
				m.kind,
				m.hp,
				if m.alive then "alive" else "dead",
				m.x,
				m.y,
				m.state
			)
		)
	end
	return table.concat(rows, "\n")
end

function Debug.init()
	local hook = ServerStorage:FindFirstChild(HOOK_NAME) or Instance.new("BindableFunction")
	hook.Name = HOOK_NAME
	hook.OnInvoke = function(command: string, ...)
		local run = commands[command]
		if not run then
			return "unknown command " .. tostring(command)
		end
		local player = Players:GetPlayers()[1]
		if not NO_PLAYER_COMMANDS[command] and not player then
			return "no player"
		end
		local ok, result = pcall(run, player, ...)
		return if ok then result else "error: " .. tostring(result)
	end
	hook.Parent = ServerStorage
end

return Debug
