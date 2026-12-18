local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.RpgShared
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Protocol = require(Shared.Protocol)

-- The Studio2D plugin's Game setup puts the runtime in this folder. It is the one thing this
-- script cannot expect, because a place can hold the game's scripts and not the runtime.
local RUNTIME_FOLDER = "Studio2D"
local TICK_ATTRIBUTES = Constants.TICK_ATTRIBUTES
-- Tick costs are reported in milliseconds, rounded down to a hundredth.
local MILLISECONDS_PER_SECOND = 1000
local HUNDREDTHS = 100

local root = ReplicatedStorage:FindFirstChild(RUNTIME_FOLDER)
if not root then
	warn("[Hollowmere] ReplicatedStorage.Studio2D is missing. Run Game setup in the Studio2D plugin.")
	return
end
local TileMap = require(root.TileMap)

local Net = require(script.Net)
local World = require(script.World)
local Stats = require(script.Stats)
local Monsters = require(script.Monsters)
local Combat = require(script.Combat)
local Dialogue = require(script.Dialogue)
local Messages = require(script.Messages)
local Quests = require(script.Quests)
local Npcs = require(script.Npcs)
local Prompts = require(script.Prompts)

Net.init()
World.init(TileMap)
local runtimeVersion = tostring(TileMap.version)
local features = {
	{ name = "combat", present = TileMap.GetPlayerPosition ~= nil, api = "GetPlayerPosition" },
	{ name = "prompts", present = TileMap.GetInteractionTarget ~= nil, api = "GetInteractionTarget" },
	{ name = "portraits", present = World.maps[Config.maps.village].GetSliceImage ~= nil, api = "GetSliceImage" },
}
local missing = {}
for _, feature in features do
	if not feature.present then
		table.insert(missing, feature.name)
		warn(
			string.format("[Hollowmere] runtime %s has no %s, so %s is off.", runtimeVersion, feature.api, feature.name)
		)
	end
end
Monsters.init()
Monsters.onKilled = Quests.monsterKilled
Monsters.onBossDefeated = Quests.bossDefeated
Quests.bind()
Npcs.bind()
if RunService:IsStudio() then
	require(script.Debug).init()
end

Net.onAction(function(player, kind, payload)
	if kind == Protocol.actions.attack then
		Combat.attack(player)
	elseif kind == Protocol.actions.potion then
		Stats.drinkPotion(player)
	elseif kind == Protocol.actions.choose then
		Dialogue.choose(player, payload)
	end
end)

local function joined(player: Player)
	Stats.init(player)
	Quests.init(player)
	if #missing > 0 then
		-- A toast sent before the HUD mounts is lost.
		task.delay(Config.oldRuntimeNoticeDelay, function()
			if player.Parent then
				local text = string.format(Messages.TOASTS.OLD_RUNTIME, table.concat(missing, ", "))
				Net.toast(player, text, Constants.TONES.BAD, Config.oldRuntimeNoticeTime)
			end
		end)
	end
end
Players.PlayerAdded:Connect(joined)
for _, player in ipairs(Players:GetPlayers()) do
	joined(player)
end
Players.PlayerRemoving:Connect(function(player)
	Stats.remove(player)
	Quests.remove(player)
	Dialogue.remove(player)
	Combat.remove(player)
	Prompts.remove(player)
end)

TileMap.PlayerEnteredMap:Connect(function(player, mapId)
	Net.send(player, Protocol.events.banner, { title = Config.mapNames[mapId] or mapId })
	Quests.entered(player, mapId)
	Monsters.entered(player, mapId)
end)

-- Tick cost in milliseconds, readable from Studio as attributes on this script.
local ticks, total, worst = 0, 0, 0
local elapsed = 0
RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	if elapsed < Config.monster.tick then
		return
	end
	local step = math.min(elapsed, Config.tick.maxStep)
	elapsed = 0
	local started = os.clock()
	local byMap = World.snapshot()
	Monsters.tick(step, byMap, started)
	World.step(started, byMap, Stats.pickup)
	Quests.tick(byMap)
	World.flush()
	Prompts.tick(started)
	local cost = (os.clock() - started) * MILLISECONDS_PER_SECOND
	ticks += 1
	total += cost
	worst = math.max(worst, cost)
	if ticks % Config.tick.reportEvery == 0 then
		script:SetAttribute(TICK_ATTRIBUTES.AVERAGE, math.floor(total / ticks * HUNDREDTHS) / HUNDREDTHS)
		script:SetAttribute(TICK_ATTRIBUTES.WORST, math.floor(worst * HUNDREDTHS) / HUNDREDTHS)
	end
end)

print(string.format("[Hollowmere] server %s ready on Studio2D runtime %s", Config.build, tostring(TileMap.version)))
