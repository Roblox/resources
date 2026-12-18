-- The shapes of a battle: the records of BattleData, the state that BattleRules keeps and what its calls take and
-- return, the records of Coop, and the messages on the Battle remote.

-- Each of these is one of the codes of the Constants group named beside it.
export type Side = string -- SIDES
export type DamageType = string -- DAMAGE_TYPES
export type TargetKind = string -- TARGETS
export type SkillKind = string -- SKILL_KINDS
export type RestoreKind = string -- RESTORES
export type StatName = string -- STATS
export type PressKind = string -- PRESSES
export type Judgement = string -- JUDGEMENTS
export type Outcome = string -- OUTCOMES
export type Reason = string -- REASONS
export type EventKind = string -- EVENTS
export type CuePlace = string -- CUE_PLACES
export type MessageKind = string -- MESSAGES
export type CloseChoice = string -- CLOSE_CHOICES

-- [item id] = count: the party's stock of battle items, or a player's Materials.
export type Stock = { [string]: number }

export type ItemCount = { item: string, count: number }

-- BattleData.

export type Stats = {
	hp: number,
	att: number,
	def: number,
	mag: number,
	res: number,
	spd: number,
	-- The same six by name, for a buff or a gear's bonus.
	[StatName]: number,
}

-- Half widths in seconds either side of a hit's time: a foe's hit has windows, a party member's has beats.
export type Windows = { dodge: number, parry: number }
export type Beats = { perfect: number, good: number }

export type TimingData = { windows: Windows, beats: Beats, counterAt: number }

export type DamageData = {
	scale: number,
	beat: { [Judgement]: number },
	perfectShields: number,
	broken: number,
}

export type TargetWeights = { base: number, hurt: number, lastAttacker: number }

export type AiData = { repeatWeight: number, target: TargetWeights }

export type XpGap = { perLevel: number, max: number }

export type PartyScale = { hp: number, power: number, shields: number }

export type Levels = {
	cap: number,
	xp: { number },
	stats: { [string]: { Stats } },
}

export type PartyMember = { key: string, unit: string, class: string }

export type Drop = { item: string, chance: number }

export type UnitRewards = { xp: number, gold: number, drops: { Drop } }

export type UnitData = {
	name: string,
	sprite: string,
	level: number,
	stats: Stats,
	shields: number,
	weak: { DamageType },
	resist: { [DamageType]: number },
	skills: { string },
	counter: string?,
	-- [skill id] = the AI's weight for it.
	ai: { [string]: number },
	rewards: UnitRewards,
}

export type SkillHit = { at: number, power: number, shields: number }

export type HitCount = { min: number, max: number }

export type Buff = { stat: StatName, mult: number, turns: number }

export type Guard = { taken: number, parry: number }

export type SkillEffect = { buff: Buff?, guard: Guard?, delay: number? }

-- A clip change. With `hit`, the clip is the swing of the action's k-th hit: on the presser's screen the unit holds the
-- clip's wind-up, and the clip plays from its contact frame (BattlePoses `impactAt`) as that hit's outcome shows.
export type ClipCue = { at: number, clip: string, hit: number? }

export type FxCue = {
	at: number,
	book: string,
	on: CuePlace,
	hit: number?,
	travel: number?,
	hold: number?,
	feet: boolean?,
	behind: boolean?,
	-- A named point of the unit's sprite (BattlePoses `points`) that the book plays on in place of the unit's middle.
	point: string?,
}

export type Cues = {
	clip: string,
	clips: { ClipCue },
	duration: number,
	bait: number?,
	fx: { FxCue },
	camera: string,
	sound: string,
}

export type Skill = {
	name: string,
	text: string?,
	kind: SkillKind,
	type: DamageType?,
	target: TargetKind,
	cooldown: number,
	hits: { SkillHit },
	hitCount: HitCount?,
	aiFromTurn: number?,
	pierce: number?,
	restore: RestoreKind?,
	beats: Beats?,
	windows: Windows?,
	effect: SkillEffect?,
	effectAt: number?,
	cues: Cues,
}

export type ItemEffect = { heal: number }

export type Item = { name: string, effect: ItemEffect, count: number, order: number }

