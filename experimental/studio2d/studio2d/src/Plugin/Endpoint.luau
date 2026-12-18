-- The agent endpoint. It lets a tool outside the editor, such as an AI agent, send the same
-- commands that the editor uses. docs/studio2d-agent-protocol.md describes the requests and replies.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local StudioTestService = game:GetService("StudioTestService")

local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local Version = require(Shared.Version)
local Hash = require(Shared.SHA256)
local Requirements = require(Shared.Requirements)
local Queue = require(script.Parent.RequestQueue)
local ImportJobs = require(script.Parent.ImportJobs)
local Endpoint = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Endpoint.__index = Endpoint
local commands = {
	"describe",
	"project",
	"scene",
	"selection",
	"switch",
	"select",
	"diagnostics",
	"prepare",
	"commit",
	"apply",
	"cancel",
	"setup",
	"recover",
	"restore",
	"undo",
	"redo",
	"input_begin",
	"input_chunk",
	"input_cancel",
	"input_transfer",
	"import_prepare",
	"import_pick",
	"import_start",
	"import_status",
	"import_resume",
	"import_review",
	"import_upload",
	"import_apply",
	"import_cancel",
	"cuts_open",
	"cuts_edit",
	"cuts_inspect",
	"cuts_refresh",
	"cuts_apply",
	"cuts_cancel",
	"result_release",
}
local playCommands = {
	"describe",
	"project",
	"scene",
	"selection",
	"switch",
	"select",
	"diagnostics",
	"apply",
	"undo",
	"redo",
	"result_release",
}

function Endpoint.new(controller)
	-- Roblox makes PlayerGui for each player at run time, so this wait is necessary.
	local parent = if controller.mode == "Play" then Players.LocalPlayer:WaitForChild("PlayerGui") else ServerStorage
	local old = parent:FindFirstChild("Studio2DAuthoring")
	if old then
		assert(old:GetAttribute("Studio2DOwned"), "Authoring endpoint name is occupied")
		old:Destroy()
	end
	local root = Instance.new("Folder")
	root.Name = "Studio2DAuthoring"
	root.Archivable = false
	root:SetAttribute("Studio2DOwned", true)
	root:SetAttribute("Protocol", Version.protocol)
	root:SetAttribute("EditorSession", controller.session)
	root.Parent = parent
	local request = Instance.new("StringValue")
	request.Name = "Request"
	request.Parent = root
	local response = Instance.new("StringValue")
	response.Name = "Response"
	response.Parent = root
	local self = setmetatable({
		root = root,
		request = request,
		response = response,
		controller = controller,
		inputs = {},
		artifacts = {},
		artifactSerial = 0,
	}, Endpoint)
	self.delivery = Queue.new({
		decode = function(bytes)
			return HttpService:JSONDecode(bytes)
		end,
		session = function()
			return controller.session
		end,
		dispatch = function(r, work)
			return self:dispatch(r, work)
		end,
		emit = function(id, value)
			return self:reply(id, value)
		end,
		deliveryError = function(problem)
			warn("Studio2D response delivery failed: " .. problem)
		end,
		replay = function(bytes, id, nextSequence)
			local result = HttpService:JSONDecode(bytes)
			local artifact = result.result and result.result.artifact
			local folder = self.root:FindFirstChild("Artifacts")
			if artifact and (not folder or not folder:FindFirstChild(artifact)) then
				self:reply(id, {
					ok = false,
					nextSequence = nextSequence,
					error = "Result artifact expired; query current state. This operation remains consumed.",
				})
			else
				result.nextSequence = nextSequence
				self.response.Value = U.encode(result)
			end
		end,
	})
	self.connection = request:GetPropertyChangedSignal("Value"):Connect(function()
		local bytes = request.Value
		task.defer(function()
			self.delivery:receive(bytes)
		end)
	end)
	return self
end

