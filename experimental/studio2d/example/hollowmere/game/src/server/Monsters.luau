-- How the monsters behave. A monster is a character that a map builder placed in a map, with
-- the tag "monster" and a "monster" property that names its entry in Config.monsters. Its own
-- collision is off.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.RpgShared
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Protocol = require(Shared.Protocol)
local Messages = require(script.Parent.Messages)
local Net = require(script.Parent.Net)
local Stats = require(script.Parent.Stats)
local World = require(script.Parent.World)

local Monsters = {
	byMap = {} :: { [string]: { any } },
	onKilled = nil :: ((any, Player) -> ())?,
	onBossDefeated = nil :: ((Player) -> ())?,
}

local EFFECTS = Constants.EFFECTS
local FACINGS = Constants.FACINGS
local STATES = Constants.STATES
local TAGS = Constants.TAGS
local TOASTS = Messages.TOASTS
local TONES = Constants.TONES

-- The boss rests, then shows where it will land (the telegraph), then lands there.
local PHASES = table.freeze({ REST = "rest", TELEGRAPH = "telegraph" })
-- A move shorter than this many cells is no move.
local MIN_MOVE = 1e-4
-- Two points closer than this many cells give no direction, so the monster is pushed down the map.
local MIN_DIRECTION = 1e-3

local CAVE = Config.maps.cave
local tuning = Config.monster
local bossTuning = Config.boss
local boss = nil
local fight = {
	active = false,
	defeated = false,
	phase = PHASES.REST,
	phaseAt = 0,
	tx = 0,
	ty = 0,
	summoned = 0,
	emptySince = nil,
}

local function distance(ax: number, ay: number, bx: number, by: number): number
	local dx, dy = ax - bx, ay - by
	return math.sqrt(dx * dx + dy * dy)
end

local function setState(m, state: string)
	if m.state ~= state then
		m.state = state
		World.setState(m.map, m.id, state)
	end
end

local function face(m, dx: number, dy: number)
	local facing = if math.abs(dx) > math.abs(dy)
		then (if dx > 0 then FACINGS.RIGHT else FACINGS.LEFT)
		else (if dy > 0 then FACINGS.DOWN else FACINGS.UP)
	if m.facing ~= facing then
		m.facing = facing
		World.face(m.map, m.id, facing)
	end
end

-- Moves by (dx, dy) cells, sliding along walls unless the monster flies.
local function shift(m, dx: number, dy: number): boolean
	local nx, ny
	if m.def.flies then
		nx, ny = m.x + dx, m.y + dy
	else
		local map = World.maps[m.map]
		local ok, mx, my = pcall(map.Move, map, m.x, m.y, dx, dy, tuning.radius)
		if not ok then
			return false
		end
		nx, ny = mx, my
	end
	local size = World.size[m.map]
	local margin = tuning.margin
	nx = math.clamp(nx, margin.side, size[1] - margin.side)
	ny = math.clamp(ny, margin.top, size[2] - margin.bottom)
	if math.abs(nx - m.x) + math.abs(ny - m.y) < MIN_MOVE then
		return false
	end
	m.x, m.y = nx, ny
	m.moved = true
	return true
end

local function walk(m, dx: number, dy: number, speed: number, dt: number): boolean
	local length = math.sqrt(dx * dx + dy * dy)
	if length < MIN_MOVE then
		return false
	end
	face(m, dx, dy)
	local stepLength = math.min(length, speed * dt)
	return shift(m, dx / length * stepLength, dy / length * stepLength)
end

local function show(m)
	m.alive = true
	m.hp = m.maxHp
	m.x, m.y = m.homeX, m.homeY
	m.hurtUntil = 0
	m.restUntil = 0
	m.respawnAt = nil
	m.moved = true
	World.show(m.map, m.id, true)
	setState(m, STATES.IDLE)
end

local function hide(m)
	m.alive = false
	World.show(m.map, m.id, false)
