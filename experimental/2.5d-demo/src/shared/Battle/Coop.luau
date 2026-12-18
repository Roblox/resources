-- A battle shared by up to four players: who joins it,
-- which player controls each party member, whose presses count for an action, who takes over when a player leaves,
-- and what each player gets from a victory. Players are UserIds, and positions, areas and classes come in as plain
-- data, so the module stays pure.
local BattleData = require(script.Parent.BattleData)
local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local Coop = {}

local SIDES = Constants.SIDES
local SKILL_KINDS = Constants.SKILL_KINDS

-- A candidate that may join, with its flat distance from the leader.
type Near = { id: number, class: string, flat: number }

-- A candidate joins within REACH studs of the leader on X and Z, and less than RISE studs above or below it.
Coop.REACH = Constants.JOIN_REACH_STUDS
Coop.RISE = Constants.JOIN_RISE_STUDS
-- The most players in one battle, the leader included: one for each party member.
Coop.MAX = #BattleData.party

local KEY_OF_CLASS: { [string]: string } = {}
for _, member in BattleData.party do
	KEY_OF_CLASS[member.class] = member.key
end

-- The battle's participants, the leader first. leader = { id, area, x, y, z, class? }; candidates = { { id, area, x,
-- y, z, class, free } }. A candidate joins if it is free (in no battle), has a class of the party that neither the
-- leader nor a nearer candidate holds, stands in the leader's area, within REACH on X and Z and less than RISE above
-- or below; the nearest join first (ties by id), up to MAX players in all.
function Coop.join(leader: Types.Leader, candidates: { Types.Candidate }): { number }
	local taken: { [string]: boolean } = {}
	if leader.class ~= nil then
		taken[leader.class] = true
	end
	local near: { Near } = {}
	local seen = { [leader.id] = true }
	for _, candidate in candidates do
		local dx = candidate.x - leader.x
		local dz = candidate.z - leader.z
		local flat = math.sqrt(dx * dx + dz * dz)
		if
			not seen[candidate.id]
			and candidate.free == true
			and KEY_OF_CLASS[candidate.class] ~= nil
			and candidate.area ~= nil
			and candidate.area == leader.area
			and flat <= Constants.JOIN_REACH_STUDS
			and math.abs(candidate.y - leader.y) < Constants.JOIN_RISE_STUDS
		then
			seen[candidate.id] = true
			table.insert(near, { id = candidate.id, class = candidate.class, flat = flat })
		end
	end
	table.sort(near, function(a: Near, b: Near)
		if a.flat ~= b.flat then
			return a.flat < b.flat
		end
		return a.id < b.id
	end)
	local participants = { leader.id }
	for _, entry in near do
		if #participants >= Coop.MAX then
			break
		end
		if not taken[entry.class] then
			taken[entry.class] = true
			table.insert(participants, entry.id)
		end
	end
	return participants
end

-- { [member key] = UserId } for every member of BattleData.party: the first participant whose class (classOf[id],
-- the player attribute Class) names the member, else the leader. A battle of one player: the leader owns all four.
function Coop.owners(classOf: Types.ClassOf, participants: { number }, leader: number): Types.Owners
	local owners: Types.Owners = {}
	local claimed: { [string]: boolean } = {}
	for _, member in BattleData.party do
		owners[member.key] = leader
	end
	for _, id in participants do
		local key = KEY_OF_CLASS[classOf[id]]
		if key and not claimed[key] then
			claimed[key] = true
			owners[key] = id
		end
	end
	return owners
end

