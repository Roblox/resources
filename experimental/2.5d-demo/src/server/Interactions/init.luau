-- Things a player can use: townsfolk and signs, the story's things (the goblins' cache, the forge, the guild board,
-- the arena's lectern) and the field's finds (pickups, chests, sparkles). The place owns them: tag a BasePart
-- Interactable and give it the attributes (Title, Message, Action, Kind, Npc, Item, Count,
-- Requires, Respawn), which Adventure/Interactable reads. The server checks that the player is near, alive and out of
-- battle and that the story allows it (Requires; the prompt hides while it does not), then does what the part's Kind
-- does and sends the lines to that player alone: InteractionsNet (part, { title, pages, confirm?, open? }). A talk
-- with an Npc speaks the story's lines (Adventure/Quest, through QuestServer), a find gives its material once to each
-- player (a sparkle again after its Respawn), craft opens the forge's menu and guild the class picker while the
-- story allows, and a confirm asks the player first: the player's yes comes back as InteractionsNet (part,
-- "confirm").
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local AdventureConstants = require(Shared.Adventure.Constants)
local AdventureTypes = require(Shared.Adventure.Types)
local Bag = require(Shared.Adventure.Bag)
local Classes = require(Shared.Adventure.Classes)
local Interactable = require(Shared.Adventure.Interactable)
local Quest = require(Shared.Adventure.Quest)
local SharedConstants = require(Shared.Constants)
local QuestServer = require(script.Parent.Adventure.QuestServer)
local Constants = require(script.Constants)

local DIALOGUE_PANELS = AdventureConstants.DIALOGUE_PANELS
local INTERACTABLE_KINDS = AdventureConstants.INTERACTABLE_KINDS
local REASONS = AdventureConstants.REASONS

local Interactions = {}

-- When one player last took each find.
type Finds = { [Instance]: number }

-- A question asked of a player: the part that asked it, and when.
type Asked = { part: BasePart, at: number }

-- A part's prompt and the connection that answers it.
type Attached = { prompt: ProximityPrompt, connection: RBXScriptConnection }

local started = false
local remote: RemoteEvent
-- When each player last took each find (os.clock), and the question each player was asked.
local taken: { [Player]: Finds } = {}
local pending: { [Player]: Asked } = {}

local function decode(value: unknown): unknown
	if typeof(value) ~= "string" then
		return nil
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, value)
	return if ok then decoded else nil
end

-- Whether the player may use `part` now: an Interactable inside workspace.Areas (of `kind`, if given), and the player
-- near it, alive and out of battle.
function Interactions.near(player: Player, part: unknown, kind: string?): boolean
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	if
		typeof(part) ~= "Instance"
		or not part:IsA("BasePart")
		or not CollectionService:HasTag(part, SharedConstants.INTERACTABLE_TAG)
		or not areas
		or not part:IsDescendantOf(areas)
		or (kind ~= nil and Interactable.read(part:GetAttributes()).kind ~= kind)
	then
		return false
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return not player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE)
		and root ~= nil
		and root:IsA("BasePart")
		and humanoid ~= nil
		and humanoid.Health > 0
		and (root.Position - part.Position).Magnitude <= Constants.REACH_STUDS + Constants.REACH_SLACK_STUDS
end

-- Sends a dialogue to one player: { title, pages, confirm?, open? }.
function Interactions.say(player: Player, part: Instance, dialogue: AdventureTypes.Dialogue)
	remote:FireClient(player, part, dialogue)
end

-- The dialogue box's title: the speaker's name for a part whose Npc speaks (QuestText.json), else its Title. The
-- forge's anvil never speaks for its Npc: CraftServer does, after a piece is made.
local function titleOf(part: Instance, spec: AdventureTypes.InteractableSpec): string
	local speaker = if spec.npc and spec.kind ~= INTERACTABLE_KINDS.CRAFT then Quest.speaker(spec.npc) else nil
	return speaker or spec.title or part.Name
end

-- A find: its material, once for each player (a sparkle again after its Respawn), then the story's lines if it has
-- an Npc (the goblins' cache gives the tome that way).
local function find(player: Player, part: Instance, spec: AdventureTypes.InteractableSpec): { string }
	local pages = {}
	local found = Interactable.gives(spec)
	if found then
		local book = taken[player] or {}
		taken[player] = book
		local now = os.clock()
		if Interactable.ready(spec, book[part], now) then
			book[part] = now
			local held = Bag.clean(decode(player:GetAttribute(SharedConstants.MATERIALS_ATTRIBUTE)))
			local materials = Bag.merge(held, { found })
			player:SetAttribute(SharedConstants.MATERIALS_ATTRIBUTE, HttpService:JSONEncode(materials))
			table.insert(pages, Interactable.foundPage(found))
		else
			table.insert(pages, Interactable.emptyPage(spec))
		end
	end
	if spec.npc then
		for _, page in (QuestServer.interact(spec.npc)) do
			table.insert(pages, page)
		end
	end
	return pages
end

-- A player uses `part` (its prompt): does what its Kind does and sends the dialogue. Gives
-- the dialogue sent, or nil and why nothing was.
function Interactions.use(player: Player, part: unknown): (AdventureTypes.Dialogue?, string?)
	if not Interactions.near(player, part) then
		return nil, REASONS.NOT_NEAR
	end
	-- Interactions.near lets only a BasePart through.
	local source = part :: BasePart
	local spec = Interactable.read(source:GetAttributes())
	if not QuestServer.allows(spec.requires) then
		return nil, REASONS.NOT_YET
	end
	local dialogue: AdventureTypes.Dialogue = { title = titleOf(source, spec), pages = {} }
	if
		spec.kind == INTERACTABLE_KINDS.PICKUP
		or spec.kind == INTERACTABLE_KINDS.CHEST
		or spec.kind == INTERACTABLE_KINDS.SPARKLE
	then
		dialogue.pages = find(player, source, spec)
	elseif spec.kind == INTERACTABLE_KINDS.CRAFT then
		-- The forge's menu opens once Garrick has read Rowan's letter; the story moves on at the first piece made
		-- (CraftServer), never by using the anvil.
		dialogue.pages = Interactable.pages(spec.message)
		dialogue.open = if QuestServer.craftOpen() then DIALOGUE_PANELS.FORGE else nil
	elseif spec.kind == INTERACTABLE_KINDS.GUILD then
		-- The picker opens while classes may change, and always for a player who holds none (ClassServer lets it pick).
		local open = QuestServer.classOpen() or not Classes.known(player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE))
		dialogue.pages = if spec.npc then (QuestServer.interact(spec.npc)) else {}
		dialogue.open = if open then DIALOGUE_PANELS.CLASSES else nil
	elseif spec.npc then
		local pages, question = QuestServer.interact(spec.npc)
		dialogue.pages = pages
		dialogue.confirm = question
		if question then
			pending[player] = { part = source, at = os.clock() }
		end
	end
	if #dialogue.pages == 0 then
		dialogue.pages = Interactable.pages(spec.message)
	end
	if #dialogue.pages == 0 and not dialogue.confirm and not dialogue.open then
		return nil, REASONS.NOTHING_TO_SAY
	end
	Interactions.say(player, source, dialogue)
	return dialogue, nil
