-- What the player sees and hears for each event of a hit as it happens: numbers, words, clips, effects, the
-- camera, the screen and the sound. BattleClient decides when; this module decides how it feels.
--
-- Hits come in tiers, and each tier stacks more of the same tools, so a bigger moment always reads bigger: a flash (two
-- frames toward cream, two in a hurt red) and a recoil on the unit hit; hitstop (both units and every effect hold still
-- for a few frames); camera trauma, a kick along the blow and, on the biggest, a zoom punch; big words (Judgements);
-- focus lines and a black-and-white impact frame (BattleScreen, inside its flash budget; only a Break and a FLAWLESS
-- finisher earn them). A Perfect grows with its chain: each Perfect in a row within one action holds longer, shakes
-- harder and counts up. A number whose hit also shows a word stands clear above the word (Callouts' lift).
--
-- Each hit shows one impact book (14 books live at a Perfect bury the struck goblin in a flat lemon blob). A skill's
-- own impact book (every damaging skill puts one on its target) is the hit's book, and nothing generic is added; a hit
-- without one shows GENERIC_FOE in its element on a foe or GENERIC_HERO on a party member. A Weak hit is the biggest
-- burst a plain hit gets: GENERIC_WEAK in the blow's element, lit, over the skill's own book. A Perfect
-- adds perfect_burst and its floor ring, and nothing more. A counter shows BOOKS.COUNTER, and the counterer's own
-- counter book a beat later as its one accent, unlit, so the hero book alone lights the stage; it lands only once the
-- parry's ring has peaked. A Break adds its burst, its shards over the foe's shield mark and its own moment
-- (BattleScreen.breakMoment); the shield's chip cracks over the mark too, and not on the hit that breaks the last
-- shield. The stage dims (BattleScreen.dim) through a spell's span (BattleFeedback.begin) and for a moment on each big
-- hit, so the stage darkens under its bright effects, and a parry flashes the screen's edges (BattleScreen.edge), never
-- over the HUD.
--
-- A skill's impact cues play with their hit's number, not at their times (otherwise a parried or dodged blow still
-- draws its slash through the one who blocked it, and an unpressed hit's book runs 0.14 to 0.18 s before its number, so
-- the hitstop freezes its tail). BattleClient hands each cue on a target with a `hit`, close before that hit's time
-- (CLAIM_LEAD_SECONDS), to BattleFeedback.claim instead of its timeline; react plays it as that hit's damage, heal or
-- revive shows, started at its contact frame (FxLibrary's `start`), on the presser's screen as the hit is decided and
-- on a watcher's as the server's result comes. On a parry or a dodge it does not play: parry_burst or dodge_dust takes
-- its place. Charges, flights, sigils and the books that fall onto their hit (rainfire_drop, holy_pillar) stay on the
-- timeline.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local BattleConstants = require(Shared.Battle.Constants)
local BattleData = require(Shared.Battle.BattleData)
local BattleTypes = require(Shared.Battle.Types)
local SharedTypes = require(Shared.Types)
local FxArt = require(Shared.FxArt) :: SharedTypes.FxArt

local FxLibrary = require(script.Parent.Parent.FxLibrary)
local BattleActors = require(script.Parent.BattleActors)
local BattleCamera = require(script.Parent.BattleCamera)
local BattleScreen = require(script.Parent.BattleScreen)
local BattleSounds = require(script.Parent.BattleSounds)
local BattleUI = require(script.Parent.BattleUI)
local CalloutsConstants = require(script.Parent.Callouts.Constants)
local ClientConstants = require(script.Parent.Constants)
local Constants = require(script.Constants)
local Judgements = require(script.Parent.Judgements)
local JudgementsConstants = require(script.Parent.Judgements.Constants)

local BattleFeedback = {}

-- An impact cue taken from the action's timeline, and how long before its hit it would have started.
type Claimed = { cue: BattleTypes.FxCue, lead: number }

-- Where an effect book plays: on a unit's anchor, or at a point of the stage.
type Place = BasePart | Vector3

local CLIPS = BattleConstants.CLIPS
local CUE_PLACES = BattleConstants.CUE_PLACES
local DAMAGE_TYPES = BattleConstants.DAMAGE_TYPES
local EVENTS = BattleConstants.EVENTS
local JUDGEMENTS = BattleConstants.JUDGEMENTS
local SIDES = BattleConstants.SIDES
local SKILL_KINDS = BattleConstants.SKILL_KINDS
local SOUNDS = ClientConstants.SOUNDS

local BOOKS = Constants.BOOKS
local HITSTOP_SECONDS = Constants.HITSTOP_SECONDS
local TRAUMA = Constants.TRAUMA
local NUMBER_STYLES = CalloutsConstants.STYLES
local WORDS = JudgementsConstants.KINDS

-- The Perfects in a row within the action that plays now, and how many timed beats it has.
local chain = 0
local beats = 0
-- The plan of the action that plays now (BattleFeedback.begin or claim), and its impact cues by the skill's hit
-- (BattleFeedback.claim).
local actionPlan: BattleTypes.Plan? = nil
local claimed: { [number]: { Claimed } } = {}
-- When the last parry's ring peaks (os.clock), and the parry's books still playing.
local parryPeak = -math.huge
local parryBooks: { FxLibrary.Handle } = {}

local function point(key: string): Vector3?
	local anchor = BattleActors.anchor(key)
	return anchor and anchor.Position
end

-- The way a blow travels, from the attacker to the one it hits, along the stage.
local function blow(from: string?, to: string): Vector3
	local a = from and BattleActors.feet(from)
	local b = BattleActors.feet(to)
	if a and b and (b - a).Magnitude > 0 then
		local d = b - a
		return Vector3.new(d.X, 0, d.Z).Unit
	end
	return Vector3.new(-1, 0, 0)
end

local function play(book: string, at: Place?, options: FxLibrary.Options?)
	if at then
		FxLibrary.play(book, at, options or { front = true })
	end
end

-- Holds the units and every effect still for `seconds`; `shaken` trembles while it holds.
local function hitstop(keys: { string }, seconds: number, shaken: string?, jitter: number?)
	BattleActors.freeze(keys, seconds, shaken, jitter)
	FxLibrary.slow(0, seconds)
end

-- The skill's own hit (its `hits` row, as a cue's `hit` names it) that an event's hit stands for: a plan's hits run
-- target by target within each of the skill's hits (BattleRules.plan), so with three foes the plan's hit 4 is the
-- skill's hit 2. Without the action's plan, the event's own index.
local function skillHit(event: BattleTypes.Event): number?
	if type(event.hit) ~= "number" then
		return nil
	end
	local plan = actionPlan
	local count = if plan and plan.actor == event.actor then math.max(1, #(plan.targets or {})) else 1
	return math.floor((event.hit - 1) / count) + 1
end

-- Whether the action that plays now put an impact book of its own on this hit's target: a cue of its skill on the
-- target for this hit (or for every hit), not held and not on the floor, with a book that shows. The skill is the
-- acting unit's (`state` is the state after BattleRules.apply, which records each unit's last skill).
local function ownImpact(event: BattleTypes.Event, state: BattleTypes.State): boolean
	local actor = event.actor
	if not (actor and state and state.actor == actor and state.units) then
		return false
	end
	local unit = state.units[actor]
	local skill = unit and unit.lastSkill and BattleData.skills[unit.lastSkill]
	local cues = skill and skill.cues
	local index = skillHit(event)
	for _, cue in (cues and cues.fx) or {} do
		local book = FxArt.books[cue.book]
		if
			cue.on == CUE_PLACES.TARGET
			and not cue.hold
			and (cue.hit == nil or cue.hit == index)
			and book
			and book.id ~= 0
			and not book.floor
		then
			return true
		end
	end
	return false
end

-- The counterer's own counter book (its counter skill's impact cue), if it has one.
local function counterBook(state: BattleTypes.State, key: string?): string?
	local unit = key and state and state.units and state.units[key]
	local data = unit and BattleData.units[unit.id]
	local skill = data and data.counter and BattleData.skills[data.counter]
	for _, cue in (skill and skill.cues and skill.cues.fx) or {} do
		if cue.on == CUE_PLACES.TARGET then
			return cue.book
		end
	end
	return nil