export type Loot = { name: string, guaranteed: number? }

export type Gear = { name: string, unit: string, bonus: { [StatName]: number } }

export type Recipe = { gear: string, materials: Stock, gold: number, order: number }

export type CueNames = {
	heroClips: { string },
	partyClips: { string },
	enemyPoses: { string },
	books: { string },
	cameras: { string },
	sounds: { string },
}

export type ReactionFx = { book: string, on: CuePlace }

export type Reaction = { clip: string?, fx: { ReactionFx } }

export type Data = {
	version: number,
	timing: TimingData,
	damage: DamageData,
	ai: AiData,
	xpGap: XpGap,
	partyScale: PartyScale,
	levels: Levels,
	party: { PartyMember },
	units: { [string]: UnitData },
	skills: { [string]: Skill },
	items: { [string]: Item },
	loot: { [string]: Loot },
	encounters: { [string]: { string } },
	gear: { [string]: Gear },
	recipes: { [string]: Recipe },
	cueNames: CueNames,
	reactions: { [string]: Reaction },
}

-- The battle state (BattleRules).

export type Stream = { seed: number, count: number }

export type ActiveBuff = { skill: string, stat: StatName, mult: number, untilTurn: number }

export type Unit = {
	key: string,
	id: string,
	side: Side,
	index: number,
	name: string,
	sprite: string,
	level: number,
	xp: number,
	stats: Stats,
	hp: number,
	shields: number,
	maxShields: number,
	weak: { DamageType },
	resist: { [DamageType]: number },
	skills: { string },
	broken: boolean,
	skip: boolean,
	turns: number,
	ready: { [string]: number },
	buffs: { ActiveBuff },
	guard: Guard?,
	lastSkill: string?,
	lastAttacker: string?,
}

-- [unit key] = the unit.
export type Units = { [string]: Unit }

export type QueuedTurn = { key: string, round: number }

export type Intent = {
	skill: string?,
	item: string?,
	targets: { string }?,
	count: number?,
}

-- The AI's intent for one turn, kept so that a second call draws nothing.
export type Choice = { turn: number, intent: Intent }

export type LevelUp = { from: number, to: number, stats: Stats? }

export type MemberReward = {
	key: string,
	unit: string,
	xp: number,
	xpTotal: number,
	level: number,
	levelUp: LevelUp?,
}

-- xpTotal and levelUp repeat the first member's share; without a victory there are no shares.
export type Rewards = {
	xp: number,
	xpTotal: number?,
	levelUp: LevelUp?,
	gold: number,
	items: { ItemCount },
	members: { MemberReward },
}

export type State = {
	seed: number,
	rng: Stream,
	units: Units,
	order: { string },
	queue: { QueuedTurn },
	lastRound: number,
	round: number,
	-- Nil only while BattleRules.new builds the state.
	actor: string?,
	turnIndex: number,
	acted: boolean,
	items: Stock,
	outcome: Outcome?,
	choice: Choice?,
	rewardResult: Rewards?,
}

-- The game's setup also names each member's owner, the leader and the start; the rules read none of them.
export type SetupMember = {
	key: string?,
	unit: string,
	level: number?,
	hp: number?,
	xp: number?,
	gear: string?,
	owner: number?,
}

export type Setup = {
	party: { SetupMember },
	enemies: { string },
	seed: number,
	items: Stock?,
	leader: number?,
	start: string?,
}

export type Option = {
	skill: string?,
	item: string?,
	name: string,
	kind: SkillKind,
	target: TargetKind,
	targets: { string },
	available: boolean,
	cooldown: number,
	reason: Reason?,
	count: number?,
}

-- One hit of a plan on one target, with the windows of a foe's hit or the beats of a party member's.
export type Hit = {
	at: number,
	target: string,
	power: number,
	type: DamageType?,
	shields: number,
	restore: RestoreKind?,
	pierce: number?,
	windows: Windows?,
	beats: Beats?,
}

export type Plan = {
	actor: string,
	skill: string,
	kind: SkillKind,
	item: string?,
	targets: { string },
	hits: { Hit },
	count: number?,
	duration: number,
	fx: { FxCue },
}

