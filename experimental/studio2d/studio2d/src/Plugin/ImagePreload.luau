-- Asks Roblox to load images, each one in an ImageLabel, as the editor draws it. Roblox can report
-- a failure for the bare asset URI of an image that it draws correctly in a label.
local ImagePreload = {}
function ImagePreload.run(provider, ids, done)
	local images = {}
	local ok, problem = pcall(function()
		for _, id in ipairs(ids) do
			local image = Instance.new("ImageLabel")
			table.insert(images, image)
			image.Image = id
		end
		provider:PreloadAsync(images, done)
	end)
	for _, image in ipairs(images) do
		image:Destroy()
	end
	if not ok then
		error(problem, 0)
	end
end
return ImagePreload
