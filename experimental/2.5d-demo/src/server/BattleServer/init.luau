-- Runs the turn-based battles and is their authority. A touch on a field enemy that carries an
-- Encounter attribute, by a player with a Class who stands on the enemy's level, starts the battle on its area's
-- stage (Battle.Slots, Battle.BattleFocus). Up to three free players near that player (the leader) join it
-- (Battle/Coop): they share one battle, each plays the party member of its class, and the leader plays the rest. The
-- rules are pure and deterministic, so each client keeps a mirror state in lockstep: the server sends the setup with
-- its seed, each turn's intent and start time, and its judgements; each client makes the same BattleRules calls, and
-- the player whose presses count predicts them during an action only to show them at once.
--
-- Messages on ReplicatedStorage.BattleNet.Battle, each to every participant still present: start { id, setup,
-- stage }, prompt { id, turn, owner }, action { id, turn, action, actor, intent, startAt, presser }, result { id,
-- action, judgements, outcome }, owner { id, key, owner, leader } and finish { id, outcome, rewards, progress }, with
-- each participant's own progress. Client to server: ready, command { intent } (from the prompt's owner), press {
-- action, press, at } (server time, from the action's presser) and close { choice = "continue" | "retry" }.
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage.GameShared
local BattleRules = require(Shared.Battle.BattleRules)
local BattleData = require(Shared.Battle.BattleData)
local Coop = require(Shared.Battle.Coop)
local Timing = require(Shared.Battle.Timing)
local BattleConstants = require(Shared.Battle.Constants)
local Types = require(Shared.Battle.Types)
local Bag = require(Shared.Adventure.Bag)
local Classes = require(Shared.Adventure.Classes)
local CameraFrame = require(Shared.CameraFrame)
local SharedConstants = require(Shared.Constants)
local Constants = require(script.Constants)

local CLOSE_CHOICES = BattleConstants.CLOSE_CHOICES
local MESSAGES = BattleConstants.MESSAGES
local OUTCOMES = BattleConstants.OUTCOMES
local PRESSES = BattleConstants.PRESSES
local SIDES = BattleConstants.SIDES
local SLOT_SIDES = Constants.SLOT_SIDES

-- How far the client's server clock (GetServerTimeNow) may stray from the server's.
local CLOCK_SLACK = 0.1
-- The most presses one action keeps. Only the first matching press in each hit's range is judged (Timing.judge), so
-- this is far above what play needs and only bounds what a flooding client can make the server sort.
local MAX_PRESSES = 64

local groundRays = RaycastParams.new()
groundRays.FilterType = Enum.RaycastFilterType.Include

type Stage = Types.Stage<Vector3>
type ServerMessage = Types.ServerMessage<Vector3>

-- Brings a hidden enemy back to the field (hideSpawn).
type Restore = () -> ()

-- A table that a client sent (a Types.ClientMessage if the client is honest) or that an attribute held: its fields
-- are unchecked.
type Fields = { [string]: unknown }

-- A command for the open prompt: its owner's intent, cleaned, or the fallback's, which is nil when the member has
-- no option (Coop.fallback).
type Command = { intent: Types.Intent? }

-- What a participant has sent and the battle has not yet used: its ready and its close as they came, and its
-- command with the intent cleaned.
type Inbox = { ready: Fields?, command: Command?, close: Fields? }

-- The turn that waits for a command. `ask` gives it the member's owner and the time of the asking.
type Prompt = { turn: number, actor: string, owner: number, since: number }

-- One battle. `begin` sets `owners` to `state` at the start of each round (a retry deals again), before anything
-- reads them. `action` to `startAt` are those of the action that plays now.
type Battle = {
	id: string,
	leader: number,
	-- Those still in the battle, in join order, and each one's player, class and inbox by UserId.
	participants: { number },
	players: { [number]: Player },
	classOf: Types.ClassOf,
	inbox: { [number]: Inbox },
	presses: { Types.Press },
	stage: Stage,
	owners: Types.Owners,
	dealt: Types.Owners,
	stock: Player?,
	setup: Types.Setup,
	state: Types.State,
	prompt: Prompt?,
	action: number?,
	plan: Types.Plan?,
	presser: number?,
	startAt: number?,
}

local BattleServer = {}

local remote: RemoteEvent
-- Each participant's battle: one entry that every participant of the battle shares.
local battles: { [Player]: Battle } = {}
-- The players each field enemy starts no battle with now (SPARE_STUDS).
local spared: { [Model]: { [number]: boolean } } = {}

-- Every message goes to every participant still present.
local function broadcast(entry: Battle, message: ServerMessage)
	for _, player in entry.players do
		if player.Parent then
			remote:FireClient(player, message)
		end
	end
end

local function present(entry: Battle): boolean
	for _, player in entry.players do
		if player.Parent then
			return true
		end
	end
	return false
end

local function stageOf(spawn: Instance): (Instance?, Instance?)
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	local at: Instance? = spawn
	while at and at.Parent ~= areas do
		at = at.Parent
	end
	return at, at and at:FindFirstChild(SharedConstants.BATTLE_STAGE_NAME)
end

-- The area (a child of workspace.Areas) that a position lies in: the one whose CameraBounds hold it, else the one
-- whose bounds span its X, since the areas lie along X and the bank and the tree line stand outside the camera's
-- bounds on Z.
local function areaAt(position: Vector3): Instance?
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	local _, _, area = CameraFrame.area(areas, position)
	if area then
		return area
	end
	for _, child in if areas then areas:GetChildren() else {} do
		local rect = child:GetAttribute(SharedConstants.CAMERA_BOUNDS_ATTRIBUTE)
		if typeof(rect) == "Rect" and position.X >= rect.Min.X and position.X <= rect.Max.X then
			return child
		end
	end
	return nil
end

-- The stage's slots and focus, as positions the client can use.
local function stageData(battle: Instance): Stage
	local slots: { [string]: { Vector3 } } = { [SLOT_SIDES.PARTY] = {}, [SLOT_SIDES.ENEMY] = {} }
	for _, slot in CollectionService:GetTagged(SharedConstants.BATTLE_SLOT_TAG) do
		if slot:IsDescendantOf(battle) and slot:IsA("Model") then
			local side = slot:GetAttribute(SharedConstants.SIDE_ATTRIBUTE)
			local index = slot:GetAttribute(SharedConstants.INDEX_ATTRIBUTE)
			if typeof(side) == "string" and slots[side] and typeof(index) == "number" then
				slots[side][index] = slot:GetPivot().Position
			end
		end
	end
	local focus = battle:FindFirstChild(SharedConstants.BATTLE_FOCUS_NAME) :: BasePart?
	return {
		party = slots[SLOT_SIDES.PARTY],
		enemy = slots[SLOT_SIDES.ENEMY],
		focus = if focus then focus.Position else nil,
	}
end

local function decode(value: unknown): unknown
	if typeof(value) ~= "string" then
		return nil
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, value)
	return if ok then decoded else nil
