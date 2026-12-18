-- Carries messages between the plugin's copy in the Edit DataModel and its copy in a play test,
-- through PluginConnectionService. A large message travels in parts (see Shared/Framing.luau).
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local PluginConnectionService = game:GetService("PluginConnectionService")
local StudioTestService = game:GetService("StudioTestService")

local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local Codec = require(Shared.Codec)
local Framing = require(Shared.Framing)
local Dress = require(Shared.Dress)
local Bridge = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Bridge.__index = Bridge
function Bridge.new(plugin, controller)
	local self = setmetatable({ controller = controller, connections = {}, channels = {}, parts = {} }, Bridge)
	local target = if controller.mode == "Edit"
		then Enum.PluginConnectionTargetType.Test
		else Enum.PluginConnectionTargetType.Edit
	local function send(connection, message)
		if connection.Connected then
			connection:SendMessage(U.encode(message))
		end
	end
	self.send = send
	local function begin()
		if controller.mode ~= "Edit" or controller.playing then
			return
		end
		-- EditModeActive observes the whole Studio test, including another DataModel.
		-- RunService:IsEdit() describes only this DataModel and is not sufficient.
		local ok, project = pcall(controller.tx.read, controller.tx)
		self.baseline = if ok then Codec.manifest(Codec.pack(project)) else nil
		self.baselineProblem = if ok then nil else tostring(project)
		if controller.pendingDraft then
			self.baseline = nil
			self.baselineProblem =
				"Resolve the retained Set Dress draft in Maps → Recovery before starting another authoring session"
		end
		self.parts = {}
		self.owner = nil
		self.author = nil
		self.draft = nil
		controller.playing = true
		controller.tx:invalidate()
		if controller.onPlay then
			controller.onPlay(true)
		end
	end
	local function resume()
		if self.destroyed or controller.mode ~= "Edit" or not StudioTestService.EditModeActive then
			return
		end
		controller.playing = false
		if controller.onPlay then
			controller.onPlay(false)
		end
		local draft = self.draft
		self.draft = nil
		self.owner = nil
		self.parts = {}
		controller.tx:invalidate()
		controller:refresh()
		if draft then
			controller.pendingDraft = draft
			task.defer(function()
				if self.destroyed or not StudioTestService.EditModeActive then
					return
				end
				local ok, problem
				local started = os.clock()
				repeat
					ok, problem = pcall(controller.acceptSave, controller, draft)
					if ok or not tostring(problem):find("history is busy", 1, true) or os.clock() - started >= 30 then
						break
					end
					task.wait(0.1)
				until self.destroyed or not StudioTestService.EditModeActive
				if self.destroyed then
					return
				end
				if ok then
					if controller.pendingDraft == draft then
						controller.pendingDraft = nil
					end
					controller:status("Set Dress saved · one Undo step")
				else
					controller:status("Dress draft retained: " .. tostring(problem))
				end
			end)
		end
	end
	local function receive(connection, bytes)
		if type(bytes) ~= "string" or #bytes > 16384 or self.destroyed then
			return
		end
		local ok, problem = pcall(function()
			local message = HttpService:JSONDecode(bytes)
			assert(message.protocol == "studio2d.dress.v2", "Unsupported Play bridge")
			if controller.mode == "Edit" then
				if message.kind == "hello" then
					if StudioTestService.EditModeActive then
						return
					end
					begin()
					assert(self.baseline, self.baselineProblem or "Play baseline is unavailable")
					assert(U.finite(message.author), "Invalid author")
					if self.owner and self.owner ~= connection then
						send(connection, { protocol = "studio2d.dress.v2", kind = "readonly" })
						return
					end
					self.owner = connection
					self.author = message.author
					send(connection, {
						protocol = "studio2d.dress.v2",
						kind = "welcome",
						pluginSession = controller.session,
						baseline = self.baseline,
					})
				elseif connection == self.owner and message.kind == "save" then
					local ready = Framing.accept(self.parts, message.part)
					if ready then
						local payload = HttpService:JSONDecode(ready)
						Dress.validateSave(payload)
						assert(
							payload.author == self.author and payload.baseline == self.baseline,
							"Dress baseline/owner mismatch"
						)
						assert(
							not self.draft or self.draft.hash == payload.hash,
							"A different save already owns this session"
						)
						self.draft = payload
						send(connection, { protocol = "studio2d.dress.v2", kind = "received", hash = payload.hash })
					end
				end
			else
				if message.kind == "welcome" and not self.handshaking and not controller.dressSession then
					self.handshaking = true
					local connected, err =
						pcall(controller.beginDress, controller, message.pluginSession, message.baseline)
					self.handshaking = false
					assert(connected, err)
				elseif message.kind == "received" then
					self.acknowledged = message.hash
				elseif message.kind == "readonly" then
					self.readonly = true
					controller:status("Another test client owns Set Dress")
				end
			end
		end)
		if not ok then
			controller:status("Play bridge: " .. tostring(problem))
		end
	end
	local function hello(connection)
		local player = Players.LocalPlayer
		if player then
			send(connection, { protocol = "studio2d.dress.v2", kind = "hello", author = player.UserId })
		end
	end
	local function bind(connection)
		if connection.Type ~= target or not connection.Connected or self.channels[connection] then
			return
		end
		local listeners = {}
		self.channels[connection] = listeners
		table.insert(
			listeners,
			connection:BindToMessage(function(bytes)
				receive(connection, bytes)
			end)
		)
		table.insert(
			listeners,
			connection:GetPropertyChangedSignal("Connected"):Connect(function()
				if not connection.Connected then
					for _, listener in ipairs(listeners) do
						listener:Disconnect()
					end
					self.channels[connection] = nil
					if controller.mode == "Edit" then
						task.defer(resume)
					else
						controller.locked = true
						controller:status("Play bridge disconnected · no save receipt")
					end
				end
			end)
		)
		if controller.mode == "Play" then
			hello(connection)
		elseif not StudioTestService.EditModeActive then
			begin()
		end
	end
	if controller.mode == "Edit" then
		table.insert(
			self.connections,
			StudioTestService:GetPropertyChangedSignal("EditModeActive"):Connect(function()
				if StudioTestService.EditModeActive then
					task.defer(resume)
				else
					begin()
				end
			end)
		)
		if not StudioTestService.EditModeActive then
			begin()
		end
	end
	table.insert(self.connections, PluginConnectionService.Connected:Connect(bind))
	for _, connection in ipairs(PluginConnectionService:GetPluginConnectionsOfType(target)) do
		bind(connection)
	end
	if controller.mode == "Play" then
		task.spawn(function()
			local deadline = os.clock() + 30
			while not self.destroyed and not controller.dressSession and not self.readonly and os.clock() < deadline do
				for connection in pairs(self.channels) do
					hello(connection)
				end
				task.wait(0.5)
			end
		end)
		controller.sendSave = function(payload)
			assert(next(self.channels), "Edit bridge is disconnected; the draft was not received")
			local parts = Framing.split(U.encode(payload), payload.session)
			for connection in pairs(self.channels) do
				for _, part in ipairs(parts) do
					send(connection, { protocol = "studio2d.dress.v2", kind = "save", part = part })
				end
			end
			local started = os.clock()
			repeat
				task.wait(0.05)
			until self.destroyed or self.acknowledged == payload.hash or os.clock() - started > 10
			assert(
				self.acknowledged == payload.hash,
				"Edit did not acknowledge the draft; keep Play open and retry Save"
			)
		end
	end
	table.insert(
		self.connections,
		plugin.Unloading:Connect(function()
			self:destroy()
		end)
	)
	return self
end
function Bridge:destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true
	for _, connection in ipairs(self.connections) do
		connection:Disconnect()
	end
	for _, listeners in pairs(self.channels) do
		for _, connection in ipairs(listeners) do
			connection:Disconnect()
		end
	end
	self.channels = {}
	self.parts = {}
	self.draft = nil
end
return Bridge