-- A timed press, `at` seconds from the action's start. A press without a kind is an attack.
export type Press = { at: number, kind: PressKind? }

-- [hit index] = the hit's judgement.
export type Judgements = { [number]: Judgement }

-- Every event has a kind; the other fields depend on it. A round has `round`. A skip and a recover have `target`,
-- and a recover the `shields` it gives back. Damage and a counter have all of `at` to `broken`; a heal and a revive
-- `at` to `hp` and the judgement, or the item. A parry and a dodge have `at`, `hit`, `actor` and `target`; a shield
-- `removed` and `shieldsLeft`; a buff its name, and `stat`, `mult` and `turns` when it starts or `ended` when it
-- ends; a delay its `slots`.
export type Event = {
	kind: EventKind,
	at: number?,
	hit: number?,
	actor: string?,
	target: string?,
	amount: number?,
	hp: number?,
	weak: boolean?,
	shieldsLeft: number?,
	judgement: Judgement?,
	type: DamageType?,
	broken: boolean?,
	removed: number?,
	item: string?,
	buff: string?,
	stat: StatName?,
	mult: number?,
	turns: number?,
	ended: boolean?,
	slots: number?,
	round: number?,
	shields: number?,
}

export type ActionResult = { events: { Event }, outcome: Outcome? }

-- Coop. A player is a UserId.

-- [member key] = the player who plays the member.
export type Owners = { [string]: number }

-- [player] = the player's Class attribute.
export type ClassOf = { [number]: string }

export type Leader = {
	id: number,
	area: string,
	x: number,
	y: number,
	z: number,
	class: string?,
}

export type Candidate = {
	id: number,
	area: string?,
	x: number,
	y: number,
	z: number,
	class: string?,
	free: boolean,
}

-- A member's progress as the Party attribute holds it.
export type MemberProgress = { level: number, xp: number? }

-- [member key] = the member's progress in one player's record.
export type PartyProgress = { [string]: MemberProgress }

-- [member key] = the gear id that one player has for the member.
export type GearRecord = { [string]: string }

export type OwnerChange = { key: string, owner: number }

export type Reassignment = {
	owners: Owners,
	participants: { number },
	leader: number?,
	changes: { OwnerChange },
}

export type PlayerRecord = { party: PartyProgress, gold: number? }

export type PlayerShare = { party: PartyProgress, gold: number, found: { ItemCount } }

-- The messages on the Battle remote. `id` is the battle's.

-- The stage's slots and its focus. Position is the engine's vector, which a pure module does not name.
export type Stage<Position> = { party: { Position }, enemy: { Position }, focus: Position? }

export type StartMessage<Position> = { kind: MessageKind, id: string, setup: Setup, stage: Stage<Position> }

export type PromptMessage = { kind: MessageKind, id: string, turn: number, owner: number }

export type ActionMessage = {
	kind: MessageKind,
	id: string,
	turn: number,
	action: number,
	actor: string,
	intent: Intent,
	startAt: number,
	presser: number?,
}

export type ResultMessage = {
	kind: MessageKind,
	id: string,
	action: number,
	judgements: Judgements,
	outcome: Outcome?,
}

export type OwnerMessage = { kind: MessageKind, id: string, key: string, owner: number, leader: number }

-- What one player has after the battle.
export type Progress = {
	party: PartyProgress,
	gold: number,
	materials: Stock,
	found: { ItemCount },
}

export type FinishMessage = {
	kind: MessageKind,
	id: string,
	outcome: Outcome,
	rewards: Rewards?,
	progress: Progress,
}

export type ServerMessage<Position> =
	StartMessage<Position>
	| PromptMessage
	| ActionMessage
	| ResultMessage
	| OwnerMessage
	| FinishMessage

-- A client writes a message without its id; the id goes in as the message is sent.
export type ReadyMessage = { kind: MessageKind, id: string? }

export type CommandMessage = { kind: MessageKind, id: string?, intent: Intent }

export type PressMessage = { kind: MessageKind, id: string?, action: number, press: PressKind, at: number }

export type CloseMessage = { kind: MessageKind, id: string?, choice: CloseChoice }

export type ClientMessage = ReadyMessage | CommandMessage | PressMessage | CloseMessage

return nil
