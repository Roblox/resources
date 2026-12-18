local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.RpgShared
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Monsters = require(script.Parent.Monsters)
local Net = require(script.Parent.Net)
local Stats = require(script.Parent.Stats)
local Messages = require(script.Parent.Messages)
local World = require(script.Parent.World)

local EFFECTS = Constants.EFFECTS
local FACINGS = Constants.FACINGS
local TONES = Constants.TONES

-- The cell step for each way that a player can face. Y grows down the map.
local DIRECTIONS = {
	[FACINGS.DOWN] = { 0, 1 },
	[FACINGS.UP] = { 0, -1 },
	[FACINGS.LEFT] = { -1, 0 },
	[FACINGS.RIGHT] = { 1, 0 },
}

local Combat = {}

local ready: { [Player]: number } = {}

function Combat.attack(player: Player)
	local now = os.clock()
	if (ready[player] or 0) > now or Stats.isDead(player) then
		return
	end
	ready[player] = now + Config.attack.cooldown
	local damage = Stats.swordDamage(player)
	if damage <= 0 then
		ready[player] = now + Config.attack.unarmedCooldown
		Net.toast(player, Messages.TOASTS.NO_SWORD, TONES.BAD)
		return
	end
	local position = World.position(player)
	if not position then
		return
	end
	local direction = DIRECTIONS[position.facing] or DIRECTIONS[FACINGS.DOWN]
	local hx = position.x + direction[1] * Config.attack.reach
	local hy = position.y + direction[2] * Config.attack.reach
	World.fx(position.mapId, EFFECTS.SLASH, hx, hy - Config.attack.effectHeight, position.facing)
	for _, m in ipairs(Monsters.byMap[position.mapId] or {}) do
		if m.alive then
			local reach = Config.attack.radius + (if m.boss then Config.attack.bossRadiusBonus else 0)
			-- A monster's pivot is at its feet; aim at the middle of its body.
			local dx, dy = hx - m.x, hy - (m.y - Config.monster.bodyHeight)
			if dx * dx + dy * dy <= reach * reach then
				Monsters.hit(m, damage, position.x, position.y, player, now)
			end
		end
	end
end

function Combat.remove(player: Player)
	ready[player] = nil
end

return Combat
