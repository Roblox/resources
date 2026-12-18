--# selene: allow(shadowing)
local Tests = {}
function Tests.run(package, helpers)
	local U = require(package.Shared.Util)
	local M = require(package.Shared.Model)
	local Commands = require(package.Shared.Commands)
	local Facts = require(package.Shared.Facts)
	local PNG = require(package.Plugin.PixelPNG)
	local Intake = require(package.Plugin.Intake)
	local Pixel = require(package.Plugin.PixelReader)
	local n, serial = 0, 0
	local failures = {}
	local function check(ok, message)
		n += 1
		if not ok then
			table.insert(failures, message)
		end
	end
	local function allocate(prefix)
		serial += 1
		return prefix .. serial
	end
	local function rgba(w, h, alpha)
		local image = { width = w, height = h, pixels = buffer.create(w * h * 4) }
		for y = 0, h - 1 do
			for x = 0, w - 1 do
				local i = (y * w + x) * 4
				buffer.writeu8(image.pixels, i, 64)
				buffer.writeu8(image.pixels, i + 1, 170)
				buffer.writeu8(image.pixels, i + 2, 90)
				buffer.writeu8(image.pixels, i + 3, alpha(x, y))
			end
		end
		return image
	end
	local function be(v)
		return string.char(
			math.floor(v / 16777216) % 256,
			math.floor(v / 65536) % 256,
			math.floor(v / 256) % 256,
			v % 256
		)
	end
	local function chunk(k, v)
		return be(#v) .. k .. v .. be(PNG.crc32(k .. v))
	end
	local function png(image)
		local rows = {}
		for y = 0, image.height - 1 do
			table.insert(rows, "\0" .. buffer.readstring(image.pixels, y * image.width * 4, image.width * 4))
		end
		local raw = table.concat(rows)
		local z = { string.char(120, 1) }
		for i = 1, #raw, 65535 do
			local part = raw:sub(i, i + 65534)
			local size, inverse = #part, bit32.bxor(#part, 65535)
			table.insert(
				z,
				string.char(
					if i + size > #raw then 1 else 0,
					size % 256,
					math.floor(size / 256),
					inverse % 256,
					math.floor(inverse / 256)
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
	local function options(settings)
		return {
			allocate = allocate,
			decode = helpers.decode,
			settings = settings,
			bindings = { ["trees.png"] = { image = "rbxassetid://123", confirmed = true } },
			probe = function(_, _, rect)
				return { loaded = true, width = rect.w, height = rect.h, pixelsMatch = true }
			end,
		}
	end
	local base = M.project()
	local overflow = rgba(32, 8, function(x, y)
		return if y == 0 or x % 6 == 1 then 255 else 0
	end)
	local bareFiles = { { name = "trees.png", bytes = png(overflow) } }
	local initial = options({})
	initial.requireIntent = true
	local choose = Intake.prepare(base, bareFiles, initial)
	check(
		not next(choose.library.slices) and not next(choose.library.tiles),
		"Initial review asks for intent before segmenting bare art"
	)
	check(not choose.report.upload.ready, "An unchosen page cannot silently publish a default segmentation")
	local bare = Intake.prepare(base, bareFiles, options({ mode = "objects", gap = 0 }))
	check(bare.ready, "Explicitly noncolliding bare art must not be blocked by a guessed five-shape base")
	check(bare.library.slices[next(bare.library.slices)].collision == "none", "Bare art starts with visible None")
	do
		-- Real Intake/Jobs/Transactions integration; only external storage and upload I/O are doubled.
		local Controller = require(package.Plugin.Controller)
		local Jobs = require(package.Plugin.ImportJobs)
		local Transactions = require(package.Shared.Transactions)
		local Codec = require(package.Shared.Codec)
		local entries, commits, queued = Codec.pack(base, true), 0, nil
		local adapter = {}
		function adapter:read()
			return U.copy(entries), "project-root"
		end
		function adapter:commit(plan)
			entries, commits = U.copy(plan.after), commits + 1
		end
		local c = setmetatable({
			mode = "Edit",
			importDrafts = {},
			importPlans = {},
			listeners = {},
			upload = {},
			uploadCreator = { type = "User", id = 1 },
		}, Controller)
		c.tx = Transactions.new(adapter, { decode = helpers.decode, importPlans = c.importPlans })
		c.importJobs = Jobs.new(c, {
			read = function() end,
			write = function() end,
			spawn = function(fn)
				queued = fn
			end,
			yield = function() end,
		})
		function c:reviewImport(id, patch)
			local d = self.importDrafts[id]
			if patch and patch.refresh then
				d.baseline, d.token = self:importBaseline()
			end
			local opts = options(d.settings)
			opts.bindings, opts.choices, opts.identities = d.bindings, d.choices, d.identities
			opts.importId, opts.newImportId = d.importId, d.newImportId
			d.plan = Intake.prepare(d.baseline, bareFiles, opts)
			d.identities = U.copy(d.plan.identities)
			self.importPlans[d.plan.id] = d.plan
			return d
		end
		function c:stepImportUpload(d)
			d.bindings = options({}).bindings
			return { status = "complete", completed = 1, total = 1, receipts = {} }
		end
		function c:prepare(ops, label)
			return self.tx:prepare(ops, label)
		end
		function c:commit(plan)
			return self.tx:commit(plan.id, plan.digest, plan.report.digest)
		end
		local function run(id, importId)
			local project, token = c:importBaseline()
			local _, fingerprint = Intake.acquire(bareFiles)
			local draft = {
				id = id,
				newImportId = importId or "job-import",
				importId = importId,
				baseline = project,
				token = token,
				acquired = { fingerprint = fingerprint },
				settings = { mode = "objects", gap = 0, rawCollision = "none" },
				choices = {},
				bindings = {},
				identities = {},
			}
			c.importDrafts[id] = draft
			c:reviewImport(id)
			c:startImportJob(id, draft.plan.digest)
			queued()
			return c:importStatus(id)
		end
		local first = run("real-job")
		check(
			first.state == "complete" and commits == 1,
			"A shared job reparses returned bindings and activates exactly one real transaction: " .. U.encode(first)
		)
		local second = run("unchanged-job", "job-import")
		check(
			second.state == "complete" and commits == 1,
			"Unchanged shared-job reimport is a no-op, not a second authored write: " .. U.encode(second)
		)
	end
	local mixedOptions = options({
		pages = {
			["trees.png"] = {
				content = "tiles",
				mode = "grid",
				grid = { w = 8, h = 8 },
				roles = { ["2"] = "objects", ["3"] = "animation", ["4"] = "animation" },
			},
		},
	})
	local mixed = Intake.prepare(base, bareFiles, mixedOptions)
	check(
		mixed.ready
			and #U.keys(mixed.library.pages) == 1
			and #U.keys(mixed.library.tiles) == 1
			and #U.keys(mixed.library.slices) == 4,
		"Mixed source cuts become tiles, objects and animation on one shared page"
	)
	if mixed.report.animations["trees.png"] then
		check(
			mixed.report.animations["trees.png"][1].frames[1].index == 3,
			"Mixed animation retains qualified source-grid frame ordinals"
		)
	end
	local suggested =
		-- Per-cell edits and off-grid cuts must survive the real accepted-source round trip.
		U.copy(mixedOptions)
	suggested.settings.pages["trees.png"].cutEdits = { ["2"] = { facts = { pivot = { x = 3, y = 7 } } } }
	suggested.settings.pages["trees.png"].rectangles =
		{ { x = 1, y = 1, w = 12, h = 6, role = "objects", name = "Wide prop" } }
	local detailed = Intake.prepare(base, bareFiles, suggested)
	check(detailed.ready, "Grid cells and independent object cuts share one ready import")
	if detailed.ready then
		local accepted = Commands.apply(
			base,
			{ { kind = "activateImport", planId = detailed.id, digest = detailed.digest } },
			{ importPlans = { [detailed.id] = detailed } }
		)
		local record = accepted.library.imports[detailed.report.importId]
		check(
			record.settings.pages["trees.png"].cutEdits == nil and record.settings.pages["trees.png"].rectangles == nil,
			"Mixed cut facts have only their accepted source-base home"
		)
		local restored = Intake.prepare(
			accepted,
			bareFiles,
			{ importId = detailed.report.importId, allocate = allocate, decode = helpers.decode }
		)
		check(
			restored.ready and U.equal(restored.library.slices, detailed.library.slices),
			"Unchanged mixed reimport preserves pivots, independent cuts, frames and stable IDs"
		)
		local changed = U.copy(record.settings)
		changed.pages["trees.png"].roles["2"] = "skip"
		local removed = Intake.prepare(
			accepted,
			bareFiles,
			{ importId = detailed.report.importId, settings = changed, allocate = allocate, decode = helpers.decode }
		)
		local active = 0
		for _, slice in pairs(removed.library.slices) do
			if not slice.removed then
				active += 1
			end
		end
		check(
			removed.ready and active == 4,
			"Skipping an accepted grid object removes it instead of recreating it as an extra cut"
		)
	end
	local free = options({
		pages = {
			["trees.png"] = {
				mode = "rectangles",
				content = "objects",
				rectangles = {
					{ x = 0, y = 0, w = 6, h = 8, role = "objects", name = "Prop" },
					{ x = 8, y = 0, w = 6, h = 8, role = "animation" },
					{ x = 16, y = 0, w = 6, h = 8, role = "animation" },
				},
				animation = { clips = { ["1"] = { order = { 3, 2 }, durations = { 120, 80 }, loop = "once" } } },
			},
		},
	})
	local freePlan = Intake.prepare(base, bareFiles, free)
	check(freePlan.ready, "Objects and explicitly ordered animation frames coexist without a grid")
	if freePlan.ready then
		local accepted = Commands.apply(
			base,
			{ { kind = "activateImport", planId = freePlan.id, digest = freePlan.digest } },
			{ importPlans = { [freePlan.id] = freePlan } }
		)
		local restored = Intake.prepare(
			accepted,
			bareFiles,
			{ importId = freePlan.report.importId, allocate = allocate, decode = helpers.decode }
		)
		check(
			restored.ready and U.equal(restored.library.slices, freePlan.library.slices),
			"Non-grid mixed reimport reconstructs frame use/order/timing without duplicate saved settings"
		)
	end
	local suggested =
		Intake.prepare(base, bareFiles, options({ mode = "objects", gap = 0, rawCollision = "suggested" }))
	check(
		not suggested.ready and not suggested.report.upload.ready,
		"Opting into overflowing suggested collision requires review before publishing"
	)
	local sheet = rgba(192, 160, function(x, y)
		local xx, yy = x % 64, y % 80
		return if xx >= 10 and xx < 54 and yy >= 4 and yy < 45 or xx >= 28 and xx < 36 and yy >= 40 and yy < 77
			then 255
			else 0
	end)
	local guesses = Pixel.frameGrids(sheet)
	check(
		guesses[1].grid.w == 64 and guesses[1].grid.h == 80 and guesses[1].manual,
		"Repeated sprite boundaries suggest editable 64 by 80 frames"
	)
	local files = { { name = "trees.png", bytes = png(sheet) } }
	local config = {
		pages = {
			["trees.png"] = {
				content = "animation",
				mode = "grid",
				grid = { w = 64, h = 80 },
				animation = {
					group = "rows",
					clips = {
						["1"] = { name = "Oak", order = { 3, 2, 1 }, durations = { 90, 110, 130 }, loop = "pingpong" },
					},
				},
			},
		},
	}
	local plan = Intake.prepare(base, files, options(config))
	check(plan.ready, "Grid animation is ready through the ordinary importer: " .. U.encode(plan.report.issues))
	local clips = plan.report.animations["trees.png"]
	check(
		#clips == 2 and U.count(plan.library.slices) == 8 and not next(plan.library.tiles),
		"Six static frame slices and two slice-owned clips use the existing Library"
	)
	check(
		clips[1].frames[1].index == 3 and clips[1].frames[2].ms == 110 and clips[1].loop == "pingpong",
		"Visible frame order and timing match the stored clip"
	)
	local owner = plan.library.slices[clips[1].id]
	check(
		owner.clip.frames[1].slice == clips[1].frames[1].slice and owner.collision == "none",
		"Animation keeps noncollision and samples static slices"
	)
	local project = Commands.apply(
		base,
		{ { kind = "activateImport", planId = plan.id, digest = plan.digest } },
		{ importPlans = { [plan.id] = plan } }
	)
	local source = project.library.imports[plan.report.importId]
	check(
		U.equal(source.settings.pages["trees.png"].animation, { group = "rows" }),
		"Accepted frame order and timing have no second saved settings copy"
	)
	local again = Intake.prepare(
		project,
		files,
		{ importId = plan.report.importId, allocate = allocate, decode = helpers.decode }
	)
	check(
		again.ready and U.equal(again.library.slices[clips[1].id].clip, owner.clip),
		"Reimport reconstructs reviewed animation order, timing and IDs from source bases"
	)
	local pinned = Commands.apply(project, {
		{
			kind = "setLibraryFacts",
			ownerKind = "slice",
			id = clips[1].id,
			edits = { { path = { "collision" }, ownership = "studio", value = { present = true, value = "none" } } },
		},
	})
	local kept =
		Intake.prepare(pinned, files, { importId = plan.report.importId, allocate = allocate, decode = helpers.decode })
	check(
		kept.library.overrides[Facts.key("slice", clips[1].id, { "collision" })]
			and kept.library.slices[clips[1].id].collision == "none",
		"Equal-to-base collision intent survives animation reimport"
	)
	local manualConfig = {
		pages = {
			["trees.png"] = {
				content = "objects",
				mode = "rectangles",
				rectangles = {
					{
						name = "Tree",
						x = 0,
						y = 0,
						w = 64,
						h = 80,
						facts = {
							collision = "solid",
							hit = { { shape = "rect", offset = { x = 32, y = 72 }, size = { w = 8, h = 10 } } },
						},
					},
				},
			},
		},
	}
	local manual = Intake.prepare(base, files, options(manualConfig))
	check(
		manual.ready and manual.library.slices[next(manual.library.slices)].collision == "solid",
		"Supplied manual trunk collision overrides the bare-art default"
	)
	local withOther = { files[1], { name = "folder/other.png", bytes = files[1].bytes } }
	local excluded =
		Intake.prepare(base, withOther, options({ exclude = { ["folder/other.png"] = true }, mode = "page" }))
	check(
		excluded.ready
			and U.count(excluded.library.pages) == 1
			and excluded.report.skipped[1].name == "folder/other.png",
		"Excluded pages retain directory identity in the skipped list"
	)
	local damaged = Intake.prepare(
		base,
		{ bareFiles[1], { name = "broken.png", bytes = "bad png" } },
		options({ mode = "objects" })
	)
	local named = false
	for _, issue in ipairs(damaged.report.issues) do
		if issue.member == "broken.png" and issue.blocking then
			named = true
		end
	end
	check(
		not damaged.ready and named and U.count(damaged.library.pages) == 1,
		"A broken page reports its own source issue while other previews survive"
	)
	local failedFetch = options({ mode = "page" })
	failedFetch.probe = function(_, _, rect)
		return { loaded = true, width = rect.w, height = rect.h, pixelsMatch = true, fetchStatus = "Failure" }
	end
	local unavailable = Intake.prepare(base, files, failedFetch)
	check(
		not unavailable.ready and unavailable.report.bindingChecks[1].fetchStatus == "Failure",
		"Readable matching pixels do not override a failed rendering fetch"
	)
	local dependent = Intake.prepare(
		base,
		{
			files[1],
			{ name = "collision.png", bytes = files[1].bytes },
		},
		options({
			mode = "objects",
			collisionImages = { ["trees.png"] = "collision.png" },
			exclude = { ["collision.png"] = true },
		})
	)
	check(not dependent.ready, "A required collision source cannot be excluded silently")
	local wide = rgba(1536, 8, function()
		return 255
	end)
	local unsafe = Intake.prepare(
		base,
		{
			{ name = "overlap.png", bytes = png(wide) },
			files[1],
		},
		options({
			pages = {
				["overlap.png"] = {
					content = "objects",
					mode = "rectangles",
					rectangles = {
						{ x = 0, y = 0, w = 1024, h = 8 },
						{ x = 512, y = 0, w = 1024, h = 8 },
					},
				},
			},
			mode = "page",
		})
	)
	local partIssue
	for _, issue in ipairs(unsafe.report.issues) do
		if issue.code == "parts" and issue.member == "overlap.png" then
			partIssue = issue
		end
	end
	check(
		not unsafe.ready and partIssue and unsafe.report.upload and #unsafe.report.upload.pages == 1,
		"Unsafe part cuts name their page and preserve other pages' prepared parts"
	)
	local Analysis = require(package.Plugin.ImportAnalysis)
	local cache = Analysis.new({})
	local calls = 0
	for _ = 1, 3 do
		cache:get("same-source-and-rect", function()
			calls += 1
			return { value = 1 }
		end)
	end
	cache:get("changed-rect", function()
		calls += 1
		return { value = 2 }
	end)
	check(calls == 2, "Only changed source analysis is recomputed")
	for i = 1, 1030 do
		cache:get(tostring(i), function()
			return { value = i }
		end)
	end
	check(U.count(cache.results) <= 1024 and cache.bytes <= 8 * 1024 * 1024, "Import session analysis is bounded")
	local decodes = 0
	local isolated = helpers.loadIsolated(package.Plugin.ImportAnalysis, {
		require = function(module)
			if module == package.Plugin.PixelPNG then
				return {
					decode = function(bytes)
						assert(bytes ~= "bad", "Corrupt pixels")
						decodes += 1
						return { pixels = buffer.fromstring(bytes) }
					end,
				}
			end
			return require(module)
		end,
	})
	local images = isolated.new({ good = { bytes = "good" }, bad = { bytes = "bad" } })
	images:image("good")
	pcall(function()
		images:image("bad")
	end)
	local restored = images:image("good")
	check(
		restored and buffer.tostring(restored.pixels) == "good" and decodes == 1,
		"A failed page decode leaves the retained good page reusable"
	)
	assert(#failures == 0, table.concat(failures, "\n"))
	return n
end
return Tests