end

function Monsters.init()
	for _, mapId in ipairs({ Config.maps.village, Config.maps.woods, Config.maps.cave }) do
		local list = {}
		Monsters.byMap[mapId] = list
		for _, handle in ipairs(World.maps[mapId]:GetObjects(TAGS.MONSTER)) do
			local record = handle:Get()
			local properties = record.properties or {}
			local def = Config.monsters[properties.monster]
			if def then
				local x, y = World.cells(mapId, handle)
				local m = {
					map = mapId,
					id = handle.Id,
					key = record.key,
					kind = properties.monster,
					def = def,
					homeX = x,
					homeY = y,
					x = x,
					y = y,
					hp = def.hp,
					maxHp = def.hp,
					alive = not record.hidden,
					guard = properties.guard,
					minion = properties.minion == true,
					boss = table.find(record.tags or {}, TAGS.BOSS) ~= nil,
					state = record.state or STATES.IDLE,
					facing = record.facing or FACINGS.DOWN,
					hurtUntil = 0,
					restUntil = 0,
					attackReady = 0,
					wanderUntil = 0,
					wx = 0,
					wy = 0,
				}
				table.insert(list, m)
				if m.boss then
					boss = m
				end
			else
				warn(
					string.format(
						"[Hollowmere] %s: monster %s has unknown kind %s",
						mapId,
						tostring(record.key),
						tostring(properties.monster)
					)
				)
			end
		end
	end
end

function Monsters.guardsAlive(mapId: string, key: string): boolean
	for _, m in ipairs(Monsters.byMap[mapId] or {}) do
		if m.guard == key and m.alive then
			return true
		end
	end
	return false
end

local function bossBar(players: { Player }?)
	if not boss then
		return
	end
	local payload = if fight.active
		then { name = Messages.BOSS_NAME, hp = math.max(0, boss.hp), max = boss.maxHp }
		else { hidden = true }
	for _, player in ipairs(players or World.playersOn(CAVE)) do
		Net.send(player, Protocol.events.boss, payload)
	end
end

local function minions(visible: boolean, count: number?)
	local shown = 0
	for _, m in ipairs(Monsters.byMap[CAVE]) do
		if m.minion then
			if visible and not m.alive and shown < (count or math.huge) then
				shown += 1
				show(m)
				World.fx(CAVE, EFFECTS.POOF, m.x, m.y - tuning.poofHeight)
			elseif not visible and m.alive then
				hide(m)
			end
		end
	end
end

local function resetFight()
	fight.active = false
	fight.summoned = 0
	fight.emptySince = nil
	boss.hp = boss.maxHp
	boss.x, boss.y = boss.homeX, boss.homeY
	boss.moved = true
	setState(boss, STATES.IDLE)
	minions(false)
	bossBar()
end

local function kill(m, player: Player)
	m.alive = false
	World.fx(m.map, EFFECTS.POOF, m.x, m.y - tuning.poofHeight)
	World.show(m.map, m.id, false)
	Stats.addXP(player, m.def.xp)
	local gold = math.random(m.def.gold[1], m.def.gold[2])
	if gold > 0 then
		World.drop(m.map, EFFECTS.COIN, m.x, m.y - tuning.dropHeight, gold)
	end
	if not m.boss and math.random() < Config.pickups.heartChance then
		World.drop(m.map, EFFECTS.HEART, m.x + tuning.heartDropOffset, m.y - tuning.dropHeight, Config.pickups.heart)
	end
	if not m.minion and not m.boss then
		m.respawnAt = os.clock() + tuning.respawn
	end
	if m.boss then
		fight.active = false
		fight.defeated = true
		minions(false)
		Net.toastAll(TOASTS.BOSS_DEFEATED, TONES.GOOD)
		for _, other in ipairs(World.playersOn(CAVE)) do
			Net.send(other, Protocol.events.boss, { hidden = true })
		end
		if Monsters.onBossDefeated then
			Monsters.onBossDefeated(player)
		end
	end
	if Monsters.onKilled then
		Monsters.onKilled(m, player)
	end
