--# selene: allow(shadowing)
local Tests = {}
function Tests.run(package, helpers)
	local decode = helpers.decode
	local S, P = package.Shared, package.Plugin
	local U = require(S.Util)
	local M = require(S.Model)
	local Facts = require(S.Facts)
	local Commands = require(S.Commands)
	local Intake = require(P.Intake)
	local Pixel = require(P.PixelReader)
	local PNG = require(P.PixelPNG)
	local A = require(P.AsepriteJSON)
	local Codec = require(S.Codec)
	local Collision = require(S.Collision)

	local n, serial = 0, 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	local function refuses(fn, message)
		local ok = pcall(fn)
		check(not ok, message)
	end
	local function allocator(prefix)
		serial += 1
		return prefix .. serial
	end
	local function rgba(w, h, at)
		local image = { width = w, height = h, pixels = buffer.create(w * h * 4) }
		for y = 0, h - 1 do
			for x = 0, w - 1 do
				local i = (y * w + x) * 4
				buffer.writeu8(image.pixels, i, 140)
				buffer.writeu8(image.pixels, i + 1, 180)
				buffer.writeu8(image.pixels, i + 2, 220)
				buffer.writeu8(image.pixels, i + 3, at(x, y))
			end
		end
		return image
	end
	local function be(value)
		return string.char(
			math.floor(value / 16777216) % 256,
			math.floor(value / 65536) % 256,
			math.floor(value / 256) % 256,
			value % 256
		)
	end
	local function chunk(kind, bytes)
		return be(#bytes) .. kind .. bytes .. be(PNG.crc32(kind .. bytes))
	end
	local function png(image)
		local rows = {}
		for y = 0, image.height - 1 do
			table.insert(rows, string.char(0) .. buffer.readstring(image.pixels, y * image.width * 4, image.width * 4))
		end
		local raw = table.concat(rows)
		local z = { string.char(120, 1) }
		for i = 1, #raw, 65535 do
			local part = raw:sub(i, i + 65534)
			local len = #part
			table.insert(
				z,
				string.char(
					if i + len > #raw then 1 else 0,
					len % 256,
					math.floor(len / 256),
					bit32.bxor(len, 65535) % 256,
					math.floor(bit32.bxor(len, 65535) / 256)
				) .. part
			)
		end
		table.insert(z, be(PNG.adler32(raw)))
		return string.char(137)
			.. "PNG\r\n"
			.. string.char(26)
			.. "\n"
			.. chunk("IHDR", be(image.width) .. be(image.height) .. string.char(8, 6, 0, 0, 0))
			.. chunk("IDAT", table.concat(z))
			.. chunk("IEND", "")
	end
	local arch = rgba(16, 24, function(x, y)
		return if x < 3 or x >= 13 or y < 4 then 255 else 0
	end)
	local pixels = {
		kind = "crop",
		page = "sheet",
		rect = { x = 0, y = 0, w = 16, h = 24 },
		size = { w = 16, h = 24 },
		trim = {
			x = 0,
			y = 0,
		},
	}
	local evidence = Pixel.evidence(arch, pixels)
	check(evidence.alpha.any and not evidence.alpha.full and #evidence.hit == 2, "Arch retains separate support bases")
	check(evidence.pivot.x == 8 and evidence.pivot.y == 24, "Arch pivot is the support bottom")
	check(#Pixel.components(arch, 0) == 1, "The top joins the arch art into one independent instance")
	local specks = rgba(8, 8, function(x, y)
		return if x == 1 and y == 1 or x == 6 and y == 6 then 1 else 0
	end)
	check(#Pixel.components(specks, 0) == 2, "Alpha 1 one-pixel islands survive")
	local half = rgba(4, 4, function()
		return 128
	end)
	check(not Pixel.evidence(half, {
		kind = "crop",
		page = "sheet",
		rect = { x = 0, y = 0, w = 4, h = 4 },
		size = { w = 4, h = 4 },
		trim = {
			x = 0,
			y = 0,
		},
	}).alpha.full, "Nonzero occupancy is not full opacity")
	local patterned = rgba(20, 20, function(x, y)
		return if x % 5 >= 1 and x % 5 <= 3 and y % 5 >= 1 and y % 5 <= 3 then 255 else 0
	end)
	local grids = Pixel.grids(patterned)
	check(#grids > 0 and grids[1].occupiedCells > 0, "Gutter proposal counts occupied cells")
	refuses(function()
		Pixel.components(arch, -1)
	end, "Negative gap is refused")
	local base = M.project()
	local files = { { name = "arch.png", bytes = png(arch) } }
	local options = {
		allocate = allocator,
		decode = decode,
		settings = { mode = "objects", gap = 0, rawCollision = "suggested" },
		bindings = { ["arch.png"] = { image = "rbxassetid://123", confirmed = true } },
		probe = function(_, _, r)
			return { loaded = true, width = r.w, height = r.h }
		end,
	}
	local plan = Intake.prepare(base, files, options)
	check(plan.ready, "Bound PNG proposal is ready: " .. U.encode(plan.report.issues))
	local suffixed = false
	for key in pairs(plan.identities) do
		suffixed = suffixed or key:find("]:", 1, true) ~= nil
	end
	check(
		suffixed and table.concat(require(P.ImportJobs).members({ identities = plan.identities }), ",") == "arch.png",
		"An unfinished job names the file of an Objects import, whose cut keys end in a recipe hash"
	)
	local sliceId = next(plan.library.slices)
	check(
		sliceId and not plan.library.slices[sliceId].hit,
		"Inferred base is derived per view, not saved as painted collision"
	)
	local revision = Commands.apply(
		base,
		{ { kind = "activateImport", planId = plan.id, digest = plan.digest } },
		{ importPlans = { [plan.id] = plan } }
	)
	check(
		next(base.library.slices) == nil and revision.library.imports[plan.report.importId] ~= nil,
		"Activation is detached and creates source history"
	)
	local changed = U.copy(base)
	changed.camera = { cellsHigh = 21 }
	refuses(function()
		Commands.apply(
			changed,
			{ { kind = "activateImport", planId = plan.id, digest = plan.digest } },
			{ importPlans = { [plan.id] = plan } }
		)
	end, "Project settings invalidate an import baseline")
	local unbound =
		Intake.prepare(base, files, { allocate = allocator, decode = decode, settings = { mode = "objects", gap = 0 } })
	check(not unbound.ready, "Missing image binding preserves a useful draft")
	refuses(function()
		Commands.apply(
			base,
			{ { kind = "activateImport", planId = unbound.id, digest = unbound.digest } },
			{ importPlans = { [unbound.id] = unbound } }
		)
	end, "Unready import cannot activate")
	local tampered = U.copy(plan)
	tampered.library.slices[sliceId].name = "Edited after review"
	refuses(function()
		Commands.apply(
			base,
			{ { kind = "activateImport", planId = plan.id, digest = plan.digest } },
			{ importPlans = { [plan.id] = tampered } }
		)
	end, "Tampered import digest fails")
	local repeated = U.copy(options)
	repeated.newImportId = plan.report.importId
	repeated.identities = plan.identities
	repeated.bindings["arch.png"].confirmed = false
	local pending = Intake.prepare(base, files, repeated)
	check(next(pending.library.slices) == sliceId and not pending.ready, "Review settings retain allocated IDs")
	local old = revision.library.slices[sliceId]
	check(old.kind == "prop", "Transparent arch is a prop")
	revision = Commands.apply(revision, {
		{
			kind = "setLibraryFacts",
			ownerKind = "slice",
			id = sliceId,
			edits = {
				{ path = { "kind" }, ownership = "studio", value = { present = true, value = "prop" } },
				{ path = { "collision" }, ownership = "studio", value = { present = false } },
			},
		},
	})
	local kindKey = Facts.key("slice", sliceId, { "kind" })
	local collisionKey = Facts.key("slice", sliceId, { "collision" })
	check(
		revision.library.overrides[kindKey] and revision.library.overrides[collisionKey],
		"Equal-to-base and unset Studio intent are explicit"
	)
	local re = U.copy(options)
	re.importId = plan.report.importId
	local again = Intake.prepare(revision, files, re)
	check(
		again.ready and again.library.slices[sliceId].kind == "prop" and again.library.slices[sliceId].collision == nil,
		"Reimport preserves intentional equal and unset values"
	)
	local fileChoice = Commands.apply(revision, {
		{
			kind = "setLibraryFacts",
			ownerKind = "slice",
			id = sliceId,
			edits = {
				{ path = { "collision" }, ownership = "file" },
			},
		},
	})
	check(
		fileChoice.library.slices[sliceId].collision == "solid" and not fileChoice.library.overrides[collisionKey],
		"Use file applies accepted base and clears intent"
	)
	local split = rgba(16, 24, function(x)
		return if x < 3 or x >= 13 then 255 else 0
	end)
	local splitPlan = Intake.prepare(revision, { { name = "arch.png", bytes = png(split) } }, re)
	check(
		splitPlan.ready and splitPlan.library.slices[sliceId].removed,
		"Split tombstones the old ID when ordinal 1 is reassigned"
	)
	check(U.count(splitPlan.library.slices) == 3, "Two new split IDs plus old tombstone")
	local imported = U.copy(base)
	imported.library = splitPlan.library
	check(
		U.equal(Codec.unpack(Codec.pack(imported), decode), imported),
		"Import history and sparse exact alpha round-trip"
	)
	refuses(function()
		Intake.acquire({ { name = "../art.png", bytes = "x" } })
	end, "Parent traversal rejected")
	refuses(function()
		Intake.acquire({ { name = "./art.png", bytes = "x" }, { name = "art.png", bytes = "y" } })
	end, "Normalized duplicate names rejected")
	local frame = {
		duration = 100,
		rotated = false,
		frame = { x = 100, y = 200, w = 32, h = 32 },
		spriteSourceSize = { x = 8, y = 16, w = 32, h = 32 },
		sourceSize = { w = 64, h = 64 },
	}
	local normalized, pivot = A.normalize(frame, { bounds = { x = 12, y = 20, w = 8, h = 16 } }, nil, "sheet")
	check(
		U.equal(normalized.rect, { x = 104, y = 204, w = 8, h = 16 }) and pivot.x == 4 and pivot.y == 16,
		"Golden Aseprite trim translation"
	)
	local empty =
		A.normalize(frame, nil, { bounds = { x = 12, y = 20, w = 8, h = 16 }, pivot = { x = 3, y = 14 } }, "sheet")
	check(empty.kind == "empty" and empty.size.h == 16, "No active slice key produces a timed empty frame")
	local indices, loop = A.sequence({ from = 0, to = 2, direction = "reverse", ["repeat"] = 2 }, 3)
	check(U.equal(indices, { 3, 2, 1, 3, 2, 1 }) and loop == "once", "Finite reverse repeats expand exactly")
	refuses(function()
		A.sequence({ from = 0, to = 63, ["repeat"] = 3 }, 64)
	end, "64 times 3 frames refuses rather than truncates")
	refuses(function()
		A.sequence({ from = 0, to = 2, direction = "pingpong", ["repeat"] = 1 }, 3)
	end, "Finite pingpong profile refuses")
	refuses(function()
		A.frames({ meta = {}, frames = { ["art0.png"] = frame, ["art2.png"] = frame } })
	end, "Hash frame gaps refuse")
	local simple = {
		frame = { x = 0, y = 0, w = 16, h = 24 },
		spriteSourceSize = { x = 0, y = 0, w = 16, h = 24 },
		sourceSize = {
			w = 16,
			h = 24,
		},
		duration = 100,
	}
	local json = {
		frames = { simple },
		meta = {
			image = "arch.png",
			size = { w = 16, h = 24 },
			slices = {
				{
					name = "arch",
					keys = { { frame = 0, bounds = { x = 0, y = 0, w = 16, h = 24 } } },
					studio2d = {
						collision = "none",
					},
				},
				{ name = "arch.hit", keys = { { frame = 0, bounds = { x = 0, y = 0, w = 16, h = 24 } } } },
			},
		},
	}
	local aplan = Intake.prepare(base, { { name = "arch.json", bytes = U.encode(json) }, files[1] }, options)
	check(aplan.ready, "Root JSON resolves a sibling PNG")
	for _, s in pairs(aplan.library.slices) do
		check(s.collision == "none", "Explicit none wins after .hit metadata")
	end
	local kit = {
		format = "studio2d.kit.v1",
		sheets = {
			{
				file = "arch.png",
				size = { 16, 24 },
				cell = 8,
				sources = { { id = "piece", name = "Pattern", cells = { { 0, 0 }, { 1, 0 } } } },
				solid = { "0:2" },
			},
		},
	}
	local kplan = Intake.prepare(base, { { name = "kit.json", bytes = U.encode(kit) }, files[1] }, options)
	check(
		kplan.ready and U.count(kplan.library.sources) == 1 and U.count(kplan.library.tiles) > 0,
		"Kit normalizes sheets and patterns into the Library"
	)
	local invalid = U.copy(imported)
	invalid.library.imports.fake = U.copy(invalid.library.imports[plan.report.importId])
	refuses(function()
		M.validate(invalid)
	end, "Import identity cannot be duplicated under another ID")
	local p = Commands.apply(revision, {
		{ kind = "createMap", id = "room", name = "Room", width = 16, length = 16 },
		{
			kind = "createInstance",
			mapId = "room",
			id = "arch",
			art = { kind = "slice", slice = sliceId },
			x = 100,
			y = 100,
		},
	})
	local field = Collision.top(p, p.maps.room)
	check(field:clear(100, 88, 2.72), "Imported arch opening admits the full player body")
	check(not field:clear(93, 99, 2.72), "Imported arch support blocks the full player body")
	-- A named repack keeps identity, but all connected geometry must choose one source.
	local atlas = rgba(32, 24, function(x, y)
		return if x < 16 and (x < 3 or x >= 13 or y < 4) then 255 else 0
	end)
	local shifted = rgba(32, 24, function(x, y)
		return if x >= 16 and (x < 19 or x >= 29 or y < 4) then 255 else 0
	end)
	local sourceOptions = {
		allocate = allocator,
		decode = decode,
		settings = {
			pages = {
				["atlas.png"] = {
					mode = "rectangles",
					rectangles = { { name = "arch", x = 0, y = 0, w = 16, h = 24 } },
				},
			},
		},
		bindings = { ["atlas.png"] = { image = "rbxassetid://123", confirmed = true } },
		probe = options.probe,
	}
	local original = Intake.prepare(base, { { name = "atlas.png", bytes = png(atlas) } }, sourceOptions)
	check(original.ready, "Named manual cuts form a valid source")
	local oldProject = U.copy(base)
	oldProject.library = original.library
	local pageId = next(original.library.pages)
	local namedId = next(original.library.slices)
	local packOptions = U.copy(sourceOptions)
	packOptions.importId = original.report.importId
	packOptions.settings.pages["atlas.png"].rectangles[1].x = 16
	packOptions.bindings["atlas.png"].image = "rbxassetid://124"
	packOptions.choices = { [Facts.key("page", pageId, { "image" })] = "studio" }
	local packed = Intake.prepare(oldProject, { { name = "atlas.png", bytes = png(shifted) } }, packOptions)
	check(
		not packed.ready and packed.report.geometryGroups[1].mixed,
		"Old image plus a valid-sized new crop is refused"
	)
	check(packed.library.slices[namedId].pixels.rect.x == 16, "Named repacking retains the stable slice ID")
	local choices = {}
	for _, group in ipairs(packed.report.geometryGroups) do
		for _, key in ipairs(group.keys) do
			choices[key] = "file"
		end
	end
	packOptions.choices = choices
	local allFile = Intake.prepare(oldProject, { { name = "atlas.png", bytes = png(shifted) } }, packOptions)
	check(
		allFile.ready
			and allFile.library.pages[pageId].image == "rbxassetid://124"
			and allFile.library.slices[namedId].pixels.rect.x == 16,
		"Taking the complete file geometry resolves the mismatch"
	)
	for key in pairs(choices) do
		choices[key] = "studio"
	end
	packOptions.choices = choices
	local allStudio = Intake.prepare(oldProject, { { name = "atlas.png", bytes = png(shifted) } }, packOptions)
	check(
		allStudio.ready
			and allStudio.library.pages[pageId].image == "rbxassetid://123"
			and U.equal(allStudio.library.slices[namedId].pixels, oldProject.library.slices[namedId].pixels),
		"Keeping the complete Studio geometry preserves the old crop and binding"
	)
	check(
		allStudio.library.overrides[Facts.key("slice", namedId, { "pixels" })]
			and allStudio.library.imports[original.report.importId].base[Facts.key("slice", namedId, { "pixels" })].value.rect.x
				== 16,
		"Geometry pinning and the reviewed new source base have distinct owners"
	)
	local absentOptions = U.copy(sourceOptions)
	absentOptions.newImportId = original.report.importId
	absentOptions.identities = original.identities
	absentOptions.choices = {}
	for _, group in ipairs(original.report.geometryGroups) do
		for _, key in ipairs(group.keys) do
			absentOptions.choices[key] = "studio"
		end
	end
	local absent = Intake.prepare(base, { { name = "atlas.png", bytes = png(atlas) } }, absentOptions)
	check(not absent.ready, "First-import Keep Studio has no previous geometry and stays a draft")
	check(not absent.library.slices[namedId].pixels, "First-import Keep Studio cannot silently retain file pixels")
	-- Manual collision persists through reconstruction; inferred facts remain distinguishable.
	local manualOptions = U.copy(sourceOptions)
	manualOptions.settings.pages["atlas.png"].rectangles[1].facts = {
		collision = "solid",
		hit = {
			{ shape = "rect", offset = { x = 1.5, y = 12 }, size = { w = 3, h = 24 } },
			{
				shape = "rect",
				offset = { x = 14.5, y = 12 },
				size = { w = 3, h = 24 },
			},
		},
	}
	local manual = Intake.prepare(base, { { name = "atlas.png", bytes = png(atlas) } }, manualOptions)
	check(manual.ready, "Manual compound collision is valid")
	local manualSource = manual.library.imports[manual.report.importId]
	local manualId = next(manual.library.slices)
	local cuts = Intake.savedCuts(manualSource, "atlas.png")
	check(
		#cuts == 1 and #cuts[1].facts.hit == 2 and cuts[1].facts.collision == "solid",
		"Saved cuts reconstruct explicit manual collision"
	)
	check(
		manualSource.settings.pages["atlas.png"].rectangles == nil,
		"Manual rectangles are stored only in source bases"
	)
	check(
		manualSource.readers[Facts.key("slice", manualId, { "pixels" })] == "manual"
			and manualSource.readers[Facts.key("slice", manualId, { "hit" })] == "manual"
			and manualSource.readers[Facts.key("slice", manualId, { "kind" })] == "pixels",
		"Review labels manual geometry and pixel guesses accurately"
	)
	local manualProject = U.copy(base)
	manualProject.library = manual.library
	local savedOptions = { allocate = allocator, decode = decode, importId = manual.report.importId }
	local reconstructed = Intake.prepare(manualProject, { { name = "atlas.png", bytes = png(atlas) } }, savedOptions)
	check(
		reconstructed.ready and U.equal(reconstructed.library.slices[manualId].hit, manual.library.slices[manualId].hit),
		"Same-file reimport preserves manual shape facts with no second settings copy"
	)
	local collisionOptions = U.copy(sourceOptions)
	collisionOptions.settings.collisionImages = { ["atlas.png"] = "collision.png" }
	local collisionImage = rgba(32, 24, function(x)
		return if x < 3 or x >= 13 and x < 16 then 255 else 0
	end)
	local painted = Intake.prepare(
		base,
		{ { name = "atlas.png", bytes = png(atlas) }, { name = "collision.png", bytes = png(collisionImage) } },
		collisionOptions
	)
	local paintedId = next(painted.library.slices)
	local paintedSource = painted.library.imports[painted.report.importId]
	check(
		painted.ready and #painted.library.slices[paintedId].hit == 2 and U.count(painted.library.pages) == 1,
		"Collision PNG creates separate supports and is never an art page"
	)
	check(
		paintedSource.readers[Facts.key("slice", paintedId, { "hit" })] == "collision image",
		"Painted geometry has the collision-image reader label"
	)
	-- Qualified members with the same basename cannot share mutable page identity.
	local qualifiedOptions = {
		allocate = allocator,
		decode = decode,
		settings = { mode = "objects", gap = 0 },
		bindings = {
			["inside/arch.png"] = { image = "rbxassetid://123", confirmed = true },
			["outside/arch.png"] = { image = "rbxassetid://124", confirmed = true },
		},
		probe = options.probe,
	}
	local qualified = Intake.prepare(
		base,
		{ { name = "inside/arch.png", bytes = files[1].bytes }, { name = "outside/arch.png", bytes = files[1].bytes } },
		qualifiedOptions
	)
	check(
		qualified.ready and U.count(qualified.library.pages) == 2 and U.count(qualified.library.slices) == 2,
		"Equal bytes and basenames in different source folders retain distinct definitions"
	)
	-- Timed empties use the last valid slice size/pivot, including changing keys.
	local samples = A.samples({ simple, simple, simple }, {
		{ frame = 0, bounds = { x = 0, y = 0, w = 8, h = 16 }, pivot = { x = 4, y = 16 } },
		{ frame = 1, bounds = { x = 0, y = 0, w = 12, h = 20 }, pivot = { x = 6, y = 19 } },
		{ frame = 2, bounds = { x = 0, y = 0, w = 0, h = 0 } },
	}, "sheet")
	check(
		samples[3].pixels.kind == "empty" and samples[3].pixels.size.w == 12 and samples[3].pivot.y == 19,
		"Blank key retains its preceding valid registration"
	)
	local late = A.samples(
		{ simple, simple },
		{ { frame = 1, bounds = { x = 0, y = 0, w = 12, h = 20 }, pivot = { x = 6, y = 19 } } },
		"sheet"
	)
	check(
		late[1].pixels.kind == "empty" and late[1].pixels.size.h == 20,
		"Blank before the first key uses the first available registration"
	)
	local mappedJSON = U.copy(json)
	mappedJSON.meta.frameTags = { { name = "Idle facing", from = 0, to = 0 } }
	local mappingOptions = U.copy(options)
	mappingOptions.settings.characters =
		{ ["arch.json"] = { { name = "Test actor", slice = "arch", clips = { idle = { down = "Idle facing" } } } } }
	local mapped =
		Intake.prepare(base, { { name = "arch.json", bytes = U.encode(mappedJSON) }, files[1] }, mappingOptions)
	check(
		mapped.ready and U.count(mapped.library.characters) == 1,
		"Explicit character mapping supports omitted size/pivot"
	)
	local character = mapped.library.characters[next(mapped.library.characters)]
	check(
		character.size.w == 16 and character.pivot.y == 24 and character.clips.idle.facings.down,
		"Character mapping uses its source registration and explicit facing"
	)
	local metadataSource = mapped.library.imports[mapped.report.importId]
	local metadataFound = false
	for key, reader in pairs(metadataSource.readers) do
		if reader == "metadata" and Facts.parse(key)[3] == "collision" then
			metadataFound = true
		end
	end
	check(metadataFound, "Aseprite metadata retains provenance after frame/owner cloning")
	local variantKit = {
		format = "studio2d.kit.v1",
		characters = {
			{
				name = "Actor",
				size = { 16, 24 },
				states = {
					idle = {
						south = {
							durations = { 100 },
							variants = {
								red = { sheet = "red.png", frames = { { 0, 0, 16, 24 } } },
								blue = { sheet = "blue.png", frames = { { 0, 0, 16, 24 } } },
							},
						},
					},
				},
			},
		},
	}
	local kitFiles = {
		{ name = "kit.json", bytes = U.encode(variantKit) },
		{ name = "red.png", bytes = files[1].bytes },
		{ name = "blue.png", bytes = files[1].bytes },
	}
	local variantOptions = {
		allocate = allocator,
		decode = decode,
		probe = options.probe,
		bindings = { ["blue.png"] = { image = "rbxassetid://123", confirmed = true } },
	}
	local unmapped = Intake.prepare(base, kitFiles, variantOptions)
	check(not unmapped.ready, "Ambiguous kit facing/variant requires a review choice")
	variantOptions.settings = {
		kit = {
			characters = { Actor = { facings = { south = "down" }, variants = {
				idle = { south = "blue" },
			} } },
		},
	}
	local variant = Intake.prepare(base, kitFiles, variantOptions)
	check(
		variant.ready
			and U.count(variant.library.characters) == 1
			and U.count(variant.library.pages) == 1
			and U.count(variant.library.slices) == 1,
		"Per-track kit variant consumes unused files without importing them as props"
	)
	check(
		next(variant.library.characters[next(variant.library.characters)].clips.idle.facings) == "down",
		"Kit facing comes from the explicit mapping"
	)
	do
		local Review = require(S.CutReview)
		local originalProject = M.project()
		originalProject.library = U.copy(plan.library)
		local pageId = originalProject.library.slices[sliceId].pixels.page
		local cut = Review.new(originalProject, pageId)
		local index
		for i, r in ipairs(cut.cuts) do
			if r.id == sliceId then
				index = i
			end
		end
		local r = cut.cuts[index]
		local split = Review.edit(cut, { [index] = true }, "split-y", r.y + 1, allocator)
		local project = M.project()
		project.library = split.library
		check(
			U.equal(project.library.imports, originalProject.library.imports),
			"Studio splitting never rewrites source history"
		)
		local opts = U.copy(options)
		opts.importId = plan.report.importId
		local same = Intake.prepare(project, files, opts)
		check(
			same.ready and same.library.slices[sliceId].removed,
			"Unchanged reimport preserves explicit Studio retirement: " .. U.encode(same.report.issues)
		)
		local manualId = split.cuts[1].id
		check(
			same.library.slices[manualId] ~= nil
				and not same.library.imports[opts.importId].base[Facts.key("slice", manualId, { "pixels" })],
			"Manual cuts survive reimport without invented source bases"
		)
		opts.bindings["arch.png"].image = "rbxassetid://124"
		local rebound = Intake.prepare(project, files, opts)
		check(not rebound.ready, "A same-size rebind still requires manual-cut geometry review")
		opts.choices = {}
		for _, group in ipairs(rebound.report.geometryGroups) do
			for _, key in ipairs(group.keys) do
				opts.choices[key] = "file"
			end
		end
		local reviewed = Intake.prepare(project, files, opts)
		check(
			reviewed.ready,
			"Explicit complete geometry review can accept manual cuts on a rebound page: "
				.. U.encode(reviewed.report.issues)
		)
		check(
			not reviewed.library.imports[opts.importId].base[Facts.key("slice", manualId, { "alpha" })],
			"Fresh manual-cut evidence has no fabricated source base"
		)
		local smaller = { { name = "arch.png", bytes = png(rgba(8, 8, function()
			return 255
		end)) } }
		local keepOptions = U.copy(opts)
		keepOptions.bindings = {}
		keepOptions.choices = {}
		local shrinking = Intake.prepare(project, smaller, keepOptions)
		for _, group in ipairs(shrinking.report.geometryGroups) do
			for _, key in ipairs(group.keys) do
				keepOptions.choices[key] = "studio"
			end
		end
		local kept = Intake.prepare(project, smaller, keepOptions)
		check(
			kept.ready
				and U.equal(kept.library.pages[pageId], project.library.pages[pageId])
				and U.equal(kept.library.slices[manualId], project.library.slices[manualId]),
			"Keep Studio retains valid old manual cuts when a new source shrinks: " .. U.encode(kept.report.issues)
		)
		local unknown = U.copy(originalProject)
		unknown.library.slices[sliceId].alpha = nil
		unknown.library.imports[opts.importId].base[Facts.key("slice", sliceId, { "alpha" })] = nil
		unknown.library.imports[opts.importId].readers[Facts.key("slice", sliceId, { "alpha" })] = nil
		local uncertain = Review.new(unknown, pageId)
		for i, item in ipairs(uncertain.cuts) do
			if item.id == sliceId then
				index = i
			end
		end
		local resized = Review.edit(
			uncertain,
			{ [index] = true },
			"resize",
			{ x = r.x, y = r.y, w = r.w, h = r.h - 1 },
			allocator
		)
		check(
			resized.library.slices[sliceId].alpha == nil,
			"Unknown imported alpha permits editing without inventing evidence/history"
		)
	end
	return n
end
return Tests
