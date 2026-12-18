local Tests = {}
function Tests.run(package, helpers)
	local n, destroyed, disconnected, view = 0, 0, 0, nil
	local function check(value, why)
		n += 1
		assert(value, why)
	end
	local host = {
		AbsoluteSize = Vector2.new(200, 200),
		GetPropertyChangedSignal = function()
			return {
				Connect = function()
					return {
						Disconnect = function()
							disconnected += 1
						end,
					}
				end,
			}
		end,
	}
	local P = helpers.loadIsolated(package.Plugin.ImportPreview, {
		Instance = {
			new = function()
				view = {
					Destroy = function()
						destroyed += 1
					end,
				}
				return view
			end,
		},
	})
	local slices = {
		wide = {
			pixels = {
				kind = "crop",
				rect = { x = 0, y = 0, w = 3, h = 2 },
				size = { w = 3, h = 2 },
				trim = { x = 0, y = 0 },
			},
		},
		small = {
			pixels = {
				kind = "crop",
				rect = { x = 4, y = 0, w = 1, h = 1 },
				size = { w = 1, h = 1 },
				trim = { x = 0, y = 0 },
			},
		},
		empty = { pixels = { kind = "empty", size = { w = 3, h = 2 } } },
	}
	local frames = { { slice = "wide", ms = 100 }, { slice = "small", ms = 200 }, { slice = "empty", ms = 100 } }
	local calls = 0
	local function resolve(s)
		calls += 1
		return { image = "rbxassetid://1", rect = s.pixels.rect }
	end
	local p = P.present(host, slices, frames, "loop", resolve)
	check(view.Visible and calls == 1, "A preview draws immediately, before importing or placing")
	p:step(0.12)
	check(
		math.abs(view.Position.X.Scale * 200 - 200 / 3) < 0.01 and math.abs(view.Position.Y.Scale * 200 - 100) < 0.01,
		"Differently sized frames keep the same fractional pivot registration"
	)
	p:step(0.15)
	check(calls == 2, "Unchanged frames do not reconstruct the presenter")
	p:step(0.31)
	check(not view.Visible, "Empty frames are timed blanks")
	p:step(0.41)
	check(view.Visible and view.ImageRectSize.X == 3, "Looping wraps locally through the canonical sampler")
	p:show(2)
	check(view.ImageRectOffset.X == 4, "Scrubbing shows the selected frame")
	p:destroy()
	p:destroy()
	check(destroyed == 1 and disconnected == 1, "Closing releases the presenter once")
	check(not pcall(P.present, host, slices, frames, "loop", function()
		error("Unavailable pixels")
	end), "Initialization failures remain visible errors")
	check(destroyed == 2 and disconnected == 2, "Failed initialization releases its image and resize connection")
	return n
end
return Tests
