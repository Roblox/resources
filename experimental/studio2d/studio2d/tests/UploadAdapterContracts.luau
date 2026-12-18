-- The upload adapter, with stand-ins for Roblox's services. These checks prove its calls and its
-- clean-up only, not that Roblox publishes or draws an image.
local Tests = {}
function Tests.run(package, helpers)
	local U = require(package.Shared.Util)
	local Hash = require(package.Shared.SHA256)
	local Upload = require(package.Plugin.ImportUpload)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local source = { width = 3, height = 2, pixels = buffer.create(24) }
	for i = 0, 23 do
		buffer.writeu8(source.pixels, i, (i * 23) % 256)
	end
	local page = { member = "folder/art.png", source = Hash.hex("source") }
	local part = { id = "part_001", rect = { x = 1, y = 0, w = 2, h = 2 } }
	local pixels = Upload.pixels(source, part.rect)
	part.pixels = Hash.hex(buffer.tostring(pixels))
	local members = { [page.member] = { bytes = "source", fingerprint = page.source } }
	local creator = { type = "Group", id = 456 }
	local fault, status, fetched = nil, "Success", "Success"
	local allocated, destroyed, published, live = 0, 0, 0, 0
	local function image()
		allocated += 1
		live += 1
		return {
			Size = Vector2.new(2, 2),
			WritePixelsBuffer = function(_, origin, size, value)
				assert(
					origin == Vector2.zero and size == Vector2.new(2, 2),
					"origin == Vector2.zero and size == Vector2.new(2, 2)"
				)
				assert(buffer.tostring(value) == buffer.tostring(pixels), "RGBA changed before publishing")
				if fault == "write" then
					error("Pixel write failed")
				end
			end,
			ReadPixelsBuffer = function()
				return pixels
			end,
			Destroy = function()
				destroyed += 1
				live -= 1
			end,
		}
	end
	local asset = {
		CreateEditableImage = function(_, options)
			assert(options.Size == Vector2.new(2, 2), "options.Size == Vector2.new(2, 2)")
			if fault == "allocation" then
				return nil
			end
			return image()
		end,
		CreateAssetAsync = function(_, editable, kind, metadata)
			published += 1
			assert(live == 1 and editable.Size == Vector2.new(2, 2), "live == 1 and editable.Size == Vector2.new(2, 2)")
			assert(
				kind == "Image" and metadata.CreatorId == creator.id and metadata.CreatorType == "Group",
				'kind == "Image" and metadata.CreatorId == creator.id and metadata.CreatorType == "Group"'
			)
			if fault == "publish" then
				error("Response lost")
			end
			return { Name = status }, if status == "Success" then 99 else nil
		end,
		CreateEditableImageAsync = function()
			if fault == "read" then
				error("Image access denied")
			end
			return image()
		end,
	}
	local adapter = helpers.loadIsolated(package.Plugin.IntakeAdapter, {
		Content = {
			fromUri = function(uri)
				return uri
			end,
		},
		Enum = { AssetType = { Image = "Image" }, AssetCreatorType = { Group = "Group", User = "User" } },
		require = function(module)
			if module == package.Plugin.PixelPNG then
				return {
					decode = function()
						return source
					end,
				}
			end
			return require(module)
		end,
		game = helpers.game({
			AssetService = asset,
			ContentProvider = {
				PreloadAsync = function(_, ids, done)
					if fault == "fetch" then
						error("Delivery unavailable")
					end
					-- Studio delivers the ImageLabel while the same bare URI reports Failure.
					local instance = ids[1]
					if typeof(instance) == "string" then
						done(instance, { Name = "Failure" })
					else
						assert(
							instance:IsA("ImageLabel") and instance.Image == "rbxassetid://99",
							'instance:IsA("ImageLabel") and instance.Image == "rbxassetid://99"'
						)
						done(instance.Image, { Name = fetched })
					end
				end,
			},
		}),
	})
	local publish = adapter.publisher(members)
	local result = publish(page, part, creator)
	check(
		result.outcome == "succeeded" and result.image == "rbxassetid://99" and live == 0 and destroyed == allocated,
		"Native publisher copies exact part pixels, chooses the creator and releases its image"
	)
	for _, failure in ipairs({ "allocation", "write" }) do
		fault = failure
		local before = published
		result = publish(page, part, creator)
		check(
			result.outcome == "failed" and published == before and live == 0 and destroyed == allocated,
			"Pre-publish " .. failure .. " failure releases resources and creates no asset"
		)
	end
	fault = "publish"
	result = publish(page, part, creator)
	check(
		result.outcome == "uncertain" and live == 0 and destroyed == allocated,
		"A lost engine response releases the image and requires reconciliation"
	)
	fault = nil
	for _, failure in ipairs({ "PermissionDenied", "UploadFailed", "Unknown" }) do
		status = failure
		result = publish(page, part, creator)
		check(
			result.outcome == (if failure == "PermissionDenied" then "failed" else "uncertain") and live == 0,
			"Engine " .. failure .. " is classified without retrying or switching creator"
		)
	end
	local changed = U.copy(part)
	changed.pixels = Hash.hex("changed")
	local before = published
	check(
		publish(page, changed, creator).outcome == "failed" and published == before,
		"Source/part mismatch is refused before any engine upload"
	)
	local probe = adapter.probe(members)
	result = probe("rbxassetid://99", page.member, part.rect)
	check(
		result.loaded and result.pixelsMatch and result.fetchStatus == "Success" and live == 0,
		"The binding probe compares exact source pixels and reports actual delivery"
	)
	fetched = "Failure"
	result = probe("rbxassetid://99", page.member, part.rect)
	check(
		not result.loaded and result.pixelsMatch and result.fetchStatus == "Failure" and live == 0,
		"Readable pixels cannot claim delivery after Roblox fetch Failure"
	)
	fault = "fetch"
	result = probe("rbxassetid://99", page.member, part.rect)
	check(
		not result.loaded and result.fetchError and live == 0,
		"A thrown fetch is exposed without losing image cleanup"
	)
	fault = "read"
	result = probe("rbxassetid://99", page.member, part.rect)
	check(
		not result.loaded and result.problem and live == 0,
		"Inaccessible images return actionable evidence without claiming moderation status"
	)
	return n
end
return Tests
