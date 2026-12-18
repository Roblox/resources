-- The import preview's pixels and clean-up, with stand-ins for Roblox's services. These checks do
-- not prove how the preview looks in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local count = 0
	local function check(value, message)
		count += 1
		assert(value, message)
	end
	check(package.Plugin:FindFirstChild("ImportPreview") ~= nil, "Manual import has local animation playback")
	local allocated, destroyed, writes, fail = 0, 0, 0, false
	local drawn
	local source = { width = 3, height = 2, pixels = buffer.create(24) }
	for i = 0, 23 do
		buffer.writeu8(source.pixels, i, i + 1)
	end
	local asset = {}
	function asset:CreateEditableImage(options)
		check(options.Size == Vector2.new(3, 2), "One preview uses the largest logical frame canvas")
		allocated += 1
		return {
			Destroy = function()
				destroyed += 1
			end,
			WritePixelsBuffer = function(_, origin, size, pixels)
				assert(
					origin == Vector2.zero and size == options.Size,
					"origin == Vector2.zero and size == options.Size"
				)
				if fail then
					error("Preview write failed")
				end
				writes += 1
				drawn = buffer.tostring(pixels)
			end,
		}
	end
	local P = helpers.loadIsolated(package.Plugin.ImportPreview, {
		game = helpers.game({ AssetService = asset }),
	})
	local slices = {
		large = {
			pixels = {
				kind = "crop",
				size = { w = 3, h = 2 },
				trim = { x = 1, y = 0 },
				rect = { x = 1, y = 0, w = 2, h = 2 },
			},
		},
		small = {
			pixels = {
				kind = "crop",
				size = { w = 1, h = 1 },
				trim = { x = 0, y = 0 },
				rect = { x = 2, y = 1, w = 1, h = 1 },
			},
		},
		empty = { pixels = { kind = "empty", size = { w = 2, h = 2 } } },
	}
	local frames = { { slice = "large", ms = 100 }, { slice = "small", ms = 200 }, { slice = "empty", ms = 100 } }
	local preview = P.new(source, slices, frames, "pingpong")
	local expected = buffer.create(24)
	buffer.copy(expected, 4, source.pixels, 4, 8)
	buffer.copy(expected, 16, source.pixels, 16, 8)
	check(drawn == buffer.tostring(expected), "First crop preserves exact pixels and logical trim")
	preview:step(0.05)
	check(writes == 1 and allocated == 1, "Unchanged sampled frames do not rewrite or allocate")
	check(preview:step(0.1) == 2, "Per-frame duration advances playback through the shared sampler")
	expected = buffer.create(24)
	buffer.copy(expected, 0, source.pixels, 20, 4)
	check(drawn == buffer.tostring(expected), "A smaller frame clears the previous frame's remaining pixels")
	preview:step(0.31)
	check(drawn == string.rep("\0", 24), "Empty frames clear the whole preview")
	check(preview:step(0.41) == 2, "Ping-pong uses canonical reverse order")
	check(allocated == 1, "Playback reuses one EditableImage")
	preview:destroy()
	preview:destroy()
	check(destroyed == 1, "Closing or replacing a preview releases it exactly once")
	fail = true
	check(not pcall(P.new, source, slices, frames, "loop"), "Initial write failure is surfaced")
	check(destroyed == allocated, "Initial failure releases the image")
	fail = false
	preview = P.new(source, slices, frames, "once")
	fail = true
	check(not pcall(preview.step, preview, 0.15), "Later write failure is surfaced")
	check(destroyed == allocated, "Later failure releases the image")
	preview:destroy()
	check(destroyed == allocated, "Dialog cleanup after failure does not double-destroy")
	return count
end
return Tests