end

-- How deep the stage dims through an action: a spell or a support skill fully (a foe's too), a party's other skill (a
-- weapon art) PHYSICAL_DEPTH deep, and a plain attack, a foe's blow, an item, Defend or Flee not at all.
local function castDepth(plan: BattleTypes.Plan?): number
	if not plan then
		return 0
	end
	local skill = BattleData.skills[plan.skill]
	if not (skill and skill.kind == SKILL_KINDS.SKILL) then
		return 0
	end
	local spell = skill.type == DAMAGE_TYPES.MAGIC or skill.type == nil
	local actor = BattleActors.get(plan.actor)
	if actor and actor.side == SIDES.ENEMY then
		return if spell then 1 else 0
	end
	return if spell then 1 else Constants.PHYSICAL_DEPTH
end

-- A new action starts with `count` timed beats: its Perfect chain starts at zero. With its `plan` and `startAt` (server
-- time) a spell dims the stage from its start to DIM_AFTER_SECONDS past its last hit.
function BattleFeedback.begin(count: number?, plan: BattleTypes.Plan?, startAt: number?)
	chain = 0
	beats = count or 0
	actionPlan = plan
	table.clear(claimed)
	-- The last action's word does not linger into this one.
	Judgements.dismiss()
	local depth = castDepth(plan)
	if plan and depth > 0 then
		local from = if startAt then math.max(0, startAt - workspace:GetServerTimeNow()) else 0
		local last = 0
		for _, hit in plan.hits or {} do
			last = math.max(last, hit.at)
		end
		local span = if last > 0
			then last + Constants.DIM_AFTER_SECONDS
			else math.max(0.4, (plan.duration or 1) - Constants.DIM_AFTER_SECONDS)
		BattleScreen.dim(from, from + span, depth, Constants.DIM_CAST_RISE_SECONDS)
	end
end

-- Takes `cue` of `plan` (a cue of the action's skill, from BattleRules.plan) to play at its hit's reveal, and says
-- whether it did: a cue on the target with a `hit`, not held, not on the floor, starting at most CLAIM_LEAD_SECONDS
-- before its hit, with a book that shows. BattleClient calls it for each of the action's cues after
-- BattleFeedback.begin and leaves out of its timeline every cue it takes.
function BattleFeedback.claim(cue: BattleTypes.FxCue, plan: BattleTypes.Plan): boolean
	if not (cue and plan) or cue.on ~= CUE_PLACES.TARGET or type(cue.hit) ~= "number" or cue.hold then
		return false
	end
	local book = FxArt.books[cue.book]
	if not (book and book.id ~= 0) or book.floor then
		return false
	end
	local skill = BattleData.skills[plan.skill]
	local hit = skill and skill.hits and skill.hits[cue.hit]
	local lead = if hit then hit.at - cue.at else math.huge
	if lead > Constants.CLAIM_LEAD_SECONDS then
		return false
	end
	if actionPlan ~= plan then
		actionPlan = plan
		table.clear(claimed)
	end
	local list = claimed[cue.hit] or {}
	claimed[cue.hit] = list
	table.insert(list, { cue = cue, lead = math.max(0, lead) })
	return true
end

-- Plays the impact cues claimed for this event's hit on its target, as BattleClient would have (mirrored for a foe's
-- action, at the feet for a `feet` cue, behind the unit for a `behind` one), from their contact frame. True when the
-- event's hit has any.
local function playClaimed(event: BattleTypes.Event): boolean
	local plan = actionPlan
	local index = skillHit(event)
	if not (plan and index and event.actor == plan.actor and event.target) then
		return false
	end
	local list = claimed[index]
	if not list then
		return false
	end
	local acting = BattleActors.get(plan.actor)
	local mirror = acting ~= nil and acting.side == SIDES.ENEMY
	local played = false
	for _, item in list do
		local cue = item.cue
		local at: Place? = if cue.feet then BattleActors.feet(event.target) else BattleActors.anchor(event.target)
		if at then
			FxLibrary.play(
				cue.book,
				at,
				if cue.behind
					then { mirror = mirror, back = 0.6, start = item.lead }
					else { mirror = mirror, front = true, start = item.lead }
			)
			played = true
		end
	end
	return played
end

-- The hit's one impact book when its skill brought none: on `anchor`, mirrored when the blow travels toward screen
-- right (+X; the books are drawn for a blow toward screen left).
local function impact(book: string, anchor: Part?, direction: Vector3, scale: number?)
	play(book, anchor, { front = true, mirror = direction.X > 0, scale = scale })
end

-- The element suffix of `key`'s blows (ELEMENT_BY_SKILL for its last skill, else ELEMENT_BY_UNIT), "" for steel.
local function element(state: BattleTypes.State, key: string?): string
	local unit = key and state and state.units and state.units[key]
	if not unit then
		return ""
	end
	local bySkill = unit.lastSkill and Constants.ELEMENT_BY_SKILL[unit.lastSkill]
	if bySkill ~= nil then
		return bySkill
	end
	return Constants.ELEMENT_BY_UNIT[unit.id] or ""
end

-- `base` in the element `suffix`, when that book shows; else `base`.
local function elemental(base: string, suffix: string): string
	local book = FxArt.books[base .. suffix]
	return if suffix ~= "" and book and book.id ~= 0 then base .. suffix else base
end

-- Where foe `key`'s shield mark shows (FoePlates: a screen frame under its feet), its middle in viewport pixels; nil
-- when its marks are not on screen.
local function shieldMark(key: string): Vector2?
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local screen = playerGui and playerGui:FindFirstChild(ClientConstants.UI_SCREEN_NAME)
	local plate = screen and screen:FindFirstChild(ClientConstants.FOE_PLATE_NAME_PREFIX .. key, true)
	local marks = plate and plate:FindFirstChild(ClientConstants.FOE_MARKS_NAME)
	local shield = marks and marks:FindFirstChildOfClass("ImageLabel")
	if not (shield and (plate :: GuiObject).Visible and shield.AbsoluteSize.Y > 0) then
		return nil
	end
	return shield.AbsolutePosition + GuiService:GetGuiInset() + shield.AbsoluteSize / 2
end

-- Plays book `name` over foe `key`'s shield mark at MARK_SCALE, over the HUD (BattleScreen.hudBook), so its shards
-- burst from the mark: as large, and as far off its point, as the world book would draw at the foe's depth. Without a
-- mark on screen, low in the world by the foe's feet.
local function markBook(name: string, key: string)
	local centre = shieldMark(key)
	local book = FxArt.books[name]
	local feet = BattleActors.feet(key)
	local camera = workspace.CurrentCamera
	if centre and book and feet and camera then
		local depth = (feet - camera.CFrame.Position):Dot(camera.CFrame.LookVector)
		if depth > 1 then
			local perStud = camera.ViewportSize.Y / (2 * depth * math.tan(math.rad(camera.FieldOfView) / 2))
			local k = Constants.MARK_SCALE * perStud
			local offset = book.offset or { 0, 0 }
			BattleScreen.hudBook(name, centre + Vector2.new(offset[1], -offset[2]) * k, book.size[1] * k)
			return
		end
	end
	if feet then
		play(name, feet + Vector3.new(0, Constants.MARK_LIFT_STUDS, 0), { scale = Constants.MARK_SCALE })
	end
end

-- A hit's damage on a foe. BattleRules gives the event both units and its amount; Types.Event leaves them open.
local function hitOnFoe(event: BattleTypes.Event, state: BattleTypes.State)
	local target = event.target :: string
	local actor = event.actor :: string
	local at = point(target)
	local anchor = BattleActors.anchor(target)
	local direction = blow(actor, target)
	local perfect = event.judgement == JUDGEMENTS.PERFECT
	local weak = event.weak == true
	if perfect then
		chain += 1
	else
		chain = 0
	end
	-- The word this hit shows over the foe, if any: the number lifts clear of it.
	local flawless = perfect and beats >= 2 and chain >= beats
	local word = if flawless
		then WORDS.FLAWLESS
		elseif perfect then WORDS.PERFECT
		elseif event.kind == EVENTS.COUNTER then WORDS.COUNTER
		elseif event.weak then WORDS.WEAK
		elseif event.judgement == JUDGEMENTS.GOOD then WORDS.GOOD
		else nil
	local clear = if word then Judgements.size(word, if perfect and not flawless then chain else nil) else nil
	BattleUI.pop(
		target,
		tostring(event.amount),
		if perfect then NUMBER_STYLES.CRIT elseif event.weak then NUMBER_STYLES.WEAK else NUMBER_STYLES.DAMAGE,
		clear
	)
	BattleActors.hit(target, actor, perfect)
	BattleActors.pose(target, CLIPS.HURT)
	-- The hit's one impact book: the counter's, else the skill's own (claimed, or already playing), else a generic one
	-- in the blow's element; a Weak hit adds its element's heavy burst over it, and a Perfect its own burst (below).
	local own = playClaimed(event) or ownImpact(event, state)
	if event.kind == EVENTS.COUNTER then
		impact(BOOKS.COUNTER, anchor, direction)
	elseif not perfect then
		local suffix = element(state, actor)
		if weak then
			impact(elemental(BOOKS.GENERIC_WEAK, suffix), anchor, direction, if own then Constants.WEAK_SCALE else nil)
		elseif not own then
			impact(elemental(BOOKS.GENERIC_FOE, suffix), anchor, direction)
		end
	end
	if perfect then
		local stop = math.min(HITSTOP_SECONDS.PERFECT + HITSTOP_SECONDS.CHAIN_STEP * (chain - 1), 0.2)
		hitstop({ target, actor }, stop, target, 0.16)
		BattleCamera.trauma(TRAUMA.PERFECT + TRAUMA.CHAIN_STEP * (chain - 1))
		BattleCamera.kick(direction, 0.5 + 0.1 * chain)
		BattleCamera.zoom(2.5 + chain, 0.4)
		play(BOOKS.PERFECT_BURST, anchor, { front = true, scale = 1 + 0.15 * (chain - 1) })
		local feet = BattleActors.feet(target)
		if feet then
			FxLibrary.play(BOOKS.PERFECT_RING, feet)
		end
		BattleScreen.dim(0, Constants.DIM_HIT_SECONDS, 1, Constants.DIM_HIT_RISE_SECONDS)
		-- Every beat of the action Perfect is the biggest moment a hit can have: its rating, FLAWLESS, comes on
		-- an impact frame (Mario & Luigi puts its one impact frame before its top word).
		Judgements.show(if flawless then WORDS.FLAWLESS else WORDS.PERFECT, at, if flawless then nil else chain)
		if at and flawless then
			BattleScreen.focusLines(at, Color3.fromRGB(255, 240, 200))
			BattleScreen.impact(at, { target, actor })
		end
		BattleSounds.play(SOUNDS.PARRY)
	else
		hitstop({ target, actor }, if weak then HITSTOP_SECONDS.WEAK else HITSTOP_SECONDS.HIT, target, 0.08)
		BattleCamera.trauma(
			if weak then TRAUMA.WEAK elseif (event.amount :: number) >= 30 then TRAUMA.HEAVY else TRAUMA.HIT
		)
		BattleCamera.kick(direction, if weak then 0.35 else 0.22)
		if weak then
			BattleScreen.split(target)
			BattleScreen.dim(0, Constants.DIM_HIT_SECONDS, Constants.DIM_WEAK_DEPTH, Constants.DIM_HIT_RISE_SECONDS)
			Judgements.show(WORDS.WEAK, at)
		end
		if event.judgement == JUDGEMENTS.GOOD then
			Judgements.show(WORDS.GOOD, at)
		end
	end
	BattleSounds.play(SOUNDS.HIT)
end

-- A hit's damage on a party member, from an event as hitOnFoe's.
local function hitOnHero(event: BattleTypes.Event, state: BattleTypes.State)
	local target = event.target :: string
	local actor = event.actor :: string
	local direction = blow(actor, target)
	BattleUI.pop(target, tostring(event.amount), NUMBER_STYLES.HERO)
	BattleActors.hit(target, actor)
	BattleActors.pose(target, CLIPS.HURT)
	hitstop({ target, actor }, HITSTOP_SECONDS.HIT, target, 0.1)
	BattleCamera.trauma(TRAUMA.HURT)
	BattleCamera.kick(direction, 0.4)
	-- The hit's one impact book: the foe's skill's own (claimed, or already playing), else the generic one, thrown
	-- along the blow.
	local own = playClaimed(event) or ownImpact(event, state)
	if event.kind == EVENTS.COUNTER then
		impact(BOOKS.COUNTER, BattleActors.anchor(target), direction)
	elseif not own then
		impact(BOOKS.GENERIC_HERO, BattleActors.anchor(target), direction)
	end
	-- A dark pulse, not a red flash (saturated red full-screen flashes are the riskiest kind; WCAG 2.3.1), over the
	-- world and under the HUD.
	BattleScreen.flash(Color3.new(0, 0, 0), 0.25, 0.3)
	BattleSounds.play(SOUNDS.HIT)
	BattleSounds.play(SOUNDS.HURT)
end

-- One event of BattleRules.apply's result. `state` is the state after the event (a scratch copy while the
-- action plays); `revealedNow` is true when a weakness hit should reveal the weakness.
function BattleFeedback.react(event: BattleTypes.Event, state: BattleTypes.State, revealedNow: boolean)
	local kind = event.kind
	-- BattleRules.apply gives every event the unit it lands on; Types.Event leaves it open.
	local target = event.target :: string
	-- A counter waits for its parry's ring to peak, and the parry's dome goes as it lands.
	if kind == EVENTS.COUNTER then
		local wait = parryPeak - os.clock()
		if wait > 0.01 then
			task.delay(wait, BattleFeedback.react, event, state, revealedNow)
			return
		end
		for _, handle in parryBooks do
			handle:Stop()
		end
		table.clear(parryBooks)
		-- A counter arrives as a damage event, without an attack cue's anticipation time.
		local counterer = event.actor :: string
		BattleActors.pose(counterer, CLIPS.ATTACK3, true)
		task.delay(0.3, function()
			BattleActors.pose(counterer, CLIPS.IDLE)
		end)
	end
	if kind == EVENTS.DAMAGE or kind == EVENTS.COUNTER then
		local unit = state.units[target]
		if unit and unit.side == SIDES.PARTY then
			hitOnHero(event, state)
		else
			hitOnFoe(event, state)
		end
		task.delay(0.35, function()
			if state.units[target] and state.units[target].hp > 0 then
				BattleActors.pose(target, CLIPS.IDLE)
			end
		end)
		if kind == EVENTS.COUNTER then
			local at = point(target)
			-- The counterer's own counter book, a beat after BOOKS.COUNTER (hitOnFoe), its one accent, unlit.
			local accent = counterBook(state, event.actor)
			local anchor = BattleActors.anchor(target)
			if accent and accent ~= BOOKS.COUNTER and anchor then
				local mirror = blow(event.actor, target).X > 0
				task.delay(Constants.COUNTER_ACCENT_SECONDS, function()
					if anchor.Parent then
						FxLibrary.play(accent, anchor, { front = true, mirror = mirror, light = false })
					end
				end)
			end
			hitstop({ target, event.actor :: string }, HITSTOP_SECONDS.COUNTER, target, 0.18)
			BattleScreen.dim(0, Constants.DIM_HIT_SECONDS + 0.05, 1, Constants.DIM_HIT_RISE_SECONDS)
			BattleCamera.zoom(3, 0.4)
			Judgements.show(WORDS.COUNTER, at)
			BattleSounds.play(SOUNDS.COUNTER)
		end
		if event.weak and unit and revealedNow then
			-- A weak hit has a type: the one its target is weak to.
			BattleUI.reveal(unit.id, event.type :: BattleTypes.DamageType)
		end
	elseif kind == EVENTS.SHIELD then
		-- Over the foe's shield mark, where its shield count shows, and not on the hit that breaks the last shield (the
		-- Break's shards show that).
		if (event.shieldsLeft or 0) > 0 then
			markBook(BOOKS.SHIELD_CHIP, target)
		end
	elseif kind == EVENTS.BREAK then
		local at = point(target)
		play(
			BOOKS.BREAK_BURST,
			BattleActors.anchor(target),
			{ front = true, scale = 1.1, start = Constants.BREAK_BURST_START_SECONDS }
		)
		markBook(BOOKS.BREAK_SHATTER, target)
		hitstop({ target }, HITSTOP_SECONDS.BROKEN, target, 0.22)
		Judgements.show(WORDS.BREAK, at)
		-- BREAK stands taller than the hit's own word: the hit's number lifts clear of it.
		BattleUI.lift(target, Judgements.size(WORDS.BREAK))
		if at then
			BattleScreen.focusLines(at, Color3.fromRGB(220, 236, 255))
		end
		-- Its impact frame, edge flash and ice flood, from the flash budget's reserve.
		BattleScreen.breakMoment(at, { target })
		BattleCamera.trauma(TRAUMA.BROKEN)
		BattleCamera.zoom(4, 0.55)
		BattleSounds.play(SOUNDS.BREAK)
	elseif kind == EVENTS.KO then
		BattleActors.ko(target)
		local anchor = BattleActors.anchor(target)
		if anchor and state.units[target].side == SIDES.ENEMY then
			task.delay(0.25, function()
				FxLibrary.play(BOOKS.KO, anchor, { front = true })
			end)
		end
	elseif kind == EVENTS.PARRY then
		-- A parry names the unit whose blow it stopped.
		local attacker = event.actor :: string
		local at = point(target)
		BattleActors.pose(target, CLIPS.PARRY)
		-- The counter after it waits for this ring to peak (its hitstop holds the ring's clock), and stops these books.
		parryPeak = os.clock() + HITSTOP_SECONDS.PARRY + Constants.COUNTER_AFTER_PARRY_SECONDS
		table.clear(parryBooks)
		local anchor = BattleActors.anchor(target)
		if anchor then
			table.insert(parryBooks, FxLibrary.play(BOOKS.PARRY_BURST, anchor, { front = true }))
			table.insert(parryBooks, FxLibrary.play(BOOKS.PARRY_FLASH, anchor, { front = true, light = false }))
		end
		-- The ring at the parrier's feet, as perfect_ring_floor lies under a Perfect.
		local feet = BattleActors.feet(target)
		if feet then
			FxLibrary.play(BOOKS.PARRY_RING, feet)
		end
		hitstop({ target, attacker }, HITSTOP_SECONDS.PARRY, attacker, 0.12)
		BattleScreen.edge(Constants.PARRY_EDGE_COLOUR, Constants.PARRY_EDGE_STRENGTH)
		BattleScreen.dim(0, Constants.DIM_HIT_SECONDS, 1, Constants.DIM_HIT_RISE_SECONDS)
		BattleCamera.trauma(TRAUMA.PARRY)
		BattleCamera.kick(blow(target, attacker), 0.35)
		Judgements.show(WORDS.PARRY, at)
		BattleSounds.play(SOUNDS.PARRY)
	elseif kind == EVENTS.DODGE then
		BattleActors.pose(target, CLIPS.DODGE)
		BattleActors.trail(target, 0.16, Color3.fromRGB(150, 210, 255))
		-- The wind's crescents and streaks at the dodger's middle, its dust at its feet (with one book, its dust floats
		-- at head height).
		play(BOOKS.DODGE, BattleActors.anchor(target))
		local feet = BattleActors.feet(target)
		local dust = FxArt.books[BOOKS.DODGE_FEET]
		if feet and dust and dust.id ~= 0 then
			play(BOOKS.DODGE_FEET, feet)
		end
		Judgements.show(WORDS.EVADE, point(target))
		BattleSounds.play(SOUNDS.DODGE)
	elseif kind == EVENTS.HEAL then
		BattleUI.pop(target, string.format(Constants.RESTORE_FORMAT, tostring(event.amount)), NUMBER_STYLES.HEAL)
		-- One book here too: the skill's own (heal_light) when it brought one.
		if not (playClaimed(event) or ownImpact(event, state)) then
			play(BOOKS.HEAL, BattleActors.anchor(target))
		end
		BattleSounds.play(SOUNDS.HEAL)
	elseif kind == EVENTS.REVIVE then
		BattleActors.revive(target)
		playClaimed(event)
		BattleUI.pop(target, string.format(Constants.RESTORE_FORMAT, tostring(event.amount)), NUMBER_STYLES.HEAL)
		BattleSounds.play(SOUNDS.HEAL)
	elseif kind == EVENTS.BUFF and not event.ended then
		play(BOOKS.BUFF, BattleActors.anchor(target))
	end
end

return BattleFeedback
