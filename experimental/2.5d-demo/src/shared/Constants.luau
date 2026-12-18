-- The names that the place and the scripts share: the attributes and tags set on instances (many of them in Studio),
-- and the folders and remotes that one module makes and another finds by name. Also the few codes and values that the
-- server and the clients, or modules far apart, must agree on.
local Constants = {
	-- A player's progress.
	CLASS_ATTRIBUTE = "Class",
	GOLD_ATTRIBUTE = "Gold",
	MATERIALS_ATTRIBUTE = "Materials",
	KEY_ITEMS_ATTRIBUTE = "KeyItems",
	GEAR_ATTRIBUTE = "Gear",
	ITEMS_ATTRIBUTE = "Items",
	QUEST_ATTRIBUTE = "Quest",
	PARTY_ATTRIBUTE = "Party",
	FIELD_PARTY_STATE_ATTRIBUTE = "FieldPartyState",

	-- Battles and the enemies in the field.
	IN_BATTLE_ATTRIBUTE = "InBattle",
	ENCOUNTER_ATTRIBUTE = "Encounter",
	SIDE_ATTRIBUTE = "Side",
	INDEX_ATTRIBUTE = "Index",
	ALERT_ATTRIBUTE = "Alert",
	CHASING_ATTRIBUTE = "Chasing",
	SPRITE_CHARACTER_ATTRIBUTE = "SpriteCharacter",

	-- Scenes and travel between them.
	TRAVELLING_ATTRIBUTE = "Travelling",
	SCENE_AREA_ATTRIBUTE = "SceneArea",
	SCENE_PREPARING_ATTRIBUTE = "ScenePreparing",
	SCENE_READY_ATTRIBUTE = "SceneReady",
	SCENE_RUNTIME_READY_ATTRIBUTE = "SceneRuntimeReady",
	SCENE_SPAWN_PLACED_ATTRIBUTE = "SceneSpawnPlaced",
	UI_PRELOADED_ATTRIBUTE = "UiPreloaded",
	ARRIVE_ATTRIBUTE = "Arrive",
	TARGET_ATTRIBUTE = "Target",
	DISPLAY_NAME_ATTRIBUTE = "DisplayName",
	SHOWCASE_ATTRIBUTE = "Showcase",

	-- The camera.
	CAMERA_BOUNDS_ATTRIBUTE = "CameraBounds",
	CAMERA_DISTANCE_ATTRIBUTE = "CameraDistance",
	CAMERA_LOOK_HEIGHT_ATTRIBUTE = "CameraLookHeight",
	CAMERA_PITCH_ATTRIBUTE = "CameraPitch",
	CAMERA_YAW_ATTRIBUTE = "CameraYaw",
	CAMERA_PROJECTION_ATTRIBUTE = "CameraProjection",
	-- The value of an area's CameraProjection that asks for the orthographic lens.
	ORTHOGRAPHIC_PROJECTION = "Orthographic",
	CAMERA_MOVES_ATTRIBUTE = "CameraMoves",
	SHAKE_SCALE_ATTRIBUTE = "ShakeScale",

	-- The look of an area and of the sprites in it.
	STYLE_ATTRIBUTE = "Style",
	STYLE_AT_ATTRIBUTE = "StyleAt",
	MOOD_ATTRIBUTE = "Mood",
	VIGNETTE_ATTRIBUTE = "Vignette",
	BAKED_CANOPY_ATTRIBUTE = "BakedCanopy",
	BAKED_FIRE_ATTRIBUTE = "BakedFire",
	SUN_ATTRIBUTE = "Sun",
	REGION_ATTRIBUTE = "Region",
	SHADOW_ALPHA_ATTRIBUTE = "ShadowAlpha",
	SOFTNESS_ATTRIBUTE = "Softness",
	BOOK_ATTRIBUTE = "Book",
	ASSET_ATTRIBUTE = "Asset",
	AXIS_Z_ATTRIBUTE = "AxisZ",
	COLOUR_SPLIT_ATTRIBUTE = "ColourSplit",
	REDUCE_FLASHES_ATTRIBUTE = "ReduceFlashes",

	-- Weather and motion.
	RAIN_ATTRIBUTE = "Rain",
	WEATHER_QUALITY_ATTRIBUTE = "WeatherQuality",
	WIND_STRENGTH_ATTRIBUTE = "WindStrength",
	DRIFT_ATTRIBUTE = "Drift",
	SPEED_ATTRIBUTE = "Speed",
	X_MIN_ATTRIBUTE = "XMin",
	X_MAX_ATTRIBUTE = "XMax",

	-- The shower the server publishes on Workspace, one attribute a field (WeatherSchedule.ATTRIBUTES).
	WEATHER_START_ATTRIBUTE = "WeatherStart",
	WEATHER_END_ATTRIBUTE = "WeatherEnd",
	WEATHER_RAMP_ATTRIBUTE = "WeatherRamp",
	WEATHER_STRENGTH_ATTRIBUTE = "WeatherStrength",
	WEATHER_WIND_X_ATTRIBUTE = "WeatherWindX",
	WEATHER_WIND_Z_ATTRIBUTE = "WeatherWindZ",

	SPRITE_CHARACTER_TAG = "SpriteCharacter",
	INTERACTABLE_TAG = "Interactable",
	PORTAL_TAG = "Portal",
	PORTAL_ARRIVAL_TAG = "PortalArrival",
	BATTLE_SLOT_TAG = "BattleSlot",
	EDIT_MARKER_TAG = "EditMarker",
	SUN_CASTER_TAG = "SunCaster",
	CLOUD_SHADOW_TAG = "CloudShadow",
	FX_LOOP_TAG = "FxLoop",
	SCROLL_TEXTURE_TAG = "ScrollTexture",

	-- Workspace.Areas holds one child for each area. An area holds its ground parts in a folder GROUND_FOLDER_NAME; an
	-- area with a battle stage holds it as BATTLE_STAGE_NAME, and the stage holds the part that the battle camera looks
	-- at as BATTLE_FOCUS_NAME.
	AREAS_FOLDER_NAME = "Areas",
	GROUND_FOLDER_NAME = "Ground",
	BATTLE_STAGE_NAME = "Battle",
	BATTLE_FOCUS_NAME = "BattleFocus",
	SPRITE_QUADS_FOLDER_NAME = "SpriteQuads",
	-- The areas that the code names, by their names under Workspace.Areas.
	AREA_NAMES = {
		STARTER_TOWN = "StarterTown",
		GREEN_HILLS = "GreenHills",
		BLACKSMITH_TOWN = "BlacksmithTown",
		PAINTED_STRIP = "PaintedStrip",
		BAKED_LIGHT_CAVE = "BakedLightCave",
	},

	-- An area with a baked canopy holds the bake as BAKED_CANOPY_NAME, and the bake holds its mask's capsules as
	-- StringValues under CANOPY_COVERAGE_NAME.
	BAKED_CANOPY_NAME = "BakedCanopy",
	CANOPY_COVERAGE_NAME = "Coverage",

	-- LookApply names each post effect in Lighting Look<Kind>; the cameras find the depth of field by its name.
	LOOK_DEPTH_OF_FIELD_NAME = "LookDepthOfField",

	-- The server makes these in ReplicatedStorage when it starts, so a client waits for them.
	BATTLE_NET_FOLDER_NAME = "BattleNet",
	BATTLE_REMOTE_NAME = "Battle",
	ADVENTURE_NET_FOLDER_NAME = "AdventureNet",
	PICK_CLASS_REMOTE_NAME = "PickClass",
	CRAFT_REMOTE_NAME = "Craft",
	PORTAL_REMOTE_NAME = "PortalNet",
	INTERACTIONS_REMOTE_NAME = "InteractionsNet",
	SHOWCASE_REMOTE_NAME = "ShowcaseNet",

	-- What a client asks of the server on the showcase's remote: (GO, an area's name) to travel to an area, or (BACK)
	-- to return to the town's spawn.
	SHOWCASE_REQUESTS = {
		GO = "go",
		BACK = "back",
	},

	-- A portal's fade to black and back, in seconds: the server sends it with an entry and waits by it, and the client
	-- fades by it when the server gives no time of its own.
	PORTAL_FADE_SECONDS = 0.35,

	-- An asset's content URI is ASSET_URI_PREFIX and the asset's id. NO_ASSET_ID is the text of an id that names no
	-- asset.
	ASSET_URI_PREFIX = "rbxassetid://",
	NO_ASSET_ID = "0",
	-- Sprites.json and Portraits.json name a sprite's battle character, where it has one, by the sprite and this.
	BATTLE_CHARACTER_SUFFIX = "_battle",
}

return Constants
