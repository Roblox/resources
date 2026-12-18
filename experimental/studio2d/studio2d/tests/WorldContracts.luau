--# selene: allow(shadowing)
-- The real runtime, server and client, with stand-ins for Roblox's services and remotes. These
-- checks do not prove RemoteEvent delivery or multiplayer play on Roblox itself.
local Tests = {}
function Tests.run(package, helpers)
	local decode = helpers.decode
	local loadIsolated = helpers.loadIsolated
	local S = package.Shared
	local U = require(S.Util)
	local M = require(S.Model)
	local Codec = require(S.Codec)
	local Commands = require(S.Commands)
	local T = require(S.Transform)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(fn, message)
		local ok = pcall(fn)
		check(not ok, message)
	end
	local function event()
		local e = { listeners = {} }
		function e:Connect(callback)
			assert(not self.fail, "Injected subscription failure")
			local connection = { Connected = true }
			self.listeners[connection] = callback
			function connection:Disconnect()
				self.Connected = false
				e.listeners[self] = nil
			end
			return connection
		end
		function e:fire(...)
			for connection, callback in pairs(table.clone(self.listeners)) do
				if connection.Connected then
					callback(...)
				end
			end
		end
		return e
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.maps.other = M.newMap("other", "Other", "top", 16, 16, 16)
	p.maps.delivery = M.newMap("delivery", "Delivery", "top", 128, 128, 16)
	p.maps.delivery.map.spawns.start = { u = 32, v = 32 }
	p.maps.delivery.map.defaultSpawn = "start"
	p.maps.side = M.newMap("side", "Side delivery", "side", 128, 128, 16)
	p.maps.side.map.spawns.start = { u = 32, v = 63 }
	p.maps.side.map.defaultSpawn = "start"
	-- Synthetic side-view floor, not game artwork.
	p.library.pages.floor = { name = "Floor", width = 16, height = 16, grid = { w = 16, h = 16 } }
	p.library.tiles["floor.0.0"] = { page = "floor", col = 0, row = 0, collision = "solid" }
	local sideLayer = p.maps.side.map.layers[next(p.maps.side.map.layers)]
	for u = 0, 127 do
		sideLayer.tiles[u .. ":64"] = { definitionId = "floor.0.0" }
	end
	p.startMapId = "room"
	p.library.slices.prop =
		{ name = "Synthetic prop", kind = "decor", pixels = { kind = "empty", size = { w = 16, h = 16 } } }
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "one",
			record = {
				key = "prop-key",
				name = "Prop",
				u = 4,
				v = 4,
				state = "closed",
				states = {
					closed = { art = { kind = "slice", slice = "prop" } },
					open = { art = { kind = "slice", slice = "prop" } },
				},
			},
		},
	})
	local door = U.copy(p.maps.room.tileObjects.one)
	door.id = nil
	door.key = "door"
	door.name = "Door"
	door.u = 6
	p = Commands.apply(p, { { kind = "createInstance", mapId = "room", id = "door", record = door } })
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "delivery",
			id = "replay-wall",
			record = {
				key = "replay-wall",
				name = "Replay wall",
				u = 32,
				v = 32,
				hidden = true,
				state = "default",
				states = { default = { art = { kind = "slice", slice = "prop" } } },
				collision = {
					mode = "on",
					shapes = {
						{
							shape = "rect",
							offset = { x = 3.2, y = -8 },
							size = { w = 0.2, h = 100 },
						},
					},
				},
			},
		},
	})
	-- Each spawn stands in reach of one interaction target; entry reaches none.
	p.maps.hud = M.newMap("hud", "Interaction targets", "top", 16, 16, 16)
	p.maps.hud.map.spawns = {
		entry = { u = 8, v = 8 },
		talk = { u = 2, v = 3 },
		loot = { u = 8, v = 3 },
		gate = { u = 2, v = 11 },
		hatch = { u = 12, v = 13 },
		door = { u = 12, v = 5 },
	}
	p.maps.hud.map.defaultSpawn = "entry"
	local function hudObject(id, key, u, v)
		return {
			kind = "createInstance",
			mapId = "hud",
			id = id,
			record = {
				key = key,
				name = id,
				u = u,
				v = v,
				state = "closed",
				states = {
					closed = { art = { kind = "slice", slice = "prop" } },
					open = { art = { kind = "slice", slice = "prop" } },
				},
			},
		}
	end
	p = Commands.apply(p, {
		hudObject("talker", "talker-key", 2, 2),
		hudObject("chest", "chest-key", 8, 2),
		hudObject("gate", "gate-key", 2, 10),
		{
			kind = "bindBehavior",
			mapId = "hud",
			id = "open-chest",
			record = {
				objectId = "chest",
				trigger = "interact",
				once = true,
				actions = { { kind = "state", objectId = "chest", state = "open" } },
			},
		},
		{
			kind = "setExit",
			mapId = "hud",
			id = "gate-exit",
			record = {
				u = 2,
				v = 10,
				w = 1,
				h = 1,
				mode = "interact",
				objectId = "gate",
				targetMap = "hud",
				targetSpawn = "entry",
			},
		},
		{
			kind = "setExit",
			mapId = "hud",
			id = "hatch",
			record = { u = 12, v = 12, w = 1, h = 1, mode = "interact", targetMap = "hud", targetSpawn = "entry" },
		},
		hudObject("door", "door-key", 12, 4),
		{
			kind = "setExit",
			mapId = "hud",
			id = "door-exit",
			record = {
				u = 12,
				v = 4,
				w = 1,
				h = 1,
				mode = "interact",
				enabled = false,
				objectId = "door",
				targetMap = "hud",
				targetSpawn = "entry",
			},
		},
		{
			kind = "bindBehavior",
			mapId = "hud",
			id = "unlock",
			record = {
				objectId = "door",
				trigger = "interact",
				actions = { { kind = "exit", exitId = "door-exit", enabled = true } },
			},
		},
	})
	local entries = Codec.pack(p)
	local serverStorage = Instance.new("Folder")
	local saved = Instance.new("Folder")
	saved.Name = "Studio2DProject"
	saved.Parent = serverStorage
	for path, bytes in pairs(entries) do
		local pieces = string.split(path, "/")
		local parent = saved
		for i = 1, #pieces - 1 do
			local folder = parent:FindFirstChild(pieces[i])
			if not folder then
				folder = Instance.new("Folder")
				folder.Name = pieces[i]
				folder.Parent = parent
			end
			parent = folder
		end
		local value = Instance.new("StringValue")
		value.Name = pieces[#pieces]
		value.Value = bytes
		value.Parent = parent
	end
	local sent, allocated, warnings = {}, {}, {}
	local failDelivery, time, serial = nil, 100, 0
	local function publish(remote, player, message)
		if failDelivery == player then
			error("Injected delivery failure")
		end
		table.insert(sent, { remote = remote.Name, player = player, message = U.copy(message) })
	end
	local remotes = {
		Request = { Name = "Request", ClassName = "RemoteFunction" },
		World = {
			Name = "World",
			ClassName = "RemoteEvent",
			OnServerEvent = event(),
			OnClientEvent = event(),
			FireClient = publish,
		},
		Changed = { Name = "Changed", ClassName = "RemoteEvent", OnClientEvent = event(), FireClient = publish },
	}
	for _, remote in pairs(remotes) do
		function remote:IsA(class)
			return self.ClassName == class
		end
	end
	-- Native Instance members win over same-named children. Folder.Changed is a
	-- property signal; only an explicit child lookup finds the Changed remote.
	local transport = { Request = remotes.Request, World = remotes.World, Changed = event() }
	function transport:FindFirstChild(name)
		for _, remote in ipairs(allocated) do
			if remote.Parent == self and remote.Name == name then
				return remote
			end
		end
		return remotes[name]
	end
	check(
		transport.Changed ~= remotes.Changed and transport:FindFirstChild("Changed") == remotes.Changed,
		"Transport double preserves the native Changed signal/child collision"
	)
	local root = { Shared = S, Transport = transport, attributes = {} }
	transport.Parent = root
	function root:SetAttribute(key, value)
		self.attributes[key] = value
	end
	local players = { CharacterAutoLoads = true, PlayerRemoving = event() }
	local run = {
		Heartbeat = event(),
		RenderStepped = event(),
		IsServer = function()
			return true
		end,
		IsClient = function()
			return false
		end,
		IsStudio = function()
			return true
		end,
	}
	local services = {
		ServerStorage = serverStorage,
		Players = players,
		RunService = run,
		HttpService = {
			JSONDecode = function(_, bytes)
				return decode(bytes)
			end,
			GenerateGUID = function()
				serial += 1
				return "session-" .. serial
			end,
		},
	}
	local version = U.copy(require(S.Version))
	version.capabilities = { sliceArt = 1, worldTree = 1, continuousCollision = 1, characterArt = 1 }
	local snapshotViews = {}
	local snapshots = setmetatable({
		prepare = function(project, mapId, sessionId, editor, ...)
			table.insert(snapshotViews, editor == true)
			return require(S.Snapshots).prepare(project, mapId, sessionId, editor, ...)
		end,
		pages = function(project, mapId, sessionId, editor)
			table.insert(snapshotViews, editor == true)
			return require(S.Snapshots).pages(project, mapId, sessionId, editor)
		end,
	}, { __index = require(S.Snapshots) })
	local env = {
		script = { Parent = { Parent = root, Renderer = package.Runtime.Renderer } },
		game = helpers.game(services),
		workspace = {
			GetServerTimeNow = function()
				return time
			end,
		},
		require = function(module)
			if module == S.Version then
				return version
			elseif module == S.Snapshots then
				return snapshots
			end
			return require(module)
		end,
		warn = function(message)
			table.insert(warnings, message)
		end,
		typeof = function(value)
			return if type(value) == "table" and value.testPlayer then "Instance" else typeof(value)
		end,
		Instance = {
			new = function(class)
				assert(class == "RemoteFunction", "Unexpected server allocation")
				local remote = {}
				function remote:Destroy()
					self.destroyed = true
					self.Parent = nil
				end
				table.insert(allocated, remote)
				return remote
			end,
		},
	}
	local worldModule = loadIsolated(package.Runtime.World, env)
	local changedRemote = remotes.Changed
	remotes.Changed = nil
	refuses(worldModule.start, "Missing Changed remote refuses server startup")
	check(
		players.CharacterAutoLoads and worldModule.get() == nil and transport.Request.OnServerInvoke == nil,
		"Missing transport does not acquire avatar or request ownership"
	)
	remotes.Changed = changedRemote
	changedRemote.ClassName = "BindableEvent"
	refuses(worldModule.start, "Wrong-class Changed child refuses server startup")
	changedRemote.ClassName = "RemoteEvent"
	run.Heartbeat.fail = true
	refuses(worldModule.start, "Partial server subscription failure refuses startup")
	check(
		players.CharacterAutoLoads and worldModule.get() == nil and transport.Request.OnServerInvoke == nil,
		"Failed startup restores avatar and request ownership"
	)
	check(
		not next(transport.World.OnServerEvent.listeners) and not next(players.PlayerRemoving.listeners),
		"Failed startup disconnects all earlier subscriptions"
	)
	run.Heartbeat.fail = false
	local server = worldModule.start()
	check(
		server == worldModule.start() and root.attributes.Studio2DReady and not players.CharacterAutoLoads,
		"Successful startup exposes one ready coordinator"
	)
	local function player(id)
		return {
			testPlayer = true,
			UserId = id,
			Parent = players,
			IsA = function(_, class)
				return class == "Player"
			end,
		}
	end
	local a, b = player(1), player(2)
	local first = server:request(a, { index = 1 })
	server:travel(b, "other")
	check(
		first.mapId == "room" and first.epoch == 1 and not next(first.maps),
		"Normal snapshot stays within the current map and excludes map catalog"
	)
	local baselineEntries = Codec.manifest(require(S.NativeStore).entries(saved))
	server:pages("room", true) -- An older cached editor view must not survive a revision.
	snapshotViews = {}
	server:apply({ { kind = "setInstance", mapId = "room", id = "one", patch = { name = "Updated prop" } } })
	check(not table.find(snapshotViews, true), "Ordinary gameplay does not build an unused editor snapshot")
	check(server.contexts.room.editorPages == nil, "A gameplay revision invalidates any cached older editor projection")
	local original = U.copy(server.actors[a].body)
	time += 0.1
	failDelivery = a
	server:report(a, {
		kind = "move",
		session = server.session,
		mapId = "room",
		epoch = 1,
		generation = server.actors[a].generation,
		baseSequence = 0,
		sequence = 1,
		x = -100,
		y = 0,
	})
	check(
		U.equal(server.actors[a].body, original) and #warnings == 1,
		"Rejected movement survives failed correction delivery without accepting the move"
	)
	server:travel(a, "room")
	check(
		server.actors[a].epoch == 2 and server.actors[a].lease == nil,
		"Same-map travel advances epoch even if its notification fails"
	)
	local actor = server.actors[a]
	time += 0.1
	server:report(a, { session = server.session, mapId = "room", epoch = 1, sequence = 99, x = 0, y = 0 })
	check(actor.lastSequence == 0, "A previous visit cannot consume the new movement sequence")
	failDelivery = nil
	sent = {}
	server:tick(0.1)
	local announced
	for _, item in ipairs(sent) do
		if item.player == a then
			announced = item.message
		end
		check(
			#item.message.actors == 1 and item.message.actors[1].userId == item.player.UserId,
			"Actor publications exclude players in other maps"
		)
	end
	check(
		announced.epoch == 2
			and announced.revision == server.project.maps.room.revision
			and announced.clockSequence ~= nil,
		"Actor announcements can recover a missed travel or final change"
	)
	local hello = server:dressRequest(a, { action = "begin", pluginSession = "editor-one" })
	check(hello.owner == 1 and hello.session == server.session, "The first Studio client owns the authoring session")
	snapshotViews = {}
	server:apply({ { kind = "setInstance", mapId = "room", id = "one", patch = { name = "Connected, not editing" } } })
	check(not table.find(snapshotViews, true), "The automatic Studio handshake does not subscribe to editor snapshots")
	server:request(a, { index = 1, editor = true })
	snapshotViews = {}
	server:apply({ { kind = "setInstance", mapId = "room", id = "one", patch = { name = "Actively editing" } } })
	check(
		table.find(snapshotViews, true),
		"An actual editor-view subscriber still gets a preflighted editor projection"
	)
	server:request(a, { index = 1, editor = false })
	refuses(function()
		server:dressRequest(b, { action = "begin", pluginSession = "editor-two" })
	end, "A second player cannot acquire the existing journal")
	local session = hello.session
	local x, y = T.anchor(server.project.maps.room.tileObjects.one, 16)
	failDelivery = a
	local moved = server:dressRequest(a, {
		action = "apply",
		session = session,
		sequence = 1,
		operations = { { kind = "setObjectTransform", mapId = "room", id = "one", x = x + 0.5, y = y + 0.25 } },
	})
	check(
		moved.sequence == 1 and server.project.maps.room.tileObjects.one.dx ~= nil,
		"A live authoring commit succeeds despite notification failure"
	)
	server:apply({ { kind = "setState", mapId = "room", id = "door", state = "open" } })
	server:dressRequest(a, { action = "undo", session = session, sequence = 2 })
	local ax, ay = T.anchor(server.project.maps.room.tileObjects.one, 16)
	check(
		ax == x and ay == y and server.project.maps.room.tileObjects.door.state == "open",
		"Coordinator Dress Undo preserves a separate gameplay state change"
	)
	server:dressRequest(a, { action = "redo", session = session, sequence = 3 })
	local revision = server.project.maps.room.revision
	server:dressRequest(a, { action = "redo", session = session, sequence = 3 })
	check(
		server.project.maps.room.revision == revision,
		"Replayed Dress delivery cannot apply the same history action twice"
	)
	local save = server:dressRequest(a, { action = "save", session = session, index = 1 })
	check(
		save.hash and save.count >= 1 and server.dress.locked,
		"Save freezes the accepted journal and returns bounded pages"
	)
	check(
		Codec.manifest(require(S.NativeStore).entries(saved)) == baselineEntries,
		"Gameplay and Set Dress never write the authored project"
	)

	local playerGui = Instance.new("Folder")
	playerGui.Name = "PlayerGui"
	players.LocalPlayer = a
	function a:WaitForChild(name)
		assert(name == "PlayerGui", 'name == "PlayerGui"')
		return playerGui
	end
	local input = {
		InputBegan = event(),
		InputEnded = event(),
		WindowFocusReleased = event(),
		GetFocusedTextBox = function()
			return nil
		end,
	}
	services.UserInputService = input
	local renderers, scheduled = {}, {}
	-- The view is a double; the camera still rounds through the real renderer's pixel rules.
	local renderer = setmetatable({
		new = function()
			local view = { root = { AbsoluteSize = Vector2.new(320, 240) }, draw = function() end }
			function view:destroy()
				self.destroyed = true
			end
			table.insert(renderers, view)
			return view
		end,
	}, { __index = require(package.Runtime.Renderer) })
	local clientEnv = table.clone(env)
	clientEnv.Instance = Instance
	clientEnv.require = function(module)
		if module == package.Runtime.Renderer then
			return renderer
		end
		return env.require(module)
	end
	clientEnv.task = {
		wait = function(seconds)
			time += seconds or 0.01
		end,
		delay = function(_, fn)
			table.insert(scheduled, fn)
		end,
	}
	run.IsClient = function()
		return true
	end
	run.IsStudio = function()
		return false
	end
	local clientModule = loadIsolated(package.Runtime.World, clientEnv)
	remotes.Changed = nil
	refuses(clientModule.join, "Missing Changed remote refuses client startup")
	check(
		#renderers == 0 and playerGui:FindFirstChild("Studio2DMap") == nil and not next(input.InputBegan.listeners),
		"Missing client transport allocates no view or input listeners"
	)
	remotes.Changed = changedRemote
	input.InputEnded.fail = true
	refuses(clientModule.join, "Partial client subscription failure refuses startup")
	check(
		clientModule.getClient() == nil and playerGui:FindFirstChild("Studio2DMap") == nil and renderers[1].destroyed,
		"Partial client startup destroys its view and renderer"
	)
	check(not next(input.InputBegan.listeners), "Partial client startup disconnects earlier input listeners")
	input.InputEnded.fail = false
	transport.Request.InvokeServer = function()
		return { ok = false, error = "Injected initial snapshot failure" }
	end
	refuses(clientModule.join, "An initial snapshot error reaches the boot caller")
	check(
		playerGui:FindFirstChild("Studio2DMap") == nil
			and clientModule.getClient() == nil
			and not next(run.RenderStepped.listeners),
		"Failed initial snapshot leaves no incomplete view or subscriptions"
	)
	local slowInitialSnapshot = true
	local queuedBeforeJoin = #scheduled
	transport.Request.InvokeServer = function(_, message)
		local ok, value = pcall(server.request, server, a, message)
		if ok and slowInitialSnapshot then
			slowInitialSnapshot = false
			-- A valid change arrives while page one is in flight. Waiting for
			-- the snapshot is not evidence of a missing map revision.
			local firstChange = #sent + 1
			local blockedPlayer = failDelivery
			failDelivery = nil
			server:apply({
				{
					kind = "setInstance",
					mapId = "room",
					id = "one",
					patch = {
						properties = { loadProbe = true },
					},
				},
			})
			failDelivery = blockedPlayer
			for i = firstChange, #sent do
				local item = sent[i]
				if item.remote == "Changed" and item.player == a then
					changedRemote.OnClientEvent:fire(item.message)
				end
			end
			time += 6
			run.RenderStepped:fire(6)
		end
		return if ok then { ok = true, value = value } else { ok = false, error = tostring(value) }
	end
	transport.World.FireServer = function() end
	time += 1
	local client = clientModule.join()
	check(
		#scheduled == queuedBeforeJoin
			and client.doc.tileObjects.one.properties
			and client.doc.tileObjects.one.properties.loadProbe == true,
		"A slow initial snapshot keeps valid buffered changes instead of discarding them and restarting: "
			.. U.encode({
				scheduled = #scheduled,
				before = queuedBeforeJoin,
				properties = client.doc.tileObjects.one.properties,
				status = client.gui:GetAttribute("SyncStatus"),
				pending = #client.pending,
			})
	)
	check(
		client.doc.id == "room" and client.epoch == server.actors[a].epoch and client == clientModule.join(),
		"Client joins through the actual snapshot coordinator once"
	)
	check(
		next(changedRemote.OnClientEvent.listeners) ~= nil and not next(transport.Changed.listeners),
		"Client subscribes to the Changed RemoteEvent, never the folder property signal"
	)
	-- Play draws at a whole scale from a whole-pixel origin that centres the player.
	local view = renderers[#renderers]
	local drawnCamera
	view.draw = function(_, _, _, camera)
		drawnCamera = camera
	end
	local savedBody, savedSize, savedDoc = U.copy(client.body), view.root.AbsoluteSize, client.doc
	local function frame(width, height, rows, x, y)
		view.root.AbsoluteSize = Vector2.new(width, height)
		local doc = U.copy(savedDoc)
		doc.map.camera = { cellsHigh = rows }
		client.doc = doc
		local body = table.clone(savedBody)
		body.x, body.y = x or savedBody.x, y or savedBody.y
		client.body = body
		client.path = {}
		client:step(0)
		return drawnCamera
	end
	local function pixelOf(value, scale)
		return math.floor(U.round(value) * scale + 0.5)
	end
	local scales, rowsShown = true, true
	for _, case in ipairs({
		{ 240, 19, 1 },
		{ 304, 19, 1 },
		{ 607, 19, 1 },
		{ 608, 19, 2 },
		{ 736, 19, 2 },
		{ 1080, 19, 3 },
		{ 200, 4, 3 },
	}) do
		local camera = frame(640, case[1], case[2])
		scales = scales and camera.scale == case[3]
		local rows = case[1] / (camera.scale * 16)
		rowsShown = rowsShown and (case[1] < case[2] * 16 or rows >= case[2] and rows < 2 * case[2])
	end
	check(scales, "Play uses the largest whole scale that shows cellsHigh rows, and 1 on a shorter view")
	check(rowsShown, "A view at least cellsHigh cells high shows at least cellsHigh rows and fewer than twice as many")
	check(client.gui:GetAttribute("CameraScale") == 3, "CameraScale reports the whole scale that Play drew")
	local held = true
	for i = 0, 47 do
		local camera = frame(301, 200, 4, 7.3 + i * 0.0123, 6.1 + i * 0.0137)
		local originX, originY = camera.x * camera.scale, camera.y * camera.scale
		held = held
			and math.abs(originX - math.floor(originX + 0.5)) < 1e-9
			and math.abs(originY - math.floor(originY + 0.5)) < 1e-9
			and pixelOf(client.body.x * 16, 3) - math.floor(originX + 0.5) == 150
			and pixelOf(client.body.y * 16, 3) - math.floor(originY + 0.5) == 100
	end
	check(held, "The Play camera holds the player's rounded anchor at the middle of the view on a whole pixel")
	local low = U.copy(frame(301, 200, 4, 0.3, 0.3))
	local high = frame(301, 200, 4, 15.8, 15.8)
	check(
		low.x == 0
			and low.y == 0
			and math.abs(high.x * 3 - (768 - 301)) < 1e-9
			and math.abs(high.y * 3 - (768 - 200)) < 1e-9,
		"The Play camera clamps to the map edges on whole pixels"
	)
	local small = frame(1280, 736, 19)
	check(
		small.scale == 2 and small.x * 2 == -384 and small.y * 2 == -112,
		"A map smaller than the view is centred on whole pixels"
	)
	client.gui:SetAttribute("DressActive", true)
	client.dressCamera = { x = 12.34, y = 5.67, scale = 2.5 }
	local dress = frame(640, 368, 19)
	check(
		dress.x == 12.34 and dress.y == 5.67 and dress.scale == 2.5,
		"Set Dress draws with the editor's free camera; its renderer rounds positions"
	)
	client.gui:SetAttribute("DressActive", nil)
	client.dressCamera = nil
	client.doc = savedDoc
	view.root.AbsoluteSize = savedSize
	client.body = savedBody
	client.path = {}
	view.draw = function() end
	sent = {}
	failDelivery = nil
	server:apply({ { kind = "setState", mapId = "room", id = "one", state = "open" } })
	local delivered = 0
	for _, item in ipairs(sent) do
		if item.player == a and item.remote == "Changed" then
			changedRemote.OnClientEvent:fire(item.message)
			delivered += 1
		end
	end
	check(
		delivered > 0
			and client.doc.revision == server.project.maps.room.revision
			and client.doc.tileObjects.one.state == "open",
		"Server publishes through the Changed child and the client applies the complete update"
	)
	local interactions = {}
	transport.World.FireServer = function(_, message)
		if message.kind == "interact" then
			table.insert(interactions, message)
		end
	end
	local function key(name)
		return {
			KeyCode = Enum.KeyCode[name],
			UserInputType = Enum.UserInputType.Keyboard,
			UserInputState = Enum.UserInputState.Begin,
		}
	end
	local w, d, e = key("W"), key("D"), key("E")
	input.InputBegan:fire(w, false)
	input.InputBegan:fire(d, false)
	input.InputBegan:fire(e, true)
	check(client.keys.W and client.keys.D and not client.keys.E, "Play holds unprocessed keys only")
	check(#interactions == 0, "A processed E sends no interaction")
	input.InputBegan:fire(e, false)
	check(#interactions == 1 and interactions[1].mapId == "room", "Play sends one interaction for E")
	d.UserInputState = Enum.UserInputState.End
	input.InputEnded:fire(d, false)
	check(client.keys.W and not client.keys.D, "Releasing one key keeps the other held in Play")
	input.WindowFocusReleased:fire()
	check(not next(client.keys), "Focus loss clears Play's held keys")
	local function ended(key)
		key.UserInputState = Enum.UserInputState.End
		input.InputEnded:fire(key, false)
	end
	w.UserInputState = Enum.UserInputState.Begin
	input.InputBegan:fire(w, false)
	ended(w)
	w.UserInputState = Enum.UserInputState.Begin
	input.InputBegan:fire(w, false)
	check(client.keys.W, "A reused key object holds W again in Play")
	ended(w)
	local later = key("W")
	w.UserInputState = Enum.UserInputState.Begin
	input.InputBegan:fire(w, false)
	input.InputBegan:fire(later, false)
	ended(w)
	check(client.keys.W, "A late end of an earlier W press leaves the newer press held in Play")
	ended(later)
	check(not next(client.keys), "The newer press's end releases W in Play")
	transport.World.FireServer = function() end
	local function announcements()
		sent = {}
		failDelivery = nil
		server:tick(0.1)
		for _, item in ipairs(sent) do
			if item.player == a then
				transport.World.OnClientEvent:fire(item.message)
			end
		end
	end
	local function flush()
		local tasks = scheduled
		scheduled = {}
		for _, callback in ipairs(tasks) do
			callback()
		end
	end
	local oldRevision = client.doc.revision
	server:apply({ { kind = "setState", mapId = "room", id = "door", state = "closed" } })
	-- Drop every Changed event and deliver only the later actor announcement.
	announcements()
	time += 0.8
	client:step(0)
	flush()
	check(
		client.doc.revision > oldRevision and client.doc.tileObjects.door.state == "closed",
		"A missing final patch recovers from its revision announcement"
	)
	local oldEpoch = client.epoch
	server:travel(a, "other")
	announcements()
	time += 1
	flush()
	check(client.doc.id == "other" and client.epoch > oldEpoch, "A missing travel event recovers from the actor epoch")
	local position = U.copy(client.body)
	transport.World.OnClientEvent:fire({
		kind = "correct",
		session = server.session,
		mapId = "room",
		epoch = oldEpoch,
		sequence = 999,
		body = { x = -999, y = -999 },
	})
	check(U.equal(client.body, position), "A delayed correction from the previous map cannot move the current player")

	-- Real coordinators under reliable, ordered but uneven delivery.
	local function resetMovement(mapId)
		time += 2
		sent = {}
		server:travel(a, mapId or "delivery")
		for _, item in ipairs(sent) do
			if item.player == a then
				transport.World.OnClientEvent:fire(item.message)
			end
		end
		flush()
		client.keys = { D = true }
		sent = {}
	end
	local function movementCase(case)
		resetMovement(case.mapId)
		local observer = require(S.Actors).new()
		local observerPrevious, observerHeld, observerBackwards = nil, 0, 0
		local started = time
		local actor = server.actors[a]
		local startX = client.body.x
		local upstream, downstream = {}, {}
		local lastUp, lastDown = time, time
		local generations, backwards, maximumInputs = {}, 0, 0
		local previousX, expectedX = startX, startX
		local droppedCorrection = false
		transport.World.FireServer = function(_, message)
			local packet = U.copy(message)
			if case.corrupt and packet.sequence == 10 then
				packet.x += 100
				packet.path = { { x = packet.x, y = packet.y } }
			end
			local delay = (case.delay or 0.1) + (if packet.sequence % 10 == 0 then case.extra or 0 else 0)
			lastUp = math.max(lastUp, time + delay)
			table.insert(upstream, { at = lastUp, message = packet })
		end
		local function advance(dt, moving)
			time += dt
			sent = {}
			while upstream[1] and upstream[1].at <= time + 1e-9 do
				local packet = table.remove(upstream, 1)
				transport.World.OnServerEvent:fire(a, packet.message)
				if case.duplicate then
					transport.World.OnServerEvent:fire(a, packet.message)
				end
			end
			server:tick(dt)
			for _, item in ipairs(sent) do
				if item.player == a then
					if case.dropCorrection and not droppedCorrection and item.message.kind == "correct" then
						droppedCorrection = true
					else
						lastDown = math.max(lastDown, time + (case.delay or 0.1))
						table.insert(downstream, { at = lastDown, message = U.copy(item.message) })
					end
				end
			end
			while downstream[1] and downstream[1].at <= time + 1e-9 do
				local packet = table.remove(downstream, 1)
				if packet.message.kind == "correct" then
					generations[packet.message.generation or packet.message.sequence] = true
				elseif packet.message.kind == "actors" then
					observer:push(packet.message.actors, packet.message.time, time)
				end
				transport.World.OnClientEvent:fire(packet.message)
			end
			if moving then
				client:step(dt)
				local seen = observer:sample(time)[tostring(a.UserId)]
				if seen and time - started > 5 and observerPrevious then
					if math.abs(seen.x - observerPrevious) < 1e-8 then
						observerHeld += 1
					end
					if seen.x < observerPrevious - 1e-8 then
						observerBackwards += 1
					end
				end
				if seen then
					observerPrevious = seen.x
				end
			end
			maximumInputs = math.max(maximumInputs, #(client.inputs or {}))
			if client.body.x < previousX - 0.0001 then
				backwards += 1
			end
			previousX = client.body.x
		end
		for i = 1, 600 do
			local dt = if case.variable then (if i % 2 == 0 then 1 / 30 else 1 / 120) else 1 / 60
			client.keys = { D = true, S = case.diagonal, Space = case.jump and i == 30 }
			expectedX += 4 * math.min(dt, 0.05) / (if case.diagonal then math.sqrt(2) else 1)
			advance(dt, true)
		end
		-- Send any fractional last report without predicting another movement step.
		client.gui:SetAttribute("DressActive", true)
		client:step(0.05)
		client.gui:SetAttribute("DressActive", false)
		for _ = 1, 120 do
			advance(1 / 60, false)
		end
		local corrections = 0
		for _ in pairs(generations) do
			corrections += 1
		end
		if case.corrupt then
			check(corrections == 1, case.name .. ": one invalid report produces one correction generation")
			check(backwards <= 1, case.name .. ": no repeated backward correction loop")
			check(math.abs(client.body.x - (expectedX - 0.2)) < 1e-6, case.name .. ": replay preserves newer input")
		else
			check(corrections == 0, case.name .. ": valid movement has no corrections")
			check(observerHeld == 0, case.name .. ": other player sees no warmed freezes")
			check(observerBackwards == 0, case.name .. ": other player playback does not rewind")
			check(backwards == 0, case.name .. ": no backward frames")
			check(math.abs(client.body.x - expectedX) < 1e-6, case.name .. ": complete normal travel")
		end
		check(
			math.abs(client.body.x - actor.body.x) < 1e-6 and math.abs(client.body.y - actor.body.y) < 1e-6,
			case.name .. ": server and client agree after delivery drains"
		)
		check(maximumInputs <= 256 and #client.inputs == 0, case.name .. ": acknowledgments release bounded history")
		check(not client.loadScheduled and not client.movementBlocked, case.name .. ": no hidden snapshot recovery")
		print("Movement delivery: " .. case.name .. "; corrections=" .. corrections .. "; backwards=" .. backwards)
	end
	for _, case in ipairs({
		{ name = "constant 100 ms" },
		{ name = "100 ms plus 100 ms jitter", extra = 0.1 },
		{ name = "100 ms plus 200 ms jitter", extra = 0.2 },
		{ name = "constant 200 ms", delay = 0.2 },
		{ name = "diagonal jitter and duplicates", extra = 0.2, diagonal = true, duplicate = true },
		{ name = "variable FPS jitter", extra = 0.2, variable = true },
		{ name = "side walking jitter", extra = 0.2, mapId = "side" },
		{ name = "side jumping jitter", extra = 0.2, mapId = "side", jump = true },
		{ name = "invalid report and delayed correction", corrupt = true, extra = 0.2 },
		{ name = "lost correction recovery", corrupt = true, dropCorrection = true },
	}) do
		movementCase(case)
	end
	transport.World.FireServer = function() end
	resetMovement()
	local replayStart = client.body.x
	local rejectedMessage
	transport.World.FireServer = function(_, message)
		rejectedMessage = U.copy(message)
	end
	for _ = 1, 4 do
		time += 1 / 60
		client:step(1 / 60)
	end
	check(
		rejectedMessage.sequence == 1 and #client.inputs == 4,
		"Replay fixture has a sent report and one unsent input step"
	)
	rejectedMessage.x += 100
	rejectedMessage.path = { { x = rejectedMessage.x, y = rejectedMessage.y } }
	server:report(a, rejectedMessage)
	local replayCorrection = U.copy(server.actors[a].correction)
	-- Change real collision while the correction is in flight, then deliver its patch.
	sent = {}
	server:apply({ { kind = "setInstance", mapId = "delivery", id = "replay-wall", patch = { hidden = false } } })
	for _, item in ipairs(sent) do
		if item.player == a and item.remote == "Changed" then
			changedRemote.OnClientEvent:fire(item.message)
		end
	end
	transport.World.OnClientEvent:fire(replayCorrection)
	check(
		client.body.x > replayStart and client.body.x < replayStart + 4 / 60 and #client.inputs == 1,
		"Correction replays the unsent tail against new collision instead of translating its old endpoint"
	)
	local replayed = U.copy(client.body)
	transport.World.OnClientEvent:fire(replayCorrection)
	client:acknowledge({ generation = client.generation - 1, sequence = client.sequence })
	check(
		U.equal(replayed, client.body) and #client.inputs == 1,
		"Duplicate correction and stale acknowledgment cannot erase or replay input"
	)
	client.gui:SetAttribute("DressActive", true)
	client:step(0.05)
	client.gui:SetAttribute("DressActive", false)
	server:report(a, rejectedMessage)
	check(
		server.actors[a].correction == nil and math.abs(server.actors[a].body.x - client.body.x) < 1e-6,
		"Rebuilt path starts at the correction baseline and passes authoritative collision"
	)
	transport.World.FireServer = function() end
	resetMovement()
	local movementActor = server.actors[a]
	local function report(patch)
		local message = {
			session = server.session,
			mapId = movementActor.mapId,
			epoch = movementActor.epoch,
			generation = movementActor.generation,
			baseSequence = movementActor.lastSequence,
			sequence = movementActor.lastSequence + 1,
			x = movementActor.body.x,
			y = movementActor.body.y,
			path = {},
		}
		for key, value in pairs(patch or {}) do
			message[key] = value
		end
		server:report(a, message)
		return message
	end
	for _, sampleTime in ipairs({ 0 / 0, math.huge, -1e10, 1e10 }) do
		resetMovement()
		movementActor = server.actors[a]
		time += 0.1
		local x, y = movementActor.body.x, movementActor.body.y
		report({ sampleTime = sampleTime, x = x - 0.1, path = { { x = x - 0.1, y = y } } })
		check(
			movementActor.correction == nil and movementActor.body.x == x - 0.1,
			"Invalid display time does not reject otherwise valid authoritative movement"
		)
		local poses = U.copy(movementActor.poseSamples)
		report({ sampleTime = sampleTime, x = x + 100, path = { { x = x + 100, y = y } } })
		check(
			movementActor.correction ~= nil
				and movementActor.body.x == x - 0.1
				and U.equal(poses, movementActor.poseSamples),
			"Display time cannot buy speed credit or publish a rejected position"
		)
	end
	resetMovement()
	movementActor = server.actors[a]
	for _ = 1, 10 do
		report()
	end
	check(movementActor.correction == nil, "A ten-report batch is admitted without a minimum arrival interval")
	local flooded = report()
	check(movementActor.correction.reason:find("rate exceeded") ~= nil, "Excess report work is refused")
	local generation, credit = movementActor.generation, U.copy(movementActor.budget)
	for _ = 1, 100 do
		server:report(a, flooded)
	end
	check(
		movementActor.generation == generation and U.equal(credit, movementActor.budget),
		"Old generation grants no credit or correction cascade"
	)
	client:load(false)
	check(U.equal(credit, movementActor.budget), "Snapshot does not reset spent movement or report credit")
	server:report(a, flooded)
	check(movementActor.lastSequence == flooded.sequence, "Snapshot invalidates in-flight old movement")
	time += 1
	report({ baseSequence = -1 })
	check(
		movementActor.correction.reason:find("base missing") ~= nil,
		"A missing path predecessor forces explicit reconciliation"
	)
	local correction = U.copy(movementActor.correction)
	resetMovement()
	position = U.copy(client.body)
	transport.World.OnClientEvent:fire(correction)
	check(U.equal(position, client.body), "Same-map revisit rejects a previous epoch's correction")
	-- Bound unacknowledged inputs even when the peer stops delivering entirely.
	for _ = 1, 257 do
		time += 1 / 120
		client:step(1 / 120)
	end
	check(
		client.movementBlocked and client.loadScheduled and #client.inputs == 0,
		"History overflow blocks movement and requests a snapshot"
	)
	position = U.copy(client.body)
	client:step(0.05)
	check(U.equal(position, client.body) and #client.path == 0, "Blocked recovery cannot send a truncated replay path")
	flush()
	check(not client.movementBlocked and #client.inputs == 0, "Complete snapshot restores a clean prediction baseline")
	-- A correction older than the bounded catch-up window must resync, not loop.
	client.sequence = 2
	client.inputs = {}
	for _ = 1, 31 do
		table.insert(client.inputs, { sequence = 2, input = { x = 1, y = 0 }, dt = 1 / 60 })
	end
	client:correct({
		generation = client.generation + 1,
		sequence = 1,
		acceptedSequence = 0,
		body = U.copy(client.body),
		reason = "Test delayed correction",
	})
	check(
		client.movementBlocked and #client.path == 0,
		"Replay beyond half a second cannot enter a repeated speed-rejection loop"
	)
	flush()
	sent = {}
	server:apply({ { kind = "setInstance", mapId = "delivery", id = "replay-wall", patch = { hidden = true } } })
	for _, item in ipairs(sent) do
		if item.player == a and item.remote == "Changed" then
			changedRemote.OnClientEvent:fire(item.message)
		end
	end
	client.sequence = 2
	client.inputs = {}
	for _ = 1, 129 do
		table.insert(client.inputs, { sequence = 2, input = { x = 1, y = 0 }, dt = 0.001 })
	end
	client:correct({
		generation = client.generation + 1,
		sequence = 1,
		acceptedSequence = 0,
		body = U.copy(client.body),
		reason = "Test oversized replay",
	})
	check(
		client.movementBlocked and #client.path == 0,
		"Replay with more than 128 endpoints resyncs without sending a partial path"
	)
	flush()
	client:destroy()
	client:destroy()
	flush()
	check(
		clientModule.getClient() == nil
			and not next(transport.World.OnClientEvent.listeners)
			and not next(changedRemote.OnClientEvent.listeners)
			and not next(input.InputBegan.listeners),
		"Client destruction releases input, transports and singleton ownership"
	)
	check(
		playerGui:FindFirstChild("Studio2DMap") == nil and renderers[#renderers].destroyed,
		"Client destruction removes its GUI and renderer"
	)

	local api = loadIsolated(package.Runtime.API, {
		require = function(module)
			if module == package.Runtime.World then
				return worldModule
			end
			return require(module)
		end,
	})
	local TileMap, facade = api.TileMap, api.TileMap.GetWorld()
	local visitor, heard, warned = player(3), {}, #warnings
	local talker = TileMap.Load("hud"):OnInteract("talker-key", function(_, object)
		table.insert(heard, object.Id)
	end)
	local hud = server:context("hud")
	local function query(expected, message)
		local published, mapRevision = #sent, server.project.maps.hud.revision
		local target = TileMap.GetInteractionTarget(visitor)
		check(U.equal(target, expected) and U.equal(facade:GetInteractionTarget(visitor), expected), message)
		check(
			#sent == published and server.project.maps.hud.revision == mapRevision,
			"The interaction target query changes and publishes nothing"
		)
		return target
	end
	local function press()
		local actor = server.actors[visitor]
		local before = actor.epoch
		time += 1
		transport.World.OnServerEvent:fire(
			visitor,
			{ kind = "interact", session = server.session, mapId = actor.mapId, epoch = before }
		)
		return before
	end
	local function arrived(epoch)
		local actor = server.actors[visitor]
		return actor.epoch == epoch + 1 and actor.body.x == 8.5 and actor.body.y == 8.5
	end
	check(
		TileMap.GetInteractionTarget(visitor) == nil and facade:GetInteractionTarget(visitor) == nil,
		"A player before the first travel has no interaction target"
	)
	server:travel(visitor, "hud")
	query(nil, "Nothing in reach gives no interaction target")
	local hudRevision = server.project.maps.hud.revision
	local epoch = press()
	check(
		server.actors[visitor].epoch == epoch and server.project.maps.hud.revision == hudRevision and #heard == 0,
		"A press with nothing in reach acts on nothing"
	)
	server:travel(visitor, "hud", "talk")
	local target = query(
		{ mapId = "hud", kind = "object", id = "talker", key = "talker-key" },
		"The target is the object whose callback a press runs"
	)
	refuses(function()
		target.id = "chest"
	end, "Interaction targets are immutable copies")
	check(#heard == 0, "The interaction target query runs no callback")
	press()
	check(#heard == 1 and heard[1] == "talker", "A press runs the queried object's callback")
	server:travel(visitor, "hud", "loot")
	query(
		{ mapId = "hud", kind = "object", id = "chest", key = "chest-key" },
		"The target is the object whose binding a press runs"
	)
	check(
		hud.once["open-chest"] == nil and server.project.maps.hud.tileObjects.chest.state == "closed",
		"The interaction target query sets no once flag and runs no action"
	)
	press()
	check(
		hud.once["open-chest"] == true and server.project.maps.hud.tileObjects.chest.state == "open" and #heard == 1,
		"A press runs the queried object's binding"
	)
	query(nil, "A spent once binding is no longer a target")
	server:travel(visitor, "hud", "gate")
	query(
		{ mapId = "hud", kind = "object", id = "gate", key = "gate-key", exitId = "gate-exit" },
		"An object target names its eligible attached exit"
	)
	check(arrived(press()), "A press takes the queried object's attached exit")
	server:travel(visitor, "hud", "hatch")
	query({ mapId = "hud", kind = "exit", id = "hatch", exitId = "hatch" }, "An unattached interact exit is a target")
	check(arrived(press()) and #warnings == warned, "A press takes the queried unattached exit")
	server:travel(visitor, "hud", "door")
	local unlock = TileMap.GetInteractionTarget(visitor)
	check(
		U.equal(unlock, { mapId = "hud", kind = "object", id = "door", key = "door-key" }) and arrived(press()),
		"A press takes an attached exit that its binding enables, although the target named no exit"
	)
	players.PlayerRemoving:fire(visitor)
	check(
		TileMap.GetInteractionTarget(visitor) == nil and facade:GetInteractionTarget(visitor) == nil,
		"A player who left has no interaction target"
	)
	talker:Disconnect()
	playerGui:Destroy()
	run.IsStudio = function()
		return true
	end
	server:destroy()
	server:destroy()
	check(
		players.CharacterAutoLoads and worldModule.get() == nil and not root.attributes.Studio2DReady,
		"World shutdown restores ownership and readiness"
	)
	check(
		transport.Request.OnServerInvoke == nil
			and not next(run.Heartbeat.listeners)
			and not next(transport.World.OnServerEvent.listeners),
		"World shutdown releases transports and subscriptions"
	)
	check(allocated[1].destroyed, "The Studio-only Dress endpoint is destroyed")
	check(worldModule.start() ~= server, "A clean world can start again after destruction")
	worldModule.get():destroy()
	serverStorage:Destroy()
	return n
end
return Tests