end

-- A player's root part and the height of its feet, which lie half the root's height and the HipHeight below it
-- (SpritePose.feetBelow; an R6 rig's HipHeight is 0 and its legs 2 studs long), or nil without a character.
local function standing(player: Player): (BasePart?, number?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local hip = if humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 then humanoid.HipHeight else 2
	return root, root.Position.Y - root.Size.Y / 2 - hip
end

-- A player's session progress (Data model): each member's { level, xp } from the Party attribute, START_LEVEL for a
-- member it does not hold yet.
local function partyOf(player: Player?): Types.PartyProgress
	local saved = if player then decode(player:GetAttribute(SharedConstants.PARTY_ATTRIBUTE)) else nil
	local party: Types.PartyProgress = {}
	for _, member in BattleData.party do
		local entry = if type(saved) == "table" then (saved :: Fields)[member.key] else nil
		local level = if type(entry) == "table" then (entry :: Fields).level else nil
		local xp = if type(entry) == "table" then (entry :: Fields).xp else nil
		party[member.key] = {
			level = if type(level) == "number" then level else Constants.START_LEVEL,
			xp = if type(xp) == "number" then xp else nil,
		}
	end
	return party
end

-- A player's Gear (Data model), { [member key] = gear id }; Coop.setupParty drops a piece meant for another unit.
local function gearOf(player: Player?): Types.GearRecord
	local saved = if player then decode(player:GetAttribute(SharedConstants.GEAR_ATTRIBUTE)) else nil
	local gear: Types.GearRecord = {}
	if type(saved) == "table" then
		for key, id in saved :: { [unknown]: unknown } do
			if type(key) == "string" and type(id) == "string" then
				gear[key] = id
			end
		end
	end
	return gear
end

local function goldOf(player: Player): number
	local gold = player:GetAttribute(SharedConstants.GOLD_ATTRIBUTE)
	return if type(gold) == "number" then gold else 0
end

-- A player's Class attribute: the id of the class it picked (ClassServer sets it), or nil before it has one.
local function classOf(player: Player): string?
	return player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE) :: string?
end

-- A client's intent, kept to the fields the rules read (BattleRules.plan), or nil.
local function cleanIntent(value: unknown): Types.Intent?
	if typeof(value) ~= "table" then
		return nil
	end
	local fields = value :: Fields
	local intent: Types.Intent = {}
	if typeof(fields.skill) == "string" then
		intent.skill = fields.skill
	end
	if typeof(fields.item) == "string" then
		intent.item = fields.item
	end
	if typeof(fields.count) == "number" and fields.count == fields.count then
		intent.count = fields.count
	end
	if typeof(fields.targets) == "table" then
		local wanted = fields.targets :: { unknown }
		local targets: { string } = {}
		for i = 1, 4 do
			local target = wanted[i]
			if typeof(target) == "string" then
				table.insert(targets, target)
			end
		end
		intent.targets = targets
	end
	return intent
end

local function freeze(player: Player, on: boolean)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		root.Anchored = on
	end
	player:SetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE, on)
