-- Which bound page images Roblox did not deliver in this plugin session. Nothing here is saved.
local PageCuts = require(script.Parent.PageCuts)
local ImageCheck = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
ImageCheck.__index = ImageCheck
local unloaded = require(script.Parent.Parent.Shared.Undelivered)
-- preload(ids, done) asks Roblox for the images and calls done(id, status) with each final AssetFetchStatus.
function ImageCheck.new(preload, changed)
	return setmetatable({ preload = preload, changed = changed, status = {} }, ImageCheck)
end
local function bindings(library)
	local list = {}
	for pageId, page in pairs(library.pages) do
		if page.image then
			table.insert(list, { pageId = pageId, image = page.image })
		end
		for part, binding in pairs(page.parts or {}) do
			table.insert(list, { pageId = pageId, part = part, image = binding.image })
		end
	end
	table.sort(list, function(a, b)
		if a.pageId ~= b.pageId then
			return a.pageId < b.pageId
		end
		return (a.part or "") < (b.part or "")
	end)
	return list
end
-- Asks once for each bound image that this session has not asked about.
function ImageCheck:check(library)
	for _, binding in ipairs(bindings(library)) do
		local id = binding.image
		if not self.status[id] then
			self.status[id] = "Loading"
			task.spawn(function()
				local ok, problem = pcall(self.preload, { id }, function(_, status)
					self:record(id, status.Name)
				end)
				if not ok then
					warn("Studio2D image check: " .. tostring(problem))
				end
			end)
		end
	end
end
function ImageCheck:record(id, status)
	if self.status[id] ~= status then
		self.status[id] = status
		if unloaded[status] then
			self.changed()
		end
	end
end
function ImageCheck.message(failure)
	return string.format(
		"%s%s: image %s did not load (Roblox reports %s). Check its moderation status in Creator Hub, or select the page (Select page, on anything cut from it) and rebind it with %s in Properties.",
		failure.page,
		if failure.part then ", part " .. failure.part else "",
		failure.image,
		failure.status,
		if failure.imported then "Binding and grid… › Adjust binding…" else "Binding and grid…"
	)
end
-- Each bound image or part that Roblox did not deliver, with its page, status and message.
function ImageCheck:failures(library)
	local list = {}
	for _, binding in ipairs(bindings(library)) do
		local status = self.status[binding.image]
		if unloaded[status] then
			binding.status = status
			binding.page = library.pages[binding.pageId].name
			binding.imported = PageCuts.owner(library, binding.pageId) ~= nil
			binding.message = ImageCheck.message(binding)
			table.insert(list, binding)
		end
	end
	return list
end
return ImageCheck
