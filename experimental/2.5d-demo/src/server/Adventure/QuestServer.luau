-- The shared story on the server: the workspace attributes Quest (JSON of { step, flags })
-- and KeyItems (a JSON array of the key items the players hold together), which only this module writes.
-- Adventure/Quest decides what a speaker says and does; this module applies what it does: the
-- key items it takes and gives, the step it moves the story to, and on the last step the reveal (StyleServer.reveal).
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local AdventureConstants = require(Shared.Adventure.Constants)
local AdventureTypes = require(Shared.Adventure.Types)
local Quest = require(Shared.Adventure.Quest)
local SharedConstants = require(Shared.Constants)
local StyleServer = require(script.Parent.Parent.StyleServer)

local QUEST_EFFECTS = AdventureConstants.QUEST_EFFECTS

local QuestServer = {}

local function decode(value: unknown): unknown
	if typeof(value) ~= "string" then
		return nil
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, value)
	return if ok then decoded else nil
end

local function write(state: AdventureTypes.QuestState, keyItems: { string })
	workspace:SetAttribute(SharedConstants.QUEST_ATTRIBUTE, HttpService:JSONEncode(state))
	workspace:SetAttribute(SharedConstants.KEY_ITEMS_ATTRIBUTE, HttpService:JSONEncode(keyItems))
end

-- The story now: its state (Quest.clean of the attribute) and the key items held.
function QuestServer.state(): (AdventureTypes.QuestState, { string })
	return Quest.clean(decode(workspace:GetAttribute(SharedConstants.QUEST_ATTRIBUTE))),
		Quest.applyItems(decode(workspace:GetAttribute(SharedConstants.KEY_ITEMS_ATTRIBUTE)), {})
end

-- Whether an Interactable's Requires lets it answer now (Quest.allows).
function QuestServer.allows(requires: unknown): boolean
	local state, keyItems = QuestServer.state()
	return Quest.allows(state, keyItems, requires)
end

function QuestServer.classOpen(): boolean
	return Quest.classOpen((QuestServer.state()))
end

function QuestServer.craftOpen(): boolean
	return Quest.craftOpen((QuestServer.state()))
end

-- A player's turn with a speaker (an Interactable's Npc; Quest.interact): the pages it says, and the question to ask
-- first when the story waits for the player's yes (the lectern), to be asked again with `confirmed`. The turn's
-- effects apply at once, for every player: the key items, the step and the reveal.
function QuestServer.interact(npc: string, confirmed: boolean?): ({ string }, string?)
	local state, keyItems = QuestServer.state()
	local pages, effects, after = Quest.interact(state, npc, keyItems, confirmed)
	local question: string? = nil
	local reveal = false
	for _, effect in effects do
		if effect.kind == QUEST_EFFECTS.CONFIRM then
			question = effect.text
		elseif effect.kind == QUEST_EFFECTS.REVEAL then
			reveal = true
		end
	end
	if after.step ~= state.step then
		write(after, Quest.applyItems(keyItems, effects))
	end
	if reveal then
		StyleServer.reveal()
	end
	return pages, question
end

-- Writes the story's attributes when the place has none yet.
function QuestServer.start()
	if
		workspace:GetAttribute(SharedConstants.QUEST_ATTRIBUTE) == nil
		or workspace:GetAttribute(SharedConstants.KEY_ITEMS_ATTRIBUTE) == nil
	then
		local state, keyItems = QuestServer.state()
		write(state, keyItems)
	end
end

return QuestServer
