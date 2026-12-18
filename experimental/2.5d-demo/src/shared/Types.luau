-- The records that the shared modules and the JSON data modules beside them hand to the client and the server.
-- Rojo makes each JSON file a ModuleScript that returns its table; a type named after a file is that whole table.

-- What CameraFrame reads of a view: ViewConfig itself, its battle block, or a copy that a camera changes each frame.
-- Angles are in degrees. Only the field camera's copy sets `orthographic`.
export type CameraView = {
	yaw: number,
	pitch: number,
	fieldOfView: number,
	distance: number,
	orthographic: boolean?,
}

-- An area's CameraBounds along world X and Z.
export type CameraBounds = { minX: number, maxX: number, minZ: number, maxZ: number }

-- ViewConfig.json `battle`: the battle camera's wide view and its staging.
export type BattleView = CameraView & {
	about: string,
	lookHeight: number,
	swayYaw: number,
	swayPeriod: number,
	punchRate: number,
	focusRadius: number,
	farBlur: number,
	stagingAbout: string,
	turnGrow: number,
	easeIn: number,
	easeWide: number,
	menuSettle: number,
	stepOut: { number },
	dim: number,
	dimFoe: number,
	veil: number,
	veilSaturation: number,
	veilBrightness: number,
	stageDim: number,
	punchScale: number,
	foeLead: number,
	foeHold: number,
}

-- ViewConfig.json: the field camera's view.
export type ViewConfig = CameraView & {
	about: string,
	lookHeight: number,
	focusRate: number,
	battle: BattleView,
}

-- One clip of a character: its sheet (a key of Sprites.json `images`), frames along a row, and the normal map's file.
export type SpriteClip = { sheet: string, frames: number, fps: number, normal: string }

export type SpriteQuadSheet = { color: string, normal: string }

-- A lit-quad clip's source sheets, by facing (FR, BK, LS).
export type SpriteQuadClip = {
	frames: number,
	columns: number,
	rows: number,
	sheets: { [string]: SpriteQuadSheet },
}

export type SpriteQuad = { scale: number, clips: { [string]: SpriteQuadClip } }

-- The texture pack that a character's quad prefabs draw from.
export type SpriteAtlas = { color: string, normal: string, layout: string, pack: number }

export type BattleQuadCell = { column: number, frame: number, page: number, row: number }

export type BattleQuadPage = { color: string, columns: number, normal: string, rows: number }

export type BattleQuad = {
	cells: { BattleQuadCell },
	mirror: boolean,
	pages: { BattleQuadPage },
	scale: number,
}

-- One character of Sprites.json. `cell` and `foot` are art pixels, [x, y]; `facings` are the sheet's rows, top first.
-- A field character's clips are idle, walk and sometimes run; a battle character has one clip, battle. Only a
-- character with lit quads has `quad`, and only a battle character has `battleQuad`.
export type SpriteCharacter = {
	cell: { number },
	scale: number,
	foot: { number },
	studsPerPixel: number,
	facings: { string },
	lightInfluence: number,
	brightness: number,
	shadowStuds: number,
	clips: { [string]: SpriteClip },
	quad: SpriteQuad?,
	atlas: SpriteAtlas,
	battleQuad: BattleQuad?,
}

-- An uploaded sprite image. The shadow blob has an id alone.
export type SpriteImage = { id: number, hash: string?, uploadedAt: number? }

-- Sprites.json `animated`: the whole cast as one AnimatedImage.
export type AnimatedCast = { about: string, id: number, characters: { string } }

export type BakedFile = { id: number, characters: { string } }

-- Sprites.json `baked`: the party lit by a fire, a few characters a file.
export type BakedCast = { about: string, version: number, files: { [string]: BakedFile } }

export type Sprites = {
	about: string,
	player: string,
	characters: { [string]: SpriteCharacter },
	images: { [string]: SpriteImage },
	animated: AnimatedCast,
	baked: BakedCast,
}

-- Where one battle pose stands on a battle character's sheet: its row (1 is the top) and its columns in play order.
-- `impactAt` is when the blow lands, in seconds from the pose's start. `points` names points on the sprite: for each
-- name, one [x, y] for each entry of `frames`, in the cell's art pixels from its top left corner, as `foot` is.
export type BattlePose = {
	row: number,
	frames: { number },
	fps: number,
	loop: boolean?,
	impactAt: number?,
	points: { [string]: { { number } } }?,
}

