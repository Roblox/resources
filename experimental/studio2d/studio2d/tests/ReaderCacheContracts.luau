local Tests = {}
function Tests.run(package, helpers)
	local U = require(package.Shared.Util)
	local n, decodes = 0, 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local Analysis = helpers.loadIsolated(package.Plugin.ImportAnalysis, {
		require = function(module)
			if module == package.Plugin.PixelPNG then
				return {
					decode = function(bytes)
						decodes += 1
						return { width = 4, height = 4, pixels = buffer.create(64), source = bytes }
					end,
				}
			end
			return require(module)
		end,
	})
	local sources = { art = { bytes = "art" }, mask = { bytes = "mask" } }
	local before = U.encode(sources)
	local analysis = Analysis.new(sources)
	local art = analysis:image("art")
	for _ = 1, 4 do
		analysis:image("mask")
		check(analysis:image("art") == art, "Shared reader session reuses alternating artwork and mask")
	end
	check(decodes == 2, "Analysis/preview share the reusable decoded cache")
	local replacement = Analysis.new({ art = { bytes = "replacement" } })
	check(
		replacement:image("art").source == "replacement" and decodes == 3,
		"New source batch cannot reuse filename-only cache from prior batch"
	)
	check(not pcall(analysis.image, analysis, "missing"), "Missing source is not fabricated")
	local result = analysis:get("geometry", function()
		return { cells = 2 }
	end)
	result.cells = 9
	check(analysis:get("geometry", function()
		error("recomputed")
	end).cells == 2, "Geometry cache remains independently copy-isolated")
	check(U.encode(sources) == before, "Cache never mutates acquired source facts")
	local shared = Analysis.new(sources)
	local actual = shared:get("same", function()
		shared:get("same", function()
			return { cells = 3 }
		end)
		return { cells = 3 }
	end)
	check(#shared.order == 1 and shared.bytes == #U.encode(actual), "Overlapping analysis counts each result once")
	actual.cells = 99
	check(shared.results.same.value.cells == 3, "Overlapping analysis still returns an isolated copy")
	for i = 1, 1024 do
		shared:get(tostring(i), function()
			return { cells = 3 }
		end)
	end
	check(
		#shared.order == 1024 and shared.results.same == nil and shared.bytes == 1024 * #U.encode({ cells = 3 }),
		"Analysis FIFO remains bounded and coherent after overlapping completion and eviction"
	)
	return n
end
return Tests
