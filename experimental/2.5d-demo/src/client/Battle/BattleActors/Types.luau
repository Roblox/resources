local Shared = game:GetService("ReplicatedStorage").GameShared
local BattleTypes = require(Shared.Battle.Types)
local SharedTypes = require(Shared.Types)

-- One unit on the stage, as BattleActors keeps it and as BattleQuad, SpriteCutout and the battle's screen read it.
export type Actor = {
	key: string,
	side: BattleTypes.Side,
	sprite: SharedTypes.SpriteCharacter,
	poses: { [string]: SharedTypes.BattlePose },
	mirror: boolean,
	anchor: Part,
	foot: Attachment,
	gui: BillboardGui,
	label: ImageLabel,
	quads: { [string]: BasePart }?,
	looks: { [BasePart]: SurfaceAppearance }?,
	quadFolder: Instance?,
	shown: BasePart?,
	shadow: Part,
	blob: Decal,
	home: Vector3,
	offset: Vector3,
	moveFrom: Vector3,
	moveTo: Vector3,
	-- Where the unit means to stand (from its slot): the last move's end; a hit's recoil leaves it as it was.
	goal: Vector3,
	moveStart: number,
	moveLength: number,
	pose: string,
	poseStart: number,
	-- A swing that waits for its hit (BattleActors.windUp): the pose's clock stops here, in seconds from its start.
	poseHold: number?,
	-- The parts that follow the sprite's named points (BattleActors.point), by name.
	points: { [string]: Part }?,
	whiteUntil: number,
	blackUntil: number,
	clockAt: number,
	frozenAt: number,
	frozenUntil: number,
	jitter: number,
	seed: number,
	koAt: number?,
	breathe: boolean,
	dim: number,
	dimGoal: number,
	-- Whether it is the member of the moment, kept out of the stage's darkening (BattleActors.lift).
	lifted: boolean,
	-- A unit drawn from the cast's AnimatedImage: its player, its poses' tracks, and which pose change it plays.
	player: AnimationPlayer?,
	tracks: { [string]: string }?,
	poseSerial: number,
	playing: number,
}

return nil
