-- The battle on this client. The server (src/server/BattleServer) is the authority; this client keeps a
-- mirror of the battle state by making the same pure BattleRules calls in the same order (the rules are
-- deterministic from the setup's seed), so the menu, the turn order and every number come from the rules
-- themselves. During an action it plays the skill's cues at their times (clips, effects, camera, sound), takes
-- the player's timed presses, and shows each hit's outcome as soon as the presses so far decide it, by applying
-- them, as far as that hit, to a copy of the mirror; the server's judgements then settle the mirror.
--
-- A battle may be shared: each member has an owner, the player who chooses its commands, and
-- each action a presser, the player whose presses count. The menu opens only for the prompt's owner and the presses
-- only for the action's presser; the others watch, and see each hit's outcome when the server's judgements come.
--
-- Every participant sees who acts by the stage and a slight push of the camera, subtly: on a member's turn the gold
-- ring lies at its feet, it steps out of the line, the others dim a little, and the camera pushes toward it by a tenth
-- of a close-up's growth, without turning (BattleCamera.turn), before its command menu opens. Once the command is
-- chosen the push eases back to the wide view, the dim lifts, and the whole action plays there: no cut to the target,
-- no tracking, no punch-in. A foe's action opens the same way on the foe (the ring, the push, the dim), while the
-- member it strikes, the one who presses, steps out of the line to take it; the view eases back to wide before the
-- blow, so the timing bar's beats play in full view. The member of the moment never darkens with the stage
-- (BattleActors.lift).
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local Battle = Shared.Battle
local BattleConstants = require(Battle.Constants)
local BattleData = require(Battle.BattleData)
local BattleRules = require(Battle.BattleRules)
local BattleTypes = require(Battle.Types)
local Timing = require(Battle.Timing)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local View = require(Shared.ViewConfig) :: SharedTypes.ViewConfig

local FxArt = require(Shared.FxArt) :: SharedTypes.FxArt
local FxLibrary = require(script.Parent.Parent.FxLibrary)
local TextureSets = require(script.Parent.Parent.TextureSets)
local TextureResidency = require(script.Parent.Parent.TextureResidency)
local TextureResidencyConstants = require(script.Parent.Parent.TextureResidency.Constants)
local BattleActors = require(script.Parent.BattleActors)
local BattleActorsConstants = require(script.Parent.BattleActors.Constants)
local BattleCamera = require(script.Parent.BattleCamera)
local BattleFeedback = require(script.Parent.BattleFeedback)
local BattleInput = require(script.Parent.BattleInput)
local BattleScreen = require(script.Parent.BattleScreen)
local BattleSounds = require(script.Parent.BattleSounds)
local BattleUI = require(script.Parent.BattleUI)
local ClientConstants = require(script.Parent.Constants)
local Judgements = require(script.Parent.Judgements)
local UiKit = require(script.Parent.UiKit)
local TimingBar = require(script.Parent.TimingBar)
local Constants = require(script.Constants)

-- Shows what the presses so far decide (play's `reveal`).
type Reveal = () -> ()

-- One step of an action's timeline: what runs `at` seconds into the action. Steps of one time run in `order`.
type Step = { at: number, run: () -> (), order: number? }

-- [member key] = its owner's name, as the party panel shows it.
type OwnerNames = { [string]: string }

-- A table of plain data, as the deep copy walks it.
type Plain = { [unknown]: unknown }

-- The battle this client is in: what the server's start message gave, the mirror of the state, and what the client
-- keeps of the action that plays and of the battle's end.
type Battle = {
	id: string,
	setup: BattleTypes.Setup,
	stage: BattleTypes.Stage<Vector3>,
	state: BattleTypes.State,
	presses: { BattleTypes.Press },
	owners: BattleTypes.Owners,
	leader: number,
	before: BattleTypes.PartyProgress?,
	plan: BattleTypes.Plan?,
	action: number?,
	startAt: number?,
	presser: number?,
	presserKey: string?,
	predicts: boolean?,
	pressMode: BattleInput.Mode?,
	reveal: Reveal?,
	promptTicket: {}?,
	finishing: boolean?,
	finished: BattleTypes.FinishMessage?,
	left: boolean?,
}

local CLIPS = BattleConstants.CLIPS
local CLOSE_CHOICES = BattleConstants.CLOSE_CHOICES
local CUE_PLACES = BattleConstants.CUE_PLACES
local DAMAGE_TYPES = BattleConstants.DAMAGE_TYPES
local EVENTS = BattleConstants.EVENTS
local INPUT_MODES = BattleConstants.INPUT_MODES
local JUDGEMENTS = BattleConstants.JUDGEMENTS
local MENU_ACTIONS = ClientConstants.MENU_ACTIONS
local MESSAGES = BattleConstants.MESSAGES
local OUTCOMES = BattleConstants.OUTCOMES
local PRESSES = BattleConstants.PRESSES
local SCOPES = TextureResidencyConstants.SCOPES
local SIDES = BattleConstants.SIDES
local SKILL_KINDS = BattleConstants.SKILL_KINDS
local SOUNDS = ClientConstants.SOUNDS

-- An event due sooner than this shows at once.
local SOON_SECONDS = 0.05

local BattleClient = {}

local remote: RemoteEvent
local current: Battle? = nil

local function now(): number
	return workspace:GetServerTimeNow()
end

local function me(): number
	return Players.LocalPlayer.UserId
end

-- The name of the player who owns a member or presses for an action, as the screen shows it.
local function nameOf(userId: number?): string
	local player = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
	if player then
		return player.DisplayName
	end
	return Constants.UNKNOWN_PLAYER_NAME
end

-- Each member's owner's name for the party panel, when the battle has more than one owner; none in a battle of one.
local function ownerNames(battle: Battle): OwnerNames
	local names: OwnerNames = {}
	local seen: { [number]: boolean } = {}
	local count = 0
	for key, owner in battle.owners do
		if not seen[owner] then
			seen[owner] = true
			count += 1
		end
		names[key] = nameOf(owner)
	end
	return if count > 1 then names else {}
end

-- Waits until a server time; the client's clock follows the server's (GetServerTimeNow).
local function waitUntil(at: number)
	local left = at - now()
	if left > 0 then
		task.wait(left)
	end
end

-- A deep copy of plain data; a table that is reached twice is copied once (`seen`: [a table] = its copy).
local function copy(value: unknown, seen: Plain?): unknown
	if type(value) ~= "table" then
		return value
	end
	local memo: Plain = seen or {}
	if memo[value] then
		return memo[value]
	end
	local out: Plain = {}
	memo[value] = out
	for k, v in value :: Plain do
		out[copy(k, memo)] = copy(v, memo)
	end
	return out
end

-- A player's Party attribute, which the server writes as JSON; nil when it is not set or is not JSON.
local function decodeParty(value: unknown): BattleTypes.PartyProgress?
	if type(value) ~= "string" then
		return nil
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, value)
	return if ok then decoded else nil
end

local function send(message: BattleTypes.ClientMessage)
	message.id = current and current.id
	remote:FireServer(message)
end

-- An effect that flies from the actor to the target over `travel` seconds (a fireball, a knife): from the actor's
-- middle, or from `point` of its sprite (the head of a staff) where its poses name one.
local function fly(book: string, from: string, to: string, travel: number, mirror: boolean, point: string?)
	local a = (if point then BattleActors.point(from, point) else nil) or BattleActors.anchor(from)
	local b = BattleActors.anchor(to)
	if not (a and b) then
		return
	end
	local carrier = Instance.new("Part")
	carrier.Anchored = true
	carrier.CanCollide = false
	carrier.CanQuery = false
	carrier.Transparency = 1
	carrier.Size = Vector3.one * 0.2
	carrier.Position = a.Position
	carrier.Parent = workspace:FindFirstChild(BattleActorsConstants.FOLDER_NAME) or workspace
	local handle = FxLibrary.loop(book, carrier, { mirror = mirror, front = true })
	local started = os.clock()
	task.spawn(function()
		while os.clock() - started < travel do
			local t = (os.clock() - started) / travel
			local rise = math.sin(t * math.pi) * Constants.FLIGHT_ARC_STUDS
			carrier.Position = a.Position:Lerp(b.Position, t) + Vector3.new(0, rise, 0)
			task.wait()
		end
		handle:Stop()
		carrier:Destroy()
	end)
end

-- One effect cue, on the actor or on every target (a volley flies to each foe, a prayer lights each ally). A cue
-- with `hold` loops its book for that many seconds (a summon circle while the mage charges); a floor book (FxArt
-- `floor`) lies on the ground under the unit, a `feet` cue plays at its feet, a `point` cue on that point of its
-- sprite (BattleActors.point: a charge on the head of a staff), and a `behind` cue draws behind the unit, so it
-- stands in front of the glow (the mage before its sigil).
-- A book on a point of a sprite keeps that sprite's pixels (`alongSight`).
local function cueOptions(cue: BattleTypes.FxCue, mirror: boolean): FxLibrary.Options
	if cue.behind then
		return { mirror = mirror, back = Constants.BEHIND_STUDS }
	end
	return { mirror = mirror, front = true, alongSight = cue.point ~= nil }
end

local function playFx(cue: BattleTypes.FxCue, plan: BattleTypes.Plan, mirror: boolean)
	if cue.on == CUE_PLACES.BETWEEN then
		for _, target in plan.targets do
			fly(cue.book, plan.actor, target, cue.travel or Constants.FLIGHT_SECONDS, mirror, cue.point)
		end
		return
	end
	local keys = if cue.on == CUE_PLACES.ACTOR or #plan.targets == 0 then { plan.actor } else plan.targets
	local floor = FxArt.books[cue.book] and FxArt.books[cue.book].floor
	local options = cueOptions(cue, mirror)
	for _, key in keys do
		local at: (Vector3 | Part)? = if floor or cue.feet
			then BattleActors.feet(key)
			elseif cue.point then BattleActors.point(key, cue.point) or BattleActors.anchor(key)
			else BattleActors.anchor(key)
		if at and cue.hold then
			local handle = FxLibrary.loop(cue.book, at, options)
			task.delay(cue.hold, function()
				handle:Stop()
			end)
		elseif at then
			FxLibrary.play(cue.book, at, options)
		end
	end
end

-- The step out of the line that a member takes on its turn, or as a foe strikes it (ViewConfig.battle.stepOut).
local function stepOut(): Vector3
	local step = View.battle.stepOut
	return Vector3.new(step[1], step[2], step[3])
end

-- The units of an action's moment: the actor and every unit it strikes, heals or lifts, once each; with `side`, only
-- those on that side.
local function moment(state: BattleTypes.State, plan: BattleTypes.Plan, side: BattleTypes.Side?): { string }
	local keys: { string } = {}
	for _, key in { plan.actor, table.unpack(plan.targets) } do
		local unit = state.units[key]
		if unit and (side == nil or unit.side == side) and not table.find(keys, key) then
			table.insert(keys, key)
		end
	end
	return keys
end

-- The command is chosen: the push eases back to the wide view and the dim lifts, at once on the chooser's own screen
-- (the action's message follows a moment later); the ring and the member's step out of the line stay through its
-- action.
local function chosen()
	BattleActors.focus(nil)
	BattleCamera.wide()
end

-- The close of a hit's widest window (the dodge window, or the Good beat's), in seconds from the action's start: its
-- range of presses ends there (Timing.judge).
local function closeOf(hit: BattleTypes.Hit): number
	return hit.at + (if hit.windows then hit.windows.dodge else hit.beats.good)
end

-- Whether hit k's judgement is final, `into` seconds into the action: its range has closed, or a press that counts has
-- come inside it. As in Timing.judge, a hit time owns the presses from the close of the time before it to its own
-- close, and the first press of a kind that counts (a parry or dodge against a foe's blow, a strike for the party's)
-- decides it, so no later press can change it.
local function final(hits: { BattleTypes.Hit }, presses: { BattleTypes.Press }, k: number, into: number): boolean
	local hit = hits[k]
	local close = closeOf(hit)
	if into >= close then
		return true
	end
	local open = 0
	for _, other in hits do
		if other.at < hit.at then
			open = math.max(open, closeOf(other))
		end
	end
	for _, press in presses do
		local counts = if hit.windows
			then press.kind == PRESSES.PARRY or press.kind == PRESSES.DODGE
			else press.kind == nil or press.kind == PRESSES.ATTACK
		if counts and press.at >= open and press.at <= close then
			return true
		end
	end
	return false
end

-- An action's plan and judgements as far as hit k: the hits after it have not landed yet. A party action's later hits
-- are left out. A foe's are judged dodged rather than cut: its "miss" is a blow that lands (otherwise the party's HP
-- falls under a PARRY and comes back), and a plan cut short would let the parries so far earn the counter that only
-- every hit parried earns.
local function soFar(
	plan: BattleTypes.Plan,
	judgements: BattleTypes.Judgements,
	k: number,
	enemy: boolean
): (BattleTypes.Plan, BattleTypes.Judgements)
	if k >= #plan.hits then
		return plan, judgements
	end
	if enemy then
		local held = table.clone(judgements)
		for i = k + 1, #plan.hits do
			held[i] = JUDGEMENTS.DODGE
		end
		return plan, held
	end
	local cut = table.clone(plan)
	cut.hits = table.move(plan.hits, 1, k, 1, {})
	return cut, judgements