end

function Monsters.hit(m, damage: number, fromX: number, fromY: number, player: Player, now: number)
	if not m.alive or (m.boss and not fight.active) then
		return
	end
	m.hp -= damage
	World.fx(m.map, EFFECTS.HIT, m.x, m.y - tuning.hitHeight)
	if m.hp <= 0 then
		kill(m, player)
		return
	end
	m.hurtUntil = now + tuning.hurtTime
	setState(m, STATES.HURT)
	if m.boss then
		bossBar()
		local thresholds = bossTuning.summonAt
		while fight.summoned < #thresholds and m.hp / m.maxHp <= thresholds[fight.summoned + 1] do
			fight.summoned += 1
			minions(true, bossTuning.minionsPerSummon)
			Net.toastAll(TOASTS.BOSS_SUMMONS, TONES.BAD)
		end
	else
		local dx, dy = m.x - fromX, m.y - fromY
		local length = math.sqrt(dx * dx + dy * dy)
		if length < MIN_DIRECTION then
			dx, dy, length = 0, 1, 1
		end
		shift(m, dx / length * tuning.knockback, dy / length * tuning.knockback)
	end
end

local function nearest(m, players)
	local target, best = nil, math.huge
	for _, p in ipairs(players) do
		if not Stats.isDead(p.player) then
			local d = distance(m.x, m.y, p.x, p.y)
			if d < best then
				target, best = p, d
			end
		end
	end
	return target, best
end

-- Monsters keep collision off because Move would collide with their own body, so a monster
-- that lands a touch hops back and rests instead of letting the player walk through it.
local function recoil(m, target, now: number)
	local dx, dy = m.x - target.x, m.y - target.y
	local length = math.sqrt(dx * dx + dy * dy)
	if length < MIN_DIRECTION then
		dx, dy, length = 0, 1, 1
	end
	shift(m, dx / length * tuning.recoil, dy / length * tuning.recoil)
	m.restUntil = now + tuning.recoilRest
end

local function think(m, players, dt: number, now: number)
	if now < m.hurtUntil or now < m.restUntil then
		return
	end
	if m.state == STATES.HURT then
		setState(m, STATES.IDLE)
	end
	local def = m.def
	local target, d = nearest(m, players)
	if target and d <= tuning.contact and now >= m.attackReady then
		m.attackReady = now + tuning.attackCooldown
		if Stats.damage(target.player, def.damage) then
			recoil(m, target, now)
		end
	end
	local chasing = target ~= nil and d <= def.sight
	if chasing and m.guard and distance(target.x, target.y, m.homeX, m.homeY) > tuning.leash then
		chasing = false
	end
	local moved = false
	if chasing then
		if d > tuning.contact * tuning.chaseStop then
			moved = walk(m, target.x - m.x, target.y - m.y, def.speed, dt)
		end
	elseif distance(m.x, m.y, m.homeX, m.homeY) > tuning.wander + tuning.homeSlack then
		moved = walk(m, m.homeX - m.x, m.homeY - m.y, def.speed * tuning.homeSpeed, dt)
	else
		if now >= m.wanderUntil then
			if math.random() < tuning.wanderRestChance then
				m.wx, m.wy = 0, 0
			else
				local angle = math.random() * 2 * math.pi
				m.wx, m.wy = math.cos(angle), math.sin(angle)
			end
			m.wanderUntil = now + tuning.wanderMinTime + math.random() * tuning.wanderExtraTime
		end
		if m.wx ~= 0 or m.wy ~= 0 then
			moved = walk(m, m.wx, m.wy, def.speed * tuning.wanderSpeed, dt)
			if not moved then
				m.wanderUntil = 0
			end
		end
	end
	setState(m, if moved then STATES.WALK else STATES.IDLE)
