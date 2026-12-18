-- How the keepers hold a texture and how a held texture is judged ready (TextureResidency's header gives the
-- measurements behind each value), and the names of the lifetimes that hold them.
local Constants = {
	-- The scopes the game holds textures under: for the session, while the player is in an area, during a battle, and
	-- while the showcase warms the lit quads.
	SCOPES = {
		SESSION = "session",
		AREA = "area",
		BATTLE = "battle",
		SHOWCASE = "showcase",
	},

	-- What made a keeper ready: its texture pack's fetch status, the client's texture memory at rest, or a wait that
	-- ran out of time.
	SIGNALS = {
		PACK = "pack",
		MEMORY = "memory",
		TIMEOUT = "timeout",
	},

	-- A sprite's keeper: one quad of its prefab, nearly clear.
	KEEPER_TRANSPARENCY = 0.999,
	-- Screen pixels of the keepers' stack inside the view.
	SLIVER_PIXELS = 8,
	-- A keeper is ready once drawn this long with its pack's status reading Success, unbroken, for SETTLED_SECONDS.
	MIN_DRAWN_SECONDS = 0.5,
	SETTLED_SECONDS = 0.5,
	-- A keeper with no pack on record is ready once the client's texture memory has not grown for this long.
	QUIET_SECONDS = 0.75,
	-- Texture memory within this many MB of its last mark counts as still.
	MEMORY_GROWTH_MB = 0.05,
	-- On a client that does not track memory, such a keeper is ready once drawn this long.
	UNTRACKED_SECONDS = 3,
	-- The longest TextureResidency.await waits, unless its caller says otherwise.
	TIMEOUT_SECONDS = 10,

	-- An image's keeper: a label this many pixels square, nearly clear, ready once it reads IsLoaded for
	-- IMAGE_LOADED_FRAMES frames.
	IMAGE_SIZE_PIXELS = 2,
	IMAGE_TRANSPARENCY = 0.97,
	IMAGE_LOADED_FRAMES = 2,
}

return Constants
