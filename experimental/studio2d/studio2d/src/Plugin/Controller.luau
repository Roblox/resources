-- The editor's state and its one path to the project: the open map, the selection, Undo, import
-- jobs and Set Dress. The panels and the agent endpoint call the controller, which prepares each
-- change as a transaction and commits it to storage.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ContentProvider = game:GetService("ContentProvider")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Selection = game:GetService("Selection")
local ServerStorage = game:GetService("ServerStorage")
local StudioTestService = game:GetService("StudioTestService")

-- The runtime's folder in ReplicatedStorage, and the remote in it that carries Set Dress
-- edits from a play test to the server.
local RUNTIME_ROOT_NAME = "Studio2D"
local SET_DRESS_REMOTE_NAME = "SetDress"
-- How long, in seconds, a play test waits for each of them.
local PLAY_START_TIMEOUT = 20

local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local M = require(Shared.Model)
local Codec = require(Shared.Codec)
local Transactions = require(Shared.Transactions)
local Collision = require(Shared.Collision)
local Snapshots = require(Shared.Snapshots)
local Commands = require(Shared.Commands)
local Dress = require(Shared.Dress)
local Version = require(Shared.Version)
local Semantic = require(Shared.Semantic)
local Hash = require(Shared.SHA256)
local Requirements = require(Shared.Requirements)
local Library = require(Shared.Library)
local Facts = require(Shared.Facts)
local CellSelection = require(script.Parent.CellSelection)
local Storage = require(script.Parent.Storage)
local StudioGuard = require(script.Parent.StudioGuard)
local Setup = require(script.Parent.Setup)
local Intake = require(script.Parent.Intake)
local IntakeAdapter = require(script.Parent.IntakeAdapter)
local ImportUpload = require(script.Parent.ImportUpload)
local ImportAnalysis = require(script.Parent.ImportAnalysis)
local ImportJobs = require(script.Parent.ImportJobs)
local PageCuts = require(script.Parent.PageCuts)
local PageBinding = require(script.Parent.PageBinding)
local ImageCheck = require(script.Parent.ImageCheck)
local ImagePreload = require(script.Parent.ImagePreload)
local Controller = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Controller.__index = Controller
local function decode(bytes)
	return HttpService:JSONDecode(bytes)
end
function Controller.preflight(candidate, previous, operations)
	local activation = false
	for _, operation in ipairs(operations or {}) do
		activation = activation or operation.kind == "activateImport"
	end
	PageBinding.guard(candidate, previous, activation)
	PageCuts.guard(candidate, previous, activation)
	IntakeAdapter.preflightBindings(candidate, previous)
end
function Controller.new(package, mode)
	local self = setmetatable({
		package = package,
		mode = mode or "Edit",
		selection = { nodes = {} },
		listeners = {},
		connections = {},
		tool = "move",
		snap = true,
		tab = "Objects",
		message = "Ready",
		importPlans = {},
		importDrafts = {},
		saveReceipts = {},
	}, Controller)
	if self.mode == "Edit" then
		self.storage = Storage.new()
		self.tx = Transactions.new(self.storage, {
			decode = decode,
			readCache = true,
			guid = function()
				return HttpService:GenerateGUID(false)
			end,
			importPlans = self.importPlans,
			preflight = Controller.preflight,
		})
		self.guard = StudioGuard.new({
			server = ServerStorage,
			selection = Selection,
			report = function(change)
				self:outsideChanged(change)
			end,
		})
		for _, event in ipairs({ ChangeHistoryService.OnUndo, ChangeHistoryService.OnRedo }) do
			table.insert(
				self.connections,
				event:Connect(function(waypoint)
					self:historyMoved(waypoint)
				end)
			)
		end
	end
	self.images = ImageCheck.new(function(ids, done)
		ImagePreload.run(ContentProvider, ids, done)
	end, function()
		self:imagesChecked()
	end)
	self:refresh()
	return self
end
-- Each bound page image that Roblox did not deliver in this plugin session.
function Controller:imageFailures()
	return if self.images then self.images:failures(self.project.library) else {}
end
function Controller:imagesChecked()
	if self.destroyed then
		return
	end
	local failures = self:imageFailures()
	local more = #failures - 1
	if failures[1] then
		self:status(
			failures[1].message
				.. (
					if more > 0
						then string.format(
							" %d more %s did not load; the Library column marks their art.",
							more,
							if more == 1 then "image" else "images"
						)
						else ""
				)
		)
	end
	self:changed("images")
end
function Controller:reload()
	self.tx:invalidate()
	return self:refresh()
end
function Controller:historyMoved(waypoint)
	local started = os.clock()
	if self.guard and type(waypoint) == "string" and waypoint:sub(1, 9) == "Studio2D." then
		self.guard:clearSelection()
		-- Undoing a Studio2D step must not silently accept an outside change that is still pending.
		if not self.outside then
			self.guard:accept()
		end
	end
	local guarded = os.clock()
	self:reload()
	self.lastHistory = {
		waypoint = waypoint,
		guardMs = (guarded - started) * 1000,
		totalMs = (os.clock() - started) * 1000,
		refresh = self.refreshTiming,
		editor = self.editorTiming,
		readCacheHit = self.tx and self.tx.lastReadCacheHit,
	}
end
-- Studio2D wrote this store state itself.
function Controller:wrote()
	self.outside = nil
	if self.guard then
		self.guard:accept()
	end
end
function Controller:guardStudioSelection()
	if self.guard then
		self.guard:clearSelection()
	end
