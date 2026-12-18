-- The versions of the editor, the runtime and each saved format, and the features (capabilities)
-- that this runtime supports. Add a capability only when its code and its tests exist.
return table.freeze({
	editor = "2.0.0-beta.1",
	runtime = "2.0.0-beta.2",
	schema = 4,
	project = 9,
	resource = 2,
	map = 11,
	wire = 10,
	import = 2,
	protocol = "studio2d.authoring.v3",
	dress = "studio2d.dress.v2",
	capabilities = table.freeze({ sliceArt = 1, worldTree = 1, continuousCollision = 1, characterArt = 1 }),
})