end

-- Shows one event of an action, `later` seconds from now, with the impact books that BattleFeedback.claim
-- took from the timeline. Counter feedback owns its contact pose after any wait for the parry ring.
local function show(event: BattleTypes.Event, scratch: BattleTypes.State, later: number)
	if later > SOON_SECONDS then
		task.delay(later, function()
			BattleFeedback.react(event, scratch, true)
		end)
	else
		BattleFeedback.react(event, scratch, true)
	end
end

-- Plays one action from its start time to its end: cues, presses and each hit's outcome. The presser's client
-- shows each hit's outcome at its time from its own presses; another participant's waits for the server's
-- judgements (settle).
local function play(battle: Battle, message: BattleTypes.ActionMessage)
	local state = battle.state
	local actor = message.actor
	local unit = state.units[actor]
	local intent = message.intent
	if unit.side == SIDES.ENEMY then
		local mine = BattleRules.choose(state, actor)
		if mine and mine.skill ~= intent.skill then
			warn("BattleClient: mirror chose " .. tostring(mine.skill) .. ", server " .. tostring(intent.skill))
		end
	end
	local plan = BattleRules.plan(state, actor, intent)
	if not plan then
		warn("BattleClient: mirror refused the server's plan")
		return
	end
	battle.plan = plan
	battle.action = message.action
	battle.presses = {}
	battle.startAt = message.startAt
	-- A command menu still waiting for its turn's push never opens now.
	battle.promptTicket = nil
	-- Whose presses count: the actor's owner for a party action, the struck member's for a foe's (Coop.presser). A
	-- setup without a leader is a battle of one player, whose presses always count.
	local presser = if type(message.presser) == "number"
		then message.presser
		elseif battle.setup.leader == nil then me()
		else nil
	battle.presser = presser
	battle.presserKey = if unit.side == SIDES.PARTY then actor else plan.targets[1]
	local mine = presser == me()
	battle.predicts = mine
	BattleUI.closeMenu()
	BattleActors.spotlight(actor)
	-- The turn opens: the turn column and the party panel's acting row move on together, from the mirror's order.
	BattleUI.turn(state, BattleRules.timeline(state, Constants.TIMELINE_TURNS))
	local skill = BattleData.skills[plan.skill]
	local cues = skill and skill.cues or {}
	local enemy = unit.side == SIDES.ENEMY
	-- The member a foe strikes steps out of the line to take it, as the member whose turn it is does: the one who
	-- presses.
	local struck = if enemy
			and #plan.targets == 1
			and state.units[plan.targets[1]].side == SIDES.PARTY
		then plan.targets[1]
		else nil
	if struck then
		BattleActors.forward(struck, stepOut(), Constants.STEP_SECONDS)
	end
	-- A party member's action plays in the wide view with no dim (its turn's push eased back as its command was
	-- chosen); a foe's opens as a turn does, the slight push toward the foe and a light dim on all but the foe and the
	-- member it strikes, and eases back to the wide view before its first blow (below).
	if enemy then
		BattleActors.focus(moment(state, plan))
		BattleCamera.turn(actor)
	else
		chosen()
	end
	-- Kept out of the stage dim under a spell (BattleScreen.dim): the party's actor and the allies its heal or ward
	-- reaches, or the member a foe strikes.
	BattleActors.lift(if enemy then (if struck then { struck } else nil) else moment(state, plan, unit.side))
	-- The move's name on the plate at the top centre, for both sides (a plain attack has none).
	if skill and skill.kind ~= SKILL_KINDS.ATTACK then
		BattleUI.banner(skill.name, Constants.BANNER_SECONDS, unit.name)
	end
	-- The timing bar: one line for each hit time, its zones from the hit's own windows (Defend widens the
	-- parry window), toward the side that takes the blow.
	local timed: { TimingBar.Hit } = {}
	local seen: { [number]: boolean } = {}
	for _, hit in plan.hits do
		if not seen[hit.at] then
			seen[hit.at] = true
			table.insert(timed, {
				at = message.startAt + hit.at,
				inner = if hit.windows then hit.windows.parry else hit.beats.perfect,
				outer = if hit.windows then hit.windows.dodge else hit.beats.good,
				bait = if cues.bait and #timed == 0 then message.startAt + cues.bait else nil,
			})
		end
	end
	table.sort(timed, function(a: TimingBar.Hit, b: TimingBar.Hit)
		return a.at < b.at
	end)
	BattleFeedback.begin(#timed, plan, message.startAt)
	if #timed > 0 then
		local pressMode = if enemy then INPUT_MODES.DEFEND else INPUT_MODES.BEAT
		TimingBar.show(pressMode, if enemy then 1 else -1, timed, now, message.startAt)
		battle.pressMode = pressMode
		BattleInput.mode = if mine then pressMode else INPUT_MODES.NONE
		if not mine then
			BattleUI.hint(string.format(Constants.PRESSES_HINT_FORMAT, nameOf(presser)))
		else
			BattleUI.hint(BattleInput.hint(pressMode))
		end
	else
		battle.pressMode = nil
		BattleInput.mode = INPUT_MODES.NONE
		BattleUI.hint("")
	end
	local startAt = message.startAt
	local timeline: { Step } = {}
	-- A plan's hits run target by target within each of the skill's hits, so plan hit k is skill hit
	-- floor((k - 1) / perHit) + 1.
	local perHit = math.max(1, #plan.targets)
	local nextHit = 1
	-- The swings that wait for their hit: [the skill's hit] = its clip, from the clip's time until that hit's outcome
	-- shows; `owned` keeps which hits took their swing off the timeline. A clip cue with `hit` is a swing that its hit
	-- owns, as a hit owns its impact books (below), on the presser's screen: the actor holds the clip's wind-up
	-- (BattleActors.windUp), and `reveal` plays the clip from its contact frame as the hit shows, so the weapon, the
	-- impact book, the number and the hitstop start on one frame. A watcher's screen has the outcome only after the
	-- action's last zone closes (settle), so there the clip keeps its time.
	local swings: { [number]: string } = {}
	local owned: { [number]: boolean } = {}
	for _, change in cues.clips or { { at = 0, clip = cues.clip or CLIPS.IDLE } } do
		table.insert(timeline, {
			at = change.at,
			run = function()
				-- The swing waits when the plan has its hit and that hit has not shown yet.
				local index = change.hit
				local waits = false
				if index and mine and not enemy then
					waits = index * perHit <= #plan.hits and nextHit <= (index - 1) * perHit + 1
				end
				if index and waits and BattleActors.windUp(actor, change.clip) then
					swings[index] = change.clip
					owned[index] = true
				else
					BattleActors.pose(actor, change.clip)
				end
				if change.clip == CLIPS.STEP and plan.targets[1] and plan.targets[1] ~= actor then
					BattleActors.dash(
						actor,
						plan.targets[1],
						Constants.HERO_DASH_GAP_STUDS,
						Constants.HERO_DASH_SECONDS,
						Constants.HERO_GHOST_COLOUR
					)
				end
			end,
		})
	end
	-- A skill's impact books land with their hit's outcome, not at their cue's own time (otherwise a parried blow's
	-- slash draws through the parrier, and an unpressed hit's number and hitstop come 0.14 to 0.18 s after its book's
	-- frame 0, so the hitstop holds the book's tail): each cue that BattleFeedback.claim takes (on the target, for one
	-- hit, close before it) plays from BattleFeedback.react as that hit's damage, heal or revive shows, and not on a
	-- parry or a dodge; the charges, flights, sigils and falling books stay on the timeline. After
	-- BattleFeedback.begin, which clears the last action's claims.
	for _, cue in plan.fx or {} do
		if not BattleFeedback.claim(cue, plan) then
			table.insert(timeline, {
				at = cue.at,
				run = function()
					playFx(cue, plan, enemy)
				end,
			})
		end
	end
	-- A foe's push eases back to the wide view, and the dim lifts, foeLead seconds before its first blow and foeHold
	-- seconds into the action at the latest, so its strike and the timing bar's beats play in full view (the wide
	-- view's ease, easeWide, is shorter than foeLead).
	if enemy then
		local first = math.huge
		for _, hit in plan.hits do
			first = math.min(first, hit.at)
		end
		table.insert(timeline, {
			at = math.clamp(first - View.battle.foeLead, 0, View.battle.foeHold),
			run = chosen,
		})
	end
	table.insert(timeline, {
		at = 0,
		run = function()
			if cues.sound then
				BattleSounds.play(cues.sound)
			end
			-- A foe's melee blow comes from up close: it dashes in, leaving afterimages and speed lines.
			if enemy and skill and skill.type == DAMAGE_TYPES.MELEE and plan.targets[1] then
				BattleActors.dash(
					actor,
					plan.targets[1],
					Constants.FOE_DASH_GAP_STUDS,
					Constants.FOE_DASH_SECONDS,
					Constants.FOE_GHOST_COLOUR
				)
			end
		end,
	})
	-- Each hit's outcome from the presses so far, applied to a copy of the mirror as far as that hit (soFar), on the
	-- presser's client only: in hit order, each once it is final. `reveal` looks at each hit's earliest time, at its
	-- window's close and at each press (onPress). A hit that owns its swing has no earliest time: it shows at once on
	-- a press inside its zone, which starts the swing, and else as its zone closes.
	local earliest = if enemy then Constants.SHOW_FOE_SECONDS else Constants.SHOW_HERO_SECONDS
	local function reveal()
		if battle ~= current then
			return
		end
		local into = now() - startAt
		while nextHit <= #plan.hits do
			local k = nextHit
			local hit = plan.hits[k]
			if not final(plan.hits, battle.presses, k, into) then
				return
			end
			local judged = Timing.judge(plan.hits, battle.presses)
			local index = math.floor((k - 1) / perHit) + 1
			local swung = owned[index] == true
			local due = if swung
				then judged[k] ~= JUDGEMENTS.MISS or into >= closeOf(hit)
				else into >= hit.at + earliest
			if not due then
				return
			end
			nextHit = k + 1
			local clip = swings[index]
			if clip then
				swings[index] = nil
				BattleActors.pose(actor, clip, true)
			end
			local through, judgements = soFar(plan, judged, k, enemy)
			local scratch = copy(state) :: BattleTypes.State
			local ok, result = pcall(BattleRules.apply, scratch, through, judgements)
			if ok then
				local last = k == #plan.hits
				for _, event in result.events do
					if (event.hit == k) or (last and event.hit == nil and event.kind ~= EVENTS.BUFF) then
						-- The counter lands after the last parried hit; a hit that owns its swing lands now.
						show(event, scratch, if event.at and not swung then event.at - into else 0)
					end
				end
				BattleUI.refresh(scratch)
			end
		end
	end
	battle.reveal = if mine then reveal else nil
	for _, hit in if mine then plan.hits else {} do
		table.insert(timeline, { at = hit.at + earliest, run = reveal })
		table.insert(timeline, { at = closeOf(hit), run = reveal })
	end
	if #plan.hits == 0 then
		table.insert(timeline, {
			at = math.min(Constants.SHOW_PLAIN_SECONDS, plan.duration),
			run = function()
				local scratch = copy(state) :: BattleTypes.State
				local ok, result = pcall(BattleRules.apply, scratch, plan, {})
				if ok then
					for _, event in result.events do
						BattleFeedback.react(event, scratch, true)
					end
					BattleUI.refresh(scratch)
				end
			end,
		})
	end
	-- Steps of one time run in the order they were added (table.sort alone does not keep it): a clip change before
	-- the effects of its moment, so that a book on a named point finds the pose that has the point.
	for order, item in timeline do
		item.order = order
	end
	table.sort(timeline, function(a: Step, b: Step)
		if a.at ~= b.at then
			return a.at < b.at
		end
		return (a.order or 0) < (b.order or 0)
	end)
	for _, item in timeline do
		waitUntil(startAt + item.at)
		if battle ~= current then
			return
		end
		item.run()
	end
	waitUntil(startAt + plan.duration)
	battle.pressMode = nil
	-- A flight's finish can come while its action still plays; the results board's keys stay on.
	if not battle.finishing then
		BattleInput.mode = INPUT_MODES.NONE
		BattleUI.hint("")
	end
	TimingBar.hide()
	BattleActors.home(actor, Constants.STEP_SECONDS)
	if struck then
		BattleActors.home(struck, Constants.STEP_SECONDS)
	end
	BattleActors.pose(actor, CLIPS.IDLE)
	BattleActors.focus(nil)
	BattleActors.lift(nil)
	BattleCamera.wide()
end

-- The member that a foe's blow at `at` (seconds into its action) aims at: the target of the nearest hit.
local function defender(plan: BattleTypes.Plan, at: number): string?
	local key: string? = nil
	local gap = math.huge
	for _, hit in plan.hits do
		if math.abs(hit.at - at) < gap then
			key = hit.target
			gap = math.abs(hit.at - at)
		end
	end
	return key
end

local function onPress(kind: BattleTypes.PressKind)
	local battle = current
	if not (battle and battle.plan and battle.startAt and battle.presser == me()) then
		return
	end
	local at = now()
	table.insert(battle.presses, { at = at - battle.startAt, kind = kind })
	send({ kind = MESSAGES.PRESS, action = battle.action, press = kind, at = at } :: BattleTypes.PressMessage)
	TimingBar.press(at, kind)
	local guard = if kind == PRESSES.PARRY or kind == PRESSES.DODGE
		then defender(battle.plan, at - battle.startAt)
		else nil
	if guard then
		BattleActors.pose(guard, kind)
		if kind == PRESSES.DODGE then
			-- Back from where it stands (stepped out of the line to take the blow), and back there.
			BattleActors.sway(
				guard,
				Constants.DODGE_SWAY,
				Constants.DODGE_OUT_SECONDS,
				Constants.GUARD_POSE_SECONDS,
				Constants.DODGE_BACK_SECONDS
			)
		end
		task.delay(Constants.GUARD_POSE_SECONDS, function()
			BattleActors.pose(guard, CLIPS.IDLE)
		end)
	end
	-- A press after the hit's earliest time decides it at once: a late dodge shows EVADE now.
	if battle.reveal then
		battle.reveal()
	end
end

local function onMenu(action: string)
	if not current then
		return
	end
	if current.finishing then
		if action == MENU_ACTIONS.CONFIRM then
			BattleUI.confirmResults()
		end
		return
	end
	BattleUI.input(action)
end

local function open(message: BattleTypes.StartMessage<Vector3>)
	local battle: Battle = {
		id = message.id,
		setup = message.setup,
		stage = message.stage,
		state = BattleRules.new(message.setup),
		presses = {},
		-- Who owns each member and who leads (a setup without owners is a battle of one player), and this player's
		-- Party before the battle, for the results.
		owners = {},
		leader = if type(message.setup.leader) == "number" then message.setup.leader else me(),
		before = decodeParty(Players.LocalPlayer:GetAttribute(SharedConstants.PARTY_ATTRIBUTE)),
	}
	for _, member in message.setup.party do
		battle.owners[member.key] = if type(member.owner) == "number" then member.owner else me()
	end
	current = battle
	BattleInput.start(onMenu, onPress)
	-- Everything this battle may show (TextureSets.battle) is held from here, so it loads while the intro plays.
	TextureResidency.hold(SCOPES.BATTLE, TextureSets.battle(battle.state))
	BattleScreen.intro()
	BattleScreen.fadeThrough(function()
		BattleActors.build(battle.state.units, battle.state.order, battle.stage)
		-- The party's slots stand clear of the party panel (BattleCamera's clear line).
		local homes: { Vector3 } = {}
		for _, member in BattleData.party do
			local feet = BattleActors.feet(member.key)
			if feet then
				table.insert(homes, feet)
			end
		end
		BattleCamera.begin(
			battle.stage.focus or BattleActors.feet(BattleData.party[1].key) or Vector3.zero,
			{ homes = homes, line = BattleUI.clearLine }
		)
		BattleUI.open(battle.state)
		BattleUI.owners(ownerNames(battle))
		BattleUI.refresh(battle.state, BattleRules.timeline(battle.state, Constants.TIMELINE_TURNS))
		-- The black lifts once every held texture is ready.
		TextureResidency.await()
	end)
	BattleSounds.music(true)
	send({ kind = MESSAGES.READY } :: BattleTypes.ReadyMessage)
end

-- The server asks the member whose turn it is; the mirror names it (BattleRules.turn). Its owner chooses; the others
-- see who is choosing.
local function prompt(battle: Battle, message: BattleTypes.PromptMessage)
	local state = battle.state
	local actor = BattleRules.turn(state)
	if not actor then
		return
	end
	local owner = if type(message.owner) == "number" then message.owner else me()
	-- The turn opens: the turn column and the party panel's acting row move on together, from the mirror's order.
	BattleUI.turn(state, BattleRules.timeline(state, Constants.TIMELINE_TURNS))
	-- The ring at the member's feet, its step out of the line, a light dim on the others and the camera's slight push
	-- toward it, for every participant.
	BattleActors.spotlight(actor)
	BattleActors.forward(actor, stepOut(), Constants.STEP_SECONDS)
	BattleActors.focus({ actor })
	BattleActors.lift({ actor })
	if owner ~= me() then
		BattleCamera.turn(actor)
		BattleUI.closeMenu()
		BattleInput.mode = INPUT_MODES.NONE
		BattleUI.hint(string.format(Constants.CHOOSING_HINT_FORMAT, nameOf(owner)))
		return
	end
	-- The player who chooses keeps the wide view, where every unit can be tapped or clicked (the turn's push took
	-- the foes off the screen's left on a narrow one): the commands open once a unit is picked (CommandMenu). Units
	-- can be picked once the camera is there (ViewConfig.battle.menuSettle at most); a later message (another prompt,
	-- an action) leaves this prompt unopened.
	BattleCamera.wide()
	local ticket = {}
	battle.promptTicket = ticket
	BattleInput.mode = INPUT_MODES.NONE
	BattleCamera.waitSettled(View.battle.menuSettle)
	if battle ~= current or battle.promptTicket ~= ticket then
		return
	end
	battle.promptTicket = nil
	BattleInput.mode = INPUT_MODES.MENU
	BattleUI.menu(BattleRules.options(state, actor), function(intent: BattleTypes.Intent)
		BattleInput.mode = INPUT_MODES.NONE
		BattleUI.hint("")
		chosen()
		send({ kind = MESSAGES.COMMAND, intent = intent } :: BattleTypes.CommandMessage)
	end, actor)
end

local function settle(battle: Battle, message: BattleTypes.ResultMessage)
	local state = battle.state
	local plan = battle.plan
	if not plan or message.action ~= battle.action then
		return
	end
	local ok, result = pcall(BattleRules.apply, state, plan, message.judgements)
	if not ok then
		warn("BattleClient: the mirror could not apply the server's judgements: " .. tostring(result))
		return
	end
	battle.plan = nil
	-- Another player pressed for this action: its hits show now, from the server's judgements.
	if not battle.predicts and #plan.hits > 0 then
		local scratch = copy(state) :: BattleTypes.State
		local into = now() - battle.startAt
		for _, event in result.events do
			show(event, scratch, if event.at then event.at - into else 0)
		end
		BattleUI.refresh(scratch)
	end
	if not state.outcome then
		BattleRules.next(state)
	end
	task.delay(math.max(0, battle.startAt + plan.duration - now()), function()
		if battle == current then
			BattleUI.refresh(
				state,
				if state.outcome then nil else BattleRules.timeline(state, Constants.TIMELINE_TURNS)
			)
		end
	end)
end

-- Back to the field: the battle's screen goes under a fade, and the keys go back to the character.
local function leave(battle: Battle)
	if battle.left then
		return
	end
	battle.left = true
	BattleScreen.fadeThrough(function()
		BattleUI.close()
		Judgements.clear()
		TimingBar.clear()
		BattleActors.clear()
		BattleCamera.finish()
		TextureResidency.release(SCOPES.BATTLE)
	end)
	BattleInput.stop()
	if current == battle then
		current = nil
	end
end

-- The results board: after a victory or a flight each player closes for itself; after a defeat only the leader
-- chooses, and the others wait for its choice.
local function results(battle: Battle)
	local message = battle.finished
	assert(message, "the results board opens after the finish message")
	local owned: { [string]: boolean } = {}
	for key, owner in battle.owners do
		owned[key] = owner == me()
	end
	BattleUI.results(message.outcome, message.rewards, message.progress, function(choice: BattleTypes.CloseChoice)
		send({ kind = MESSAGES.CLOSE, choice = choice } :: BattleTypes.CloseMessage)
		if choice == CLOSE_CHOICES.RETRY then
			return
		end
		leave(battle)
	end, {
		chooses = message.outcome ~= OUTCOMES.DEFEAT or battle.leader == me(),
		leader = nameOf(battle.leader),
		owned = owned,
		before = battle.before,
	})
end

local function finish(battle: Battle, message: BattleTypes.FinishMessage)
	battle.finishing = true
	battle.finished = message
	BattleActors.spotlight(nil)
	BattleActors.focus(nil)
	BattleActors.lift(nil)
	BattleSounds.music(false)
	task.wait(Constants.FINISH_PAUSE_SECONDS)
	if message.outcome == OUTCOMES.VICTORY then
		-- The party that stands, framed together for its victory poses.
		local standing: { string } = {}
		for _, key in battle.state.order do
			local unit = battle.state.units[key]
			if unit.side == SIDES.PARTY and unit.hp > 0 then
				table.insert(standing, key)
			end
		end
		if #standing > 0 then
			BattleCamera.victory(standing)
		end
		local levelled: { [string]: boolean } = {}
		for _, share in message.rewards and message.rewards.members or {} do
			levelled[share.key] = share.levelUp ~= nil
		end
		for _, key in battle.state.order do
			local anchor = BattleActors.anchor(key)
			if battle.state.units[key].side == SIDES.PARTY and battle.state.units[key].hp > 0 and anchor then
				BattleActors.pose(key, CLIPS.VICTORY)
				FxLibrary.play(Constants.VICTORY_BOOK, anchor, { front = true })
				if levelled[key] then
					FxLibrary.play(Constants.LEVEL_UP_BOOK, anchor, { front = true })
				end
			end
		end
		BattleSounds.play(SOUNDS.VICTORY)
	end
	if battle == current and not battle.left then
		BattleInput.mode = INPUT_MODES.MENU
		results(battle)
	end
end

-- A participant left (Coop.reassign): member `key` now belongs to `owner`, and `leader` leads. The presses of the
-- action that plays may now be this player's, and after a defeat the choice may now be this player's.
local function reown(battle: Battle, message: BattleTypes.OwnerMessage)
	if type(message.key) ~= "string" or battle.owners[message.key] == nil or type(message.owner) ~= "number" then
		return
	end
	battle.owners[message.key] = message.owner
	local led = battle.leader == me()
	if type(message.leader) == "number" then
		battle.leader = message.leader
	end
	BattleUI.owners(ownerNames(battle))
	if battle.plan and battle.presserKey == message.key then
		battle.presser = message.owner
		if message.owner == me() and battle.pressMode then
			BattleInput.mode = battle.pressMode
			BattleUI.hint("")
		end
	end
	local finished = battle.finished
	if finished and finished.outcome == OUTCOMES.DEFEAT and not led and battle.leader == me() and not battle.left then
		results(battle)
	end
end

function BattleClient.start()
	BattleSounds.preload()
	UiKit.preload()
	remote = ReplicatedStorage:WaitForChild(SharedConstants.BATTLE_NET_FOLDER_NAME)
		:WaitForChild(SharedConstants.BATTLE_REMOTE_NAME) :: RemoteEvent
	remote.OnClientEvent:Connect(function(message: BattleTypes.ServerMessage<Vector3>)
		if message.kind == MESSAGES.START then
			if current and current.id == message.id then
				-- A retry: a fresh battle on the same stage.
				BattleUI.close()
				TimingBar.clear()
				BattleActors.clear()
			end
			task.spawn(open, message :: BattleTypes.StartMessage<Vector3>)
			return
		end
		local battle = current
		if not (battle and message.id == battle.id) then
			return
		end
		if message.kind == MESSAGES.PROMPT then
			task.spawn(prompt, battle, message :: BattleTypes.PromptMessage)
		elseif message.kind == MESSAGES.ACTION then
			task.spawn(play, battle, message :: BattleTypes.ActionMessage)
		elseif message.kind == MESSAGES.RESULT then
			settle(battle, message :: BattleTypes.ResultMessage)
		elseif message.kind == MESSAGES.OWNER then
			reown(battle, message :: BattleTypes.OwnerMessage)
		elseif message.kind == MESSAGES.FINISH then
			task.spawn(finish, battle, message :: BattleTypes.FinishMessage)
		end
	end)
	Players.LocalPlayer:GetAttributeChangedSignal(SharedConstants.IN_BATTLE_ATTRIBUTE):Connect(function()
		if not Players.LocalPlayer:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
			BattleCamera.finish()
			-- Freed without a close of this player's own (the leader ended a lost battle, or the close timed out).
			local battle = current
			if battle and battle.finishing then
				leave(battle)
			end
		end
	end)
end

return BattleClient
