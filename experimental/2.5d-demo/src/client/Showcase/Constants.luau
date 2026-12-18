-- The showcase's lights, areas and keys, and the words it shows. The tour panel (Tour/Constants) lists the same
-- lights and areas.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)

local AREAS = SharedConstants.AREA_NAMES
local REQUESTS = SharedConstants.SHOWCASE_REQUESTS

-- How every sprite is lit: an unlit billboard, baked light, lit quads, and lit quads held ready under a cover first.
local MODES = {
	UNLIT = "unlit",
	BAKED = "baked",
	QUADS = "quads",
	WARMED = "warmed",
}

-- What a key asks of the server: the request and, with GO, the area's name.
type Travel = { kind: string, area: string? }

local TRAVEL_KEYS: { [Enum.KeyCode]: Travel } = {
	[Enum.KeyCode.Seven] = { kind = REQUESTS.GO, area = AREAS.PAINTED_STRIP },
	[Enum.KeyCode.Eight] = { kind = REQUESTS.GO, area = AREAS.BAKED_LIGHT_CAVE },
	[Enum.KeyCode.Nine] = { kind = REQUESTS.BACK },
}

local Constants = {
	MODES = MODES,
	-- Key 0's order; the game starts on DEFAULT_MODE. Each press names the mode on screen for a moment.
	MODE_ORDER = { MODES.UNLIT, MODES.BAKED, MODES.QUADS, MODES.WARMED },
	DEFAULT_MODE = MODES.BAKED,
	MODE_NAMES = {
		[MODES.UNLIT] = "Billboard",
		[MODES.BAKED] = "Baked light (AnimatedImage)",
		[MODES.QUADS] = "Lit quads",
		[MODES.WARMED] = "Lit quads, warmed",
	},

	-- The key that steps the modes, and the keys that travel.
	MODE_KEY = Enum.KeyCode.Zero,
	TRAVEL_KEYS = TRAVEL_KEYS,

	-- The caption stays this long, over the world at this stroke.
	CAPTION_SECONDS = 2.5,
	CAPTION_STROKE_TRANSPARENCY = 0.4,
	CAPTION_DISPLAY_ORDER = 50,

	-- The warm's cover: over every other screen, with the seconds it has stood, then what it holds for
	-- WARMED_REPORT_SECONDS before it lifts.
	COVER_DISPLAY_ORDER = 150,
	WARMING_TEXT = "Warming lit quads…",
	WARMING_PROGRESS_FORMAT = "Warming lit quads… %.1f s",
	WARMED_REPORT_FORMAT = "Holding %d textures, ready in %.2f s; each stays loaded",
	WARMED_REPORT_SECONDS = 1.5,
}

return Constants
