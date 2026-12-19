# AnimationEvents

The **AnimationEvents** module is for any creator who wants to hook up points along a character animation timeline to events, dynamically through scripting without owning or even touching animation files.

- Easily update your game to make all characters (yours and other players') emit accurate footstep, landing, swimming, and climbing sounds. Less than a minute to get most games up-and-running!
- Get **real** character animation audio and dump the looping `RbxCharacterSounds` tracks that never change in speed, volume, or by material.
- Footsteps and ladder touches match the actual material they touch, or any part can have an override attribute associated with an audio asset (43 materials are supported, each with a publicly-accessible audio clip). Or hook up your own audio clips by ID!
- Don't own the animations or don't want to edit animation tracks? No need to! The module picks up tracks by name, and you just define via scripting where along those tracks you want to fire events.

Source project for https://www.youtube.com/watch?v=B3bZHRfnwdo

## Setup

1. Download and open `AnimationEvents.rbxl` in Studio. If you use [Rojo](https://rojo.space), clone this repository, `cd` into the `animation-events` folder, run `rojo serve` in the terminal, open the place file, and connect to Rojo.

2. In the data model, 3 parent scripts and a few supporting scripts support animation events and audio configurations. You can copy these scripts into the same locations within your own project:

   - `ReplicatedStorage`/`AnimEventsModule` along with its `AudioConfig`, `AudioEvents`, `DebugOutput`, and `Types` child scripts.
   - `ServerScriptService`/`AnimEventsSetup`
   - `StarterPlayer`/`StarterPlayerScripts`/`ClientAnimEvents`
   
3. Within `AnimEventsModule`, one `TrackedAnimations` table defines which animations are connected. Animations are associated by either:

   - An `Animation.Name` (`RunAnim`, `ClimbAnim`, `Swim`, `SwimIdle`, etc.) and the default ID used by each character's `Animate` script.
   - Known animation IDs if you want to track specific animations running through the character's `Animator`. No `defaultID` is needed.

	```lua
	local TrackedAnimations: { [string]: AnimDefinition } = {
		RunAnim = {
			defaultID = "10921261968",
			events = {

			},
		},
		["10921257536"] = {
			events = {

			},
		},
		Swim = {
			defaultID = "10921264784",
			events = {

			},
		},
		SwimIdle = {
			defaultID = "10921265698",
			events = {

			},
		},
	```

4. For each track, the `events` table contains any number of timed events across the animation's timespan: At the minimum, you set:

   - `trackTime` — An exact time in seconds from the start of the track's loop.
   - `eventName` — String name checked as an identity for the event when it's processed.
   - `eventParam` — For finer event identity such as a body part name, commonly used to raycast from for material detection.

	```lua
	local TrackedAnimations: { [string]: AnimDefinition } = {
		RunAnim = {
			defaultID = "10921261968",
			events = {
				{ trackTime = 0.18, eventName = "FootStep", eventParam = "LeftFoot" },
				{ trackTime = 0.4925, eventName = "FootStep", eventParam = "RightFoot" },
			},
		},
		ClimbAnim = {
			defaultID = "10921257536",
			events = {
				{ trackTime = 0.43, eventName = "LadderGrip", raycast = "Forward" },
				{ trackTime = 1.2, eventName = "LadderGrip", raycast = "Forward" },
			},
		},
		Swim = {
			defaultID = "10921264784",
			events = {
				{ trackTime = 0.13, eventName = "SwimStrokeDeep", raycast = "None" },
				{ trackTime = 0.3, eventName = "SwimStrokeDeep", raycast = "None" },
				{ trackTime = 1.23, eventName = "SwimStrokeDeep", raycast = "None" },
				{ trackTime = 1.4, eventName = "SwimStrokeDeep", raycast = "None" },
			},
		},
	```
	> [!WARNING]
	> `trackTime` must be shorter than the animation that actually plays. The default times fit the default R15 animations, but a different animation pack or your custom animations may need different times.

	The following events are built into the module via `eventName` strings and are processed in `AudioEvents.playAudio()`:

	| Event | Fired by | Sound Chosen by | Volume & Extras |
	|---|---|---|---|
	| `FootStep` | `RunAnim` | Material below foot | Silent below `MIN_MOVE_SPEED` (default `2`); volume fades from zero at `MIN_MOVE_SPEED` to full at `16`. Playback speed randomized slightly for subtle variation in consecutive steps. |
	| `LadderGrip` | `ClimbAnim` | Surface in front of gripping hand | Silent below `MIN_MOVE_SPEED`, louder at faster climb speeds. Playback speed randomized slightly for subtle variation in consecutive grips. |
	| `SwimStrokeDeep` | `Swim` | Event name | Louder at faster swim speeds and additionally scaled from 100% at the surface to 25% at 40+ studs deep. Lower pitch and more reverb with depth. |
	| `SwimStrokeIdle` | `SwimIdle` | Event name | Scaled from 100% at the surface to 25% at 40 studs deep. Lower pitch with depth. |
	| `Landed` | The humanoid's `Landed` state | Material below character's primary part | 125% at 20 studs per second, up to 300% at 100 studs. Adds `HeavyHit` reverb when over 20 studs/second. |

	> [!NOTE]
	> Any other event name plays its clip at normal volume with no variation; add a logical branch in `AudioEvents.playAudio()` to give it rules.

5. The `AudioConfig` module lets you define which materials or [override attributes](#material-overrides) to associate with which audio clips. For example, the `Wood` and `WoodPlanks` materials play a hollow wooden sound, while the `Snow` and `Glacier` materials play a scrunching snow sound. The same name across entries adds randomly picked variants.

	```lua
	local EventClips: { CustomAudioClip } = {
		{ names = { "Default", "Plastic", "SmoothPlastic", "Cardboard" }, assetID = "rbxassetid://79904289505719", volume = 1 },
		{ names = { "Grass", "LeafyGrass" }, assetID = "rbxassetid://108760107967616", volume = 1 },
		{ names = { "Grass", "LeafyGrass" }, assetID = "rbxassetid://106764860248474", volume = 1 },
		{ names = { "DiamondPlate", "Metal", "CorrodedMetal" }, assetID = "rbxassetid://91959994591493", volume = 0.9 },
		{ names = { "DiamondPlate", "Metal", "CorrodedMetal" }, assetID = "rbxassetid://116595096195371", volume = 0.9 },
		{ names = { "Asphalt", "Concrete", "Pavement", "Basalt", "Brick", "Rock", "Cobblestone", "Plaster", "Sandstone", "Slate", }, assetID = "rbxassetid://138692681617592", volume = 1 },
		{ names = { "Ice", "Ground", "Pebble", "Salt", "CrackedLava" }, assetID = "rbxassetid://124012589309060", volume = 1, playbackRange = NumberRange.new(0.2, 2) },
		{ names = { "Water" }, assetID = "rbxassetid://117763105452891", volume = 1 },
		{ names = { "Water" }, assetID = "rbxassetid://103594543163549", volume = 1 },
		{ names = { "CeramicTiles", "Marble", "Limestone", "Granite" }, assetID = "rbxassetid://76506465273589", volume = 1 },
		{ names = { "Wood", "WoodPlanks" }, assetID = "rbxassetid://107226717181298", volume = 1 },
		{ names = { "Carpet", "Fabric", "Leather" }, assetID = "rbxassetid://105399368316861", volume = 0.25 },
		{ names = { "Sand" }, assetID = "rbxassetid://121306005890533", volume = 0.25 },
		{ names = { "Rubber", "RoofShingles" }, assetID = "rbxassetid://89341933581397", volume = 1 },
		{ names = { "Snow", "Glacier" }, assetID = "rbxassetid://140359155945740", volume = 1 },
		{ names = { "Foil" }, assetID = "rbxassetid://76787741706449", volume = 1 },
		{ names = { "ClayRoofTiles" }, assetID = "rbxassetid://74644796173271", volume = 1 },
		{ names = { "Glass", "Neon" }, assetID = "rbxassetid://109220172067390", volume = 1 },
		{ names = { "Mud" }, assetID = "rbxassetid://116970587673183", volume = 1 },
		{ names = { "MoltenLava", "ToxicWaste" }, assetID = "rbxassetid://83771761625402", volume = 1 },
		{ names = { "Cheese" }, assetID = "rbxassetid://72506831188173", volume = 1 },
		{ names = { "MetalClink", "CustomPlastic" }, assetID = "rbxassetid://119260182163220", volume = 1 },
		{ names = { "SwimStrokeIdle", "SwimStrokeDeep" }, assetID = "rbxassetid://91865701164224", volume = 1 },
		{ names = { "SwimStrokeIdle", "SwimStrokeDeep" }, assetID = "rbxassetid://80288016185710", volume = 1 },
	}
	```

	> [!WARNING]
	> Make sure your game can use every audio asset in `AudioConfig`, as a clip that fails to load logs one warning at startup and its events stay silent.

6. The `AnimEventsSetup` server script prepares each player character by adding an `AudioEmitter`, an `EmitterPointer` value that points to it, and the `AnimEventsCharacter` tag. Each client then watches every tagged character and plays their sounds locally (nothing is sent over the network).

	```lua
		-- Create AudioEmitter to receive custom audio clip playbacks
		local audioEmitter = Instance.new("AudioEmitter")
		audioEmitter.DistanceAttenuationMode = Enum.DistanceAttenuationMode.InverseTapered
		audioEmitter.DistanceAttenuationBounds = NumberRange.new(4, 300)
		audioEmitter.AcousticSimulationEnabled = true
		audioEmitter.Parent = root

		-- Create ObjectValue as consistent pointer to the emitter
		local objectVal = Instance.new("ObjectValue")
		objectVal.Value = audioEmitter
		objectVal.Name = "EmitterPointer"
		objectVal.Parent = character

		-- IMPORTANT: Tag character model for animation event tracking
		CollectionService:AddTag(character, "AnimEventsCharacter")
	end
	```

## Material Overrides

Material overrides are easily managed through **attributes** assigned to any part. For instance, tiles on a disco dance floor can be marked as `DanceTile[Color]` and footsteps on those tiles will play that override's audio clip, even if the tile's material is `Neon` or any other.

```lua
local EventClips: { CustomAudioClip } = {
	{ names = { "DanceTileMagenta" }, assetID = "rbxassetid://82997506274036", volume = 1 },
	{ names = { "DanceTileRed" }, assetID = "rbxassetid://129926969777631", volume = 1 },
	{ names = { "DanceTileOrange" }, assetID = "rbxassetid://75611208767991", volume = 1 },
	{ names = { "DanceTileYellow" }, assetID = "rbxassetid://132162511486883", volume = 1 },
	{ names = { "DanceTileLime" }, assetID = "rbxassetid://79287112082840", volume = 1 },
	{ names = { "DanceTileGreen" }, assetID = "rbxassetid://72082059573385", volume = 1 },
	{ names = { "DanceTileBlue" }, assetID = "rbxassetid://97173423466581", volume = 1 },
	{ names = { "DanceTilePurple" }, assetID = "rbxassetid://137226914731664", volume = 1 },
}
```
## Default Character Sounds

The `SILENCED` table in `ClientAnimEvents` lists the default `RbxCharacterSounds` to mute, by default `Running`, `Landing`, `Climbing`, and `Swimming`. If you remove an animation track that the `AnimEventsModule` handles, such as `ClimbAnim`, remove its respective default `RbxCharacterSounds` track name from `SILENCED` as well, or that action will make no sound at all.

```lua
local SILENCED = { "Running", "Landing", "Climbing", "Swimming" } -- Default character sounds to silence
```

## Reverb Templates

`ReverbTemplates` in the `AudioConfig` script holds `AudioReverb` settings, including two custom (`Neutral`, `HeavyHit`) and 23 templates based on FMOD presets. `ENVIRONMENTAL_REVERB` at the top of the `ClientAnimEvents` script sets a reverb on everything the player hears, not only this module's sounds. It defaults to `Neutral` which is effectively off.

## Debug Output

A boolean `AnimEventsDebugOutput` attribute exists on `Workspace` with a default of `false`. Setting it to `true` during runtime or near the top of the `AnimEventsSetup` script outputs various debugging messages, such as which characters are being tracked, why an event stayed silent, etc.

## Catches

- Animation IDs are read once, when a client starts watching the character. This happens at spawn **or** when the character streams in. Animations swapped later are not picked up until then.
- A material name or `OverrideMaterial` attribute value with no associated audio clip in `EventClips` plays the `Default` audio clip. An event with `raycast = "None"` and no clip for its `eventName` is silent.
- For events that use raycasting, such as `FootStep` and `LadderGrip`, rays ignore terrain water and the character itself. A `"Down"` ray is 10 studs long and starts 1 stud above the `eventParam` part (or the character's primary part). A `"Forward"` ray is 4 studs long and starts 1 stud behind the `eventParam` part or primary part. If a ray hits nothing, the event is silent.
- A character part specified in `eventParam`, such as `LeftFoot`, must be a direct child of the character. If the part does not exist, the character's primary part is used.
- Audio events for distant characters are skipped to improve performance. An event that would be nearly inaudible to the listener is not played. `AUDIBILITY_THRESHOLD` sets this limit.
- A `MaterialVariant` without its own `EventClips` entry does not fall back to its base material's sound. Add desired `MaterialVariant` names to the `EventClips` table setup.
- A material variant applied through a base material override, or on terrain, is not detected. The base material name is used.
- Ladders need something to hit. The sample ladders carry an invisible `QueryPart` across the climbing face with `OverrideMaterial` set to `MetalClink`.
- Very short looped tracks under about 0.5 seconds are unreliable. They can be misread as playing backward when they start.
- The defaults are tuned for R15, and R6 only partly works. Footsteps and landings play, but swimming is silent (R6 has no swim animations), ladders play only one of the two grips, and every sound emits from the character's head because R6 has no `LeftFoot`, `RightFoot`, or `UpperTorso` parts and its primary part is `Head`. Footsteps can also play underwater near a floor, because R6 keeps its `WalkAnim` animation playing while swimming and its ID is shared by `RunAnim`.