end

-- A participant leaves the battle alone: it is free in the field again.
local function free(entry: Battle, id: number)
	local player = entry.players[id]
	entry.players[id] = nil
	if player then
		if battles[player] == entry then
			battles[player] = nil
		end
		freeze(player, false)
	end
end

-- Takes the enemy off the field while it fights, and brings it back.
local function hideSpawn(spawn: Model): Restore
	local parent = spawn.Parent
	spawn.Parent = ServerStorage
	return function()
		if spawn.Parent == ServerStorage then
			spawn.Parent = parent
		end
	end
end

-- Brings a beaten enemy back RESPAWN_SECONDS after its defeat, once no player stands within RESPAWN_CLEAR_STUDS of
-- where it stood.
local function respawn(at: Vector3, restore: Restore)
	task.delay(Constants.RESPAWN_SECONDS, function()
		while true do
			local near = false
			for _, player in Players:GetPlayers() do
				local root = standing(player)
				if root and (root.Position - at).Magnitude < Constants.RESPAWN_CLEAR_STUDS then
					near = true
				end
			end
			if not near then
				break
			end
			task.wait(1)
		end
		restore()
	end)
end

-- Sets a player back from an enemy's post after a flight or a defeat (SET_BACK_STUDS), or leaves it where it is
-- when no ground fits.
local function setBack(player: Player, post: Vector3, area: Instance)
	local root, feet = standing(player)
	local character = player.Character
	local ground = area:FindFirstChild(SharedConstants.GROUND_FOLDER_NAME)
	if not (root and feet and character and ground) then
		return
	end
	-- One who closed its board early may have walked off, or travelled, while the others read theirs.
	local offset = root.Position - post
	if Vector2.new(offset.X, offset.Z).Magnitude >= Constants.SET_BACK_STUDS then
		return
	end
	groundRays.FilterDescendantsInstances = { ground }
	local side = if root.Position.X >= post.X then 1 else -1
	for _, sign in { side, -side } do
		for distance = Constants.SET_BACK_STUDS, Constants.SET_BACK_STUDS + Constants.SET_BACK_MORE_STUDS, 2 do
			local x = post.X + sign * distance
			local hit = workspace:Raycast(Vector3.new(x, feet + 4, root.Position.Z), Vector3.new(0, -10, 0), groundRays)
			if hit and math.abs(hit.Position.Y - feet) < 1 then
				character:PivotTo(character:GetPivot() + Vector3.new(x - root.Position.X, hit.Position.Y - feet, 0))
				return
			end
		end
	end
end