end

local function inArena(p): boolean
	local arena = bossTuning.arena
	return p.x >= arena.minX and p.x <= arena.maxX and p.y <= arena.maxY
end

local function bossThink(m, players, now: number)
	local inside = {}
	for _, p in ipairs(players) do
		if inArena(p) and not Stats.isDead(p.player) then
			table.insert(inside, p)
		end
	end
	if not fight.active then
		if #inside > 0 and World.flags.bossDoorOpen then
			fight.active = true
			fight.summoned = 0
			fight.phase, fight.phaseAt = PHASES.REST, now + bossTuning.firstHopDelay
			m.maxHp = math.floor(m.def.hp * (1 + bossTuning.perPlayer * (#inside - 1)) + 0.5)
			m.hp = m.maxHp
			Net.toastAll(TOASTS.BOSS_AWAKENS, TONES.BAD)
			bossBar()
		end
		return
	end
	if #inside == 0 then
		fight.emptySince = fight.emptySince or now
		if now - fight.emptySince > bossTuning.emptyReset then
			resetFight()
		end
		return
	end
	fight.emptySince = nil
	for _, p in ipairs(inside) do
		if distance(p.x, p.y, m.x, m.y) < bossTuning.touchRadius and now >= m.attackReady then
			m.attackReady = now + bossTuning.touchCooldown
			Stats.damage(p.player, m.def.damage)
		end
	end
	if now < m.hurtUntil then
		return
	end
	if fight.phase == PHASES.REST and now >= fight.phaseAt then
		local target = inside[math.random(1, #inside)]
		local landing = bossTuning.landing
		local tx = math.clamp(target.x, landing.minX, landing.maxX)
		local ty = math.clamp(target.y, landing.minY, landing.maxY)
		local map = World.maps[m.map]
		local ok, clear = pcall(map.IsClear, map, tx, ty, bossTuning.landingClearance)
		if not (ok and clear) then
			tx, ty = m.x, m.y
		end
		fight.tx, fight.ty = tx, ty
		World.fx(m.map, EFFECTS.SHADOW, tx, ty, nil, bossTuning.telegraph + bossTuning.shadowLinger)
		face(m, tx - m.x, ty - m.y)
		setState(m, STATES.WALK)
		fight.phase, fight.phaseAt = PHASES.TELEGRAPH, now + bossTuning.telegraph
	elseif fight.phase == PHASES.TELEGRAPH and now >= fight.phaseAt then
		m.x, m.y = fight.tx, fight.ty
		m.moved = true
		World.fx(m.map, EFFECTS.POOF, m.x, m.y - bossTuning.poofHeight)
		for _, p in ipairs(inside) do
			if distance(p.x, p.y, m.x, m.y) <= bossTuning.slamRadius then
				Stats.damage(p.player, m.def.damage)
			end
		end
		setState(m, STATES.IDLE)
		fight.phase, fight.phaseAt = PHASES.REST, now + bossTuning.hopEvery - bossTuning.telegraph
	end
end

function Monsters.tick(dt: number, byMap, now: number)
	for mapId, list in pairs(Monsters.byMap) do
		local players = byMap[mapId] or {}
		for _, m in ipairs(list) do
			if m.alive then
				if #players > 0 then
					if m.boss then
						bossThink(m, players, now)
					else
						think(m, players, dt, now)
					end
				end
			elseif m.respawnAt and now >= m.respawnAt then
				show(m)
			end
			if m.moved then
				m.moved = false
				World.move(m.map, m.id, m.x, m.y)
			end
		end
	end
end

function Monsters.entered(player: Player, mapId: string)
	if mapId == CAVE and fight.active then
		bossBar({ player })
	else
		Net.send(player, Protocol.events.boss, { hidden = true })
	end
end

function Monsters.isBossDefeated(): boolean
	return fight.defeated
end

return Monsters
