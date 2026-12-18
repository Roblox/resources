local Tests = {}
function Tests.run(package, helpers)
	local n, allocated, destroyed, fault = 0, 0, 0, nil
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local preload = helpers.loadIsolated(package.Plugin.ImagePreload, {
		Instance = {
			new = function(class)
				assert(class == "ImageLabel", 'class == "ImageLabel"')
				if fault == "allocate" and allocated > destroyed then
					error("Allocation failed")
				end
				allocated += 1
				return setmetatable({
					Destroy = function()
						destroyed += 1
					end,
				}, {
					__newindex = function(target, key, value)
						if fault == "property" then
							error("Image assignment failed")
						end
						rawset(target, key, value)
					end,
				})
			end,
		},
	})
	local provider = {
		PreloadAsync = function(_, images, done)
			assert(
				#images == 2 and images[1].Image == "rbxassetid://1" and images[2].Image == "rbxassetid://2",
				'#images == 2 and images[1].Image == "rbxassetid://1" and images[2].Image == "rbxassetid://2"'
			)
			if fault == "service" then
				error("Content provider failed")
			end
			for _, image in ipairs(images) do
				done(image.Image, { Name = "Success" })
			end
		end,
	}
	local delivered = 0
	preload.run(provider, { "rbxassetid://1", "rbxassetid://2" }, function()
		delivered += 1
	end)
	check(
		delivered == 2 and allocated == destroyed,
		"Image-bearing preload reports delivery and destroys all temporary labels"
	)
	for _, failure in ipairs({ "allocate", "property", "service", "callback" }) do
		fault = failure
		local ok = pcall(preload.run, provider, { "rbxassetid://1", "rbxassetid://2" }, function()
			error("Callback failed")
		end)
		check(not ok and allocated == destroyed, failure .. " failure does not leak image consumers")
	end
	return n
end
return Tests
