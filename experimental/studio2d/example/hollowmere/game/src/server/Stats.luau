local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.RpgShared
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Protocol = require(Shared.Protocol)
local Messages = require(script.Parent.Messages)
local Net = require(script.Parent.Net)
local World = require(script.Parent.World)

local A = Protocol.attributes
local EFFECTS = Constants.EFFECTS
local TOASTS = Messages.TOASTS
local TONES = Constants.TONES

local Stats = { data = {} :: { [Player]: any } }

function Stats.sync(player: Player)
	local d = Stats.data[player]
	if not d then
		return
	end
	player:SetAttribute(A.hearts, d.hearts)
	player:SetAttribute(A.maxHearts, d.maxHearts)
	player:SetAttribute(A.gold, d.gold)
	local floor = Config.levels[d.level - 1] or 0
	local goal = Config.levels[d.level]
	player:SetAttribute(A.xp, d.xp - floor)
	player:SetAttribute(A.xpNext, if goal then goal - floor else d.xp - floor)
	player:SetAttribute(A.level, d.level)
	player:SetAttribute(A.potions, d.potions)
	player:SetAttribute(A.sword, d.sword)
end

function Stats.init(player: Player)
	Stats.data[player] = {
		hearts = Config.player.hearts,
		maxHearts = Config.player.hearts,
		gold = 0,
		xp = 0,
		level = 1,
		potions = Config.player.startPotions,
		sword = Constants.SWORDS.NONE,
		invulnerableUntil = 0,
		dead = false,
	}
	Stats.sync(player)
end

function Stats.remove(player: Player)
	Stats.data[player] = nil
end

function Stats.get(player: Player)
	return Stats.data[player]
end

function Stats.isDead(player: Player): boolean
	local d = Stats.data[player]
	return d == nil or d.dead
end

function Stats.swordDamage(player: Player): number
	local d = Stats.data[player]
	local sword = d and Config.swords[d.sword]
	return if sword then sword.damage else 0
end

function Stats.giveSword(player: Player, kind: string)
	local d = Stats.data[player]
	if d then
		d.sword = kind
		Stats.sync(player)
	end
end

function Stats.addGold(player: Player, amount: number)
	local d = Stats.data[player]
	if d then
		d.gold += amount
		Stats.sync(player)
	end
end

function Stats.spend(player: Player, amount: number): boolean
	local d = Stats.data[player]
	if not d or d.gold < amount then
		return false
	end
	d.gold -= amount
	Stats.sync(player)
	return true
end

function Stats.addPotion(player: Player, count: number)
	local d = Stats.data[player]
	if d then
		d.potions += count
		Stats.sync(player)
	end
end

function Stats.heal(player: Player, amount: number)
	local d = Stats.data[player]
	if d and not d.dead then
		d.hearts = math.min(d.maxHearts, d.hearts + amount)
		Stats.sync(player)
	end
end

function Stats.addMaxHearts(player: Player, hearts: number)
	local d = Stats.data[player]
	if d then
		d.maxHearts += hearts * Config.player.halvesPerHeart
		d.hearts = d.maxHearts
		Stats.sync(player)
	end
end

local function effectAt(player: Player, kind: string)
	local position = World.position(player)
	if position then
		World.fx(position.mapId, kind, position.x, position.y - Config.player.effectHeight)
	end
end

function Stats.addXP(player: Player, amount: number)
	local d = Stats.data[player]
	if not d then
		return
	end
	d.xp += amount
	while Config.levels[d.level] and d.xp >= Config.levels[d.level] do
		d.level += 1
		local extra = Config.heartLevels[d.level]
		if extra then
			d.maxHearts += Config.player.halvesPerHeart
		end
		d.hearts = d.maxHearts
		local text = if extra then TOASTS.LEVEL_UP_HEART else TOASTS.LEVEL_UP
		Net.toast(player, string.format(text, d.level), TONES.GOOD)
		effectAt(player, EFFECTS.LEVEL)
	end
	Stats.sync(player)
end

function Stats.faint(player: Player)
	local d = Stats.data[player]
	d.dead = true
	local delay = Config.player.respawnDelay
	Net.send(player, Protocol.events.dead, { respawnIn = delay })
	task.delay(delay, function()
		if Stats.data[player] ~= d then
			return
		end
		local position = World.position(player)
		local mapId = (position and position.mapId) or World.TileMap.GetPlayerMap(player) or Config.maps.village
		d.hearts = d.maxHearts
		d.dead = false
		d.invulnerableUntil = os.clock() + Config.player.respawnInvulnerable
		Stats.sync(player)
		local ok, problem = pcall(World.TileMap.Travel, player, mapId, Config.checkpoints[mapId])
		if not ok then
			warn("[Hollowmere] respawn travel failed: " .. tostring(problem))
		end
		Net.send(player, Protocol.events.respawned)
	end)
end

function Stats.damage(player: Player, amount: number): boolean
	local d = Stats.data[player]
	local now = os.clock()
	if not d or d.dead or now < d.invulnerableUntil then
		return false
	end
	d.hearts = math.max(0, d.hearts - amount)
	d.invulnerableUntil = now + Config.player.invulnerable
	Stats.sync(player)
	Net.send(player, Protocol.events.hit, { damage = amount })
	if d.hearts <= 0 then
		Stats.faint(player)
	end
	return true
end

function Stats.drinkPotion(player: Player)
	local d = Stats.data[player]
	if not d or d.dead then
		return
	end
	if d.potions <= 0 then
		Net.toast(player, TOASTS.NO_POTIONS, TONES.BAD)
	elseif d.hearts >= d.maxHearts then
		Net.toast(player, TOASTS.FULL_HEALTH)
	else
		d.potions -= 1
		Stats.heal(player, Config.player.potionHeal)
		effectAt(player, EFFECTS.HEART)
		local hearts = Config.player.potionHeal / Config.player.halvesPerHeart
		Net.toast(player, string.format(TOASTS.DRANK_POTION, hearts), TONES.GOOD)
	end
end

function Stats.pickup(player: Player, kind: string, value: number)
	if kind == EFFECTS.COIN then
		Stats.addGold(player, value)
		Net.toast(player, string.format(TOASTS.GOLD_PICKED_UP, value), TONES.GOOD)
	elseif kind == EFFECTS.HEART then
		Stats.heal(player, value)
	end
end

return Stats
