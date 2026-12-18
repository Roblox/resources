-- Intake turns picked source files into a proposed import. It identifies each source, runs the
-- reader for its format, and compares the result with the Library and with the last import, so
-- that review can show what would change. It writes nothing.
local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local M = require(Shared.Model)
local Facts = require(Shared.Facts)
local Hash = require(Shared.SHA256)
local Codec = require(Shared.Codec)
local Collision = require(Shared.Collision)
local Snapshots = require(Shared.Snapshots)
local PNG = require(script.Parent.PixelPNG)
local DecodedImages = require(script.Parent.DecodedImages)
local Zip = require(script.Parent.ZipArchive)
local Pixel = require(script.Parent.PixelReader)
local Aseprite = require(script.Parent.AsepriteJSON)
local Merge = require(script.Parent.ImportMerge)
local PageCuts = require(script.Parent.PageCuts)
local PageBinding = require(script.Parent.PageBinding)
local Upload = require(script.Parent.ImportUpload)
local Intake = {}
local Context = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Context.__index = Context

function Intake.name(name)
	assert(
		type(name) == "string" and utf8.len(name) and #name > 0 and #name <= 1024 and not name:find("[%c]"),
		"Source name must be relative UTF-8 without controls"
	)
	name = name:gsub("\\", "/")
	assert(not name:match("^/") and not name:match("^%a:"), "Source member must be relative")
	local parts = {}
	for part in name:gmatch("[^/]+") do
		assert(part ~= "..", "Source member cannot contain ..")
		if part ~= "." then
			table.insert(parts, part)
		end
	end
	assert(#parts > 0, "Empty source member")
	return table.concat(parts, "/")
end
function Intake.acquire(files, step)
	U.list(files, 1, 2048, "Picked files")
	local members, skipped = {}, {}
	local total = 0
	local function add(file)
		local name = Intake.name(file.name)
		assert(not members[name], "Duplicate normalized source member: " .. name)
		assert(type(file.bytes) == "string" and #file.bytes <= PNG.maxBytes, "Source members must fit 8 MiB")
		total += #file.bytes
		assert(total <= 128 * 1024 * 1024, "Selected source set exceeds 128 MiB")
		members[name] = { name = name, bytes = file.bytes, fingerprint = Hash.hex(file.bytes) }
	end
	for _, file in ipairs(files) do
		if Zip.isZip(file.bytes) then
			local archive = Zip.read(file.bytes, step)
			for _, entry in ipairs(archive.files) do
				add(entry)
			end
			for _, entry in ipairs(archive.skipped) do
				table.insert(skipped, entry)
			end
		elseif not file.name:lower():match("%.png$") and not file.name:lower():match("%.json$") then
			table.insert(skipped, { name = Intake.name(file.name), reason = "Unsupported file type" })
		else
			add(file)
		end
	end
	assert(U.count(members) <= 2048, "Selected source set exceeds 2048 members")
	local manifest = {}
	for _, name in ipairs(U.keys(members)) do
		local m = members[name]
		table.insert(manifest, #name .. ":" .. name .. ":" .. #m.bytes .. ":" .. m.fingerprint)
	end
	return members, Hash.hex(table.concat(manifest, "\n")), skipped
end
function Context:label(value)
	value = tostring(value):gsub("[%c]", " ")
	while #value > 128 do
		value = value:sub(1, (utf8.offset(value, -1) or #value) - 1)
	end
	return if value == "" then "Artwork" else value
end
function Context:issue(code, message, member, blocking)
	table.insert(self.issues, { code = code, message = message, member = member, blocking = blocking ~= false })
end
function Context:resolve(member, target)
	local prefix = member:match("^(.*)/")
	local relative = Intake.name(if prefix then prefix .. "/" .. target else target)
	-- A root JSON and picked PNG have no path prefix.
	if self.files[relative] then
		assert(not (self.settings.exclude or {})[relative], "Required source member is excluded: " .. relative)
		return relative
	end
	local direct = Intake.name(target)
	assert(self.files[direct], "Pick the named source member: " .. target)
	assert(not (self.settings.exclude or {})[direct], "Required source member is excluded: " .. direct)
	return direct
end
function Context:image(member)
	assert(not (self.settings.exclude or {})[member], "Required source member is excluded: " .. member)
	if self.options.analysis then
		return self.options.analysis:image(member, self.options.step)
	end
	self.imageCache = self.imageCache or DecodedImages.new()
	return self.imageCache:get(member, function()
		local file = assert(self.files[member], "Missing PNG source " .. member)
		return PNG.decode(file.bytes, self.options.step)
	end)
end
function Context:cached(member, kind, parameters, make)
	if not self.options.analysis then
		return make()
	end
	return self.options.analysis:get(U.encode({ self.files[member].fingerprint, kind, parameters }), make)
end
function Context:evidence(member, pixels)
	local coordinates = U.copy(pixels)
	coordinates.page = nil
	return self:cached(member, "evidence", coordinates, function()
		return Pixel.evidence(if pixels.kind == "crop" then self:image(member) else nil, pixels)
	end)
end
function Context:sourceKey(sourceKind, member, owner, localName)
	return U.encode({ self.id, member, sourceKind, owner or "", localName or "" })
end
function Context:add(kind, sourceKind, member, owner, localName, record, reader, given)
	local key = self:sourceKey(sourceKind, member, owner, localName)
	local store = Facts.stores[kind]
	local target = self.previous and self.previous.names[key]
	local id = given
	if not id then
		id = self.identities[key]
	end
	if not id and target then
		local parts = Facts.parse(target)
		assert(parts[1] == kind, "Source record kind changed; import as new or explicitly map it")
		id = parts[2]
	end
	if not id then
		if kind == "slice" then
			id = U.unique("slc-", record.name, self.reserved[store])
		elseif kind == "tile" then
			id = record.page .. "." .. record.col .. "." .. record.row
		else
			id = self.options.allocate(
				({ page = "sheet-", character = "chr-", source = "src-", terrainSet = "terrain-" })[kind]
			)
		end
	end
	assert(U.id(id), "Invalid import ID")
	self.identities[key] = id
	local recordKey = Facts.key(kind, id)
	assert(
		not self.owned[recordKey] or self.owned[recordKey] == key,
		"Two source names cannot own one mutable definition"
	)
	self.owned[recordKey] = key
	self.reserved[store][id] = true
	if record.name then
		record.name = self:label(record.name)
	end
	self.names[key] = Facts.key(kind, id, if sourceKind == "tag" and kind == "slice" then { "clip" } else nil)
	self.records[id] = record
	if not self.proposalByKey[recordKey] then
		local proposal = { kind = kind, id = id, record = record, reader = reader, source = key }
		self.proposalByKey[recordKey] = proposal
		table.insert(self.proposals, proposal)
	else
		self.proposalByKey[recordKey].record = record
	end
	local issue = self.geometryProblems[record]
	if issue and not record.hit and record.collision ~= "none" then
		self:issue("collision-cover", issue, member)
	end
	return id
end
-- The binding that an unchanged source member keeps on reimport, when review supplies none.
-- Only the binding that review accepted is kept; a binding changed elsewhere must be chosen again.
function Context:reusedBinding(member, id, file)
	local oldMember = self.previous and self.previous.members[member]
	if not (oldMember and oldMember.fingerprint == file.fingerprint) then
		return nil
	end
	local reviewed = PageBinding.reviewed(self.previous, id)
	if not (reviewed.image or reviewed.parts) then
		return nil
	end
	local old = self.baseline.library.pages[id]
	if old and not U.equal(PageBinding.of(old), reviewed) then
		self:issue(
			"binding",
			"This page is bound to "
				.. PageBinding.describe(PageBinding.of(old))
				.. ", but Import review last bound "
				.. PageBinding.describe(reviewed)
				.. ". Bind it again in Bind image / page parts… before Apply; enter the current image to keep it.",
			member
		)
	end
	return reviewed
end
function Context:page(member, grid)
	if self.pages[member] then
		local id = self.pages[member]
		local page = self.records[id]
		assert(not grid or not page.grid or U.equal(grid, page.grid), "One source page has conflicting grids")
		if grid then
			page.grid = U.copy(grid)
		end
		return id
	end
	local file = assert(self.files[member], "Missing PNG " .. member)
	local header = PNG.header(file.bytes)
	local page = {
		name = self:label(member:match("([^/]+)$")),
		width = header.width,
		height = header.height,
		grid = U.copy(grid),
	}
	local id = self:add("page", "page", member, "", "", page, "image")
	self.pages[member] = id
	local binding = (self.options.bindings or {})[member]
	local reused = not binding and self:reusedBinding(member, id, file)
	if reused then
		page.image = reused.image
		page.parts = U.copy(reused.parts)
	elseif binding then
		U.fields(binding, U.set("image parts confirmed"), "Image association")
		assert(not (binding.image and binding.parts), "Choose one image or parts")
		page.image = binding.image
		page.parts = U.copy(binding.parts)
		local parts = binding.parts
			or {
				whole = {
					image = binding.image,
					rect = {
						x = 0,
						y = 0,
						w = page.width,
						h = page.height,
					},
				},
			}
		for _, part in pairs(parts) do
			local r = part.rect
			local uri = part.image
			assert(type(uri) == "string" and uri:match("^rbxassetid://%d+$"), "Bind each page part by image asset ID")
			local ok, probe = pcall(assert(self.options.probe, "Binding probe is required"), uri, member, r)
			table.insert(self.bindingChecks, {
				member = member,
				image = uri,
				rect = U.copy(r),
				fetchStatus = ok and probe.fetchStatus or nil,
				fetchError = ok and probe.fetchError or nil,
				loaded = ok and probe.loaded == true,
				pixelsMatch = ok and probe.pixelsMatch,
				problem = if ok then probe.problem else tostring(probe),
			})
			if not ok then
				self:issue("binding", tostring(probe), member)
			elseif
				not probe.loaded
				or probe.width ~= r.w
				or probe.height ~= r.h
				or probe.fetchError
				or (probe.fetchStatus ~= nil and probe.fetchStatus ~= "Success")
			then
				self:issue(
					"binding",
					(probe.problem or "Image is unavailable or its dimensions differ from the source")
						.. (if probe.fetchStatus then " · Roblox fetch: " .. probe.fetchStatus else ""),
					member
				)
			elseif probe.pixelsMatch == false then
				self:issue("binding", "Bound image pixels differ from the selected source", member)
			elseif probe.pixelsMatch ~= true and binding.confirmed ~= true then
				self:issue(
					"association",
					"Confirm the source/image association; matching dimensions alone cannot prove pixel identity",
					member
				)
			end
		end
	else
		self:issue("upload-pending", "Import will upload this page's exact pixels before activation", member)
	end
	return id
end
function Context:metadata(data)
	if type(data) ~= "string" then
		return nil
	end
	local ok, value = pcall(self.options.decode, data)
	return if ok and type(value) == "table" then value.studio2d else nil
end
function Context:mark(record, fields, reader)
	self.recordReaders[record] = self.recordReaders[record] or {}
	for _, field in ipairs(fields) do
		self.recordReaders[record][field] = reader
	end
end
function Context:copyRecord(record)
	local copy = U.copy(record)
	self.recordReaders[copy] = U.copy(self.recordReaders[record] or {})
	return copy
end
function Context:hints(record, hints, reader)
	if not hints then
		return
	end
	U.fields(
		hints,
		U.set("kind collision playback pivot sortOrigin hit center tags properties"),
		"Studio2D art metadata"
	)
	for key, value in pairs(hints) do
		record[key] = U.copy(value)
		self:mark(record, { key }, reader or "metadata")
	end
end
function Context:makeSlice(member, pixels, name, pivot, policy)
	local evidence = self:evidence(member, pixels)
	self.alpha[evidence.alpha.fingerprint] = evidence.blocks
	local record = {
		name = self:label(name),
		pixels = U.copy(pixels),
		pivot = U.copy(pivot or evidence.pivot),
		sortOrigin = U.copy(evidence.pivot),
		kind = evidence.kind,
		alpha = evidence.alpha,
		collision = if policy == "none"
			then "none"
			elseif evidence.kind == "prop" or evidence.kind == "wall" then "solid"
			else "none",
	}
	self:mark(record, { "sortOrigin", "kind", "alpha", "collision" }, "pixels")
	if not pivot then
		self:mark(record, { "pivot" }, "pixels")
	end
	local collision = (self.settings.collisionImages or {})[member]
	if collision then
		local painted = self:image(collision)
		local art = self:image(member)
		assert(
			painted.width == art.width and painted.height == art.height,
			"Collision PNG must use the same source layout"
		)
		local shapes = Pixel.collision(painted, pixels)
		record.collision = if #shapes == 0 then "none" else "solid"
		record.hit = if #shapes > 0 and #shapes <= 4 then shapes else nil
		self:mark(record, { "collision", "hit" }, "collision image")
		evidence.hit = shapes
		evidence.overflow = #shapes > 4
		self.collisionMembers[collision] = true
	end
	if evidence.overflow and record.collision ~= "none" then
		if (self.settings.approximate or {})[member] then
			record.hit = Pixel.approximate(evidence.hit)
			self:issue("approximation", "Accepted collision box approximation can close openings", member, false)
			self:mark(record, { "hit" }, "accepted approximation")
		else
			self.geometryProblems[record] =
				"Collision needs more than four primitives; split the art, draw shapes, or explicitly accept a box approximation"
		end
	end
	return record
end
function Context:raw(member)
	require(script.Parent.RawImport).read(self, member, Intake)
end
function Context:newSliceId(name)
	local id = U.unique("slc-", name, self.reserved.slices)
	self.reserved.slices[id] = true
	return id
end
function Intake.savedCuts(previous, member, mixed)
	local result = {}
	local wanted = if ((previous.settings.pages or {})[member] or {}).content == "animation" then "frame" else "slice"
	for key, target in pairs(previous.names) do
		local source = Facts.parse(key)
		local parts = Facts.parse(target)
		if
			source[2] == member
			and (source[3] == wanted or mixed and (source[3] == "slice" or source[3] == "frame"))
			and parts[1] == "slice"
		then
			local base = previous.base[Facts.key("slice", parts[2], { "pixels" })]
			local removed = previous.base[Facts.key("slice", parts[2], { "removed" })]
			if
				base
				and base.present
				and base.value.kind == "crop"
				and not (removed and removed.present and removed.value)
			then
				local r = U.copy(base.value.rect)
				if source[3] == "frame" then
					r.ordinal = tonumber(source[5])
				elseif mixed then
					r.ordinal = tonumber(source[5]:match("^island%-(%d+)$"))
					if r.ordinal then
						r.ordinal -= 1
					end
				end
				if mixed then
					r.role = if source[3] == "frame" then "animation" else "objects"
				end
				if source[4] ~= "" then
					r.name = source[4]
				end
				for _, field in ipairs({
					"kind",
					"collision",
					"playback",
					"pivot",
					"sortOrigin",
					"hit",
					"center",
					"tags",
					"properties",
				}) do
					local fact = Facts.key("slice", parts[2], { field })
					local value = previous.base[fact]
					if previous.readers[fact] == "manual" and value and value.present then
						r.facts = r.facts or {}
						r.facts[field] = U.copy(value.value)
					end
				end
				table.insert(result, r)
			end
		end
	end
	table.sort(result, function(a, b)
		if a.ordinal and b.ordinal then
			return a.ordinal < b.ordinal
		end
		return if a.y == b.y then a.x < b.x else a.y < b.y
	end)
	for _, rect in ipairs(result) do
		rect.ordinal = nil
	end
	return result
end
function Intake.matchUnnamed(ctx, member, rects, mode, grid, sourceKind)
	local result = {}
	local previous = ctx.previous
	if not previous then
		return result
	end
	local oldSettings = (previous.settings.pages or {})[member] or {}
	if
		(oldSettings.mode or previous.settings.mode or "objects") ~= mode
		or not U.equal(oldSettings.grid or previous.settings.grid, grid)
	then
		return result
	end
	local old = {}
	for key, target in pairs(previous.names) do
		local parts = Facts.parse(key)
		if parts[2] == member and parts[3] == (sourceKind or "slice") and parts[4] == "" then
			local id = Facts.parse(target)[2]
			local pixelFact = previous.base[Facts.key("slice", id, { "pixels" })]
			if pixelFact and pixelFact.present and pixelFact.value.kind == "crop" then
				old[id] = pixelFact.value.rect
			end
		end
	end
	local oldDegree, newEdges = {}, {}
	local budget = 0
	for i, r in ipairs(rects) do
		if not r.name or sourceKind == "frame" then
			newEdges[i] = {}
			for id, a in pairs(old) do
				budget += 1
				assert(
					budget <= 262144,
					"Ambiguous re-slicing exceeds the matching budget; import as new or split the source"
				)
				if r.x < a.x + a.w and a.x < r.x + r.w and r.y < a.y + a.h and a.y < r.y + r.h then
					table.insert(newEdges[i], id)
					oldDegree[id] = (oldDegree[id] or 0) + 1
				end
			end
		end
	end
	for i, edges in pairs(newEdges) do
		if #edges == 1 and oldDegree[edges[1]] == 1 then
			result[i] = edges[1]
		end
	end
	return result
end
function Intake.prepare(project, files, options)
	options = options or {}
	assert(options.allocate and options.decode, "Intake needs an ID allocator and JSON decoder")
	local members, fingerprint, skipped
	if options.acquired then
		members, fingerprint, skipped =
			options.acquired.members, options.acquired.fingerprint, U.copy(options.acquired.skipped)
	else
		members, fingerprint, skipped = Intake.acquire(files, options.step)
	end
	local id = options.importId or options.newImportId or options.allocate("import-")
	assert(U.id(id), "Invalid import ID")
	local previous = project.library.imports[id]
	assert(not options.importId or previous, "Reimport record is missing")
	local settings = U.copy(options.settings or previous and previous.settings or {})
	U.fields(
		settings,
		U.set("pages mode grid gap rawCollision exclude collisionImages approximate characters kit"),
		"Import settings"
	)
	if not previous and settings.rawCollision == nil then
		settings.rawCollision = "none"
	end
	for member, excluded in pairs(settings.exclude or {}) do
		assert(
			Intake.name(member) == member and excluded == true,
			"Excluded members must be normalized names with true values"
		)
	end
	local reserved = {}
	for _, store in pairs(Facts.stores) do
		reserved[store] = {}
		for key in pairs(project.library[store]) do
			reserved[store][key] = true
		end
	end
	for _, key in pairs(options.identities or {}) do
		if type(key) == "string" then
			for _, ids in pairs(reserved) do
				ids[key] = true
			end
		end
	end
	local ctx = setmetatable({
		id = id,
		baseline = project,
		previous = previous,
		settings = settings,
		options = options,
		files = members,
		identities = U.copy(options.identities or {}),
		issues = {},
		proposals = {},
		proposalByKey = {},
		recordReaders = {},
		names = {},
		owned = {},
		records = {},
		pages = {},
		alpha = {},
		consumed = {},
		collisionMembers = {},
		gridProposals = {},
		gridNotes = {},
		frameProposals = {},
		pageKinds = {},
		animations = {},
		bindingChecks = {},
		geometryProblems = {},
		reserved = reserved,
	}, Context)
	for _, member in pairs(settings.collisionImages or {}) do
		ctx.collisionMembers[member] = true
	end
	for _, member in ipairs(U.keys(members)) do
		if (settings.exclude or {})[member] then
			table.insert(skipped, { name = member, reason = "Excluded in review" })
			continue
		end
		if member:lower():match("%.json$") then
			local read, problem = pcall(function()
				local data = options.decode(members[member].bytes)
				if data.format == "studio2d.kit.v1" then
					require(script.Parent.KitReader).read(ctx, member, data)
				elseif data.frames and data.meta then
					Aseprite.read(ctx, member, data)
				else
					table.insert(skipped, { name = member, reason = "Unsupported JSON profile" })
				end
			end)
			if not read then
				ctx:issue("source", tostring(problem), member)
			end
		end
	end
	for _, member in ipairs(U.keys(members)) do
		if
			member:lower():match("%.png$")
			and not ctx.consumed[member]
			and not ctx.collisionMembers[member]
			and not (settings.exclude or {})[member]
		then
			local read, problem = pcall(ctx.raw, ctx, member)
			if not read then
				ctx:issue("source", tostring(problem), member)
			end
		end
	end
	local info = {}
	for member, file in pairs(members) do
		info[member] = {
			fingerprint = file.fingerprint,
			bytes = #file.bytes,
			role = if ctx.collisionMembers[member]
				then "collision"
				elseif member:lower():match("%.png$") then "image"
				else "metadata",
		}
	end
	local pageKeys = {}
	for member, pageId in pairs(ctx.pages) do
		pageKeys[ctx:sourceKey("page", member, "", "")] = pageId
	end
	local savedSettings = U.copy(settings)
	for _, optionsForPage in pairs(savedSettings.pages or {}) do
		optionsForPage.rectangles = nil
		optionsForPage.cutEdits = nil
		if optionsForPage.animation then
			optionsForPage.animation = { group = optionsForPage.animation.group }
		end
	end
	local source = {
		format = 2,
		fileName = ctx:label(options.fileName or files[1].name),
		fingerprint = fingerprint,
		profile = "studio2d-intake-v1",
		settings = savedSettings,
		members = info,
		pages = pageKeys,
		names = ctx.names,
	}
	for _, proposal in ipairs(ctx.proposals) do
		proposal.readers = {}
		for key in pairs(Facts.flatten(proposal.kind, proposal.id, proposal.record)) do
			proposal.readers[key] = (ctx.recordReaders[proposal.record] or {})[Facts.parse(key)[3]] or proposal.reader
		end
	end
	-- An image associated in review is the reviewed binding, so an older Studio pin on it gives way.
	local choices = U.copy(options.choices or {})
	for member in pairs(options.bindings or {}) do
		local pageId = ctx.pages[member]
		for _, field in ipairs({ "image", "parts" }) do
			local key = pageId and Facts.key("page", pageId, { field })
			if key and project.library.overrides[key] and choices[key] == nil then
				choices[key] = "file"
			end
		end
	end
	-- Page bindings affect Studio-authored cuts too. Offer newly measured
	-- geometry in the same group, without adding source names or source bases.
	local owned, unmeasured = {}, {}
	-- Definitions already proposed by the source may be adopted from existing
	-- Studio artwork; they must not also become manual-dependent proposals.
	for _, proposal in ipairs(ctx.proposals) do
		owned[Facts.key(proposal.kind, proposal.id)] = true
	end
	for _, record in pairs(project.library.imports) do
		for _, target in pairs(record.names) do
			owned[target] = true
		end
	end
	for sliceId, slice in pairs(project.library.slices) do
		local p = slice.pixels
		if not slice.removed and p.kind == "crop" and not owned[Facts.key("slice", sliceId)] then
			for member, pageId in pairs(ctx.pages) do
				if pageId == p.page then
					local record = U.copy(slice)
					local measured, evidence = pcall(ctx.evidence, ctx, member, p)
					if measured then
						record.alpha = evidence.alpha
						ctx.alpha[evidence.alpha.fingerprint] = evidence.blocks
					else
						unmeasured[sliceId] = member
					end
					table.insert(ctx.proposals, {
						kind = "slice",
						id = sliceId,
						record = record,
						reader = "reviewed Studio cut",
						studio = true,
						sourceMember = member,
					})
					break
				end
			end
		end
	end
	local library, report = Merge.apply(project.library, id, ctx.proposals, source, choices)
	local function layout(page)
		return { image = page.image, parts = page.parts, width = page.width, height = page.height }
	end
	for sliceId, member in pairs(unmeasured) do
		local before, after = project.library.slices[sliceId], library.slices[sliceId]
		local pageId = before.pixels.page
		if
			not U.equal(layout(project.library.pages[pageId]), layout(library.pages[pageId]))
			or not U.equal(before.pixels, after.pixels)
			or not U.equal(before.alpha, after.alpha)
		then
			ctx:issue(
				"manual-cuts",
				"Saved cut "
					.. before.name
					.. " does not fit the new source; keep the Studio page geometry or correct the source layout.",
				member
			)
		end
	end
	for _, group in ipairs(report.geometryGroups) do
		if group.mixed then
			ctx:issue(
				"geometry-choice",
				"Image bindings and crop/alpha geometry have mixed Studio/file choices. Choose one value source for the geometry group.",
				nil
			)
		end
	end
	for hash, blocks in pairs(ctx.alpha) do
		library.alpha[hash] = blocks
	end
	report.issues = ctx.issues
	report.skipped = skipped
	report.gridProposals = ctx.gridProposals
	report.gridNotes = ctx.gridNotes
	report.frameProposals = ctx.frameProposals
	report.pageKinds = ctx.pageKinds
	report.animations = ctx.animations
	report.bindingChecks = ctx.bindingChecks
	report.structuredPages = U.copy(ctx.consumed)
	report.definitions = #ctx.proposals
	report.importId = id
	local candidate = U.copy(project)
	candidate.library = library
	local fits, refusal = pcall(PageCuts.guard, candidate, project, true)
	if not fits then
		ctx:issue("grid", tostring(refusal), nil)
	end
	local ok, problem = pcall(function()
		M.validate(candidate)
		Codec.pack(candidate, true)
		for mapId, doc in pairs(candidate.maps) do
			Collision.build(candidate, doc)
			Snapshots.pages(candidate, mapId, "import-preflight", false)
			Snapshots.pages(candidate, mapId, "import-preflight", true)
		end
	end)
	if not ok then
		ctx:issue("validation", tostring(problem), nil)
	end
	local uploadPages, retainedBindings = U.copy(ctx.pages), {}
	-- Kept geometry uses its accepted binding, not replacement source bytes. It
	-- must not ask the uploader to hash or publish old rectangles from a new file.
	for _, group in ipairs(report.geometryGroups) do
		if group.choice == "studio" and not group.mixed then
			for member, pageId in pairs(uploadPages) do
				if
					table.find(group.pages, pageId)
					and project.library.pages[pageId]
					and (library.pages[pageId].image or library.pages[pageId].parts)
					and U.equal(layout(library.pages[pageId]), layout(project.library.pages[pageId]))
				then
					uploadPages[member] = nil
					retainedBindings[member] = true
				end
			end
		end
	end
	for i = #ctx.issues, 1, -1 do
		local issue = ctx.issues[i]
		if issue.code == "upload-pending" and retainedBindings[issue.member] then
			table.remove(ctx.issues, i)
		end
	end
	for _, issue in ipairs(ctx.issues) do
		if issue.code == "intent" then
			uploadPages[issue.member] = nil
		end
	end
	local uploadOk, upload = pcall(Upload.prepare, library, uploadPages, members, function(member)
		return ctx:image(member)
	end, function(member, rect, digest)
		return ctx:cached(member, "part-digest", rect, digest)
	end)
	if uploadOk then
		report.upload = upload
		for _, issue in ipairs(upload.issues) do
			ctx:issue("parts", issue.message, issue.member)
		end
	else
		ctx:issue("parts", tostring(upload), nil)
	end
	local ready = true
	local uploadReady = uploadOk
	for _, issue in ipairs(ctx.issues) do
		if issue.blocking then
			ready = false
			if issue.code ~= "binding" and issue.code ~= "association" and issue.code ~= "upload-pending" then
				uploadReady = false
			end
		end
	end
	if report.upload then
		report.upload.ready = uploadReady
	end
	local plan = {
		id = options.planId or options.allocate("intake-"),
		library = library,
		libraryRevision = project.libraryRevision,
		projectHash = Hash.hex(U.encode(project)),
		report = report,
		ready = ready,
		created = os.clock(),
		identities = ctx.identities,
	}
	plan.digest = Hash.hex(U.encode({ library = library, report = report, projectHash = plan.projectHash }))
	return U.freeze(plan)
end
return Intake
