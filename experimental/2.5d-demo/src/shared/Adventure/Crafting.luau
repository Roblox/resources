-- The forge: whether a player can make a recipe of BattleData.recipes, and what making it
-- takes and gives. A player's side is plain data: its Materials (a Bag), its Gold and its Gear ({ [member key] = gear
-- id }). A piece goes on the party member whose unit it is for, and a player makes each piece
-- once. The server checks that the forge is open (Quest.craftOpen) before it asks. Pure.
local BattleData = require(script.Parent.Parent.Battle.BattleData)
local Bag = require(script.Parent.Bag)
local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local REASONS = Constants.REASONS

local Crafting = {}

local KEY_OF_UNIT: { [string]: string } = {}
for _, member in BattleData.party do
	KEY_OF_UNIT[member.unit] = member.key
end

-- The recipe ids in the forge menu's order.
function Crafting.recipes(): { string }
	local ids = {}
	for id in BattleData.recipes do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return BattleData.recipes[a].order < BattleData.recipes[b].order
	end)
	return ids
end

-- The key of the party member that a recipe's gear goes on, or nil for an unknown recipe.
function Crafting.memberOf(recipeId: unknown): string?
	local recipe = if type(recipeId) == "string" then BattleData.recipes[recipeId] else nil
	return if recipe then KEY_OF_UNIT[BattleData.gear[recipe.gear].unit] else nil
end

-- true, or false and the reason: "unknown recipe", "already made" (the member wears that piece), "not enough
-- <material>" (the first short one by id) or "not enough gold".
function Crafting.canCraft(recipeId: unknown, materials: unknown, gold: unknown, gear: unknown): (boolean, string?)
	local key = Crafting.memberOf(recipeId)
	if type(recipeId) ~= "string" or not key then
		return false, REASONS.UNKNOWN_RECIPE
	end
	local recipe = BattleData.recipes[recipeId]
	if type(gear) == "table" and (gear :: Types.Fields)[key] == recipe.gear then
		return false, REASONS.ALREADY_MADE
	end
	local left, reason = Bag.spend(materials, recipe.materials)
	if not left then
		return false, reason
	end
	if type(gold) ~= "number" or gold < recipe.gold then
		return false, REASONS.NOT_ENOUGH_GOLD
	end
	return true, nil
end

-- What the player has after making the recipe: { materials, gold, gear, key, made } (key: the member that wears the
-- new piece; made: its gear id), or nil and canCraft's reason. Changes nothing it is given.
function Crafting.craft(
	recipeId: unknown,
	materials: unknown,
	gold: unknown,
	gear: Types.Gear?
): (Types.Crafted?, string?)
	local ok, reason = Crafting.canCraft(recipeId, materials, gold, gear)
	if not ok then
		return nil, reason
	end
	-- After canCraft's yes the recipe is known, the gold is a number and the materials cover the cost.
	assert(type(recipeId) == "string" and type(gold) == "number", "canCraft let a bad recipe or gold through")
	local recipe = BattleData.recipes[recipeId]
	local key = assert(Crafting.memberOf(recipeId), "canCraft let an unknown recipe through")
	local left = assert(Bag.spend(materials, recipe.materials), "canCraft let too few materials through")
	local after: Types.Gear = {}
	if type(gear) == "table" then
		for member, id in gear do
			after[member] = id
		end
	end
	after[key] = recipe.gear
	return {
		materials = left,
		gold = gold - recipe.gold,
		gear = after,
		key = key,
		made = recipe.gear,
	}
end

return Crafting
