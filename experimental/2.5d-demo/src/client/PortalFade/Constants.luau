-- The scene cover's names, its words, its colours and its timings.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)

local Constants = {
	-- The cover that src/first/Loading.client.luau puts up before any module loads, and its black frame. That script
	-- runs before the shared modules arrive, so it names both itself.
	COVER_SCREEN_NAME = "PortalFade",
	VEIL_NAME = "Veil",
	DISPLAY_ORDER = 100,

	-- Seconds the veil takes to lift, and to come down when the server gives no time of its own.
	FADE_SECONDS = SharedConstants.PORTAL_FADE_SECONDS,
	-- The longest each wait under the veil lasts, in seconds: for the scene's runtime, for its assets, and on the first
	-- entry for the UI's images.
	ASSET_WAIT_SECONDS = 10,
	-- The longest wait for the character and its area to arrive on this client, and how near the character must stand
	-- to where the server set it down.
	PLACE_WAIT_SECONDS = 3,
	ARRIVAL_REACH_STUDS = 8,
	-- A scene still preparing after this long says so.
	STATUS_DELAY_SECONDS = 0.75,

	-- The next destination is fetched while the player is this near a gate, looked for every GATE_CHECK_SECONDS.
	GATE_REACH_STUDS = 120,
	GATE_CHECK_SECONDS = 0.5,

	STILL_LOADING_TEXT = "The destination is still loading.",
	PREPARING_TEXT = "Preparing the scene…",
	LOAD_FAILED_TEXT = "Some scenery could not load.",
	RETRY_TEXT = "Retry",
	CONTINUE_TEXT = "Continue",

	TEXT_COLOUR = Color3.fromRGB(246, 234, 206),
	BUTTON_COLOUR = Color3.fromRGB(45, 40, 31),
}

return Constants