-- Asks the owner of the member whose turn it is to choose; every participant sees whose turn it is. A command sent
-- before the prompt is dropped, so each answer is to this prompt.
local function ask(entry: Battle)
	local prompt = assert(entry.prompt, "no prompt is open")
	prompt.owner = entry.owners[prompt.actor]
	prompt.since = os.clock()
	for _, box in entry.inbox do
		box.command = nil
	end
	broadcast(entry, { kind = MESSAGES.PROMPT, id = entry.id, turn = prompt.turn, owner = prompt.owner })
end

-- The command that answers the open prompt: its owner's, or the fallback (Defend) once it has waited
-- PROMPT_WAIT_SECONDS with two or more participants. nil once no participant is present.
local function answer(entry: Battle): Command?
	local prompt = assert(entry.prompt, "no prompt is open")
	while present(entry) do
		local waited = os.clock() - prompt.since
		local box = entry.inbox[prompt.owner]
		local command = box and box.command
		if command then
			box.command = nil
			return command
		end
		if #entry.participants >= 2 and waited >= Constants.PROMPT_WAIT_SECONDS then
			return { intent = Coop.fallback(BattleRules.options(entry.state, prompt.actor)) }
		end
		task.wait(0.03)
	end
	return nil
end

-- Waits for every participant's ready, READY_WAIT_SECONDS at most.
local function allReady(entry: Battle)
	local deadline = os.clock() + Constants.READY_WAIT_SECONDS
	while os.clock() < deadline do
		local waiting = false
		for id, player in entry.players do
			if player.Parent and not entry.inbox[id].ready then
				waiting = true
			end
		end
		if not waiting then
			break
		end
		task.wait(0.03)
	end
	for _, box in entry.inbox do
		box.ready = nil
	end
end

-- A participant leaves the battle (it quit): its members go to the leader, and if it led, the next participant
-- leads (Coop.reassign). Everyone left hears of each change, the open prompt goes again to its member's new owner,
-- and the presses of the action that plays now count from its new presser.
local function leave(entry: Battle, id: number)
	local after = Coop.reassign(entry.owners, entry.participants, entry.leader, id)
	entry.participants = after.participants
	entry.players[id] = nil
	entry.inbox[id] = nil
	if after.leader == nil then
		return
	end
	entry.owners = after.owners
	entry.leader = after.leader
	for _, change in after.changes do
		broadcast(
			entry,
			{ kind = MESSAGES.OWNER, id = entry.id, key = change.key, owner = change.owner, leader = after.leader }
		)
	end
	if entry.prompt and entry.prompt.owner == id then
		ask(entry)
	end
	if entry.plan and entry.presser == id then
		entry.presser = Coop.presser(entry.plan, entry.state.units, entry.owners)
	end
end

local function run(entry: Battle): Types.Outcome?
	local state = entry.state
	broadcast(entry, { kind = MESSAGES.START, id = entry.id, setup = entry.setup, stage = entry.stage })
	allReady(entry)
	-- new() takes the first turn off the queue; next() ends a turn and starts the one after (docs section 4).
	local turnNo = 0
	local actionNo = 0
	while present(entry) and not state.outcome do
		turnNo += 1
		local actor = BattleRules.turn(state)
		if not actor then
			break
		end
		local unit = state.units[actor]
		local intent: Types.Intent?
		local plan: Types.Plan?
		if unit.side == SIDES.PARTY then
			entry.prompt = { turn = turnNo, actor = actor } :: Prompt
			ask(entry)
			while true do
				local command = answer(entry)
				if not command then
					entry.prompt = nil
					return nil
				end
				local ok, made = pcall(BattleRules.plan, state, actor, command.intent)
				if ok and made then
					intent = command.intent
					plan = made
					break
				end
				ask(entry)
			end
			entry.prompt = nil
		else
			intent = BattleRules.choose(state, actor)
			plan = intent and BattleRules.plan(state, actor, intent)
		end
		if not plan then
			BattleRules.next(state)
			continue
		end
		actionNo += 1
		entry.presses = {}
		entry.action = actionNo
		entry.plan = plan
		entry.presser = Coop.presser(plan, state.units, entry.owners)
		local startAt = workspace:GetServerTimeNow() + Constants.ACTION_LEAD_SECONDS
		entry.startAt = startAt
		broadcast(entry, {
			kind = MESSAGES.ACTION,
			id = entry.id,
			turn = turnNo,
			action = actionNo,
			actor = actor,
			-- A plan is made from an intent, so there is one here.
			intent = intent :: Types.Intent,
			startAt = startAt,
			presser = entry.presser,
		})
		local close = 0
		for _, hit in plan.hits do
			close = math.max(close, hit.at + (if hit.windows then hit.windows.dodge else hit.beats.good))
		end
		task.wait(math.max(0, startAt + close + Constants.LATE_PRESS_SECONDS - workspace:GetServerTimeNow()))
		local judgements = Timing.judge(plan.hits, entry.presses)
		entry.action = nil
		entry.plan = nil
		entry.presser = nil
		local result = BattleRules.apply(state, plan, judgements)
		broadcast(entry, {
			kind = MESSAGES.RESULT,
			id = entry.id,
			action = actionNo,
			judgements = judgements,
			outcome = result.outcome,
		})
		task.wait(math.max(0, startAt + plan.duration + Constants.SETTLE_SECONDS - workspace:GetServerTimeNow()))
		if not state.outcome then
			BattleRules.next(state)
		end
	end
	return state.outcome
