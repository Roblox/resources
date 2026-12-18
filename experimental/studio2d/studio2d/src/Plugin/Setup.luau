-- Game setup: installs the Studio2D runtime and its two start scripts in a place, and reports what
-- an earlier setup installed.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")
local StudioTestService = game:GetService("StudioTestService")

local Shared = script.Parent.Parent.Shared
local Version = require(Shared.Version)
local Hash = require(Shared.SHA256)

-- The names of what Game setup puts in a place: the runtime's folder in ReplicatedStorage,
-- and the two scripts that start the runtime on the server and on each client.
local ROOT_NAME = "Studio2D"
local SESSION_SCRIPT_NAME = "Studio2DSession"
local CLIENT_SCRIPT_NAME = "Studio2DClient"
local STARTER_SCRIPTS_NAME = "StarterPlayerScripts"
-- The parts of the plugin's package that Game setup copies into the runtime's folder.
local RUNTIME_PARTS = { "Shared", "Runtime", "TileMap", "World" }
-- The runtime's folder also holds this folder of remotes. Each remote has a name and a class.
local TRANSPORT_NAME = "Transport"
local TRANSPORT_KINDS = { Request = "RemoteFunction", Changed = "RemoteEvent", World = "RemoteEvent" }
local TRANSPORT_COUNT = 3
-- The attributes that Game setup writes. OWNED marks each instance that Studio2D installed,
-- so that setup never replaces or removes an instance that the developer made. SOURCE_HASH
-- holds the SHA-256 of an installed script's source, so that setup can tell that the
-- developer edited the script.
local ATTRIBUTES = table.freeze({
	OWNED = "Studio2DOwned",
	SOURCE_HASH = "Studio2DSourceHash",
	RUNTIME_VERSION = "Studio2DRuntimeVersion",
	RUNTIME_SOURCE = "Studio2DRuntimeSource",
	SOURCE = "Studio2DSource",
})
-- The source label of a package that no build stamped.
local DEVELOPMENT_SOURCE = "development"
-- The name of the Undo step for Game setup, and the words that Studio shows for it.
local HISTORY_NAME = "Studio2D.Setup"
local HISTORY_DISPLAY_NAME = "Set up Studio2D game"

local Setup = {}

local function unique(parent, name)
	local found
	for _, child in ipairs(parent:GetChildren()) do
		if child.Name == name then
			assert(not found, "Duplicate setup target: " .. parent:GetFullName() .. "." .. name)
			found = child
		end
	end
	return found
end

local function targets()
	local starter = StarterPlayer:FindFirstChild(STARTER_SCRIPTS_NAME)
	assert(starter, "StarterPlayerScripts is missing")
	-- The runtime's folder is first. The scripts that start the runtime follow it.
	return {
		{ parent = ReplicatedStorage, name = ROOT_NAME },
		{ parent = ServerScriptService, name = SESSION_SCRIPT_NAME },
		{ parent = starter, name = CLIENT_SCRIPT_NAME },
	}
end

