-- The parts of an import that need Studio itself: the file picker, the upload service, and reads
-- of an image's size and pixels. The bytes of picked files stay in the plugin's memory, within a
-- limit, and are never saved in the place.
local AssetService = game:GetService("AssetService")
local ContentProvider = game:GetService("ContentProvider")
local StudioService = game:GetService("StudioService")

local U = require(script.Parent.Parent.Shared.Util)
local Intake = require(script.Parent.Intake)
local PNG = require(script.Parent.PixelPNG)
local Upload = require(script.Parent.ImportUpload)
local ImagePreload = require(script.Parent.ImagePreload)
local Adapter = {}
local function fetch(uri)
	local status = "Unknown"
	local ok, problem = pcall(function()
		ImagePreload.run(ContentProvider, { uri }, function(_, value)
			status = value.Name
		end)
	end)
	return status, if not ok then tostring(problem) else nil
end
function Adapter.preflightBindings(candidate, previous)
	for id, page in pairs(candidate.library.pages) do
		local before = previous.library.pages[id]
		if
			before
			and U.equal(
				{ image = before.image, parts = before.parts, width = before.width, height = before.height },
				{ image = page.image, parts = page.parts, width = page.width, height = page.height }
			)
		then
			continue
		end
		local parts = page.parts
			or (page.image and { whole = { image = page.image, rect = { w = page.width, h = page.height } } })
			or {}
		for _, part in pairs(parts) do
			local image
			local ok, problem = pcall(function()
				local status, failure = fetch(part.image)
				assert(
					status == "Success" and not failure,
					"Roblox fetch: " .. status .. (failure and " · " .. failure or "")
				)
				image = AssetService:CreateEditableImageAsync(Content.fromUri(part.image))
				assert(image, "Image is unavailable")
				assert(
					image.Size.X == part.rect.w and image.Size.Y == part.rect.h,
					"Bound image dimensions differ from the page or part"
				)
			end)
			if image then
				image:Destroy()
			end
			assert(ok, "Image binding for " .. page.name .. " is not ready: " .. tostring(problem))
		end
	end
end
function Adapter.pick()
	local picked = StudioService:PromptImportFilesAsync({ "png", "json", "zip" })
	assert(picked, "A selected file exceeds Studio’s file size limit")
	local files, handles = {}, {}
	local ok, problem = pcall(function()
		for _, file in ipairs(picked) do
			local max = if file.Name:lower():match("%.zip$") then 64 * 1024 * 1024 else 8 * 1024 * 1024
			assert(file.Size <= max, "Selected file exceeds the import budget: " .. file.Name)
			local bytes = file:GetBinaryContents()
			local name = Intake.name(file.Name)
			assert(not handles[name], "Two picked files have the same name; use a ZIP to preserve their folders")
			table.insert(files, { name = name, bytes = bytes })
			handles[name] = file
		end
	end)
	if not ok then
		for _, file in ipairs(picked) do
			file:Destroy()
		end
		error(problem)
	end
	return files, handles
end
function Adapter.creator()
	local id = game.CreatorId
	if id > 0 then
		return { id = id, type = if game.CreatorType == Enum.CreatorType.Group then "Group" else "User" }
	end
	return { id = StudioService:GetUserId(), type = "User" }
end
function Adapter.publisher(members, analysis)
	local decoded, decodedMember
	return function(page, part, creator)
		local image
		local publishing = false
		local ok, result = pcall(function()
			local file = assert(members[page.member], "Reselect the upload source")
			local source
			if analysis then
				source = analysis:image(page.member)
			elseif decodedMember ~= page.member then
				decoded = PNG.decode(file.bytes)
				decodedMember = page.member
			end
			local pixels = Upload.pixels(source or decoded, part.rect)
			local Hash = require(script.Parent.Parent.Shared.SHA256)
			assert(
				file.fingerprint == page.source and Hash.hex(buffer.tostring(pixels)) == part.pixels,
				"Upload source or part pixels changed; review again"
			)
			local size = Vector2.new(part.rect.w, part.rect.h)
			image = AssetService:CreateEditableImage({ Size = size })
			assert(image, "Image allocation failed; close a preview and retry")
			image:WritePixelsBuffer(Vector2.zero, size, pixels)
			publishing = true
			local status, assetId = AssetService:CreateAssetAsync(image, Enum.AssetType.Image, {
				Name = (page.member:match("([^/]+)$") or "Artwork"):sub(1, 40) .. " " .. part.id,
				Description = "Studio2D exact-pixel source part",
				CreatorId = creator.id,
				CreatorType = Enum.AssetCreatorType[creator.type],
			})
			local name = status.Name
			if name == "Success" and tonumber(assetId) and tonumber(assetId) > 0 then
				return { outcome = "succeeded", image = "rbxassetid://" .. tostring(assetId), message = name }
			end
			return {
				outcome = if name == "PermissionDenied" then "failed" else "uncertain",
				message = "Roblox upload: "
					.. name
					.. ". Check permission for "
					.. creator.type
					.. " "
					.. creator.id
					.. ".",
			}
		end)
		if image then
			image:Destroy()
		end
		if not ok then
			return { outcome = if publishing then "uncertain" else "failed", message = tostring(result) }
		end
		return result
	end