end

-- The end of one battle: a victory paid to every participant still present (Coop.split, then Bag.victory into its
-- Materials), the battle's items left back to the leader whose stock it used, and to each participant its finish
-- with its own progress.
local function pay(entry: Battle, outcome: Types.Outcome)
	local state = entry.state
	local rewards = if outcome == OUTCOMES.VICTORY then BattleRules.rewards(state) else nil
	local records: { [number]: Types.PlayerRecord } = {}
	for id, player in entry.players do
		records[id] = { party = partyOf(player), gold = goldOf(player) }
	end
	local shares = Coop.split(rewards, entry.dealt, records)
	local stock = entry.stock
	if outcome ~= OUTCOMES.DEFEAT and state.items and stock and entry.players[stock.UserId] == stock then
		stock:SetAttribute(SharedConstants.ITEMS_ATTRIBUTE, HttpService:JSONEncode(state.items))
	end
	for id, player in entry.players do
		local share = shares[id]
		local materials = Bag.clean(decode(player:GetAttribute(SharedConstants.MATERIALS_ATTRIBUTE)))
		local found: { Types.ItemCount } = {}
		if rewards then
			materials, found = Bag.victory(materials, share.found)
			player:SetAttribute(SharedConstants.PARTY_ATTRIBUTE, HttpService:JSONEncode(share.party))
			player:SetAttribute(SharedConstants.GOLD_ATTRIBUTE, share.gold)
			player:SetAttribute(SharedConstants.MATERIALS_ATTRIBUTE, HttpService:JSONEncode(materials))
		end
		if player.Parent then
			local finish: Types.FinishMessage = {
				kind = MESSAGES.FINISH,
				id = entry.id,
				outcome = outcome,
				rewards = rewards,
				progress = { party = share.party, gold = share.gold, materials = materials, found = found },
			}
			remote:FireClient(player, finish)
		end
	end
end

-- After a victory or a flight each participant leaves the battle alone, on its own close (CLOSE_WAIT_SECONDS at
-- most).
local function closeEach(entry: Battle)
	local deadline = os.clock() + Constants.CLOSE_WAIT_SECONDS
	while next(entry.players) ~= nil and os.clock() < deadline do
		local ids = {}
		for id in entry.players do
			table.insert(ids, id)
		end
		for _, id in ids do
			if not entry.players[id].Parent or entry.inbox[id].close then
				free(entry, id)
			end
		end
		task.wait(0.03)
	end
end

-- After a defeat the leader decides for everyone: its close, CLOSE_WAIT_SECONDS at most. The leader may change
-- meanwhile.
local function leaderClose(entry: Battle): Fields?
	local deadline = os.clock() + Constants.CLOSE_WAIT_SECONDS
	while present(entry) and os.clock() < deadline do
		local box = entry.inbox[entry.leader]
		if box and box.close then
			return box.close
		end
		task.wait(0.03)
	end
	return nil
end

