--# selene: allow(shadowing)
-- Uploads an import's page images to Roblox and keeps a record of each upload's outcome (a
-- receipt), so that an interrupted import does not upload an image twice. An uploaded image
-- reaches the project only when the import is applied.
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local Hash = require(S.SHA256)
local PNG = require(script.Parent.PixelPNG)
local Parts = require(script.Parent.ImportParts)
local Upload = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Upload.__index = Upload
Upload.limit = 128
Upload.maxBytes = 192 * 1024

function Upload.pixels(source, rect)
	assert(
		U.integer(rect.x, 0, source.width - 1)
			and U.integer(rect.y, 0, source.height - 1)
			and U.integer(rect.w, 1, math.min(1024, source.width - rect.x))
			and U.integer(rect.h, 1, math.min(1024, source.height - rect.y)),
		"Upload part must fit its source and 1024 pixels"
	)
	local pixels = buffer.create(rect.w * rect.h * 4)
	for y = 0, rect.h - 1 do
		buffer.copy(pixels, y * rect.w * 4, source.pixels, ((rect.y + y) * source.width + rect.x) * 4, rect.w * 4)
	end
	return pixels
end

function Upload.prepare(library, pages, members, readImage, cached)
	local manifest = { pages = {}, issues = {}, totalParts = 0 }
	for _, member in ipairs(U.keys(pages)) do
		local ok, row = pcall(function()
			local pageId = pages[member]
			local page = assert(library.pages[pageId], "Upload page is missing")
			local file = assert(members[member], "Upload source is missing")
			local source
			local layout = page.parts
				or (page.width <= 1024 and page.height <= 1024 and {
					whole = { rect = { x = 0, y = 0, w = page.width, h = page.height } },
				})
				or Parts.propose(page.width, page.height, Parts.crops(library, pageId))
			local row = {
				member = member,
				pageId = pageId,
				source = file.fingerprint,
				needed = not (page.image or page.parts),
				parts = {},
			}
			for _, id in ipairs(U.keys(layout)) do
				local rect = layout[id].rect
				local function digest()
					source = source or (if readImage then readImage(member) else PNG.decode(file.bytes))
					return Hash.hex(buffer.tostring(Upload.pixels(source, rect)))
				end
				table.insert(
					row.parts,
					{ id = id, rect = U.copy(rect), pixels = if cached then cached(member, rect, digest) else digest() }
				)
			end
			return row
		end)
		if ok then
			manifest.totalParts += #row.parts
			table.insert(manifest.pages, row)
		else
			table.insert(manifest.issues, { member = member, message = tostring(row) })
		end
	end
	manifest.digest = Hash.hex(U.encode(manifest))
	return manifest
end

function Upload.creator(value)
	assert(type(value) == "table", "Choose the upload creator")
	U.fields(value, U.set("id type"), "Upload creator")
	assert(
		U.integer(value.id, 1, 9007199254740991) and (value.type == "User" or value.type == "Group"),
		"Choose a User or Group creator ID"
	)
	return U.copy(value)
end

function Upload.key(page, part, creator)
	return Hash.hex(U.encode({ source = page.source, rect = part.rect, pixels = part.pixels, creator = creator }))
end

local outcomes = U.set("pending uncertain succeeded failed")
local function validReceipt(receipt)
	assert(
		type(receipt) == "table"
			and type(receipt.key) == "string"
			and #receipt.key == 64
			and receipt.key:match("^[0-9a-f]+$")
			and outcomes[receipt.outcome],
		"Invalid upload receipt; reconcile local receipts before uploading"
	)
	Upload.creator(receipt.creator)
	assert(
		type(receipt.rect) == "table" and U.integer(receipt.rect.w, 1, 1024) and U.integer(receipt.rect.h, 1, 1024),
		"Invalid receipt dimensions"
	)
	if receipt.outcome == "succeeded" then
		assert(
			type(receipt.image) == "string" and receipt.image:match("^rbxassetid://%d+$"),
			"Upload receipt has no asset ID"
		)
	end
