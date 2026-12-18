local Tests = {}
function Tests.run(package)
	local U = require(package.Shared.Util)
	local M = require(package.Shared.Model)
	local Review =
		require(assert(package.Shared:FindFirstChild("CutReview"), "A shared reviewed cut editor is required"))
	local Recipe = require(package.Plugin.ImportRecipe)
	local Alpha = require(package.Shared.Alpha)
	local n = 0
	local function check(value, why)
		n += 1
		assert(value, why)
	end
	local p = M.project()
	p.library.pages.sheet = { name = "house", width = 32, height = 32, image = "rbxassetid://123" }
	p.library.slices.house = {
		name = "House",
		collision = "none",
		pixels = {
			kind = "crop",
			page = "sheet",
			rect = { x = 0, y = 0, w = 32, h = 32 },
			size = { w = 32, h = 32 },
			trim = { x = 0, y = 0 },
		},
	}
	local draft = Review.new(p, "sheet")
	local serial = 0
	local function allocate()
		serial += 1
		return "slc-new-" .. serial
	end
	local edited = Review.edit(draft, { [1] = true }, "split-y", 12, allocate)
	check(
		#edited.cuts == 2 and edited.cuts[1].h == 12 and edited.cuts[2].y == 12,
		"Split uses the chosen pixel divider"
	)
	check(edited.library.slices.house.removed == true, "Unused original is retired, not deleted or reused")
	check(edited.library.slices[edited.cuts[1].id].collision == "none", "New pieces never inherit guessed blocking")
	check(
		not p.library.slices.house.removed and #draft.cuts == 1,
		"Draft edits leave the source project and prior history untouched"
	)
	local withClip = U.copy(p)
	withClip.library.slices.house.clip = { frames = { { slice = "house", ms = 100 } }, loop = "loop" }
	local kept = Review.edit(Review.new(withClip, "sheet"), { [1] = true }, "split-y", 12, allocate)
	check(
		not kept.library.slices.house.removed and #kept.cuts == 3,
		"A clip keeps the original definition and identity"
	)
	check(kept.preserved == 1, "The review reports preserved originals")
	check(not pcall(Review.edit, draft, { [1] = true }, "split-y", 32, allocate), "An edge is not a valid split")
	local resized = Review.edit(draft, { [1] = true }, "resize", { x = 0, y = 4, w = 32, h = 20 }, allocate)
	check(
		resized.cuts[1].id == "house" and resized.library.slices.house.pivot.y == 28,
		"One-to-one correction retains identity and page-space anchor"
	)
	local divided = Recipe.edit({ { x = 0, y = 0, w = 32, h = 32 } }, { [1] = true }, "split-y", 12)
	check(divided[1].h == 12 and divided[2].h == 20, "First-import and later splitting use the same divider convention")
	local trimmed = U.copy(p)
	trimmed.library.slices.house.pixels.trim = { x = 3, y = 5 }
	trimmed.library.slices.house.hit = { { offset = { x = 9, y = 12 }, size = { w = 4, h = 6 } } }
	local overlay = Review.list(trimmed.library, "sheet")[1].facts.hit[1]
	check(
		overlay.offset.x == 6 and overlay.offset.y == 7 and trimmed.library.slices.house.hit[1].offset.x == 9,
		"Trimmed collision overlay uses crop coordinates without changing facts"
	)
	local evidence = U.copy(p.library)
	local function measure(sample)
		local descriptor, blocks = Alpha.build({ w = 32, h = 32 }, sample)
		evidence.slices.house.alpha = descriptor
		if blocks then
			evidence.alpha[descriptor.fingerprint] = blocks
		end
	end
	local rect = { x = 0, y = 0, w = 8, h = 8 }
	measure(function()
		return 255
	end)
	check(Review.alpha(evidence, "sheet", rect).full, "Accepted full opacity proves a full subcrop")
	measure(function()
		return 128
	end)
	check(Review.alpha(evidence, "sheet", rect) == nil, "Occupancy alone never invents full opacity")
	evidence.slices.conflict = U.copy(evidence.slices.house)
	evidence.slices.conflict.alpha = Alpha.build({ w = 32, h = 32 }, function()
		return 255
	end)
	check(
		Review.alpha(evidence, "sheet", { x = 0, y = 0, w = 32, h = 32 }) == nil,
		"Conflicting identical-footprint opacity evidence never proves full opacity"
	)
	evidence.slices.conflict = nil
	measure(function(x)
		return if x == 0 then 0 else 128
	end)
	local descriptor = Review.alpha(evidence, "sheet", rect)
	check(
		descriptor and descriptor.any and not descriptor.full,
		"Known holes prove non-full occupancy despite unknown per-pixel opacity"
	)
	evidence.slices.conflict = U.copy(evidence.slices.house)
	evidence.slices.conflict.alpha = Alpha.build({ w = 32, h = 32 }, function()
		return 255
	end)
	check(Review.alpha(evidence, "sheet", rect) == nil, "Contradictory overlapping evidence remains unknown")
	check(Review.alpha(evidence, "sheet", { x = 32, y = 0, w = 1, h = 1 }) == nil, "Uncovered pixels remain unknown")
	local partitioned = M.project()
	partitioned.library.pages.sheet = {
		name = "Parts",
		width = 32,
		height = 32,
		parts = {
			left = { image = "rbxassetid://1", rect = { x = 0, y = 0, w = 16, h = 32 } },
			right = { image = "rbxassetid://2", rect = { x = 16, y = 0, w = 16, h = 32 } },
		},
	}
	local parts = Review.new(partitioned, "sheet")
	check(
		pcall(Review.edit, parts, {}, "draw", { x = 2, y = 2, w = 8, h = 8 }, allocate),
		"A saved-page cut can fit an existing bound part"
	)
	check(
		not pcall(Review.edit, parts, {}, "draw", { x = 12, y = 2, w = 8, h = 8 }, allocate),
		"Manual cuts cannot bypass the one-bound-part crop rule"
	)
	return n
end
return Tests
