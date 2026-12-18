local Tests = {}
function Tests.run(package)
	local U = require(package.Shared.Util)
	local Recipe = require(package.Plugin.ImportRecipe)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local cuts = { { x = 0, y = 0, w = 16, h = 16 }, { x = 16, y = 0, w = 16, h = 16 } }
	local original = U.copy(cuts)
	local merged = Recipe.edit(cuts, { [1] = true, [2] = true }, "merge")
	check(
		#merged == 1 and merged[1].w == 32 and U.equal(cuts, original),
		"Visual merge returns a recipe without mutating source cuts"
	)
	local split = Recipe.edit(merged, { [1] = true }, "split-x")
	check(U.equal(split, cuts), "Visual splitting preserves exact integer pixel bounds")
	local pivot = Recipe.edit(cuts, { [2] = true }, "pivot", { x = 24, y = 16 })
	check(
		U.equal(pivot[2].facts.pivot, { x = 8, y = 16 }),
		"Canvas pivot handles convert source coordinates to owner-local pixels"
	)
	local collision = Recipe.edit(cuts, { [2] = true }, "collision", { x = 18, y = 10, w = 10, h = 6 })
	check(
		U.equal(collision[2].facts.hit[1], { shape = "rect", offset = { x = 7, y = 13 }, size = { w = 10, h = 6 } }),
		"Visual collision uses existing owner-local shape records"
	)
	local none = Recipe.edit(collision, { [1] = true, [2] = true }, "none")
	check(
		none[1].facts.collision == "none" and none[2].facts.hit == nil,
		"Bulk None clears explicit shapes without inventing a collision default"
	)
	local clip = { order = { 2, 1, 2 }, durations = { 100, 200, 300 } }
	local moved = Recipe.moveFrame(clip, 1, 3)
	check(
		U.equal(moved, { order = { 1, 2, 2 }, durations = { 200, 300, 100 } }),
		"Visual frame reordering carries timing and preserves repeated frames"
	)
	check(U.equal(clip.order, { 2, 1, 2 }), "Filmstrip edits remain prospective until reviewed")
	local grid = { mode = "grid", content = "tiles", grid = { w = 16, h = 16 }, roles = { ["2"] = "objects" } }
	local edited = Recipe.change(grid, cuts, 2, { [2] = true }, "pivot", { x = 24, y = 16 })
	check(
		edited.mode == "grid" and edited.cutEdits["2"].facts.pivot.x == 8,
		"Mixed object pivots do not replace the tile grid"
	)
	local divided = Recipe.change(grid, cuts, 2, { [2] = true }, "split-x")
	check(
		divided.roles["2"] == "skip" and #divided.rectangles == 2 and divided.rectangles[1].role == "objects",
		"Splitting an object adds independent cuts and retains the original tile slots"
	)
	check(
		not pcall(Recipe.change, grid, cuts, 2, { [1] = true }, "split-x"),
		"Splitting a tile cannot silently move its identity"
	)
	local drawn = Recipe.change(grid, cuts, 2, {}, "draw", { x = 4, y = 3, w = 20, h = 9 })
	check(
		drawn.rectangles[1].role == "objects" and drawn.mode == "grid",
		"A drawn object coexists with tiles on one source page"
	)
	local positioned = Recipe.change(grid, cuts, 2, { [2] = true }, "split-x", 21)
	check(
		positioned.rectangles[1].w == 5 and positioned.rectangles[2].x == 21,
		"Initial import uses the user-positioned divider instead of always halving the cut"
	)
	return n
end
return Tests
