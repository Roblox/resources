-- Battle rules v1: turn order, commands, targets, damage, heals and revives, shields and Break,
-- cooldowns, buffs, Defend, items, Flee, the enemy AI and rewards. Pure and deterministic: the state is plain
-- data, every random number comes from the seeded stream inside it (Rng), and nothing here touches Roblox.
--
-- A turn: turn(state) names the actor; options() lists its commands; choose() is the enemy AI; plan() turns
-- an intent into timed hits and changes nothing; apply() resolves a plan with one judgement per hit; next()
-- ends the turn and starts the next actor's. rewards() reads a won battle.
local BattleData = require(script.Parent.BattleData)
local Constants = require(script.Parent.Constants)
local Rng = require(script.Parent.Rng)
local Types = require(script.Parent.Types)

local BattleRules = {}

local SKILLS = BattleData.skills
local DAMAGE = BattleData.damage

local DAMAGE_TYPES = Constants.DAMAGE_TYPES
local EVENTS = Constants.EVENTS
local JUDGEMENTS = Constants.JUDGEMENTS
local OUTCOMES = Constants.OUTCOMES
local REASONS = Constants.REASONS
local RESTORES = Constants.RESTORES
local SIDES = Constants.SIDES
local SKILL_IDS = Constants.SKILL_IDS
local SKILL_KINDS = Constants.SKILL_KINDS
local STATS = Constants.STATS
local TARGETS = Constants.TARGETS

-- Rng.hash's first key for the turn order's tie-breaks (the stream uses Rng.STREAM_KEY).
local ORDER_KEY = 2

-- What a setup may say of a unit. An enemy has none of it: it starts from its data alone.
type Start = { level: number?, hp: number?, xp: number?, gear: string? }

-- What a strike reads of a hit. A counter's blow is no more than this: it has no time and no windows of its own.
type Blow = { power: number, type: Types.DamageType?, shields: number, pierce: number? }

local function round(x: number): number
	return math.floor(x + 0.5)
end

local function opposite(side: Types.Side): Types.Side
	return if side == SIDES.PARTY then SIDES.ENEMY else SIDES.PARTY
end

-- Living unit keys in slot order (the party first, then the enemies), of one side or of both.
local function living(state: Types.State, side: Types.Side?): { string }
	local keys: { string } = {}
	for _, key in state.order do
		local unit = state.units[key]
		if unit.hp > 0 and (side == nil or unit.side == side) then
			table.insert(keys, key)
		end
	end
	return keys
end

