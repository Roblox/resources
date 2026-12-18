-- A bag of counts: a player's Materials, a battle's finds, a recipe's cost. A bag is { [item
-- id] = count } with whole counts above 0 and nothing else, so its JSON (HttpService:JSONEncode) is an object of
-- whole numbers. A list of drops as BattleRules.rewards gives them, { { item, count } }, reads as a bag too. No
-- function changes what it is given; each returns a new bag. Pure.
local BattleData = require(script.Parent.Parent.Battle.BattleData)
local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local Bag = {}

-- A count as a whole number above 0 (a fraction is cut down), or nil.
local function whole(value: unknown): number?
	if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
		return nil
	end
	local count = math.floor(value)
	return if count > 0 then count else nil
end

local function sortedKeys<Value>(map: { [string]: Value }): { string }
	local keys = {}
	for key in map do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

-- Any value as a bag, such as a decoded attribute: a value that is not a table gives an empty bag, and an entry whose
-- id is not a string or whose count is not a whole number above 0 is left out.
function Bag.clean(value: unknown): Types.Bag
	local bag: Types.Bag = {}
	if type(value) == "table" then
		for item, count in value do
			local n = whole(count)
			if type(item) == "string" and n then
				bag[item] = n
			end
		end
	end
	return bag
end

-- A bag or a list of { item, count } as a bag; a list may name an item twice.
function Bag.from(found: unknown): Types.Bag
	local bag: Types.Bag = {}
	if type(found) == "table" then
		for key, value in found do
			local item = key
			local count = value
			if type(value) == "table" then
				local entry = value :: Types.Fields
				item = entry.item
				count = entry.count
			end
			local n = whole(count)
			if type(item) == "string" and n then
				bag[item] = (bag[item] or 0) + n
			end
		end
	end
	return bag
end

-- The bag as a list { { item, count } } in the order of the ids, as rewards.items lists drops.
function Bag.list(bag: unknown): { Types.BagEntry }
	local clean = Bag.clean(bag)
	local out = {}
	for _, item in sortedKeys(clean) do
		table.insert(out, { item = item, count = clean[item] })
	end
	return out
end

function Bag.count(bag: unknown, item: string): number
	return Bag.clean(bag)[item] or 0
end

-- The bag with `found` (a bag or a list) added.
function Bag.merge(bag: unknown, found: unknown): Types.Bag
	local out = Bag.clean(bag)
	for item, count in Bag.from(found) do
		out[item] = (out[item] or 0) + count
	end
	return out
end

-- The bag less `cost` (a bag or a list), or nil and "not enough <item>" for the first short item by id: all or
-- nothing.
function Bag.spend(bag: unknown, cost: unknown): (Types.Bag?, string?)
	local out = Bag.clean(bag)
	local need = Bag.from(cost)
	for _, item in sortedKeys(need) do
		if (out[item] or 0) < need[item] then
			return nil, string.format(Constants.NOT_ENOUGH_FORMAT, item)
		end
	end
	for item, count in need do
		out[item] -= count
		if out[item] == 0 then
			out[item] = nil
		end
	end
	return out
end

-- The bag with at least `count` of `item`.
function Bag.guarantee(bag: unknown, item: string, count: number): Types.Bag
	local out = Bag.clean(bag)
	local least = whole(count)
	if least and (out[item] or 0) < least then
		out[item] = least
	end
	return out
end

-- A participant's Materials after a victory: `found` is the battle's drops (rewards.items, or
-- Coop.split's `found`), raised to each material's `guaranteed` count (BattleData.loot: one Goblin Crest a victory
-- when none dropped), then merged in. Returns the new Materials and what the participant found, as a list.
function Bag.victory(materials: unknown, found: unknown): (Types.Bag, { Types.BagEntry })
	local haul = Bag.from(found)
	for _, id in sortedKeys(BattleData.loot) do
		local least = BattleData.loot[id].guaranteed
		if least then
			haul = Bag.guarantee(haul, id, least)
		end
	end
	return Bag.merge(materials, haul), Bag.list(haul)
end

return Bag