-- The participants (Coop.join): the leader, and the free players with a class near it in the stage's area.
local function gather(leader: Player, area: Instance): { number }
	local root = standing(leader)
	local at = if root then root.Position else Vector3.zero
	local candidates: { Types.Candidate } = {}
	for _, player in Players:GetPlayers() do
		local other = if player ~= leader then standing(player) else nil
		if other then
			local where = areaAt(other.Position)
			table.insert(candidates, {
				id = player.UserId,
				area = where and where.Name,
				x = other.Position.X,
				y = other.Position.Y,
				z = other.Position.Z,
				class = classOf(player),
				free = battles[player] == nil
					and player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) ~= true
					and player:GetAttribute(SharedConstants.TRAVELLING_ATTRIBUTE) ~= true,
			})
		end
	end
	local me: Types.Leader =
		{ id = leader.UserId, area = area.Name, x = at.X, y = at.Y, z = at.Z, class = classOf(leader) }
	return Coop.join(me, candidates)
end

local function begin(leader: Player, spawn: Model, encounter: string)
	local area, battle = stageOf(spawn)
	if not (area and battle and BattleData.encounters[encounter]) then
		warn("BattleServer: no stage or encounter for " .. spawn:GetFullName())
		return
	end
	local entry = {
		id = HttpService:GenerateGUID(false),
		leader = leader.UserId,
		participants = {},
		players = {},
		classOf = {},
		inbox = {},
		presses = {},
		stage = stageData(battle),
	} :: Battle
	-- Every participant is booked before the first yield, so none starts or joins another battle meanwhile.
	local byId: { [number]: Player } = {}
	for _, player in Players:GetPlayers() do
		byId[player.UserId] = player
	end
	for _, id in gather(leader, area) do
		local player = byId[id]
		table.insert(entry.participants, id)
		entry.players[id] = player
		entry.classOf[id] = classOf(player)
		entry.inbox[id] = {}
		battles[player] = entry
	end
	for _, player in entry.players do
		freeze(player, true)
	end
	local post = spawn:GetPivot().Position
	local restore = hideSpawn(spawn)
	local outcome: Types.Outcome?
	-- Whatever goes wrong in a battle, its players are freed and its enemy comes back below.
	local ok, problem = pcall(function()
		repeat
			-- The setup from the participants still present (a retry plays on without those who left). The owners it
			-- was dealt with stay for the pay: a member taken over from a player who left levels in the record that
			-- played it.
			entry.owners = Coop.owners(entry.classOf, entry.participants, entry.leader)
			entry.dealt = table.clone(entry.owners)
			local parties: { [number]: Types.PartyProgress } = {}
			local gears: { [number]: Types.GearRecord } = {}
			for _, id in entry.participants do
				parties[id] = partyOf(entry.players[id])
				gears[id] = gearOf(entry.players[id])
			end
			local stock: Player? = entry.players[entry.leader]
			entry.stock = stock
			entry.setup = {
				party = Coop.setupParty(entry.owners, parties, gears),
				enemies = table.clone(BattleData.encounters[encounter]),
				seed = math.floor(os.clock() * 1000) % 2147483647 + 1,
				-- Only this server writes the Items attribute (pay), so what it holds is a stock.
				items = if stock
					then decode(stock:GetAttribute(SharedConstants.ITEMS_ATTRIBUTE)) :: Types.Stock?
					else nil,
				leader = entry.leader,
				start = BattleConstants.NORMAL_START,
			}
			entry.state = BattleRules.new(entry.setup)
			outcome = run(entry)
			local retry = false
			if outcome then
				pay(entry, outcome)
				if outcome == OUTCOMES.DEFEAT then
					local close = leaderClose(entry)
					retry = close ~= nil and close.choice == CLOSE_CHOICES.RETRY and present(entry)
				else
					closeEach(entry)
				end
			end
			for _, box in entry.inbox do
				table.clear(box)
			end
		until not retry
	end)
	if not ok then
		warn("BattleServer: battle " .. entry.id .. " stopped: " .. tostring(problem))
		outcome = nil
	end
	local ids = {}
	for id in entry.players do
		table.insert(ids, id)
	end
	for _, id in ids do
		free(entry, id)
	end
	if outcome == OUTCOMES.VICTORY then
		respawn(post, restore)
	else
		-- Everyone booked into the fight (classOf): each one's close has already freed it from entry.players.
		local fought: { [number]: boolean } = {}
		for id in entry.classOf do
			fought[id] = true
		end
		spared[spawn] = fought
		for id in fought do
			local player = Players:GetPlayerByUserId(id)
			if player and not battles[player] then
				setBack(player, post, area)
			end
		end
		restore()
	end