-- setup.party, in BattleData.party's order: each member's level and XP from its owner's record (parties[owner] = {
-- [member key] = { level, xp? } }, the Party attribute read with its defaults), and its gear from its owner's Gear
-- (gears[owner] = { [member key] = gear id }; a gear that is not for the member's unit is left out).
function Coop.setupParty(
	owners: Types.Owners,
	parties: { [number]: Types.PartyProgress },
	gears: { [number]: Types.GearRecord }?
): { Types.SetupMember }
	local list: { Types.SetupMember } = {}
	for _, member in BattleData.party do
		local owner = owners[member.key]
		local record = parties[owner]
		assert(record and record[member.key], "no record of " .. member.key .. " for its owner " .. tostring(owner))
		local progress = record[member.key]
		local entry: Types.SetupMember =
			{ key = member.key, unit = member.unit, level = progress.level, xp = progress.xp, owner = owner }
		local gear = gears and gears[owner] and gears[owner][member.key]
		local piece = if type(gear) == "string" then BattleData.gear[gear] else nil
		if piece and piece.unit == member.unit then
			entry.gear = gear
		end
		table.insert(list, entry)
	end
	return list
end

-- The UserId whose presses count for a plan (BattleRules.plan): the actor's owner for a party action, and for a foe
-- action the owner of the member it strikes, its first target (every foe skill strikes one member). units is the
-- battle state's units.
function Coop.presser(plan: Types.Plan, units: Types.Units, owners: Types.Owners): number?
	local key = if units[plan.actor].side == SIDES.PARTY then plan.actor else plan.targets[1]
	return if key then owners[key] else nil
end

-- The intent the server plays for a member when its owner does not choose (a prompt left unanswered with two or more
-- participants): Defend, or the first available skill other than Flee, on its first target. options is
-- BattleRules.options of the member; nil when nothing is available.
function Coop.fallback(options: { Types.Option }): Types.Intent?
	for _, option in options do
		if option.kind == SKILL_KINDS.DEFEND and option.available then
			return { skill = option.skill }
		end
	end
	for _, option in options do
		if option.skill and option.available and option.kind ~= SKILL_KINDS.FLEE then
			return { skill = option.skill, targets = if option.targets[1] then { option.targets[1] } else nil }
		end
	end
	return nil
end

-- After `leaving` leaves: { owners, participants, leader, changes }. Its members go to the leader; if it led, the
-- next participant in join order leads and takes every member the old leader held. changes lists { key, owner } for
-- each member whose owner changed, in BattleData.party's order (the `owner` messages). With no one left, leader is
-- nil and the owners stay as they were.
function Coop.reassign(
	owners: Types.Owners,
	participants: { number },
	leader: number,
	leaving: number
): Types.Reassignment
	local left: { number } = {}
	for _, id in participants do
		if id ~= leaving then
			table.insert(left, id)
		end
	end
	local nextLeader = if leaving == leader then left[1] else leader
	local after = table.clone(owners)
	local changes: { Types.OwnerChange } = {}
	if nextLeader ~= nil and #left < #participants then
		for _, member in BattleData.party do
			if owners[member.key] == leaving then
				after[member.key] = nextLeader
				table.insert(changes, { key = member.key, owner = nextLeader })
			end
		end
	end
	return { owners = after, participants = left, leader = nextLeader, changes = changes }
end

-- A record of a member after it gains xp: the total from its own XP (the threshold of its level when it has none,
-- as BattleRules counts it), and the level that the total reaches.
local function gain(record: Types.MemberProgress, xp: number): Types.MemberProgress
	local levels = BattleData.levels
	local total = (record.xp or levels.xp[record.level] or 0) + xp
	local level = record.level
	while level < levels.cap and total >= levels.xp[level + 1] do
		level += 1
	end
	return { level = level, xp = total }
end

-- What each participant has after the battle: records[id] = { party, gold } before it
-- (party as the Party attribute holds it), rewards = BattleRules.rewards of a victory, or nil. Returns { [id] = {
-- party, gold, found } }: the full gold for each, every member's XP in each participant's own record (the battle's
-- level and xpTotal for the member's owner), and found, the drops (rewards.items), which Bag.victory merges into the
-- participant's Materials with the guaranteed crest. Changes nothing it is given.
function Coop.split(
	rewards: Types.Rewards?,
	owners: Types.Owners,
	records: { [number]: Types.PlayerRecord }
): { [number]: Types.PlayerShare }
	local out: { [number]: Types.PlayerShare } = {}
	for id, record in records do
		local party: Types.PartyProgress = {}
		for key, entry in record.party do
			party[key] = table.clone(entry)
		end
		local found: { Types.ItemCount } = {}
		if rewards then
			for _, share in rewards.members do
				local own = party[share.key]
				if owners[share.key] == id or own == nil then
					party[share.key] = { level = share.level, xp = share.xpTotal }
				else
					party[share.key] = gain(own, share.xp)
				end
			end
			for _, drop in rewards.items do
				table.insert(found, { item = drop.item, count = drop.count })
			end
		end
		out[id] = { party = party, gold = (record.gold or 0) + (if rewards then rewards.gold else 0), found = found }
	end
	return out
end

return Coop