end

-- The player's yes to the question `part` asked (the lectern's "Turn the last page?"): the story moves on, and the
-- pages that follow are sent. Gives the dialogue sent, or nil and why nothing was.
function Interactions.confirm(player: Player, part: unknown): (AdventureTypes.Dialogue?, string?)
	local asked = pending[player]
	pending[player] = nil
	if not (asked and asked.part == part and os.clock() - asked.at <= Constants.CONFIRM_WAIT_SECONDS) then
		return nil, REASONS.NOTHING_ASKED
	end
	if not Interactions.near(player, part) then
		return nil, REASONS.NOT_NEAR
	end
	-- `part` is the part that asked.
	local source = asked.part
	local spec = Interactable.read(source:GetAttributes())
	if not (spec.npc and QuestServer.allows(spec.requires)) then
		return nil, REASONS.NOT_YET
	end
	local pages = QuestServer.interact(spec.npc, true)
	if #pages == 0 then
		return nil, REASONS.NOTHING_TO_SAY
	end
	local dialogue: AdventureTypes.Dialogue = { title = titleOf(source, spec), pages = pages }
	Interactions.say(player, source, dialogue)
	return dialogue, nil
end

function Interactions.start()
	if started then
		return
	end
	started = true
	remote = Instance.new("RemoteEvent")
	remote.Name = SharedConstants.INTERACTIONS_REMOTE_NAME
	remote.Parent = ReplicatedStorage
	local attached: { [Instance]: Attached } = {}

	-- A part's prompt shows only while the story allows it (Requires), for every player alike: the story is shared.
	local function gate(item: Instance, prompt: ProximityPrompt)
		prompt.Enabled = QuestServer.allows(item:GetAttribute(AdventureConstants.REQUIRES_ATTRIBUTE))
	end

	local function attach(item: Instance)
		if not item:IsA("BasePart") or attached[item] then
			return
		end
		local spec = Interactable.read(item:GetAttributes())
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "Interaction"
		prompt.ObjectText = spec.title or (spec.npc and Quest.speaker(spec.npc)) or item.Name
		prompt.ActionText = spec.action
		prompt.MaxActivationDistance = Constants.REACH_STUDS
		prompt.RequiresLineOfSight = false
		prompt.KeyboardKeyCode = Constants.USE_KEY
		prompt.GamepadKeyCode = Constants.USE_GAMEPAD_BUTTON
		prompt.HoldDuration = 0
		-- Drawn by the client in the UI's look (src/client/FieldPrompts), not in Roblox's default style.
		prompt.Style = Enum.ProximityPromptStyle.Custom
		gate(item, prompt)
		prompt.Parent = item
		local connection = prompt.Triggered:Connect(function(player: Player)
			Interactions.use(player, item)
		end)
		attached[item] = { prompt = prompt, connection = connection }
	end

	local function regate()
		for item, entry in attached do
			gate(item, entry.prompt)
		end
	end
	workspace:GetAttributeChangedSignal(SharedConstants.QUEST_ATTRIBUTE):Connect(regate)
	workspace:GetAttributeChangedSignal(SharedConstants.KEY_ITEMS_ATTRIBUTE):Connect(regate)

	remote.OnServerEvent:Connect(function(player: Player, part: unknown, answer: unknown)
		if answer == AdventureConstants.DIALOGUE_ANSWERS.CONFIRM then
			Interactions.confirm(player, part)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		taken[player] = nil
		pending[player] = nil
	end)

	CollectionService:GetInstanceAddedSignal(SharedConstants.INTERACTABLE_TAG):Connect(attach)
	CollectionService:GetInstanceRemovedSignal(SharedConstants.INTERACTABLE_TAG):Connect(function(item: Instance)
		local entry = attached[item]
		if entry then
			entry.connection:Disconnect()
			entry.prompt:Destroy()
			attached[item] = nil
		end
		for _, book in taken do
			book[item] = nil
		end
	end)
	for _, item in CollectionService:GetTagged(SharedConstants.INTERACTABLE_TAG) do
		attach(item)
	end
end

return Interactions
