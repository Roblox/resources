-- What the main quest needs next. Pure, so the quest tracker (src/client/Adventure/QuestTracker) uses these
-- rules as they are. Costs come from the forge's recipes; collecting remains Interactions' job.
local Bag = require(script.Parent.Bag)
local Classes = require(script.Parent.Classes)
local Constants = require(script.Parent.Constants)
local Crafting = require(script.Parent.Crafting)
local Quest = require(script.Parent.Quest)
local Types = require(script.Parent.Types)
local BattleData = require(script.Parent.Parent.Battle.BattleData)

local QUEST_STEPS = Constants.QUEST_STEPS
local OBJECTIVE_KINDS = Constants.OBJECTIVE_KINDS

local QuestObjectives = {}

function QuestObjectives.plan(state: unknown, player: Types.PlayerProgress): Types.Objective
	local step = Quest.clean(state).step
	local out = { step = step, goal = Quest.goal(state), needs = {}, gold = 0 } :: Types.Objective
	if not Classes.known(player.class) then
		out.kind = OBJECTIVE_KINDS.GUILD
		out.goal = Constants.GUILD_GOAL
	elseif step == QUEST_STEPS.REVEALED then
		out.kind = OBJECTIVE_KINDS.DONE
	elseif step ~= QUEST_STEPS.DELIVERED then
		out.kind = OBJECTIVE_KINDS.STORY
		out.npc = Constants.OBJECTIVE_SPEAKER_OF_STEP[step]
	else
		local materials = Bag.clean(player.materials)
		local gear: Types.Fields = if type(player.gear) == "table" then player.gear :: Types.Fields else {}
		local gold = if type(player.gold) == "number" and player.gold == player.gold
			then math.max(0, player.gold)
			else 0
		local preferred: string? = nil
		local first: string? = nil
		local class = Classes.get(player.class)
		for _, id in Crafting.recipes() do
			local member = assert(Crafting.memberOf(id), "a recipe makes gear for no party member")
			if gear[member] ~= BattleData.recipes[id].gear then
				first = first or id
				if class and member == class.key then
					preferred = id
				end
				if Crafting.canCraft(id, materials, gold, gear) then
					out.kind = OBJECTIVE_KINDS.FORGE
					out.recipe = id
					return out
				end
			end
		end
		local id = preferred or first
		if not id then
			out.kind = OBJECTIVE_KINDS.FORGE
			return out
		end
		local recipe = BattleData.recipes[id]
		out.kind = OBJECTIVE_KINDS.MATERIALS
		out.recipe = id
		local missing = {}
		for _, entry in Bag.list(recipe.materials) do
			local count = math.max(0, entry.count - (materials[entry.item] or 0))
			if count > 0 then
				out.needs[entry.item] = count
				table.insert(
					missing,
					string.format(Constants.FORGE_GOAL_MATERIAL_FORMAT, count, BattleData.loot[entry.item].name)
				)
			end
		end
		out.gold = math.max(0, recipe.gold - gold)
		if out.gold > 0 then
			table.insert(missing, string.format(Constants.FORGE_GOAL_GOLD_FORMAT, out.gold))
		end
		out.goal = string.format(Constants.FORGE_GOAL_FORMAT, table.concat(missing, Constants.FORGE_GOAL_SEPARATOR))
	end
	return out
end

return QuestObjectives
