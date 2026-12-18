-- What Game setup installs and how it marks it, on real Instances from Lune. These checks do not
-- prove that Studio runs the installed scripts.
local Tests = {}
function Tests.run(package, helpers)
	local loadIsolated = helpers.loadIsolated
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(fn, message)
		local ok = pcall(fn)
		check(not ok, message)
	end
	local function node(class, name, parent, source)
		local value = Instance.new(class)
		value.Name = name
		if source then
			value.Source = source
		end
		value.Parent = parent
		return value
	end
	local services = {}
	for _, name in ipairs({ "ReplicatedStorage", "ServerScriptService", "StarterPlayer" }) do
		services[name] = node("Folder", name)
	end
	local starter = node("Folder", "StarterPlayerScripts", services.StarterPlayer)
	local history = { commits = 0 }
	function history:TryBeginRecording()
		if self.busy then
			return nil
		end
		self.active = true
		return "recording"
	end
	function history:FinishRecording(_, operation)
		if operation == Enum.FinishRecordingOperation.Commit then
			assert(not self.fail, "Injected finish failure")
			self.commits += 1
		end
		self.active = false
	end
	services.ChangeHistoryService = history
	services.RunService = {
		IsEdit = function()
			return true
		end,
	}
	services.StudioTestService = { EditModeActive = true }
	local setup = loadIsolated(package.Plugin.Setup, { game = helpers.game(services) })
	local template = node("Model", "SyntheticPackage")
	template:SetAttribute("Studio2DRuntimeSource", "synthetic-source")
	local shared = node("Folder", "Shared", template)
	node("ModuleScript", "Data", shared, "return {}")
	local runtime = node("Folder", "Runtime", template)
	node("ModuleScript", "World", runtime, "return {}")
	node("ModuleScript", "TileMap", template, "return {}")
	node("ModuleScript", "World", template, "return {}")
	local boot = node("Folder", "Boot", template)
	node("Script", "Studio2DSession", boot, "return").Disabled = true
	node("LocalScript", "Studio2DClient", boot, "return").Disabled = true
	check(not setup.current(template), "Absent runtime is not ready")
	local unrelated = node("Script", "GameRules", services.ServerScriptService, "return 42")
	setup.install(template)
	check(setup.current(template) and history.commits == 1, "Exact installed inventory is ready in one recording")
	check(
		unrelated.Parent == services.ServerScriptService and unrelated.Source == "return 42",
		"Setup preserves game scripts"
	)
	local root = services.ReplicatedStorage.Studio2D
	local server, client = services.ServerScriptService.Studio2DSession, starter.Studio2DClient
	server.Disabled = true
	check(not setup.current(template), "A disabled server boot cannot report ready")
	server.Disabled = false
	client.Disabled = true
	check(not setup.current(template), "A disabled client boot cannot report ready")
	client.Disabled = false
	local missing = root.Shared.Data
	missing.Parent = nil
	check(not setup.current(template), "A missing module cannot report ready")
	missing.Parent = root.Shared
	local duplicate = missing:Clone()
	duplicate.Parent = root.Shared
	check(not setup.current(template), "Duplicate runtime entries cannot report ready")
	duplicate:Destroy()
	missing.Source = "return 'edited'"
	check(not setup.current(template), "Modified source cannot report ready with an unchanged version")
	refuses(function()
		setup.install(template)
	end, "Game setup preserves edited source")
	check(
		missing.Source == "return 'edited'" and missing.Parent == root.Shared,
		"Edited source survives refused installation"
	)
	missing.Source = template.Shared.Data.Source
	root.Archivable = false
	check(not setup.current(template), "Uncopyable runtime cannot report ready")
	root.Archivable = true
	root:SetAttribute("worldTree", 99)
	check(not setup.current(template), "Incorrect capability cannot report ready")
	root:SetAttribute("worldTree", require(package.Shared.Version).capabilities.worldTree)
	local added = node("ModuleScript", "GameExtension", root, "return true")
	check(not setup.current(template), "Extra runtime content cannot report ready")
	refuses(function()
		setup.install(template)
	end, "Setup preserves added developer modules")
	added:Destroy()
	local remote = root.Transport.Request
	remote.Parent = nil
	check(not setup.current(template), "Missing transport cannot report ready")
	remote.Parent = root.Transport
	check(setup.current(template), "Restored exact inventory is ready")
	history.busy = true
	refuses(function()
		setup.install(template)
	end, "History contention refuses setup")
	check(
		root == services.ReplicatedStorage.Studio2D
			and server == services.ServerScriptService.Studio2DSession
			and client == starter.Studio2DClient,
		"Busy history preserves exact target identities"
	)
	history.busy = false
	history.fail = true
	refuses(function()
		setup.install(template)
	end, "A failed history finish refuses setup")
	check(
		not history.active
			and root == services.ReplicatedStorage.Studio2D
			and server == services.ServerScriptService.Studio2DSession
			and client == starter.Studio2DClient,
		"Failed finish restores all original target identities"
	)
	check(setup.current(template), "Rolled-back runtime remains complete")
	history.fail = false
	services.StudioTestService.EditModeActive = false
	refuses(function()
		setup.install(template)
	end, "Setup cannot run while Play is active")
	services.StudioTestService.EditModeActive = true
	local twin = root:Clone()
	twin.Parent = services.ReplicatedStorage
	check(not setup.current(template), "Duplicate runtime roots cannot report ready")
	refuses(function()
		setup.install(template)
	end, "Duplicate setup targets refuse without writes")
	twin:Destroy()
	template:Destroy()
	for _, name in ipairs({ "ReplicatedStorage", "ServerScriptService", "StarterPlayer" }) do
		services[name]:Destroy()
	end
	return n
end
return Tests