export type BattlePoseSet = { mirror: boolean, poses: { [string]: BattlePose } }

export type BattlePoses = { about: string, characters: { [string]: BattlePoseSet } }

-- An uploaded image of the kit, the UI or the portraits: its asset id and the hash of the file it came from.
export type ArtImage = { id: number, hash: string }

export type KitArt = { about: string, images: { [string]: ArtImage } }

-- `slice` is a nine-slice image's centre: [left, top, right, bottom] in image pixels.
export type UiImage = { id: number, hash: string, slice: { number }? }

export type UiArt = { about: string, images: { [string]: UiImage } }

-- A field character's bust for the dialogue box. A hand-drawn bust has `drawn` (its size in art pixels) alone; one
-- cut from the sheet also has its square (`x`, `y`, `size`, in sheet pixels) and its eye line.
export type PortraitBust = {
	drawn: { number },
	eye: number?,
	size: number?,
	x: number?,
	y: number?,
}

-- A battle character's portrait: a square in sheet pixels, its eye line, and the idle frames' box.
export type PortraitCrop = {
	eye: number,
	figure: { number },
	size: number,
	x: number,
	y: number,
}

export type Portraits = {
	about: string,
	busts: { [string]: PortraitBust },
	characters: { [string]: PortraitCrop },
	emblems: { [string]: { number } },
	images: { [string]: ArtImage },
	kinds: { [string]: string },
	paint: number,
	speakers: { [string]: string },
}

export type BattleSound = { id: number, name: string, creator: string, volume: number }

export type BattleAudio = { about: string, sounds: { [string]: BattleSound } }

-- The light an effect book casts. `colour` is [r, g, b] from 0 to 255; the times are seconds on the book's clock.
export type FxLight = {
	colour: { number },
	brightness: number,
	range: number,
	fall: number,
	peak: number?,
	rise: number?,
	flicker: number?,
	rate: number?,
	up: number?,
	right: number?,
}

-- One effect flipbook of FxArt.json. `mode` is "loop" or "oneshot" and `look` is "pixel" or "soft"; `glow` names
-- another book. Only a book with frames held unevenly has `durations` (seconds, one a frame).
export type FxBook = {
	id: number,
	frames: number,
	fps: number,
	durations: { number }?,
	columns: number,
	rows: number,
	cell: { number },
	pad: number,
	scale: number,
	size: { number },
	offset: { number },
	brightness: number,
	mode: string,
	look: string,
	glow: string?,
	palette: { { number } }?,
	light: FxLight?,
	floor: boolean?,
	screen: boolean?,
}

export type FxArt = { about: string, books: { [string]: FxBook } }

-- A value of Look.json: a number, a switch, or a colour as [r, g, b] from 0 to 255.
export type LookValue = number | boolean | { number }

-- One kind's values, by the name of the property each sets on Lighting or on the kind's effect.
export type LookProperties = { [string]: LookValue }

-- The values a mood takes in a full shower: only the kinds a shower may move.
export type LookRain = {
	lighting: LookProperties,
	bloom: LookProperties,
	grade: LookProperties,
	sunRays: LookProperties,
	vignette: number,
}

-- A mood as LookApply draws it. Look.json's own moods name every kind but atmosphere and tonemap; a style may add
-- those and take another kind away (LookApply.resolve), so only the light is certain.
export type LookMood = {
	about: string?,
	lighting: LookProperties,
	bloom: LookProperties?,
	dof: LookProperties?,
	grade: LookProperties?,
	sunRays: LookProperties?,
	atmosphere: LookProperties?,
	tonemap: LookProperties?,
	vignette: number,
	rain: LookRain?,
}

-- What a style lays over a mood: values for the kinds it changes, and false for a kind it takes away.
export type LookOverride = {
	lighting: LookProperties?,
	bloom: (LookProperties | false)?,
	dof: (LookProperties | false)?,
	grade: (LookProperties | false)?,
	sunRays: (LookProperties | false)?,
	atmosphere: (LookProperties | false)?,
	tonemap: (LookProperties | false)?,
	vignette: number?,
	rain: LookRain?,
}

