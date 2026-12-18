-- The demo's story, which every player shares (the workspace attributes Quest and KeyItems):
-- its steps, and what each speaker says and does when a player talks to it, picks up the tome, crafts at the forge or
-- reads at the lectern. interact() is the whole chain: each step is reached only from the one before it, by one
-- speaker, and talking again changes nothing. The copy is Adventure/QuestText.json. Pure.
local Constants = require(script.Parent.Constants)
local Text = require(script.Parent.QuestText)
local Types = require(script.Parent.Types)

-- A speaker of QuestText.json.
type Speaker = {
	name: string,
	lines: { [string]: { string } }?,
	advance: { [string]: { string } }?,
	missing: { string }?,
	confirm: string?,
}

local QUEST_STEPS = Constants.QUEST_STEPS
local QUEST_EFFECTS = Constants.QUEST_EFFECTS

local Quest = {}

Quest.STEPS = Constants.QUEST_STEP_ORDER
Quest.KEY_ITEMS = Constants.KEY_ITEM_LIST

local INDEX: { [string]: number } = {}
for index, step in Quest.STEPS do
	INDEX[step] = index
end

function Quest.new(): Types.QuestState
	return { step = QUEST_STEPS.START, flags = {} }
end

-- Any value as a state, such as a decoded Quest attribute: an unknown step reads as start, and flags keep only their
-- string names.
function Quest.clean(value: unknown): Types.QuestState
	local state = Quest.new()
	if type(value) == "table" then
		local saved = value :: Types.Fields
		if type(saved.step) == "string" and INDEX[saved.step] then
			state.step = saved.step
		end
		if type(saved.flags) == "table" then
			for name, fact in saved.flags do
				if type(name) == "string" then
					state.flags[name] = fact
				end
			end
		end
	end
	return state
end

-- Whether the story has reached `step` (or gone past it).
function Quest.reached(state: unknown, step: string): boolean
	local index = INDEX[step]
	assert(index, "unknown step " .. tostring(step))
	return INDEX[Quest.clean(state).step] >= index
end

-- A player may change class at the guild board until the players hold the tome.
function Quest.classOpen(state: unknown): boolean
	return not Quest.reached(state, QUEST_STEPS.HAS_TOME)
end

-- The forge opens when Garrick has read Rowan's letter.
function Quest.craftOpen(state: unknown): boolean
	return Quest.reached(state, QUEST_STEPS.DELIVERED)
end

-- Whether an Interactable's Requires lets it answer: nothing required, a step the story has reached, or a key item
-- the players hold.
function Quest.allows(state: unknown, keyItems: { string }?, requires: unknown): boolean
	if requires == nil or requires == "" then
		return true
	elseif type(requires) ~= "string" then
		return false
	elseif INDEX[requires] then
		return Quest.reached(state, requires)
	end
	return table.find(keyItems or {}, requires) ~= nil
end

local function copy(pages: { string }?): { string }
	return if type(pages) == "table" then table.clone(pages) else {}
end

-- The pages a speaker says at a step: its lines of that step, else of the latest step before it that has lines.
local function linesAt(speaker: Speaker, step: string): { string }
	for index = INDEX[step], 1, -1 do
		local pages = speaker.lines and speaker.lines[Quest.STEPS[index]]
		if pages then
			return copy(pages)
		end
	end
	return {}
end

-- A player's turn with `who` (an Interactable's Npc, a speaker of QuestText.json): returns the pages it says, what the
-- server must do, and the state after. Effects, in order: { kind = "take", item } and { kind = "give", item } on
-- KeyItems (Quest.applyItems), { kind = "confirm", text } (ask the player, and call again with confirmed = true on a
-- yes) and { kind = "reveal" }. Only the chain's speaker at the story's step moves it on, by one step; it does not
-- while the players lack the key item it needs, nor at the lectern before the player confirms. An unknown speaker
-- says nothing. Changes nothing it is given: the state returned is a new one.
function Quest.interact(
	state: unknown,
	who: unknown,
	keyItems: { string }?,
	confirmed: boolean?
): ({ string }, { Types.QuestEffect }, Types.QuestState)
	local now = Quest.clean(state)
	local speaker: Speaker? = if type(who) == "string" then Text.speakers[who] else nil
	if not speaker then
		return {}, {}, now
	end
	local link = Constants.QUEST_CHAIN[now.step]
	if not (link and link.who == who) then
		return linesAt(speaker, now.step), {}, now
	end
	if link.needs and table.find(keyItems or {}, link.needs) == nil then
		local pages = if speaker.missing then copy(speaker.missing) else linesAt(speaker, now.step)
		return pages, {}, now
	end
	if link.confirm and confirmed ~= true then
		return linesAt(speaker, now.step), { { kind = QUEST_EFFECTS.CONFIRM, text = speaker.confirm } }, now
	end
	local effects: { Types.QuestEffect } = {}
	if link.take then
		table.insert(effects, { kind = QUEST_EFFECTS.TAKE, item = link.take })
	end
	if link.give then
		table.insert(effects, { kind = QUEST_EFFECTS.GIVE, item = link.give })
	end
	if link.reveal then
		table.insert(effects, { kind = QUEST_EFFECTS.REVEAL })
	end
	local pages = copy(speaker.advance and speaker.advance[now.step])
	now.step = Quest.STEPS[INDEX[now.step] + 1]
	return pages, effects, now
end

-- KeyItems after interact's effects: a take removes the item, a give adds it once, at the end. Changes nothing it is
-- given.
function Quest.applyItems(keyItems: unknown, effects: { Types.QuestEffect }): { string }
	local out: { string } = {}
	for _, item in if type(keyItems) == "table" then keyItems else {} do
		if type(item) == "string" and not table.find(out, item) then
			table.insert(out, item)
		end
	end
	for _, effect in effects do
		local item = effect.item
		local at = item and table.find(out, item)
		if effect.kind == QUEST_EFFECTS.TAKE and at then
			table.remove(out, at)
		elseif effect.kind == QUEST_EFFECTS.GIVE and item and not at then
			table.insert(out, item)
		end
	end
	return out
end

-- The dialogue box's title for a speaker, or nil.
function Quest.speaker(who: unknown): string?
	local speaker: Speaker? = if type(who) == "string" then Text.speakers[who] else nil
	return speaker and speaker.name
end

-- The quest tracker's line: what the players do next at the story's step.
function Quest.goal(state: unknown): string
	return Text.goals[Quest.clean(state).step] or ""
end

-- A key item's name in the bag, or nil for one that is not a key item.
function Quest.itemName(item: unknown): string?
	return if type(item) == "string" and table.find(Quest.KEY_ITEMS, item) then Text.items[item] else nil
end

return Quest