end
function Adapter.probe(files, analysis)
	local decoded = {}
	return function(uri, member, rect)
		local image
		local fetchStatus, fetchProblem = fetch(uri)
		local ok, result = pcall(function()
			image = AssetService:CreateEditableImageAsync(Content.fromUri(uri))
			assert(image, "Image allocation failed; release another preview and retry")
			local size = image.Size
			local evidence = {
				loaded = fetchStatus == "Success" and fetchProblem == nil,
				width = size.X,
				height = size.Y,
				fetchStatus = fetchStatus,
				fetchError = fetchProblem,
			}
			if size.X ~= rect.w or size.Y ~= rect.h then
				return evidence
			end
			local accessible, pixels = pcall(function()
				return image:ReadPixelsBuffer(Vector2.zero, size)
			end)
			if accessible then
				local source = if analysis then analysis:image(member) else decoded[member]
				if not source then
					source = PNG.decode(assert(files[member], "Selected page is missing").bytes)
					decoded = { [member] = source }
				end
				evidence.pixelsMatch = true
				for y = 0, rect.h - 1 do
					if
						buffer.readstring(source.pixels, ((y + rect.y) * source.width + rect.x) * 4, rect.w * 4)
						~= buffer.readstring(pixels, y * rect.w * 4, rect.w * 4)
					then
						evidence.pixelsMatch = false
						break
					end
				end
			end
			return evidence
		end)
		if image then
			image:Destroy()
		end
		if not ok then
			return {
				loaded = false,
				fetchStatus = fetchStatus,
				fetchError = fetchProblem,
				problem = "Cannot inspect image " .. uri .. ": " .. tostring(result),
			}
		end
		return result
	end
end
function Adapter.preview(file, region, source)
	source = source or PNG.decode(file.bytes)
	region = region or { x = 0, y = 0, w = source.width, h = source.height }
	assert(
		U.integer(region.x, 0, source.width - 1)
			and U.integer(region.y, 0, source.height - 1)
			and U.integer(region.w, 1, source.width - region.x)
			and U.integer(region.h, 1, source.height - region.y),
		"Preview crop is outside the image"
	)
	local scale = math.min(1, 1024 / region.w, 1024 / region.h)
	local w, h = math.max(1, math.floor(region.w * scale)), math.max(1, math.floor(region.h * scale))
	local pixels = buffer.create(w * h * 4)
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			buffer.copy(
				pixels,
				(y * w + x) * 4,
				source.pixels,
				(
					(region.y + math.min(region.h - 1, math.floor(y / scale))) * source.width
					+ region.x
					+ math.min(region.w - 1, math.floor(x / scale))
				) * 4,
				4
			)
		end
	end
	local image = AssetService:CreateEditableImage({ Size = Vector2.new(w, h) })
	assert(image, "Image preview allocation failed")
	local ok, problem = pcall(function()
		image:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), pixels)
	end)
	if not ok then
		image:Destroy()
		error(problem)
	end
	return image, region.w, region.h
end
function Adapter.release(draft)
	for _, file in pairs(draft.handles or {}) do
		file:Destroy()
	end
	draft.files = nil
	draft.members = nil
	draft.acquired = nil
	draft.handles = nil
	draft.publisher = nil
	draft.analysis = nil
end
return Adapter