-- A style's overrides by mood; "*" is laid over every mood.
export type LookStyle = { overrides: { [string]: LookOverride } }

-- Look.json. `mood` names the default mood. `styles` also holds a note, `about`, beside its styles.
export type Look = {
	about: string,
	mood: string,
	moods: { [string]: LookMood },
	styles: { [string]: LookStyle | string },
	images: { vignette: number },
}

-- The image a style swaps in for a pixel image; a Decal's colour is scaled by `color3Scale`.
export type StyleImage = { id: number, color3Scale: number? }

-- What one style of Styles.json swaps on a client. `materials` and `surfaces` are paths under ReplicatedStorage,
-- `images` goes by the pixel image id each replaces, and a `vignette` of 0 keeps Look.json's.
export type Style = {
	materials: string,
	surfaces: string,
	images: { [string]: StyleImage },
	vignette: number,
	preload: { number },
}

export type Styles = { about: string, styles: { [string]: Style } }

-- How a rain streak falls: its speed down at the start, gravity and drag.
export type RainDrop = { speed: number, gravity: number, drag: number }

-- A [least, most] pair is a range a value is rolled from.
export type WeatherScheduleConfig = {
	gap: { number },
	length: { number },
	ramp: number,
	strength: { number },
}

export type WeatherWindConfig = {
	speed: { number },
	across: number,
	gust: number,
	gustPeriod: number,
}

export type WeatherClouds = { Cover: number, Density: number, Color: { number } }

export type WeatherDensity = { streaks: number, splashes: number, mist: number, overlay: number }

export type WeatherQuality = { default: number, touch: number }

export type WeatherRainSound = { id: number, name: string, creator: string, volume: number }

export type WeatherThunderClip = { id: number, name: string, creator: string }

export type WeatherThunder = {
	volume: number,
	every: { number },
	from: number,
	clips: { WeatherThunderClip },
}

export type WeatherSounds = { about: string, rain: WeatherRainSound, thunder: WeatherThunder }

export type WeatherConfig = {
	about: string,
	schedule: WeatherScheduleConfig,
	wind: WeatherWindConfig,
	drop: RainDrop,
	clouds: WeatherClouds,
	density: WeatherDensity,
	quality: WeatherQuality,
	sounds: WeatherSounds,
}

-- One shower as the server publishes it. start and finish are server times, ramp is in seconds, strength (0 to 1)
-- scales every level and the wind, and windX and windZ are the storm's wind in studs a second.
export type Shower = {
	start: number,
	finish: number,
	ramp: number,
	strength: number,
	windX: number,
	windZ: number,
}

-- The field party as the server publishes it: the leader's UserId (0 for none) and the classes that follow.
export type FieldRoster = { leader: number, followers: { string } }

-- What decides whether the followers show. The last four are attribute values as read: nil or false is unset.
export type FieldPartyContext = {
	hasLeader: boolean,
	spawnPlaced: boolean,
	alive: boolean,
	leaderBattle: unknown,
	leaderTravelling: unknown,
	viewerBattle: unknown,
	viewerTravelling: unknown,
}

-- A point of a follower trail, in studs.
export type TrailPoint = { x: number, y: number, z: number }

-- Where a follower stands on a trail, and the level direction the trail runs there.
export type TrailSample = {
	x: number,
	y: number,
	z: number,
	lookX: number,
	lookZ: number,
}

-- One entry into a scene as SceneTransit keeps it: its id, its phase (SceneTransit.PHASES) and whether the client's
-- screen is dark. The server keeps the character and its own bookkeeping on the same table.
export type SceneTransit = { id: number, phase: string, dark: boolean }

-- What the server sends a client with each kind of SceneTransit.KINDS. Every message has the entry's id. LEAVE adds
-- the area to travel to, the name of its arrival point and the fade's seconds; ARRIVE adds the area arrived in and
-- where the feet stand; CANCEL adds the reason; SYNC repeats the entry's last message and adds its phase.
export type SceneTransitMessage = {
	id: number,
	target: string?,
	arrive: string?,
	fade: number?,
	area: string?,
	at: Vector3?,
	reason: string?,
	phase: string?,
}

return nil