local function exact(actual, expected, enabled)
	assert(actual and actual.ClassName == expected.ClassName, "Missing or wrong class: " .. expected.Name)
	assert(actual:GetAttribute(ATTRIBUTES.OWNED) == true, "Unrecognized runtime content: " .. actual:GetFullName())
	assert(actual.Archivable, "Runtime content cannot be copied into Play: " .. actual:GetFullName())
	if actual:IsA("LuaSourceContainer") then
		-- Source equality avoids computing SHA-256 for every authoring gesture.
		assert(actual.Source == expected.Source, "Runtime source differs: " .. actual:GetFullName())
	end
	if actual:IsA("BaseScript") then
		assert(actual.Disabled == not enabled, "Runtime script is disabled: " .. actual:GetFullName())
		assert(actual.RunContext == expected.RunContext, "Runtime execution context differs: " .. actual:GetFullName())
	end
	local children = expected:GetChildren()
	assert(#actual:GetChildren() == #children, "Runtime inventory differs: " .. actual:GetFullName())
	for _, child in ipairs(children) do
		exact(unique(actual, child.Name), child, enabled)
	end
end

function Setup.current(package)
	local ok, problem = pcall(function()
		local entries = targets()
		local root = unique(entries[1].parent, entries[1].name)
		assert(root and root:IsA("Folder") and root:GetAttribute(ATTRIBUTES.OWNED) == true, "Runtime is not installed")
		assert(root.Archivable, "Runtime cannot be copied into Play")
		assert(root:GetAttribute(ATTRIBUTES.RUNTIME_VERSION) == Version.runtime, "Runtime version differs")
		assert(
			root:GetAttribute(ATTRIBUTES.RUNTIME_SOURCE)
				== (package:GetAttribute(ATTRIBUTES.RUNTIME_SOURCE) or DEVELOPMENT_SOURCE),
			"Runtime build differs"
		)
		for name, value in pairs(Version.capabilities) do
			assert(root:GetAttribute(name) == value, "Runtime capability differs: " .. name)
		end
		assert(#root:GetChildren() == #RUNTIME_PARTS + 1, "Runtime root inventory differs")
		for _, name in ipairs(RUNTIME_PARTS) do
			exact(unique(root, name), package[name], true)
		end
		local transport = unique(root, TRANSPORT_NAME)
		assert(
			transport
				and transport:IsA("Folder")
				and transport:GetAttribute(ATTRIBUTES.OWNED) == true
				and transport.Archivable,
			"Runtime transport is missing"
		)
		assert(#transport:GetChildren() == TRANSPORT_COUNT, "Runtime transport inventory differs")
		for name, kind in pairs(TRANSPORT_KINDS) do
			local remote = unique(transport, name)
			assert(
				remote
					and remote.ClassName == kind
					and remote.Archivable
					and remote:GetAttribute(ATTRIBUTES.OWNED) == true
					and #remote:GetChildren() == 0,
				"Runtime remote differs: " .. name
			)
		end
		for i = 2, #entries do
			exact(unique(entries[i].parent, entries[i].name), package.Boot[entries[i].name], true)
		end
	end)
	return ok, if ok then nil else tostring(problem)
end

local function verifyOwned(root)
	local nodes = { root }
	for _, node in ipairs(root:GetDescendants()) do
		table.insert(nodes, node)
	end
	for _, node in ipairs(nodes) do
		assert(node:GetAttribute(ATTRIBUTES.OWNED) == true, "Preserve developer-owned content: " .. node:GetFullName())
		if node:IsA("LuaSourceContainer") then
			assert(
				node:GetAttribute(ATTRIBUTES.SOURCE_HASH) == Hash.hex(node.Source),
				"Preserve edited script: " .. node:GetFullName()
			)
		end
	end
end

local function mark(root)
	local nodes = { root }
	for _, node in ipairs(root:GetDescendants()) do
		table.insert(nodes, node)
	end
	for _, node in ipairs(nodes) do
		node:SetAttribute(ATTRIBUTES.OWNED, true)
		if node:IsA("LuaSourceContainer") then
			node:SetAttribute(ATTRIBUTES.SOURCE_HASH, Hash.hex(node.Source))
		end
	end
end

function Setup.inspect(_package)
	local entries = targets()
	for _, entry in ipairs(entries) do
		entry.old = unique(entry.parent, entry.name)
		if entry.old then
			verifyOwned(entry.old)
		end
	end
	return entries
end

function Setup.install(package)
	assert(RunService:IsEdit() and StudioTestService.EditModeActive, "Game setup is Edit-only")
	local entries = Setup.inspect(package)
	local fresh, recording = {}, nil
	local ok, problem = pcall(function()
		local root = Instance.new("Folder")
		root.Name = ROOT_NAME
		fresh[1] = root
		for _, name in ipairs(RUNTIME_PARTS) do
			local copy = assert(package[name]:Clone(), "Runtime template is not Archivable: " .. name)
			copy.Parent = root
		end
		local transport = Instance.new("Folder")
		transport.Name = TRANSPORT_NAME
		transport.Parent = root
		for name, class in pairs(TRANSPORT_KINDS) do
			local remote = Instance.new(class)
			remote.Name = name
			remote.Parent = transport
		end
		root:SetAttribute(ATTRIBUTES.RUNTIME_VERSION, Version.runtime)
		root:SetAttribute(ATTRIBUTES.SOURCE, package:GetAttribute(ATTRIBUTES.SOURCE) or DEVELOPMENT_SOURCE)
		root:SetAttribute(
			ATTRIBUTES.RUNTIME_SOURCE,
			package:GetAttribute(ATTRIBUTES.RUNTIME_SOURCE) or DEVELOPMENT_SOURCE
		)
		for name, value in pairs(Version.capabilities) do
			root:SetAttribute(name, value)
		end
		for i = 2, #entries do
			fresh[i] = assert(package.Boot[entries[i].name]:Clone(), "Boot template is not Archivable")
			fresh[i].Disabled = false
		end
		for _, node in ipairs(fresh) do
			mark(node)
		end
		for _, entry in ipairs(entries) do
			assert(unique(entry.parent, entry.name) == entry.old, "Setup changed during preparation")
			if entry.old then
				verifyOwned(entry.old)
			end
		end
		recording = ChangeHistoryService:TryBeginRecording(HISTORY_NAME, HISTORY_DISPLAY_NAME)
		assert(recording, "Studio history is busy")
		for i, entry in ipairs(entries) do
			if entry.old then
				entry.old.Parent = nil
			end
			fresh[i].Name = entry.name
			fresh[i].Parent = entry.parent
		end
		local current, reason = Setup.current(package)
		assert(current, reason)
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end)
	if not ok then
		if recording then
			pcall(function()
				ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Cancel)
			end)
		end
		for _, node in ipairs(fresh) do
			node:Destroy()
		end
		for _, entry in ipairs(entries) do
			if entry.old then
				entry.old.Parent = entry.parent
			end
		end
		error(problem, 0)
	end
	return { version = Version.runtime, source = fresh[1]:GetAttribute(ATTRIBUTES.SOURCE) }
end
return Setup