end

function Upload.new(io)
	local value = io.read()
	if value == nil then
		value = { format = 1, entries = {} }
	end
	assert(
		type(value) == "table" and value.format == 1,
		"Unknown upload receipt format; reconcile local receipts before uploading"
	)
	U.list(value.entries, 0, Upload.limit, "Upload receipts")
	assert(#U.encode(value) <= Upload.maxBytes, "Upload receipts exceed their local budget")
	local seen = {}
	for _, receipt in ipairs(value.entries) do
		validReceipt(receipt)
		assert(not seen[receipt.key], "Duplicate upload receipt")
		seen[receipt.key] = true
	end
	return setmetatable({ io = io, entries = U.copy(value.entries), unsaved = {} }, Upload)
end

function Upload:_find(key)
	if self.unsaved[key] then
		return self.unsaved[key]
	end
	for _, receipt in ipairs(self.entries) do
		if receipt.key == key then
			return receipt
		end
	end
	return nil
end

function Upload:_save(receipt, protected)
	validReceipt(receipt)
	local entries = {}
	for _, old in ipairs(self.entries) do
		if old.key ~= receipt.key then
			table.insert(entries, old)
		end
	end
	while #entries >= Upload.limit do
		local oldest
		for i, old in ipairs(entries) do
			if (old.outcome == "succeeded" or old.outcome == "failed") and not (protected and protected[old.key]) then
				oldest = i
				break
			end
		end
		assert(oldest, "Local upload receipts are full. Reconcile unfinished uploads before publishing more.")
		table.remove(entries, oldest)
	end
	table.insert(entries, U.copy(receipt))
	local value = { format = 1, entries = entries }
	assert(#U.encode(value) <= Upload.maxBytes, "Local upload receipts exceed 192 KiB")
	self.io.write(value)
	self.entries = entries
	self.unsaved[receipt.key] = nil
end

function Upload:reconcile(key, image, evidence)
	local previous = assert(self:_find(key), "Upload receipt expired")
	assert(
		previous.outcome == "uncertain" or previous.outcome == "pending",
		"Only an uncertain upload needs reconciliation"
	)
	assert(type(image) == "string" and image:match("^rbxassetid://%d+$"), "Enter the existing image asset ID")
	assert(
		evidence.loaded
			and not evidence.fetchError
			and (evidence.fetchStatus == nil or evidence.fetchStatus == "Success")
			and evidence.pixelsMatch == true
			and evidence.width == previous.rect.w
			and evidence.height == previous.rect.h,
		"Reconciliation requires matching source pixels and dimensions"
	)
	local receipt = U.copy(previous)
	receipt.outcome, receipt.image, receipt.message = "succeeded", image, "Reconciled against source pixels"
	receipt.at = os.time()
	self:_save(receipt)
	return receipt
end

local function selected(manifest, members)
	local wanted
	if members then
		U.list(members, 1, 2048, "Upload pages")
		wanted = {}
		for _, member in ipairs(members) do
			assert(type(member) == "string" and not wanted[member], "List each upload page once")
			wanted[member] = true
		end
	end
	local pages, count = {}, 0
	for _, page in ipairs(manifest.pages) do
		if (wanted and wanted[page.member]) or (not wanted and page.needed) then
			table.insert(pages, page)
			count += #page.parts
			if wanted then
				wanted[page.member] = nil
			end
		end
	end
	assert(not wanted or not next(wanted), "Upload page is not in the reviewed draft")
	assert(count <= Upload.limit, "Upload at most 128 parts in one batch; exclude pages or bind existing IDs")
	return pages
end

function Upload:_summary(pages, creator)
	local result = { status = "complete", receipts = {}, bindings = {}, completed = 0, total = 0 }
	local pending
	for _, page in ipairs(pages) do
		local parts, complete = {}, true
		for _, part in ipairs(page.parts) do
			local key = Upload.key(page, part, creator)
			local found = self:_find(key)
			local receipt = U.copy(found or { key = key, outcome = "waiting" })
			receipt.member, receipt.part = page.member, part.id
			table.insert(result.receipts, receipt)
			result.total += 1
			if found and found.outcome == "succeeded" then
				parts[part.id] = { rect = U.copy(part.rect), image = found.image }
				result.completed += 1
			else
				complete = false
				pending = pending or { page = page, part = part, key = key, previous = found }
				if found and (found.outcome == "pending" or found.outcome == "uncertain") then
					result.status = "reconcile"
				elseif found and found.outcome == "failed" and result.status ~= "reconcile" then
					result.status = "failed"
				elseif result.status == "complete" then
					result.status = "pending"
				end
			end
		end
		if complete then
			result.bindings[page.member] = if parts.whole and #page.parts == 1
				then { image = parts.whole.image, confirmed = true }
				else { parts = parts, confirmed = true }
		end
	end
	return result, pending
end

-- One native request per step. A retry after an explicit failure is a separate user action.
function Upload:_step(manifest, creator, members, publish, options)
	creator = Upload.creator(creator)
	options = options or {}
	for _, key in ipairs(U.keys(self.unsaved)) do
		self:_save(self.unsaved[key])
	end
	local pages = selected(manifest, members)
	local protected = {}
	for _, page in ipairs(pages) do
		for _, part in ipairs(page.parts) do
			protected[Upload.key(page, part, creator)] = true
		end
	end
	local result, pending = self:_summary(pages, creator)
	if options.cancelled and options.cancelled() then
		result.status = "cancelled"
		return result
	end
	if result.status == "reconcile" or (result.status == "failed" and not options.retry) or not pending then
		return result
	end
	local clock = self.io.clock or os.clock
	local wait = self.io.wait or task.wait
	while self.nextUpload and clock() < self.nextUpload do
		wait(math.min(0.25, self.nextUpload - clock()))
		if options.cancelled and options.cancelled() then
			result.status = "cancelled"
			return result
		end
	end
	local receipt = {
		key = pending.key,
		outcome = "pending",
		creator = creator,
		source = pending.page.source,
		pixels = pending.part.pixels,
		rect = U.copy(pending.part.rect),
		at = os.time(),
	}
	self:_save(receipt, protected)
	-- At most 30 starts in any 60-second window, shared by jobs and legacy steps.
	self.nextUpload = clock() + 2.001
	local ok, outcome = pcall(publish, pending.page, pending.part, creator)
	if not ok then
		outcome = { outcome = "uncertain", message = tostring(outcome) }
	end
	if type(outcome) ~= "table" or not outcomes[outcome.outcome] or outcome.outcome == "pending" then
		outcome =
			{ outcome = "uncertain", message = "Publishing returned no recognized outcome; reconcile in Creator Hub" }
	end
	if
		outcome.outcome == "succeeded"
		and not (type(outcome.image) == "string" and outcome.image:match("^rbxassetid://%d+$"))
	then
		outcome = {
			outcome = "uncertain",
			message = "Publishing succeeded without a usable asset ID; reconcile in Creator Hub",
		}
	end
	receipt.outcome, receipt.image = outcome.outcome, outcome.image
	receipt.message = outcome.message and tostring(outcome.message):sub(1, 512)
	receipt.at = os.time()
	local persisted, problem = pcall(self._save, self, receipt)
	if not persisted then
		self.unsaved[receipt.key] = receipt
	end
	result = self:_summary(pages, creator)
	if not persisted then
		result.status, result.error = "storage-error", tostring(problem)
	elseif options.cancelled and options.cancelled() then
		result.status = "cancelled"
	end
	return result
end
function Upload:step(manifest, creator, members, publish, options)
	assert(not self.active, "Another native upload is in progress")
	self.active = true
	local ok, result = pcall(self._step, self, manifest, creator, members, publish, options)
	self.active = false
	if not ok then
		error(result, 0)
	end
	return result
end
return Upload