-- extra: the party members past the first, which make a foe grow (BattleData.partyScale). A member's gear adds its
-- bonus to the stats of its level.
local function newUnit(
	key: string,
	id: string,
	side: Types.Side,
	index: number,
	member: Start,
	extra: number
): Types.Unit
	local data = BattleData.units[id]
	assert(data, "unknown unit " .. tostring(id))
	local level = member.level or data.level
	local rows = BattleData.levels.stats[id]
	local stats = table.clone(if rows and rows[level] then rows[level] else data.stats)
	if member.gear ~= nil then
		local gear = BattleData.gear[member.gear]
		assert(gear, "unknown gear " .. tostring(member.gear))
		assert(gear.unit == id, tostring(member.gear) .. " is not gear for " .. id)
		for name, bonus in gear.bonus do
			stats[name] += bonus
		end
	end
	local shields = data.shields
	if side == SIDES.ENEMY and extra > 0 then
		local scale = BattleData.partyScale
		stats.hp = round(stats.hp * (1 + scale.hp * extra))
		stats.att = round(stats.att * (1 + scale.power * extra))
		stats.mag = round(stats.mag * (1 + scale.power * extra))
		shields += scale.shields * extra
	end
	return {
		key = key,
		id = id,
		side = side,
		index = index,
		name = data.name,
		sprite = data.sprite,
		level = level,
		xp = member.xp or BattleData.levels.xp[level] or 0,
		stats = stats,
		hp = math.clamp(math.floor(member.hp or stats.hp), 1, stats.hp),
		shields = shields,
		maxShields = shields,
		weak = table.clone(data.weak),
		resist = table.clone(data.resist or {}),
		skills = table.clone(data.skills),
		-- Broken: no shields, damage taken x1.5. skip: the next turn is lost.
		broken = false,
		skip = false,
		-- The number of turns this unit has started, skipped ones included.
		turns = 0,
		-- [skill id] = the first turn number on which the skill may be used again.
		ready = {},
		-- { skill, stat, mult, untilTurn }: on until the start of turn untilTurn + 1.
		buffs = {},
		-- Defend's { taken, parry } until the start of the unit's next turn.
		guard = nil,
		lastSkill = nil,
		-- The key of the foe whose hit last landed on this unit (the AI's target weights).
		lastAttacker = nil,
	}
end

local function isWeak(unit: Types.Unit, kind: Types.DamageType?): boolean
	return kind ~= nil and table.find(unit.weak, kind) ~= nil
end

local function stat(unit: Types.Unit, name: Types.StatName): number
	local value = unit.stats[name]
	for _, buff in unit.buffs do
		if buff.stat == name then
			value *= buff.mult
		end
	end
	return value
end

-- The order of one round: base Speed high to low, ties by Rng.hash of the seed, the round and the unit.
local function roundOrder(state: Types.State, roundNumber: number): { string }
	local keys = living(state)
	local tie: { [string]: number } = {}
	for _, key in keys do
		tie[key] = Rng.hash(state.seed, ORDER_KEY, roundNumber, state.units[key].index)
	end
	table.sort(keys, function(a, b)
		local first = state.units[a]
		local second = state.units[b]
		if first.stats.spd ~= second.stats.spd then
			return first.stats.spd > second.stats.spd
		end
		if tie[a] ~= tie[b] then
			return tie[a] < tie[b]
		end
		return first.index < second.index
	end)
	return keys
end

local function appendRound(state: Types.State)
	local roundNumber = state.lastRound + 1
	for _, key in roundOrder(state, roundNumber) do
		table.insert(state.queue, { key = key, round = roundNumber })
	end
	state.lastRound = roundNumber
end

-- A revived unit acts again from the next round: in each round of the queue after the current one, its turn goes
-- in at its place by Spd. The rest of the current round stays as it is.
local function rejoin(state: Types.State, key: string)
	for roundNumber = state.round + 1, state.lastRound do
		local rank: { [string]: number } = {}
		for index, other in roundOrder(state, roundNumber) do
			rank[other] = index
		end
		local at = #state.queue + 1
		for index, entry in state.queue do
			if entry.round > roundNumber or (entry.round == roundNumber and rank[entry.key] > rank[key]) then
				at = index
				break
			end
		end
		table.insert(state.queue, at, { key = key, round = roundNumber })
	end
end

-- Takes turns off the queue until one belongs to a unit that acts: ticks each unit's buffs and Defend at the
-- start of its turn, spends a Broken unit's skipped turn, and refills its shields at the turn after.
local function startNextTurn(state: Types.State, events: { Types.Event })
	for _ = 1, 1000 do
		if #state.queue == 0 then
			appendRound(state)
		end
		local entry = table.remove(state.queue, 1)
		if entry.round > state.round then
			state.round = entry.round
			table.insert(events, { kind = EVENTS.ROUND, round = state.round })
		end
		if state.lastRound <= state.round then
			appendRound(state)
		end
		local unit = state.units[entry.key]
		if unit.hp > 0 then
			unit.turns += 1
			for i = #unit.buffs, 1, -1 do
				local buff = unit.buffs[i]
				if buff.untilTurn < unit.turns then
					table.remove(unit.buffs, i)
					table.insert(events, { kind = EVENTS.BUFF, target = unit.key, buff = buff.skill, ended = true })
				end
			end
			if unit.guard then
				unit.guard = nil
				table.insert(events, { kind = EVENTS.BUFF, target = unit.key, buff = SKILL_IDS.DEFEND, ended = true })
			end
			if unit.skip then
				unit.skip = false
				table.insert(events, { kind = EVENTS.SKIP, target = unit.key })
			else
				if unit.broken then
					unit.broken = false
					unit.shields = unit.maxShields
					table.insert(events, { kind = EVENTS.RECOVER, target = unit.key, shields = unit.shields })
				end
				state.actor = unit.key
				state.turnIndex += 1
				state.acted = false
				return
			end
		end
	end
	error("no unit can act")
end

-- setup = { party = { { key, unit, level, hp?, xp?, gear? } }, enemies = { unit ids }, seed, items? }. Enemy i
-- gets the key "e" .. i. items (optional) = { [item id] = count } replaces the data's starting stock. gear is a
-- BattleData.gear id for the member's unit. The game's setup also carries each member's owner, the leader and the
-- start; the rules read none of them.
function BattleRules.new(setup: Types.Setup): Types.State
	assert(type(setup.seed) == "number", "setup.seed must be a number")
	assert(setup.party and #setup.party > 0, "setup.party is empty")
	assert(setup.enemies and #setup.enemies > 0, "setup.enemies is empty")
	local state: Types.State = {
		seed = math.floor(setup.seed),
		rng = Rng.new(setup.seed),
		units = {},
		order = {},
		queue = {},
		lastRound = 0,
		round = 0,
		actor = nil,
		turnIndex = 0,
		acted = false,
		items = {},
		outcome = nil,
		choice = nil,
		rewardResult = nil,
	}
	local extra = #setup.party - 1
	local function add(key: string, id: string, side: Types.Side, member: Start)
		assert(state.units[key] == nil, "two units share the key " .. tostring(key))
		table.insert(state.order, key)
		state.units[key] = newUnit(key, id, side, #state.order, member, extra)
	end
	for i, member in setup.party do
		add(member.key or `{Constants.PARTY_KEY_PREFIX}{i}`, member.unit, SIDES.PARTY, member)
	end
	for i, id in setup.enemies do
		add(`{Constants.ENEMY_KEY_PREFIX}{i}`, id, SIDES.ENEMY, {})
	end
	for id, item in BattleData.items do
		local count = setup.items and setup.items[id]
		state.items[id] = if count ~= nil then count else item.count
	end
	appendRound(state)
	startNextTurn(state, {})
	return state
end

-- The key of the unit whose turn it is, or nil once the battle is over.
function BattleRules.turn(state: Types.State): string?
	if state.outcome then
		return nil
	end
	return state.actor
end

-- The next n turns that will act, the current actor first. A Broken unit's skipped turn is left out.
function BattleRules.timeline(state: Types.State, n: number): { string }
	local keys: { string } = {}
	if state.outcome or n <= 0 then
		return keys
	end
	table.insert(keys, state.actor)
	local skipping: { [string]: boolean } = {}
	for key, unit in state.units do
		if unit.skip and unit.hp > 0 then
			skipping[key] = true
		end
	end
	local function visit(key: string): boolean
		if skipping[key] then
			skipping[key] = nil
		else
			table.insert(keys, key)
		end
		return #keys >= n
	end
	if #keys >= n then
		return keys
	end
	for _, entry in state.queue do
		if visit(entry.key) then
			return keys
		end
	end
	local roundNumber = state.lastRound
	while #keys < n do
		roundNumber += 1
		local order = roundOrder(state, roundNumber)
		if #order == 0 then
			break
		end
		for _, key in order do
			if visit(key) then
				return keys
			end
		end
	end
	return keys
end

-- How many of the unit's turns must pass before the skill is ready, counted from the turn the unit is in (its
-- next turn while another unit acts).
local function cooldownLeft(state: Types.State, unit: Types.Unit, id: string): number
	local now = if state.actor == unit.key then unit.turns else unit.turns + 1
	return math.max(0, (unit.ready[id] or 0) - now)
end

local function itemIds(): { string }
	local ids: { string } = {}
	for id in BattleData.items do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return BattleData.items[a].order < BattleData.items[b].order
	end)
	return ids
end

-- The keys that a skill of this target kind may take, in slot order: the user ("self"), its living allies, the user
-- included ("ally", "allies"), its KO'd allies ("fallen"), or its living foes ("enemy", "hero", "enemies").
local function candidates(state: Types.State, unit: Types.Unit, target: Types.TargetKind): { string }
	if target == TARGETS.SELF then
		return { unit.key }
	elseif target == TARGETS.ALLY or target == TARGETS.ALLIES then
		return living(state, unit.side)
	elseif target == TARGETS.FALLEN then
		local keys: { string } = {}
		for _, key in state.order do
			local other = state.units[key]
			if other.side == unit.side and other.hp == 0 then
				table.insert(keys, key)
			end
		end
		return keys
	end
	return living(state, opposite(unit.side))
end

-- Every command the unit has, in menu order: its skills (its attack, skills, Defend and Flee), then the party's
-- items. Each entry is { skill or item, name, kind, target, targets, available, cooldown, reason, count? }: target
-- is the skill's target kind and targets the keys it may take now, in slot order.
function BattleRules.options(state: Types.State, key: string): { Types.Option }
	local unit = state.units[key]
	local list: { Types.Option } = {}
	for _, id in unit.skills do
		local skill = SKILLS[id]
		local left = cooldownLeft(state, unit, id)
		local targets = candidates(state, unit, skill.target)
		local reason = if left > 0 then REASONS.COOLDOWN elseif #targets == 0 then REASONS.NO_TARGET else nil
		table.insert(list, {
			skill = id,
			name = skill.name,
			kind = skill.kind,
			target = skill.target,
			targets = targets,
			available = reason == nil,
			cooldown = left,
			reason = reason,
		})
	end
	if unit.side == SIDES.PARTY then
		local target = SKILLS[SKILL_IDS.ITEM].target
		for _, id in itemIds() do
			local count = state.items[id] or 0
			table.insert(list, {
				item = id,
				name = BattleData.items[id].name,
				kind = SKILL_KINDS.ITEM,
				target = target,
				targets = candidates(state, unit, target),
				available = count > 0,
				cooldown = 0,
				reason = if count > 0 then nil else REASONS.NONE_LEFT,
				count = count,
			})
		end
	end
	return list
end

-- One target kind's keys for a plan. "self", "enemies" and "allies" take every candidate; the others take the one
-- that the intent names, or with none named the user ("ally") or the first candidate by slot.
local function resolveTargets(
	state: Types.State,
	unit: Types.Unit,
	skill: Types.Skill,
	wanted: { string }?
): ({ string }?, Types.Reason?)
	local keys = candidates(state, unit, skill.target)
	if #keys == 0 then
		return nil, REASONS.NO_TARGET
	end
	if skill.target == TARGETS.SELF or skill.target == TARGETS.ENEMIES or skill.target == TARGETS.ALLIES then
		return keys, nil
	end
	local want = wanted and wanted[1]
	if want == nil then
		return { if skill.target == TARGETS.ALLY then unit.key else keys[1] }, nil
	end
	if table.find(keys, want) then
		return { want }, nil
	end
	return nil, if skill.target == TARGETS.FALLEN then REASONS.NOT_FALLEN_ALLY else REASONS.NOT_LIVING_TARGET
end

-- intent = { skill, targets?, item?, count? } -> plan, or nil and a reason. Changes nothing. The skill's target
-- kind decides its targets (resolveTargets).
function BattleRules.plan(state: Types.State, key: string, intent: Types.Intent): (Types.Plan?, Types.Reason?)
	if state.outcome then
		return nil, REASONS.BATTLE_OVER
	end
	if key ~= state.actor then
		return nil, REASONS.NOT_UNITS_TURN
	end
	if state.acted then
		return nil, REASONS.TURN_ACTED
	end
	local unit = state.units[key]
	local skillId = intent.skill or (if intent.item then SKILL_IDS.ITEM else nil)
	local skill = skillId and SKILLS[skillId]
	if not skill then
		return nil, REASONS.UNKNOWN_SKILL
	end
	if skill.kind == SKILL_KINDS.ITEM then
		if unit.side ~= SIDES.PARTY then
			return nil, REASONS.PARTY_ONLY_ITEMS
		end
		if not BattleData.items[intent.item] then
			return nil, REASONS.UNKNOWN_ITEM
		end
		if (state.items[intent.item] or 0) <= 0 then
			return nil, REASONS.NONE_LEFT
		end
	else
		if not table.find(unit.skills, skillId) then
			return nil, REASONS.NOT_UNITS_SKILL
		end
		if cooldownLeft(state, unit, skillId) > 0 then
			return nil, REASONS.COOLDOWN
		end
	end
	local targets, reason = resolveTargets(state, unit, skill, intent.targets)
	if not targets then
		return nil, reason
	end
	local count = #skill.hits
	if skill.hitCount then
		count = math.clamp(math.floor(intent.count or skill.hitCount.max), skill.hitCount.min, skill.hitCount.max)
	end
	local hits: { Types.Hit } = {}
	for i = 1, count do
		local data = skill.hits[i]
		for _, target in targets do
			local hit: Types.Hit = {
				at = data.at,
				target = target,
				power = data.power,
				type = skill.type,
				shields = data.shields,
				restore = skill.restore,
				pierce = skill.pierce,
			}
			if skill.windows then
				local guard = state.units[target].guard
				local scale = if guard then guard.parry else 1
				hit.windows = { dodge = skill.windows.dodge, parry = skill.windows.parry * scale }
			elseif skill.beats then
				hit.beats = { perfect = skill.beats.perfect, good = skill.beats.good }
			end
			table.insert(hits, hit)
		end
	end
	local duration = skill.cues.duration
	if count < #skill.hits then
		duration -= skill.hits[#skill.hits].at - skill.hits[count].at
	end
	local fx: { Types.FxCue } = {}
	for _, cue in skill.cues.fx do
		if cue.hit == nil or cue.hit <= count then
			table.insert(fx, table.clone(cue))
		end
	end
	return {
		actor = key,
		skill = skillId,
		kind = skill.kind,
		item = if skill.kind == SKILL_KINDS.ITEM then intent.item else nil,
		targets = targets,
		hits = hits,
		count = if skill.hitCount then count else nil,
		duration = duration,
		fx = fx,
	}
end

-- The damage of one hit: max(1, round(power * A * 20 / (20 + D) * (1 - resist) * mods)), with A = att (mag
-- for Magic) and D = def (res for Magic) after buffs, less the share `pierce` of it, and mods = the beat's
-- multiplier, x1.5 on a Broken target and Defend's x0.5 on a guarding one.
function BattleRules.damage(
	attacker: Types.Unit,
	target: Types.Unit,
	power: number,
	kind: Types.DamageType?,
	beat: Types.Judgement?,
	pierce: number?
): number
	local magic = kind == DAMAGE_TYPES.MAGIC
	local a = stat(attacker, if magic then STATS.MAG else STATS.ATT)
	local d = stat(target, if magic then STATS.RES else STATS.DEF) * (1 - (pierce or 0))
	local resist = if kind then target.resist[kind] or 0 else 0
	local mods = (DAMAGE.beat[beat] or 1)
		* (if target.broken then DAMAGE.broken else 1)
		* (if target.guard then target.guard.taken else 1)
	return math.max(1, round(power * a * DAMAGE.scale / (DAMAGE.scale + d) * (1 - resist) * mods))
end

local function knockOut(state: Types.State, unit: Types.Unit, at: number, index: number?, events: { Types.Event })
	unit.hp = 0
	unit.broken = false
	unit.skip = false
	unit.guard = nil
	unit.buffs = {}
	for i = #state.queue, 1, -1 do
		if state.queue[i].key == unit.key then
			table.remove(state.queue, i)
		end
	end
	table.insert(events, { kind = EVENTS.KO, at = at, hit = index, target = unit.key })
end

-- One hit that lands: damage, then shields and Break on a hit of a type the target is weak to. The hit
-- that breaks a target does not take the Broken multiplier; the hits after it do.
local function strike(
	state: Types.State,
	attacker: Types.Unit,
	target: Types.Unit,
	hit: Blow,
	beat: Types.Judgement?,
	at: number,
	index: number?,
	kind: Types.EventKind,
	events: { Types.Event }
)
	local amount = BattleRules.damage(attacker, target, hit.power, hit.type, beat, hit.pierce)
	local wasBroken = target.broken
	local weak = isWeak(target, hit.type)
	target.hp = math.max(0, target.hp - amount)
	target.lastAttacker = attacker.key
	local removed = 0
	if target.hp > 0 and weak and not target.broken and target.shields > 0 then
		local extra = if beat == JUDGEMENTS.PERFECT then DAMAGE.perfectShields else 0
		removed = math.min(target.shields, hit.shields + extra)
		target.shields -= removed
	end
	table.insert(events, {
		kind = kind,
		at = at,
		hit = index,
		actor = attacker.key,
		target = target.key,
		amount = amount,
		hp = target.hp,
		weak = weak,
		shieldsLeft = target.shields,
		judgement = beat,
		type = hit.type,
		broken = wasBroken,
	})
	if target.hp == 0 then
		knockOut(state, target, at, index, events)
		return
	end
	if removed > 0 then
		table.insert(events, {
			kind = EVENTS.SHIELD,
			at = at,
			hit = index,
			target = target.key,
			removed = removed,
			shieldsLeft = target.shields,
		})
		if target.shields == 0 then
			target.broken = true
			target.skip = true
			table.insert(events, { kind = EVENTS.BREAK, at = at, hit = index, target = target.key })
		end
	end
end

-- One hit of a skill with `restore`: "heal" gives power x the user's Mag (after buffs) to a living ally, "revive"
-- brings a KO'd ally back with power x its max HP and puts it back in the turn order. The beat multiplies both, as
-- it multiplies damage, and HP stops at max.
local function restore(
	state: Types.State,
	actor: Types.Unit,
	target: Types.Unit,
	hit: Types.Hit,
	beat: Types.Judgement,
	index: number,
	events: { Types.Event }
)
	local base = if hit.restore == RESTORES.REVIVE then target.stats.hp else stat(actor, STATS.MAG)
	local amount = math.max(1, round(hit.power * base * (DAMAGE.beat[beat] or 1)))
	local before = target.hp
	target.hp = math.min(target.stats.hp, before + amount)
	if hit.restore == RESTORES.REVIVE then
		rejoin(state, target.key)
	end
	table.insert(events, {
		kind = hit.restore,
		at = hit.at,
		hit = index,
		actor = actor.key,
		target = target.key,
		amount = target.hp - before,
		hp = target.hp,
		judgement = beat,
	})
end

-- Moves the target's next turn behind the next turn of another unit (one slot back); the moved turn takes
-- the round of the slot it moves into.
local function delayTurn(state: Types.State, key: string): boolean
	local queue = state.queue
	local from: number? = nil
	for index, entry in queue do
		if entry.key == key then
			from = index
			break
		end
	end
	if from == nil then
		return false
	end
	for _ = 1, 2 do
		for index = from + 1, #queue do
			if queue[index].key ~= key then
				local moved = table.remove(queue, index)
				moved.round = queue[from].round
				table.insert(queue, from, moved)
				return true
			end
		end
		appendRound(state)
	end
	return false
end

local function outcomeOf(state: Types.State): Types.Outcome?
	if #living(state, SIDES.ENEMY) == 0 then
		return OUTCOMES.VICTORY
	elseif #living(state, SIDES.PARTY) == 0 then
		return OUTCOMES.DEFEAT
	end
	return nil
end

-- Resolves a plan from plan() for the current actor. judgements = { [hit index] = "perfect" | "good" |
-- "miss" } for a party member's hits and "parry" | "dodge" | "miss" for an enemy's; a missing or other word is
-- "miss". Returns { events, outcome }.
function BattleRules.apply(state: Types.State, plan: Types.Plan, judgements: Types.Judgements?): Types.ActionResult
	assert(state.outcome == nil, "the battle is over")
	assert(plan.actor == state.actor, "it is not this unit's turn")
	assert(not state.acted, "this turn has acted")
	local given: Types.Judgements = judgements or {}
	local events: { Types.Event } = {}
	local actor = state.units[plan.actor]
	local skill = SKILLS[plan.skill]
	state.acted = true
	actor.lastSkill = plan.skill
	if skill.cooldown > 0 then
		actor.ready[plan.skill] = actor.turns + skill.cooldown
	end
	local effectAt = skill.effectAt or 0
	if skill.kind == SKILL_KINDS.FLEE then
		state.outcome = OUTCOMES.FLED
		return { events = events, outcome = state.outcome }
	elseif skill.kind == SKILL_KINDS.ITEM then
		local item = BattleData.items[plan.item]
		state.items[plan.item] -= 1
		for _, key in plan.targets do
			local target = state.units[key]
			local before = target.hp
			target.hp = math.min(target.stats.hp, target.hp + item.effect.heal)
			table.insert(events, {
				kind = EVENTS.HEAL,
				at = effectAt,
				target = key,
				amount = target.hp - before,
				hp = target.hp,
				item = plan.item,
			})
		end
	elseif skill.kind == SKILL_KINDS.DEFEND then
		actor.guard = skill.effect.guard
		table.insert(events, { kind = EVENTS.BUFF, at = effectAt, target = actor.key, buff = SKILL_IDS.DEFEND })
	end

	local parried = 0
	local lastAt = 0
	for index, hit in plan.hits do
		local target = state.units[hit.target]
		-- A revive lands only on a KO'd ally; every other hit only on a living unit.
		local reached = if hit.restore == RESTORES.REVIVE then target.hp == 0 else target.hp > 0
		if reached and actor.hp > 0 then
			lastAt = hit.at
			local word = given[index]
			if hit.windows and (word == JUDGEMENTS.PARRY or word == JUDGEMENTS.DODGE) then
				if word == JUDGEMENTS.PARRY then
					parried += 1
				end
				table.insert(events, { kind = word, at = hit.at, hit = index, actor = actor.key, target = target.key })
			elseif hit.windows then
				strike(state, actor, target, hit, JUDGEMENTS.MISS, hit.at, index, EVENTS.DAMAGE, events)
			else
				local beat = if word == JUDGEMENTS.PERFECT or word == JUDGEMENTS.GOOD then word else JUDGEMENTS.MISS
				if hit.restore then
					restore(state, actor, target, hit, beat, index, events)
				else
					strike(state, actor, target, hit, beat, hit.at, index, EVENTS.DAMAGE, events)
				end
			end
		end
	end

	-- Every hit of an enemy action parried: the defender's counter.
	if #plan.hits > 0 and parried == #plan.hits and actor.hp > 0 then
		local defender = state.units[plan.hits[1].target]
		local counterId = BattleData.units[defender.id].counter
		if counterId and defender.hp > 0 then
			local counter = SKILLS[counterId]
			local data = counter.hits[1]
			local hit: Blow = { power = data.power, type = counter.type, shields = data.shields }
			strike(state, defender, actor, hit, nil, lastAt + BattleData.timing.counterAt, nil, EVENTS.COUNTER, events)
		end
	end

	-- A buff holds on each target's own next `turns` turns; a second cast replaces the first.
	local effect = skill.effect
	if effect and effect.buff then
		local buff = effect.buff
		for _, key in plan.targets do
			local target = state.units[key]
			if target.hp > 0 then
				for i = #target.buffs, 1, -1 do
					if target.buffs[i].skill == plan.skill then
						table.remove(target.buffs, i)
					end
				end
				table.insert(
					target.buffs,
					{ skill = plan.skill, stat = buff.stat, mult = buff.mult, untilTurn = target.turns + buff.turns }
				)
				table.insert(events, {
					kind = EVENTS.BUFF,
					at = effectAt,
					target = key,
					buff = plan.skill,
					stat = buff.stat,
					mult = buff.mult,
					turns = buff.turns,
				})
			end
		end
	end
	if effect and effect.delay then
		for _, key in plan.targets do
			local moved = false
			for _ = 1, effect.delay do
				if state.units[key].hp > 0 and delayTurn(state, key) then
					moved = true
				end
			end
			if moved then
				table.insert(events, { kind = EVENTS.DELAY, at = lastAt, target = key, slots = effect.delay })
			end
		end
	end

	state.outcome = outcomeOf(state)
	return { events = events, outcome = state.outcome }
end

-- Ends the current turn and starts the next actor's. Returns the events of the turns' starts: round, buff
-- (ended), skip and recover.
function BattleRules.next(state: Types.State): { Types.Event }
	local events: { Types.Event } = {}
	if state.outcome then
		return events
	end
	startNextTurn(state, events)
	return events
end

local function usable(state: Types.State, unit: Types.Unit, id: string): boolean
	local skill = SKILLS[id]
	if cooldownLeft(state, unit, id) > 0 then
		return false
	end
	return skill.aiFromTurn == nil or unit.turns >= skill.aiFromTurn
end

local function copyIntent(intent: Types.Intent): Types.Intent
	local copy = table.clone(intent)
	copy.targets = table.clone(intent.targets)
	return copy
end

-- One living foe of the unit, picked by weight (BattleData.ai.target): a hurt foe and the foe whose hit last
-- landed on the unit weigh more. One draw from the stream, and none when only one foe lives.
local function pickFoe(state: Types.State, unit: Types.Unit): string?
	local foes = living(state, opposite(unit.side))
	if #foes <= 1 then
		return foes[1]
	end
	local rule = BattleData.ai.target
	local shares: { number } = {}
	local total = 0
	for i, key in foes do
		local foe = state.units[key]
		local weight = rule.base
			+ rule.hurt * (1 - foe.hp / foe.stats.hp)
			+ (if unit.lastAttacker == key then rule.lastAttacker else 0)
		shares[i] = weight
		total += weight
	end
	local roll = Rng.next(state.rng) * total
	for i, key in foes do
		roll -= shares[i]
		if roll < 0 then
			return key
		end
	end
	return foes[#foes]
end

-- The current actor's intent by its AI: a weighted pick among its ready skills (a repeat weighs less), a
-- weighted pick among its living foes for a skill with one foe as its target, and a hit count for a skill with
-- one. A second call in the same turn gives the same intent and draws nothing. A unit with no AI weights takes
-- its first ready skill.
function BattleRules.choose(state: Types.State, key: string): Types.Intent?
	if state.outcome or key ~= state.actor then
		return nil
	end
	local cached = state.choice
	if cached and cached.turn == state.turnIndex then
		return copyIntent(cached.intent)
	end
	local unit = state.units[key]
	local weights = BattleData.units[unit.id].ai
	local ids: { string } = {}
	local shares: { number } = {}
	local total = 0
	for _, id in unit.skills do
		local weight = weights[id] or 0
		if weight > 0 and usable(state, unit, id) then
			if unit.lastSkill == id then
				weight *= BattleData.ai.repeatWeight
			end
			table.insert(ids, id)
			table.insert(shares, weight)
			total += weight
		end
	end
	local skillId: string? = nil
	if #ids > 0 then
		local roll = Rng.next(state.rng) * total
		for i, id in ids do
			roll -= shares[i]
			if roll < 0 then
				skillId = id
				break
			end
		end
		skillId = skillId or ids[#ids]
	else
		for _, id in unit.skills do
			if usable(state, unit, id) then
				skillId = id
				break
			end
		end
	end
	assert(skillId, "no skill is ready for " .. key)
	local skill = SKILLS[skillId]
	local intent: Types.Intent = { skill = skillId, targets = {} }
	if skill.target == TARGETS.ENEMY or skill.target == TARGETS.HERO then
		intent.targets = { pickFoe(state, unit) }
	end
	if skill.hitCount then
		intent.count = Rng.int(state.rng, skill.hitCount.min, skill.hitCount.max)
	end
	state.choice = { turn = state.turnIndex, intent = intent }
	return copyIntent(intent)
end

-- One party member's share of a won battle: each enemy's XP scaled by the level gap to this member, nothing for a
-- KO'd member; its new XP total, its level after the battle and a levelUp = { from, to, stats } when it rose.
local function memberReward(state: Types.State, member: Types.Unit): Types.MemberReward
	local gained = 0
	if member.hp > 0 then
		for _, key in state.order do
			local unit = state.units[key]
			if unit.side == SIDES.ENEMY then
				local gap = math.clamp(unit.level - member.level, -BattleData.xpGap.max, BattleData.xpGap.max)
				gained += round(BattleData.units[unit.id].rewards.xp * (1 + gap * BattleData.xpGap.perLevel))
			end
		end
	end
	local levels = BattleData.levels
	local total = member.xp + gained
	local to = member.level
	while to < levels.cap and total >= levels.xp[to + 1] do
		to += 1
	end
	local share: Types.MemberReward = { key = member.key, unit = member.id, xp = gained, xpTotal = total, level = to }
	if to > member.level then
		local rows = levels.stats[member.id]
		share.levelUp = { from = member.level, to = to, stats = if rows then table.clone(rows[to]) else nil }
	end
	return share
end

-- What a won battle gives: { xp, xpTotal, levelUp?, gold, items = { { item, count } }, members }. members holds
-- every party member's share in slot order ({ key, unit, xp, xpTotal, level, levelUp? }); every living member
-- gains the XP, a KO'd one gains none. xp, xpTotal and levelUp repeat the first member's share (the hero's).
-- Nothing unless the outcome is victory. The drops are rolled on the first call; later calls return the same
-- result.
function BattleRules.rewards(state: Types.State): Types.Rewards
	if state.rewardResult then
		return state.rewardResult
	end
	local result: Types.Rewards = { xp = 0, gold = 0, items = {}, members = {} }
	if state.outcome ~= OUTCOMES.VICTORY then
		return result
	end
	local found: { [string]: Types.ItemCount } = {}
	for _, key in state.order do
		local unit = state.units[key]
		if unit.side == SIDES.ENEMY then
			local reward = BattleData.units[unit.id].rewards
			result.gold += reward.gold
			for _, drop in reward.drops do
				if Rng.next(state.rng) < drop.chance then
					if not found[drop.item] then
						found[drop.item] = { item = drop.item, count = 0 }
						table.insert(result.items, found[drop.item])
					end
					found[drop.item].count += 1
				end
			end
		else
			table.insert(result.members, memberReward(state, unit))
		end
	end
	local hero = result.members[1]
	result.xp = hero.xp
	result.xpTotal = hero.xpTotal
	result.levelUp = hero.levelUp
	state.rewardResult = result
	return result
end

return BattleRules