end
local function outsideMessage(outside)
	local text = "The saved project changed outside Studio2D: " .. table.concat(outside.changes, "; ")
	if outside.count > #outside.changes then
		text ..= string.format("; and %d more", outside.count - #outside.changes)
	end
	if outside.undo and outside.undo:sub(1, 9) ~= "Studio2D." then
		text ..= ". Press Cmd+Z once now (Ctrl+Z on Windows) to restore it while Studio's Undo still holds the step: “" .. outside.undo .. "”."
	else
		text ..= ". Studio's newest undo step is not this change, so Undo will not restore it."
	end
	return text
		.. if outside.readable
			then " The project still reads. Continue editing only if you meant this change."
			else " The project cannot be read until the change is undone or a backup is restored."
end
function Controller:outsideChanged(change)
	if self.destroyed then
		return
	end
	if not change then
		if self.outside then
			self.outside = nil
			self:reload()
			self:status("The outside change was undone. Editing resumed")
			if self.onOutside then
				self.onOutside(nil)
			end
		end
		return
	end
	local readable = self:reload()
	local ok, canUndo, name = pcall(function()
		return ChangeHistoryService:GetCanUndo()
	end)
	local outside = {
		changes = change.list,
		count = change.count,
		readable = readable,
		undo = if ok and canUndo and type(name) == "string" then name else nil,
	}
	outside.message = outsideMessage(outside)
	self.outside = outside
	self:status(outside.message)
	if self.onOutside then
		self.onOutside(outside)
	end
end
function Controller:acknowledgeOutside()
	assert(not self.destroyed, "Editor was closed")
	assert(self.outside, "No outside change is waiting")
	assert(
		self.outside.readable and not self.problem,
		"The project cannot be read. Undo the change or restore a backup first"
	)
	self:wrote()
	self:status("Outside change accepted. Editing resumed")
	if self.onOutside then
		self.onOutside(nil)
	end
end
function Controller:onChange(callback)
	self.listeners[callback] = true
	return function()
		self.listeners[callback] = nil
	end
end
function Controller:changed(kind)
	local listeners = {}
	for callback in pairs(self.listeners) do
		table.insert(listeners, callback)
	end
	for _, callback in ipairs(listeners) do
		if self.listeners[callback] then
			local ok, problem = pcall(callback, self, kind or "document")
			if not ok then
				warn("Studio2D view refresh: " .. tostring(problem))
			end
		end
	end
end
function Controller:status(message)
	self.message = message
	self.messageSerial = (self.messageSerial or 0) + 1
	self:changed("status")
end
function Controller:select(selection)
	assert(not self.destroyed, "Editor was closed")
	selection = selection or { nodes = {} }
	U.fields(selection, U.set("nodes library cells collision"), "Selection")
	local doc = self:doc()
	U.list(selection.nodes or {}, 0, 65536, "Selected nodes")
	for _, key in ipairs(selection.nodes or {}) do
		assert(doc and doc.map.tree[key], "Selected layer disappeared")
	end
	if selection.library then
		U.fields(selection.library, U.set("kind id"), "Library selection")
		local kind = selection.library.kind
		local store = ({
			slice = "slices",
			tile = "tiles",
			page = "pages",
			character = "characters",
			source = "sources",
			terrainSet = "terrainSets",
		})[kind]
		assert(
			kind == "player" or store and self.project.library[store][selection.library.id],
			"Selected Library item disappeared"
		)
	end
	if selection.cells then
		CellSelection.validate(doc, selection.cells)
	end
	if selection.collision then
		assert(
			doc and doc.tileObjects[selection.collision.objectId] and U.integer(selection.collision.index, 1, 4),
			"Collision selection disappeared"
		)
	end
	self.selection = selection
	self.selectionGeneration = (self.selectionGeneration or 0) + 1
	self:changed("selection")
end
function Controller:refresh()
	if self.destroyed then
		return false
	end
	local started = os.clock()
	local ok, problem = pcall(function()
		if self.mode == "Edit" then
			self.project = self.tx:read()
			if self.mapId and not self.project.maps[self.mapId] then
				self.mapId = nil
			end
			self.mapId = self.mapId or self.project.startMapId or U.keys(self.project.maps)[1]
		else
			local player = Players.LocalPlayer
			local gui = player and player:FindFirstChild("PlayerGui") and player.PlayerGui:FindFirstChild("Studio2DMap")
			self.gameGui = gui
			local control = gui and gui:FindFirstChild("Studio2DControl")
			if control then
				self.project, self.mapId, self.mapSummaries = control:Invoke("snapshot")
				self.runtimeLibrary = self.project and self.project.library
				self:mergeEditorDefinitions()
			end
			self.project = self.project or M.project()
		end
		self.problem = nil
	end)
	local readAt = os.clock()
	if not ok then
		self.problem = tostring(problem)
		self.message = self.problem
		self.project = self.project or M.project()
	end
	self:reconcileSelection()
	if ok and self.images then
		self.images:check(self.project.library)
	end
	local uiAt = os.clock()
	self:changed()
	self.refreshTiming =
		{ readMs = (readAt - started) * 1000, reconcileMs = (uiAt - readAt) * 1000, uiMs = (os.clock() - uiAt) * 1000 }
	return ok
end
function Controller:reconcileSelection()
	local selection = self.selection
	local doc = self:doc()
	local nodes = {}
	for _, key in ipairs(selection.nodes or {}) do
		if doc and doc.map.tree[key] then
			table.insert(nodes, key)
		end
	end
	selection.nodes = nodes
	if selection.cells then
		selection.cells = CellSelection.prune(doc, selection.cells)
	end
	if selection.collision then
		local hit = selection.collision
		local object = doc and doc.tileObjects[hit.objectId]
		if not object then
			selection.collision = nil
		else
			local geometry = Library.collision(self.project.library, object, doc.map.view)
			if not geometry.shapes or not geometry.shapes[hit.index] then
				selection.collision = nil
			end
		end
	end
	if selection.library then
		local item = selection.library
		local store = ({
			slice = "slices",
			tile = "tiles",
			page = "pages",
			character = "characters",
			source = "sources",
			terrainSet = "terrainSets",
		})[item.kind]
		if item.kind ~= "player" and (not store or not self.project.library[store][item.id]) then
			selection.library = nil
		end
	end
end
function Controller:doc()
	return self.project and self.mapId and self.project.maps[self.mapId]
end
function Controller:mapCatalog()
	if self.mode == "Play" then
		return self.mapSummaries or {}
	end
	local catalog = {}
	for id, doc in pairs(self.project.maps) do
		catalog[id] = { name = doc.map.name, view = doc.map.view }
	end
	return catalog
end
function Controller:mergeEditorDefinitions()
	if not self.project or not self.runtimeLibrary then
		return
	end
	local merged = {}
	for kind, records in pairs(self.runtimeLibrary) do
		merged[kind] = if kind == "player" then records else table.clone(records)
	end
	self.project.library = merged
	if not self.editorDefinitions or self.editorDefinitions.revision ~= self.project.libraryRevision then
		return
	end
	for kind, records in pairs(self.editorDefinitions.library) do
		if kind ~= "player" then
			for id, record in pairs(records) do
				if self.project.library[kind][id] == nil then
					self.project.library[kind][id] = record
				end
			end
		end
	end
end
function Controller:browseLibrary(request)
	assert(self.mode == "Play" and self.dressSession, "Set Dress is not connected")
	local response = ReplicatedStorage.Studio2D.Transport.SetDress:InvokeServer({
		action = "catalog",
		session = self.dressSession,
		mapId = self.mapId,
		request = request,
	})
	assert(response.ok, response.error)
	return response.value
end
function Controller:readLibraryItem(kind, id)
	assert(self.mode == "Play" and self.dressSession, "Set Dress is not connected")
	local deadline = os.clock() + 30
	while self.libraryReading do
		assert(not self.destroyed and os.clock() < deadline, "Library is busy; select the item again")
		task.wait()
	end
	assert(not self.destroyed, "Editor was closed")
	self.libraryReading = true
	local session, revision = self.dressSession, self.project.libraryRevision
	local ok, library = pcall(function()
		local remote = ReplicatedStorage.Studio2D.Transport.SetDress
		local first = remote:InvokeServer({ action = "library", session = session, kind = kind, id = id, index = 1 })
		assert(first.ok, first.error)
		local header = first.value
		assert(U.integer(header.count, 1, 512), "Invalid Library page count")
		local pages = { header.page }
		for index = 2, header.count do
			assert(not self.destroyed and self.dressSession == session, "Library selection was interrupted")
			local result =
				remote:InvokeServer({ action = "library", session = session, token = header.token, index = index })
			assert(result.ok, result.error)
			local value = result.value
			assert(
				value.token == header.token
					and value.manifest == header.manifest
					and value.count == header.count
					and value.session == header.session
					and value.libraryRevision == header.libraryRevision,
				"Mixed Library lease"
			)
			pages[index] = value.page
		end
		local entries, wire = Codec.assemble(pages, decode)
		assert(
			not self.destroyed and self.dressSession == session and self.project.libraryRevision == revision,
			"Library selection was interrupted"
		)
		assert(
			header.session == session
				and header.libraryRevision == revision
				and wire.session == session
				and wire.manifest == header.manifest
				and wire.libraryRevision == revision,
			"Stale Library projection"
		)
		local projection = Codec.unpack(entries, decode)
		assert(
			not next(projection.maps)
				and not next(projection.library.imports)
				and not next(projection.library.overrides),
			"Library browse includes private project data"
		)
		return projection.library
	end)
	self.libraryReading = false
	if not ok then
		error(library, 0)
	end
	return library
end
function Controller:loadLibraryItem(kind, id, isCurrent)
	local store = assert(Facts.stores[kind], "Unknown Library kind")
	if self.runtimeLibrary and self.runtimeLibrary[store][id] then
		self.editorDefinitions = nil
		self:mergeEditorDefinitions()
		return
	end
	if self.editorDefinitions and self.editorDefinitions.library[store][id] then
		return
	end
	local library = self:readLibraryItem(kind, id)
	if isCurrent and not isCurrent() then
		return false
	end
	self.editorDefinitions = { library = library, revision = self.project.libraryRevision }
	self:mergeEditorDefinitions()
	return true
end
function Controller:spawnCatalog(mapId)
	if self.project.maps[mapId] then
		return self.project.maps[mapId].map.spawns
	end
	assert(self.mode == "Play" and self.dressSession, "Destination map is unavailable")
	self.spawnCache = self.spawnCache or {}
	local cached = self.spawnCache[mapId]
	if cached and os.clock() - cached.at < 2 then
		return cached.spawns
	end
	local response = ReplicatedStorage.Studio2D.Transport.SetDress:InvokeServer({
		action = "spawns",
		session = self.dressSession,
		mapId = mapId,
	})
	assert(response.ok, response.error)
	self.spawnCache[mapId] = { spawns = response.value.spawns, at = os.clock() }
	return response.value.spawns
end
function Controller:describe()
	local commands = {}
	for _, name in ipairs(Commands.names) do
		if self.mode == "Edit" or Commands.dress[name] then
			table.insert(commands, name)
		end
	end
	return {
		protocol = Version.protocol,
		version = Version.editor,
		runtime = Version.runtime,
		source = self.package and self.package:GetAttribute("Studio2DSource") or "development",
		runtimeSource = self.package and self.package:GetAttribute("Studio2DRuntimeSource") or "development",
		formats = { schema = 4, project = 9, resource = 2, map = 11, wire = 10, import = 2 },
		capabilities = U.copy(Version.capabilities),
		commands = commands,
		mode = self.mode,
		editorSession = self.session,
		dressConnected = self.dressSession ~= nil,
		upload = if self.mode == "Edit"
			then {
				available = self.upload ~= nil,
				configured = self.upload ~= nil,
				nativeVerified = self.uploadVerified == true,
				prerequisite = "Local plugin + CreateAssetAsync Luau API Studio beta; restart Studio after enabling",
				requestsPerMinute = 30,
				creator = U.copy(self.uploadCreator),
				problem = self.uploadProblem,
				partPixels = 1024,
				partsPerPage = 64,
				partsPerBatch = ImportUpload.limit,
			}
			else nil,
		importJobs = if self.mode == "Edit"
			then { version = 1, available = self.importJobs ~= nil, problem = self.importJobProblem }
			else nil,
		scope = { arches = "first release", dualRouteBridges = "later", phone = "excluded" },
	}
end
function Controller:enableUpload(plugin)
	if self.mode ~= "Edit" then
		return
	end
	local ok, problem = pcall(function()
		self.uploadCreator = ImportUpload.creator(IntakeAdapter.creator())
		self.upload = ImportUpload.new({
			read = function()
				return plugin:GetSetting("Studio2D.UploadReceipts.v1")
			end,
			write = function(value)
				plugin:SetSetting("Studio2D.UploadReceipts.v1", value)
			end,
		})
	end)
	if not ok then
		self.uploadProblem = tostring(problem)
	end
	local jobsOk, jobs = pcall(ImportJobs.new, self, {
		read = function()
			return plugin:GetSetting("Studio2D.ImportJobs.v1")
		end,
		write = function(value)
			plugin:SetSetting("Studio2D.ImportJobs.v1", value)
		end,
	})
	if jobsOk then
		self.importJobs = jobs
		if jobs:unfinished() then
			self:status("An import stopped when Studio closed. Choose Import to resume or cancel it.")
		end
	else
		self.importJobProblem = tostring(jobs)
	end
end

function Controller:startImportJob(id, digest, creator)
	assert(self.importJobs, self.importJobProblem or "Import jobs need the loaded local plugin")
	return self.importJobs:start(id, digest, creator)
end
function Controller:importStatus(id)
	assert(self.importJobs, self.importJobProblem or "Import jobs need the loaded local plugin")
	return self.importJobs:status(id)
end
function Controller:resumeImportJob(id, retry)
	assert(self.importJobs, self.importJobProblem or "Import jobs need the loaded local plugin")
	return self.importJobs:resume(id, retry)
end

function Controller:uploadImport(id, digest, uploadDigest, creator, options)
	assert(not self.destroyed and self.mode == "Edit" and not self.playing, "Upload is available in Edit after Stop")
	assert(self.upload, self.uploadProblem or "Activate the locally loaded plugin to upload")
	assert(not self.uploadActive, "Another upload part is in progress")
	local draft = assert(self.importDrafts[id], "Import draft expired")
	assert(not ImportJobs.locked(draft.job), "This import is owned by its queued or running job")
	assert(not (self.importJobs and self.importJobs.active), "Wait for the active import job")
	assert(not draft.busy, "Import review is already updating")
	local plan = assert(draft.plan, "Resolve the import errors first")
	assert(
		plan.digest == digest and plan.report.upload and plan.report.upload.digest == uploadDigest,
		"Import or source parts changed; review again before uploading"
	)
	assert(plan.report.upload.ready, "Resolve slicing, collision and source issues before uploading")
	creator = ImportUpload.creator(creator or self.uploadCreator)
	options = options or {}
	U.fields(options, U.set("members retry reconcile"), "Upload options")
	if options.reconcile and draft.job then
		assert(
			ImportJobs.parts(plan) == draft.job.parts and U.equal(creator, draft.job.creator),
			"Reconcile only the frozen source parts and creator"
		)
	else
		assert(os.clock() - plan.created <= 300, "Import review expired; prepare again before uploading")
		self:checkImportBaseline(draft)
	end
	local result = self:stepImportUpload(draft, creator, options)
	if options.reconcile and draft.job then
		draft.job.state = "paused"
		self.importJobs:changed(draft.job)
	end
	return result
end
-- Internal unit shared by the compatibility operation and background jobs.
function Controller:stepImportUpload(draft, creator, options)
	assert(not self.uploadActive, "Another upload part is in progress")
	local id, plan = draft.id, draft.plan
	local digest, uploadDigest = plan.digest, plan.report.upload.digest
	self.uploadActive, draft.busy, draft.uploading = id, true, true
	local ok, result = pcall(function()
		if options.reconcile then
			local requested = options.reconcile
			local found
			for _, page in ipairs(plan.report.upload.pages) do
				for _, part in ipairs(page.parts) do
					if ImportUpload.key(page, part, creator) == requested.key then
						found = { page = page, part = part }
					end
				end
			end
			assert(found, "Receipt does not belong to these reviewed source parts and creator")
			local evidence =
				IntakeAdapter.probe(draft.members, draft.analysis)(requested.image, found.page.member, found.part.rect)
			return { status = "reconciled", receipt = self.upload:reconcile(requested.key, requested.image, evidence) }
		end
		if not draft.publisher then
			local publish = IntakeAdapter.publisher(draft.members, draft.analysis)
			draft.publisher = function(page, part, owner)
				local outcome = publish(page, part, owner)
				if outcome.outcome == "succeeded" then
					self.uploadVerified = true
				end
				return outcome
			end
		end
		local progress = self.upload:step(plan.report.upload, creator, options.members, draft.publisher, {
			retry = options.retry == true,
			cancelled = function()
				return self.destroyed or draft.closed == true or self.playing == true
			end,
		})
		for member, binding in pairs(progress.bindings) do
			draft.bindings[member] = U.copy(binding)
		end
		progress.creator = creator
		progress.draftId, progress.digest, progress.uploadDigest = id, digest, uploadDigest
		draft.uploadResult = U.copy(progress)
		return progress
	end)
	self.uploadActive, draft.busy, draft.uploading = nil, false, false
	if draft.closed and not self.destroyed then
		self:cancelImport(id)
	end
	if not ok then
		error(result, 0)
	end
	return result
end
function Controller:prepare(operations, label, expected)
	assert(not self.destroyed, "Editor was closed")
	assert(
		self.mode == "Edit" and not self.playing and StudioTestService.EditModeActive,
		"Prepare this Edit command after Stop"
	)
	assert(not self.outside, self.outside and self.outside.message)
	assert(not self.problem, self.problem)
	local plan = self.tx:prepare(operations, label, expected)
	if self.destroyed then
		self.tx:cancel(plan.id)
		error("Editor was closed", 0)
	end
	return plan
end
function Controller:commit(plan, reviewDigest)
	assert(not self.destroyed, "Editor was closed")
	if self.mode == "Play" then
		return self:execute(plan.operations, plan.label, reviewDigest)
	end
	assert(self.mode == "Edit" and not self.playing and StudioTestService.EditModeActive, "Commit only after Stop")
	assert(not self.outside, self.outside and self.outside.message)
	local receipt = self.tx:commit(plan.id, plan.digest, reviewDigest)
	self:wrote()
	self.message = receipt.noop and "No change" or plan.label
	self:refresh()
	if receipt.report.selection then
		self:select(receipt.report.selection)
	end
	if not self.setupQueued then
		self.setupQueued = true
		task.defer(function()
			self.setupQueued = false
			if not self.destroyed then
				self:ensureSetup()
			end
		end)
	end
	return receipt
end
function Controller:execute(operations, label, reviewDigest)
	assert(not self.destroyed, "Editor was closed")
	if self.mode == "Play" then
		assert(self.dressSession and not self.locked, "Set Dress is not connected or is locked")
		local session, sequence = self.dressSession, self.sequence + 1
		local remote = ReplicatedStorage.Studio2D.Transport.SetDress
		if not reviewDigest then
			local preview = remote:InvokeServer({
				action = "preview",
				session = session,
				sequence = sequence,
				operations = operations,
			})
			assert(preview.ok, preview.error)
			assert(not self.destroyed and self.dressSession == session, "Set Dress was closed")
			if preview.value.report.reviewRequired then
				local plan = { operations = operations, label = label, report = preview.value.report }
				if self.onReview then
					self.onReview(plan)
				end
				return { review = plan }
			end
		end
		assert(
			not self.destroyed and self.dressSession == session and self.sequence + 1 == sequence,
			"Set Dress changed while previewing; retry the edit"
		)
		local response = remote:InvokeServer({
			action = "apply",
			session = session,
			sequence = sequence,
			operations = operations,
			reviewDigest = reviewDigest,
		})
		assert(response.ok, response.error)
		if self.destroyed or self.dressSession ~= session then
			return response.value
		end
		self.sequence = response.value.sequence
		if self.gameGui then
			self.gameGui.Studio2DControl:Invoke("sync", response.value)
		end
		if self.destroyed then
			return response.value
		end
		self:refresh()
		self.message = label or "Edited live map"
		self:changed()
		if response.value.report and response.value.report.selection then
			self:select(response.value.report.selection)
		end
		return response.value
	end
	local plan = self:prepare(operations, label)
	if plan.report.reviewRequired and not reviewDigest then
		if self.onReview then
			self.onReview(plan)
		end
		return { review = plan }
	end
	return self:commit(plan, reviewDigest)
end
function Controller:undo(redo)
	assert(not self.destroyed, "Editor was closed")
	if self.mode == "Play" then
		assert(self.dressSession and not self.locked, "Set Dress is unavailable or locked")
		local response = ReplicatedStorage.Studio2D.Transport.SetDress:InvokeServer({
			action = if redo then "redo" else "undo",
			session = self.dressSession,
			sequence = self.sequence + 1,
		})
		assert(response.ok, response.error)
		if self.destroyed then
			return response.value
		end
		self.sequence = response.value.sequence
		if self.gameGui then
			self.gameGui.Studio2DControl:Invoke("sync", response.value)
		end
		self:refresh()
	else
		if redo then
			ChangeHistoryService:Redo()
		else
			ChangeHistoryService:Undo()
		end
	end
end
function Controller:switch(mapId)
	assert(not self.destroyed, "Editor was closed")
	if self.mode == "Play" then
		assert(self.dressSession, "Set Dress is not connected")
		local response = ReplicatedStorage.Studio2D.Transport.SetDress:InvokeServer({
			action = "switch",
			session = self.dressSession,
			mapId = mapId,
		})
		assert(response.ok, response.error)
		if self.destroyed then
			return
		end
		if self.gameGui then
			self.gameGui.Studio2DControl:Invoke("sync", response.value)
		end
		if self.destroyed then
			return
		end
		self:select({ nodes = {} })
		self:refresh()
	else
		assert(self.project.maps[mapId], "Missing map")
		self.mapId = mapId
		self:select({ nodes = {} })
		self:changed()
	end
end
function Controller:setup()
	assert(not self.destroyed, "Editor was closed")
	assert(self.mode == "Edit" and not self.playing and StudioTestService.EditModeActive, "Game setup is Edit-only")
	local p = self.tx:read()
	M.validate(p)
	assert(p.startMapId, "Create a start map first")
	Requirements.check(Version, Requirements.from(p))
	for id, doc in pairs(p.maps) do
		Collision.build(p, doc)
		Snapshots.pages(p, id, "setup-preflight", false)
	end
	Setup.inspect(self.package)
	local result = Setup.install(self.package)
	self.setupProblem = nil
	self:status("Game ready · " .. result.version)
	return result
end
function Controller:ensureSetup()
	if
		self.destroyed
		or self.mode ~= "Edit"
		or self.playing
		or self.problem
		or not self.project.startMapId
		or self.settingUp
		or Setup.current(self.package)
	then
		return
	end
	local owned = ReplicatedStorage:FindFirstChild("Studio2D")
	local authorized = self.setupConsent or owned and owned:GetAttribute("Studio2DOwned") == true
	if not authorized then
		if self.onSetupRequired and not self.setupDeferred then
			self.setupDeferred = true
			self.onSetupRequired()
		end
		return
	end
	self.settingUp = true
	local ok, problem = pcall(self.setup, self)
	self.settingUp = false
	if not ok then
		self.setupProblem = tostring(problem)
		self:status("Game setup needs attention: " .. self.setupProblem)
	end
end
function Controller:recover(transactionId)
	assert(not self.destroyed, "Editor was closed")
	assert(self.mode == "Edit" and not self.playing and StudioTestService.EditModeActive, "Recover only after Stop")
	self.storage:recover(transactionId, decode)
	self:wrote()
	self:reload()
	self:status("Recovered the saved preimage")
end
function Controller:recoveryReview()
	assert(not self.destroyed, "Editor was closed")
	assert(self.mode == "Edit", "Recovery is available after Stop")
	local review = self.storage:review(decode)
	local ok, canUndo, name = pcall(function()
		return ChangeHistoryService:GetCanUndo()
	end)
	if ok and canUndo and type(name) == "string" and name:sub(1, 9) ~= "Studio2D." then
		review.outsideUndo = name
	end
	return review
end
function Controller:restoreBackup(backupId, expected)
	assert(not self.destroyed, "Editor was closed")
	assert(self.mode == "Edit" and not self.playing and StudioTestService.EditModeActive, "Restore only after Stop")
	assert(not pcall(self.tx.read, self.tx), "The project reads normally; use Undo for ordinary edits")
	self.storage:restore(backupId, decode, expected, self.tx:id("tx-"))
	self:wrote()
	self:reload()
	self:status("Restored the saved project from " .. backupId)
end
-- The editor holds only the draft that its review shows; agents hold up to two of their own.
function Controller:importBaseline()
	local project, entries, root = self.tx:read()
	return project, { root = root, entries = Hash.hex(U.encode(entries or {})), generation = self.tx.generation }
end
function Controller:checkImportBaseline(draft)
	assert(not self.outside, "Acknowledge or undo the outside change before continuing import")
	local project, token = self:importBaseline()
	assert(
		Hash.hex(U.encode(project)) == Hash.hex(U.encode(draft.baseline))
			and (
				not draft.token
				or token.root == draft.token.root
					and token.entries == draft.token.entries
					and token.generation == draft.token.generation
			),
		"Project changed; refresh the import review before continuing"
	)
end
function Controller:startImport(files, importId, handles, baseline, editor, token, options)
	assert(not self.destroyed, "Editor was closed")
	assert(self.mode == "Edit" and not self.playing, "Import is available after Stop")
	local held = 0
	for _, other in pairs(self.importDrafts) do
		if (other.editor == true) == (editor == true) then
			held += 1
		end
	end
	assert(held < (if editor then 1 else 2), "Finish or cancel an existing import before starting another")
	if not baseline then
		baseline, token = self:importBaseline()
	end
	local previous = importId and assert(baseline.library.imports[importId], "Reimport record disappeared")
	options = options or {}
	U.fields(
		options,
		U.set("settings bindings choices identities newImportId draftId source requireIntent"),
		"Initial import options"
	)
	local id = options.draftId or self.tx:id("draft-")
	assert(not self.importDrafts[id], "Import draft already exists")
	local draft = {
		id = id,
		editor = editor == true or nil,
		baseline = baseline,
		token = token,
		files = files,
		handles = handles,
		importId = importId,
		newImportId = importId or options.newImportId or self.tx:id("import-"),
		settings = U.copy(options.settings or previous and previous.settings or {}),
		bindings = U.copy(options.bindings or {}),
		choices = U.copy(options.choices or {}),
		identities = U.copy(options.identities or {}),
		requireIntent = options.requireIntent,
		expectedSource = options.source,
		created = os.clock(),
	}
	self.importDrafts[id] = draft
	return self:reviewImport(id)
end
function Controller:pickImport(importId, options, resumeId)
	assert(not self.destroyed, "Editor was closed")
	assert(self.mode == "Edit" and not self.playing, "Import is available after Stop")
	local baseline, token = self:importBaseline()
	local files, handles = IntakeAdapter.pick()
	if #files == 0 then
		return nil
	end
	if resumeId then
		return self:restoreImport(resumeId, files, handles)
	end
	local ok, draft = pcall(
		self.startImport,
		self,
		files,
		importId,
		handles,
		baseline,
		nil,
		token,
		options or { requireIntent = true }
	)
	if not ok then
		IntakeAdapter.release({ handles = handles })
		error(draft, 0)
	end
	return draft
end
function Controller:returningImportJob()
	return self.importJobs and self.importJobs:returning()
end
-- Picking an unfinished job's exact source batch again is how a person returns to that job.
function Controller:importJobFor(files)
	local jobs = self.importJobs
	if not jobs or not jobs:unfinished() then
		return nil
	end
	local ok, _, fingerprint = pcall(Intake.acquire, files)
	local job = ok and jobs:unfinished(fingerprint)
	return if job then job.id else nil
end
function Controller:restoreImport(jobId, files, handles)
	assert(self.importJobs, self.importJobProblem)
	local ok, draft = pcall(self.importJobs.restore, self.importJobs, jobId, files, handles)
	if not ok or not draft then
		IntakeAdapter.release({ handles = handles })
	end
	if not ok then
		error(draft, 0)
	end
	return draft
end
function Controller:reviewImport(id, patch, job)
	assert(not self.destroyed, "Editor was closed")
	assert(self.mode == "Edit" and not self.playing, "Import is available after Stop")
	local draft = assert(self.importDrafts[id], "Import draft expired")
	assert(not draft.cutReview, "Use cut review commands for saved artwork")
	assert(not draft.busy, "Import review is already updating")
	assert(
		not ImportJobs.locked(draft.job) or draft.job == job,
		"Wait for or cancel the queued import before changing review"
	)
	draft.busy = true
	local ok, problem = pcall(function()
		if patch then
			U.fields(patch, U.set("settings bindings choices refresh"), "Import review")
			if patch.refresh then
				draft.baseline, draft.token = self:importBaseline()
				if not job then
					draft.choices = {}
				end
			end
			for key, value in pairs(patch) do
				if key ~= "refresh" then
					draft[key] = U.copy(value)
				end
			end
		end
		if draft.plan then
			self.importPlans[draft.plan.id] = nil
		end
		if draft.commitPlan then
			self.tx:cancel(draft.commitPlan.id)
			draft.commitPlan = nil
		end
		if not draft.acquired then
			local members, fingerprint, skipped = Intake.acquire(draft.files)
			assert(
				not draft.expectedSource or draft.expectedSource == fingerprint,
				"Source batch differs from the resume journal; reselect the original files or start a new import"
			)
			draft.acquired = { members = members, fingerprint = fingerprint, skipped = skipped }
			draft.members = members
			draft.analysis = ImportAnalysis.new(members)
		end
		draft.plan = Intake.prepare(draft.baseline, draft.files, {
			acquired = draft.acquired,
			analysis = draft.analysis,
			importId = draft.importId,
			newImportId = draft.newImportId,
			identities = draft.identities,
			settings = draft.settings,
			bindings = draft.bindings,
			choices = draft.choices,
			requireIntent = draft.requireIntent,
			allocate = function(prefix)
				return self.tx:id(prefix)
			end,
			decode = decode,
			probe = IntakeAdapter.probe(draft.members, draft.analysis),
			step = function()
				assert(not self.destroyed and not self.playing and not draft.closed, "Import interrupted")
				task.wait()
			end,
		})
		assert(not self.destroyed and self.importDrafts[id] == draft, "Import was closed")
		draft.identities = U.copy(draft.plan.identities)
		self.importPlans[draft.plan.id] = draft.plan
		draft.problem = nil
	end)
	draft.busy = false
	if not ok then
		draft.problem = tostring(problem)
		draft.plan = nil
	end
	return draft
end
function Controller:applyImport(id, digest, job)
	assert(not self.destroyed, "Editor was closed")
	local draft = assert(self.importDrafts[id], "Import draft expired")
	assert(not draft.busy, "Wait for the current import operation to finish")
	assert(
		not ImportJobs.locked(draft.job) or draft.job == job,
		"Activation belongs to the queued or running import job"
	)
	self:checkImportBaseline(draft)
	local plan = assert(draft.plan, "Resolve the import errors first")
	assert(plan.digest == digest, "Import review changed; review it again")
	if not draft.commitPlan then
		draft.commitPlan = self:prepare({
			{
				kind = if draft.cutReview then "applyCutReview" else "activateImport",
				planId = plan.id,
				digest = digest,
			},
		}, if draft.cutReview then "Edit artwork cuts" else "Import artwork")
	end
	assert(not draft.closed and self.importDrafts[id] == draft, "Import cancelled before activation")
	local receipt = self:commit(draft.commitPlan)
	if job then
		draft.job = nil
	end
	self:cancelImport(id)
	return receipt
end
function Controller:cancelImport(id)
	local draft = self.importDrafts[id]
	if self.importJobs and (not draft or draft.job) then
		self.importJobs:cancel(id)
	end
	if not draft then
		return
	end
	if draft.uploading or draft.job and draft.job.running then
		draft.closed = true
		return
	end
	assert(not draft.busy, "Wait for the current import read to finish")
	if draft.plan then
		self.importPlans[draft.plan.id] = nil
	end
	if draft.commitPlan then
		self.tx:cancel(draft.commitPlan.id)
	end
	IntakeAdapter.release(draft)
	self.importDrafts[id] = nil
end
function Controller:beginDress(pluginSession, baseline)
	assert(self.mode == "Play", "Dress handshake belongs to Play")
	-- These two waits are necessary. Roblox does not promise a plugin that the place has
	-- loaded on this client, and the server makes the SetDress remote when the game starts.
	local root = ReplicatedStorage:WaitForChild(RUNTIME_ROOT_NAME, PLAY_START_TIMEOUT)
	assert(root, "Runtime is not installed")
	local remote = root.Transport:WaitForChild(SET_DRESS_REMOTE_NAME, PLAY_START_TIMEOUT)
	assert(remote, "Studio Set Dress endpoint is unavailable")
	local response = remote:InvokeServer({ action = "begin", pluginSession = pluginSession })
	assert(response.ok, response.error)
	assert(response.value.baseline == baseline, "Edit/Play baselines differ; Stop and retry")
	self.dressSession = response.value.session
	self.sequence = response.value.sequence
	self:refresh()
	self:status("Set Dress connected · Set Dress button or Cmd/Ctrl+Shift+8 to edit")
end
function Controller:setDress(active)
	assert(self.mode == "Play" and self.dressSession, "Set Dress is not connected")
	self:refresh()
	assert(self.gameGui and self.gameGui:FindFirstChild("Studio2DControl"), "Play view is not ready")
	self.gameGui.Studio2DControl:Invoke("dress", active)
	self.activeDress = active
	self:refresh()
end
function Controller:saveDress()
	assert(self.mode == "Play" and self.dressSession, "Set Dress is not connected")
	local remote = ReplicatedStorage.Studio2D.Transport.SetDress
	local parts, first = {}, nil
	local index = 1
	repeat
		local response = remote:InvokeServer({ action = "save", session = self.dressSession, index = index })
		assert(response.ok, response.error)
		local value = response.value
		if first then
			assert(
				value.session == first.session
					and value.hash == first.hash
					and value.count == first.count
					and value.bytes == first.bytes,
				"Mixed dress pages"
			)
		else
			first = value
		end
		assert(value.index == index and value.count <= 525 and #value.chunk <= 8000, "Invalid dress page")
		parts[index] = value.chunk
		index += 1
	until index > first.count
	local bytes = table.concat(parts)
	assert(#bytes == first.bytes, "Incomplete dress save")
	local payload = decode(bytes)
	Dress.validateSave(payload)
	self.locked = true
	assert(self.sendSave, "Edit bridge is not connected")
	self.sendSave(payload)
	self:status("Draft received · Stop to save into the project")
	return { hash = payload.hash, session = payload.session, sequence = payload.sequence }
end
function Controller:acceptSave(payload)
	assert(
		self.mode == "Edit" and not self.playing and StudioTestService.EditModeActive,
		"Dress saves apply only after Stop"
	)
	Dress.validateSave(payload)
	if self.saveReceipts[payload.hash] then
		return self.saveReceipts[payload.hash]
	end
	assert(
		self.pendingDraft and self.pendingDraft.hash == payload.hash,
		"This draft was not received by the Edit bridge or its receipt expired"
	)
	local project = self.tx:read()
	assert(project.libraryRevision == payload.libraryRevision, "Library changed since Play; dress draft retained")
	assert(
		Hash.hex(U.encode(project.library)) == payload.libraryHash,
		"Library semantics changed since Play; dress draft retained"
	)
	Semantic.check(project, payload.guards)
	local pending = self.pendingSavePlan
	if not pending or pending.hash ~= payload.hash or not self.tx.plans[pending.plan.id] then
		if pending then
			self.tx:cancel(pending.plan.id)
		end
		pending = {
			hash = payload.hash,
			plan = self.tx:prepare(
				{ { kind = "dressSave", session = payload.session, hash = payload.hash } },
				"Save Set Dress",
				nil,
				payload.delta
			),
		}
		self.pendingSavePlan = pending
	end
	local receipt = self:commit(pending.plan)
	self.saveReceipts[payload.hash] = receipt
	self.saveReceiptOrder = self.saveReceiptOrder or {}
	table.insert(self.saveReceiptOrder, payload.hash)
	while #self.saveReceiptOrder > 128 do
		self.saveReceipts[table.remove(self.saveReceiptOrder, 1)] = nil
	end
	self.pendingSavePlan = nil
	if self.pendingDraft and self.pendingDraft.hash == payload.hash then
		self.pendingDraft = nil
	end
	return receipt
end
function Controller:destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true
	for _, draft in pairs(self.importDrafts) do
		IntakeAdapter.release(draft)
	end
	table.clear(self.importDrafts)
	table.clear(self.importPlans)
	if self.tx then
		self.tx:invalidate()
		self.tx.readViews = {}
	end
	if self.guard then
		self.guard:destroy()
	end
	for _, connection in ipairs(self.connections) do
		connection:Disconnect()
	end
	self.listeners = {}
end
require(script.Parent.CutController).extend(Controller)
return Controller
