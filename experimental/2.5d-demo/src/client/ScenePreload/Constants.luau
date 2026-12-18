local Constants = {
	-- The view's art is what stands within this many studs of the arrival along X; a part reaches half its
	-- diagonal farther.
	RANGE_STUDS = 76,
	-- The assets one request asks the provider for.
	BATCH_SIZE = 20,

	-- The attributes that name a MeshPart's SurfaceAppearance maps, where Edit stamped them.
	PRELOAD_ATTRIBUTES = { "PreloadColor", "PreloadNormal", "PreloadRoughness", "PreloadMetalness", "PreloadEmissive" },

	-- A failed asset's status when its request raised an error and the provider gave no status.
	REQUEST_ERROR_STATUS = "RequestError",
}

return Constants
