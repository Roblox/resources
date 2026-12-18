-- The four classes a player can pick (the player attribute Class), in the picker's order, and
-- what each plays: the party member's key and unit (BattleData.party), its name on screen (the unit's), and the actor
-- id, its sprite character in Sprites.json. One player at most holds each class. Pure.
local BattleData = require(script.Parent.Parent.Battle.BattleData)
local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local REASONS = Constants.REASONS

local Classes = {}

-- { { id, key, unit, name, actor } }, in the picker's order.
Classes.list = {} :: { Types.Class }

local byId: { [string]: Types.Class } = {}
local byKey: { [string]: Types.Class } = {}
for _, pick in Constants.CLASS_PICKS do
	local member = nil
	for _, entry in BattleData.party do
		if entry.class == pick.id then
			member = entry
		end
	end
	assert(member, "no party member plays the class " .. pick.id)
	local class = table.freeze({
		id = pick.id,
		key = member.key,
		unit = member.unit,
		name = BattleData.units[member.unit].name,
		actor = pick.actor,
	}) :: Types.Class
	table.insert(Classes.list, class)
	byId[pick.id] = class
	byKey[member.key] = class
end
table.freeze(Classes.list)

function Classes.known(id: unknown): boolean
	return type(id) == "string" and byId[id] ~= nil
end

-- The class by its id ("warrior"), or nil.
function Classes.get(id: unknown): Types.Class?
	return if type(id) == "string" then byId[id] else nil
end

-- The class that plays a party member, by the member's key ("hero"), or nil.
function Classes.ofKey(key: unknown): Types.Class?
	return if type(key) == "string" then byKey[key] else nil
end

-- { [class id] = UserId } of the classes held: classOf is { [UserId] = class id }, each player's Class.
function Classes.taken(classOf: Types.ClassOf): Types.ClassHolders
	local out: Types.ClassHolders = {}
	for player, id in classOf do
		if Classes.known(id) then
			out[id] = player
		end
	end
	return out
end

-- classOf after `player` picks the class `id`, or nil and the reason: "unknown class", "taken" (another player holds
-- it) or "locked" (the player holds another class and may no longer change it: `locked` is true once the story has
-- moved on, Quest.classOpen). Picking the class one holds changes nothing. Changes nothing it is given.
function Classes.claim(classOf: Types.ClassOf, player: number, id: unknown, locked: boolean?): (Types.ClassOf?, string?)
	if type(id) ~= "string" or not Classes.known(id) then
		return nil, REASONS.UNKNOWN_CLASS
	end
	local holder = Classes.taken(classOf)[id]
	if holder ~= nil and holder ~= player then
		return nil, REASONS.TAKEN
	end
	local current = classOf[player]
	if locked and Classes.known(current) and current ~= id then
		return nil, REASONS.LOCKED
	end
	local out = table.clone(classOf)
	out[player] = id
	return out
end

return Classes