function Endpoint:reply(id, value)
	local result = {
		requestId = id,
		editorSession = self.controller.session,
		nextSequence = value.nextSequence,
		ok = value.ok,
		result = value.result,
		error = value.error,
	}
	local encoded, bytes = pcall(U.encode, result)
	if not encoded or #bytes > 16 * 1024 * 1024 then
		bytes = U.encode({
			requestId = id,
			editorSession = self.controller.session,
			nextSequence = value.nextSequence,
			ok = false,
			error = "Result exceeds its encoding/16 MiB bound; use a narrower query",
		})
	end
	if #bytes > 32000 then
		assert(not self.destroyed, "Endpoint closed before response delivery")
		while #self.artifacts >= 4 do
			table.remove(self.artifacts, 1):Destroy()
		end
		local allocated = {}
		local function make(class)
			local instance = Instance.new(class)
			table.insert(allocated, instance)
			return instance
		end
		self.artifactSerial += 1
		local key = "result-" .. self.artifactSerial
		local folder
		local ok, problem = pcall(function()
			local artifacts = self.root:FindFirstChild("Artifacts")
			if not artifacts then
				artifacts = make("Folder")
				artifacts.Name = "Artifacts"
			end
			folder = make("Folder")
			folder.Name = key
			local count = math.ceil(#bytes / 8000)
			for i = 1, count do
				local part = make("StringValue")
				part.Name = string.format("Page%04d", i)
				part.Value = bytes:sub((i - 1) * 8000 + 1, i * 8000)
				part.Parent = folder
			end
			local response = U.encode({
				requestId = id,
				editorSession = self.controller.session,
				nextSequence = value.nextSequence,
				ok = value.ok,
				result = { artifact = key, bytes = #bytes, pages = count, sha256 = Hash.hex(bytes) },
			})
			folder.Parent = artifacts
			artifacts.Parent = self.root
			self.response.Value = response
			bytes = response
		end)
		if not ok then
			for i = #allocated, 1, -1 do
				pcall(function()
					allocated[i]:Destroy()
				end)
			end
			error(problem, 0)
		end
		table.insert(self.artifacts, folder)
		return bytes
	end
	assert(not self.destroyed, "Endpoint closed before response delivery")
	self.response.Value = bytes
	return bytes
end

function Endpoint:pruneInputs()
	for key, input in pairs(self.inputs) do
		if os.clock() - input.created > 300 then
			self.inputs[key] = nil
		end
	end
end

-- Source batch state lives in the plugin, not in an agent-side byte/ID loop.
function Endpoint:transfer(request, work)
	assert(
		type(request.transferId) == "string" and #request.transferId <= 96 and request.transferId:match("^[%w_-]+$"),
		"Invalid source transfer ID"
	)
	self.transfers = self.transfers or {}
	for key, old in pairs(self.transfers) do
		if os.clock() - old.at > 300 then
			for _, inputId in pairs(old.inputs) do
				self.inputs[inputId] = nil
			end
			self.transfers[key] = nil
		end
	end
	local id = request.transferId
	local transfer = self.transfers[id]
	if request.cancel then
		if transfer then
			for _, inputId in pairs(transfer.inputs) do
				self.inputs[inputId] = nil
			end
			self.transfers[id] = nil
		end
		return { cancelled = true, transferId = id }
	end
	U.list(request.rows, 1, 32, "Source transfer batch")
	assert(U.integer(request.batch, 1, 65536), "Invalid transfer batch number")
	if not transfer then
		assert(request.batch == 1, "Start with source batch 1")
		for key, old in pairs(self.transfers) do
			if old.complete then
				self.transfers[key] = nil
			end
		end
		assert(U.count(self.transfers) < 2, "Finish or cancel an existing source transfer first")
		transfer = { inputs = {}, batch = 0, at = os.clock() }
		self.transfers[id] = transfer
	end
	local digest = Hash.hex(U.encode(request.rows))
	if request.batch == transfer.batch then
		assert(transfer.digest == digest, "Source batch changed after acceptance")
		return U.copy(transfer.result)
	end
	assert(
		not transfer.failed and not transfer.complete and request.batch == transfer.batch + 1,
		"Source transfer is finished, failed or out of order; inspect its result before continuing"
	)
	local ok, result = pcall(function()
		local prepared
		for index, row in ipairs(request.rows) do
			local inner = U.copy(row)
			local file = inner.file
			inner.file = nil
			assert(
				U.set("input_begin input_chunk import_prepare")[inner.command],
				"Source batches cannot publish or mutate authored data"
			)
			if inner.command == "input_begin" then
				assert(U.integer(file, 1, 16) and not transfer.inputs[file], "Source input is listed twice")
			elseif inner.command == "input_chunk" then
				inner.inputId = assert(transfer.inputs[file], "Source input is missing")
			else
				assert(index == #request.rows, "Prepare must finish a source transfer")
				inner.inputs, inner.summary, inner.requireIntent = transfer.inputs, true, true
			end
			local value = self:perform(inner, work)
			if inner.command == "input_begin" then
				transfer.inputs[file] = value.id
			end
			if inner.command == "import_prepare" then
				prepared = value
				transfer.complete = true
			end
		end
		return { transferId = id, batch = request.batch, complete = transfer.complete == true, draft = prepared }
	end)
	if not ok then
		transfer.failed = true
		error(result, 0)
	end
	transfer.batch, transfer.digest, transfer.result = request.batch, digest, U.copy(result)
	transfer.at = os.clock()
	return result
end
function Endpoint:perform(request, work)
	local c = self.controller
	local command = request.command
	local available = if c.mode == "Play" then playCommands else commands
	assert(table.find(available, command), "This endpoint command is unavailable in " .. c.mode)
	if command == "describe" then
		local description = c:describe()
		description.endpointCommands = U.copy(available)
		description.nextSequence = self.delivery.sequence + 1
		description.limits = {
			requestBytes = 32768,
			queue = 32,
			receipts = 128,
			plans = 8,
			planSeconds = 300,
			inputBytes = 64 * 1024 * 1024,
			totalInputBytes = 128 * 1024 * 1024,
			inputCount = 16,
			artifacts = 4,
			resultBytes = 16 * 1024 * 1024,
		}
		return description
	elseif command == "project" then
		c:refresh()
		assert(not c.problem, c.problem)
		return c.project
	elseif command == "scene" then
		c:refresh()
		assert(not c.problem, c.problem)
		return request.mapId and assert(c.project.maps[request.mapId], "Map missing") or c:doc()
	elseif command == "selection" then
		return { mapId = c.mapId, selection = c.selection }
	elseif command == "switch" then
		c:switch(request.mapId)
		return { mapId = c.mapId, selection = c.selection }
	elseif command == "diagnostics" then
		c:refresh()
		local required = not c.problem and Requirements.from(c.project) or nil
		local pending = c.storage and c.storage:pending()
		local recovery
		if c.problem and c.storage and not pending then
			local ok, review = pcall(c.recoveryReview, c)
			recovery = if ok then review else { error = tostring(review) }
		end
		return {
			problem = c.problem,
			setupProblem = c.setupProblem,
			pending = pending,
			recovery = recovery,
			outside = c.outside,
			lastHistory = U.copy(c.lastHistory),
			images = c:imageFailures(),
			playing = c.playing == true,
			mapId = c.mapId,
			required = required,
			capabilities = Version.capabilities,
			plans = c.tx and U.count(c.tx.plans),
			inputs = U.count(self.inputs),
		}
	elseif command == "input_begin" then
		assert(c.mode == "Edit" and not c.playing and StudioTestService.EditModeActive, "Import input is Edit-only")
		self:pruneInputs()
		assert(U.count(self.inputs) < 16 and U.integer(request.bytes, 1, 64 * 1024 * 1024), "Input budget exceeded")
		assert(
			type(request.name) == "string"
				and #request.name > 0
				and #request.name <= 1024
				and not request.name:find("[%c]"),
			"Invalid source filename"
		)
		assert(
			type(request.hash) == "string" and #request.hash == 64 and not request.hash:find("[^0-9a-f]"),
			"Use a lowercase SHA-256 fingerprint"
		)
		local total = request.bytes
		for _, input in pairs(self.inputs) do
			total += input.bytes
		end
		assert(total <= 128 * 1024 * 1024, "Source input exceeds 128 MiB")
		local key = c.tx:id("input-")
		self.inputs[key] = {
			name = request.name,
			bytes = request.bytes,
			hash = request.hash,
			chunks = {},
			received = 0,
			created = os.clock(),
		}
		return { id = key, chunkBytes = 4096, encoding = "hex" }
	elseif command == "input_chunk" then
		self:pruneInputs()
		local input = assert(self.inputs[request.inputId], "Input expired")
		assert(U.integer(request.index, 1, math.ceil(input.bytes / 4096)), "Invalid input part")
		local hex = request.hex
		assert(
			type(hex) == "string" and #hex <= 8192 and #hex % 2 == 0 and not hex:find("[^0-9a-f]"),
			"Input chunks use lowercase hex"
		)
		local chunk = hex:gsub("..", function(pair)
			return string.char(tonumber(pair, 16))
		end)
		assert(#chunk == math.min(4096, input.bytes - (request.index - 1) * 4096), "Wrong input part size")
		if input.chunks[request.index] then
			assert(input.chunks[request.index] == chunk, "Input part contents changed")
		else
			input.chunks[request.index] = chunk
			input.received += #chunk
		end
		return { received = input.received, bytes = input.bytes }
	elseif command == "input_cancel" then
		self.inputs[request.inputId] = nil
		return { cancelled = true }
	elseif command == "input_transfer" then
		return self:transfer(request, work)
	elseif command == "import_pick" then
		local draft =
			c:pickImport(request.importId, { settings = request.settings, requireIntent = true }, request.resumeId)
		return if draft then ImportJobs.summary(draft) else { cancelled = true }
	elseif command == "import_start" then
		return c:startImportJob(request.draftId, request.digest, request.creator)
	elseif command == "import_status" then
		return c:importStatus(request.jobId)
	elseif command == "import_resume" then
		return c:resumeImportJob(request.jobId, request.retry)
	elseif command == "import_prepare" then
		self:pruneInputs()
		U.list(request.inputs, 1, 16, "Import inputs")
		local files, seen = {}, {}
		for _, key in ipairs(request.inputs) do
			assert(not seen[key], "Input is listed twice")
			seen[key] = true
			local input = assert(self.inputs[key], "Input expired")
			assert(input.received == input.bytes, "Input is incomplete")
			local contents = table.concat(input.chunks)
			assert(Hash.hex(contents) == input.hash, "Input fingerprint mismatch")
			table.insert(files, { name = input.name, bytes = contents })
		end
		local draft = c:startImport(
			files,
			request.importId,
			nil,
			nil,
			nil,
			nil,
			{ settings = request.settings, requireIntent = request.requireIntent }
		)
		for _, key in ipairs(request.inputs) do
			self.inputs[key] = nil
		end
		if request.summary then
			return ImportJobs.summary(draft, request.page)
		end
		return {
			draftId = draft.id,
			planId = draft.plan and draft.plan.id,
			digest = draft.plan and draft.plan.digest,
			ready = draft.plan and draft.plan.ready,
			report = draft.plan and draft.plan.report,
			error = draft.problem,
		}
	elseif command == "cuts_open" or command == "cuts_edit" or command == "cuts_inspect" then
		local draft = if command == "cuts_open"
			then c:startCutReview(request.pageId)
			elseif command == "cuts_edit" then c:editCutReview(
				request.draftId,
				request.selected or {},
				request.action,
				request.value
			)
			else assert(c.importDrafts[request.draftId], "Cut review expired")
		assert(draft.cutReview, "Not a cut review")
		return {
			draftId = draft.id,
			digest = draft.plan.digest,
			pageId = draft.pageId,
			cuts = draft.cutState.cuts,
			report = draft.plan.report,
		}
	elseif command == "cuts_refresh" then
		local draft = c:refreshCutReview(request.draftId)
		return { draftId = draft.id, digest = draft.plan.digest, cuts = draft.cutState.cuts, report = draft.plan.report }
	elseif command == "cuts_apply" then
		assert(c.importDrafts[request.draftId] and c.importDrafts[request.draftId].cutReview, "Not a cut review")
		return c:applyImport(request.draftId, request.digest)
	elseif command == "cuts_cancel" then
		assert(c.importDrafts[request.draftId] and c.importDrafts[request.draftId].cutReview, "Not a cut review")
		c:cancelImport(request.draftId)
		return { cancelled = true }
	elseif command == "import_review" then
		local draft = c:reviewImport(request.draftId, request.patch)
		if request.summary then
			return ImportJobs.summary(draft, request.page)
		end
		return {
			draftId = draft.id,
			planId = draft.plan and draft.plan.id,
			digest = draft.plan and draft.plan.digest,
			ready = draft.plan and draft.plan.ready,
			report = draft.plan and draft.plan.report,
			error = draft.problem,
		}
	elseif command == "import_apply" then
		return c:applyImport(request.draftId, request.digest)
	elseif command == "import_upload" then
		return c:uploadImport(request.draftId, request.digest, request.uploadDigest, request.creator, {
			members = request.members,
			retry = request.retry,
			reconcile = request.reconcile,
		})
	elseif command == "import_cancel" then
		c:cancelImport(request.draftId)
		return { cancelled = true }
	elseif command == "select" then
		c:select(request.selection)
		return { mapId = c.mapId, selection = c.selection }
	elseif command == "prepare" or command == "apply" then
		if c.mode == "Play" then
			return c:execute(request.operations, request.label, request.reviewDigest)
		end
		if not work.plan then
			work.plan = c:prepare(request.operations, request.label, request.expected)
		end
		local plan = work.plan
		if command == "prepare" then
			return {
				id = plan.id,
				digest = plan.digest,
				report = plan.report,
				changes = #plan.changes,
				before = plan.beforeHash,
				after = plan.afterHash,
				required = plan.required,
			}
		end
		if plan.report.reviewRequired then
			return { review = { id = plan.id, digest = plan.digest, report = plan.report } }
		end
		return c:commit(plan)
	elseif command == "commit" then
		if c.tx.receipts[request.planId] then
			return c.tx:commit(request.planId, request.digest, request.reviewDigest)
		end
		local plan = assert(c.tx.plans[request.planId], "Prepared plan expired; prepare again")
		assert(plan.digest == request.digest, "Wrong plan digest")
		return c:commit(plan, request.reviewDigest)
	elseif command == "cancel" then
		c.tx:cancel(request.planId)
		return { cancelled = true }
	elseif command == "setup" then
		return c:setup()
	elseif command == "recover" then
		c:recover(request.transactionId)
		return { recovered = true }
	elseif command == "restore" then
		c:restoreBackup(request.backupId, request.expected)
		return { restored = true }
	elseif command == "undo" then
		c:undo(false)
		return { undone = true }
	elseif command == "redo" then
		c:undo(true)
		return { redone = true }
	elseif command == "result_release" then
		assert(U.id(request.artifact), "Invalid artifact ID")
		local folder = self.root:FindFirstChild("Artifacts")
		local artifact = folder and folder:FindFirstChild(request.artifact)
		if artifact then
			local i = table.find(self.artifacts, artifact)
			if i then
				table.remove(self.artifacts, i)
			end
			artifact:Destroy()
		end
		return { released = true }
	end
	error("Unknown endpoint command")
end

function Endpoint:dispatch(request, work)
	local started = os.clock()
	repeat
		assert(not self.destroyed, "Endpoint closed")
		local ok, result = pcall(self.perform, self, request, work)
		if ok then
			return result
		end
		-- Only operations retaining a concrete plan may retry history contention.
		local retryable = request.command == "apply" or request.command == "commit" or request.command == "import_apply"
		if not retryable or not tostring(result):find("history is busy", 1, true) or os.clock() - started >= 30 then
			error(result, 0)
		end
		task.wait(0.1)
	until self.destroyed
	error("Endpoint closed")
end
function Endpoint:destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true
	self.inputs = {}
	self.delivery:destroy()
	self.connection:Disconnect()
	self.root:Destroy()
end
return Endpoint