end

local function listen()
	remote.OnServerEvent:Connect(function(player: Player, message: unknown)
		local entry = battles[player]
		if not (entry and typeof(message) == "table" and message.id == entry.id) then
			return
		end
		local fields = message :: Fields
		local id = player.UserId
		local box = entry.inbox[id]
		if not box then
			return
		end
		if fields.kind == MESSAGES.PRESS then
			-- A press counts only from the action's presser, and its own time only if it is no later than its arrival
			-- and no earlier than the arrival less the latency allowance, so a client cannot claim a time after seeing
			-- the blow.
			local arrived = workspace:GetServerTimeNow()
			local claimed = fields.at
			if
				id == entry.presser
				and fields.action == entry.action
				and typeof(claimed) == "number"
				and claimed <= arrived + CLOCK_SLACK
				and claimed >= arrived - Constants.LATE_PRESS_SECONDS - CLOCK_SLACK
				and entry.startAt
				and #entry.presses < MAX_PRESSES
			then
				local kind = if fields.press == PRESSES.PARRY
					then PRESSES.PARRY
					elseif fields.press == PRESSES.DODGE then PRESSES.DODGE
					else PRESSES.ATTACK
				table.insert(entry.presses, { at = claimed - entry.startAt, kind = kind })
			end
		elseif fields.kind == MESSAGES.COMMAND then
			-- Only the owner of the member that the open prompt asks for may answer it.
			local intent = cleanIntent(fields.intent)
			if intent and entry.prompt and entry.prompt.owner == id then
				box.command = { intent = intent }
			end
		elseif fields.kind == MESSAGES.READY then
			box.ready = fields
		elseif fields.kind == MESSAGES.CLOSE then
			box.close = fields
		end
	end)
end

-- Every field enemy with an Encounter attribute; a free player with a class who comes close on its level starts
-- its battle.
local function watch()
	while true do
		for _, player in Players:GetPlayers() do
			local root, feet = standing(player)
			if
				root
				and feet
				and not battles[player]
				and not player:GetAttribute(SharedConstants.TRAVELLING_ATTRIBUTE)
				and Classes.known(player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE))
			then
				for _, model in CollectionService:GetTagged(SharedConstants.SPRITE_CHARACTER_TAG) do
					local encounter = model:GetAttribute(SharedConstants.ENCOUNTER_ATTRIBUTE)
					if typeof(encounter) == "string" and model:IsA("Model") and model:IsDescendantOf(workspace) then
						local pivot = model:GetPivot().Position
						local offset = pivot - root.Position
						local fought = spared[model]
						if fought and fought[player.UserId] then
							if Vector2.new(offset.X, offset.Z).Magnitude > Constants.SPARE_STUDS then
								fought[player.UserId] = nil
								if next(fought) == nil then
									spared[model] = nil
								end
							end
							continue
						end
						if
							Vector2.new(offset.X, offset.Z).Magnitude < Constants.TOUCH_STUDS
							and math.abs(pivot.Y - feet) < Constants.TOUCH_RISE_STUDS
						then
							task.spawn(begin, player, model, encounter)
							break
						end
					end
				end
			end
		end
		task.wait(0.1)
	end
end

function BattleServer.start()
	local net = Instance.new("Folder")
	net.Name = SharedConstants.BATTLE_NET_FOLDER_NAME
	remote = Instance.new("RemoteEvent")
	remote.Name = SharedConstants.BATTLE_REMOTE_NAME
	remote.Parent = net
	net.Parent = ReplicatedStorage
	listen()
	Players.PlayerRemoving:Connect(function(player)
		for model, fought in spared do
			fought[player.UserId] = nil
			if next(fought) == nil then
				spared[model] = nil
			end
		end
		local entry = battles[player]
		battles[player] = nil
		if entry then
			leave(entry, player.UserId)
		end
	end)
	task.spawn(watch)
end

return BattleServer
