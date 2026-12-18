--# selene: allow(shadowing)
local Tests = {}
function Tests.run(package, helpers)
	local loadIsolated = helpers.loadIsolated
	local S = package.Shared
	local U = require(S.Util)
	local M = require(S.Model)
	local Commands = require(S.Commands)
	local Collision = require(S.Collision)
	local Movement = require(S.Movement)
	local Signal = require(S.Signal)
	local Snapshots = require(S.Snapshots)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(fn, message)
		local ok = pcall(fn)
		check(not ok, message)
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.startMapId = "room"
	p.library.pages["sheet-a"] =
		{ name = "Synthetic", width = 16, height = 16, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet-a.0.0"] = { page = "sheet-a", col = 0, row = 0, tags = { "floor" }, collision = "none" }
	p.library.slices["slc-a"] = {
		name = "Prop",
		kind = "decor",
		pixels = {
			kind = "crop",
			page = "sheet-a",
			rect = { x = 0, y = 0, w = 16, h = 16 },
			size = { w = 16, h = 16 },
			trim = {
				x = 0,
				y = 0,
			},
		},
	}
	p.library.pages["sheet-b"] = {
		name = "Synthetic parts",
		width = 32,
		height = 16,
		parts = {
			left = { image = "rbxassetid://1", rect = { x = 0, y = 0, w = 16, h = 16 } },
			right = { image = "rbxassetid://2", rect = { x = 16, y = 0, w = 16, h = 16 } },
		},
	}
	p.library.pages["sheet-c"] = { name = "Unbound", width = 16, height = 16 }
	local function crop(page, x, y, w, h)
		local rect = { x = x, y = y, w = w, h = h }
		return { kind = "crop", page = page, rect = rect, size = { w = w, h = h }, trim = { x = 0, y = 0 } }
	end
	p.library.slices["slc-part"] = { name = "Portrait", kind = "decor", pixels = crop("sheet-b", 20, 2, 8, 12) }
	p.library.slices["slc-gone"] =
		{ name = "Gone", kind = "decor", removed = true, pixels = crop("sheet-a", 0, 0, 8, 8) }
	p.library.slices["slc-empty"] =
		{ name = "Empty", kind = "decor", pixels = { kind = "empty", size = { w = 16, h = 16 } } }
	p.library.slices["slc-unbound"] = { name = "Unbound", kind = "decor", pixels = crop("sheet-c", 0, 0, 16, 16) }
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "a",
			record = {
				name = "Lamp",
				key = "lamp-key",
				u = 4,
				v = 4,
				state = "off",
				states = {
					off = { art = { kind = "slice", slice = "slc-a" } },
					on = {
						art = { kind = "slice", slice = "slc-a" },
					},
				},
				properties = { count = 0 },
				tags = { "light" },
			},
		},
	})
	local immediate = function(fn)
		fn()
	end
	local world = { project = p, session = "server", contexts = {}, actors = {}, playerEntered = Signal.new(immediate) }
	function world:context(id)
		self.contexts[id] = self.contexts[id] or { callbacks = {}, stateEvents = {}, changed = Signal.new(immediate) }
		local context = self.contexts[id]
		context.collision = Collision.build(self.project, self.project.maps[id])
		return context
	end
	function world:apply(ops)
		local old = self.project
		local nextProject = Commands.apply(old, ops, { gameplay = true })
		if U.equal(old, nextProject) then
			return
		end
		self.project = nextProject
		self.project.maps.room.revision += 1
		local context = self:context("room")
		context.changed:fire(self.project.maps.room.revision)
		for id, event in pairs(context.stateEvents) do
			local a, b = old.maps.room.tileObjects[id], nextProject.maps.room.tileObjects[id]
			if a and b and a.state ~= b.state then
				event:fire(a.state, b.state)
			end
		end
	end
	function world:travel(player, id, spawn)
		assert(self.project.maps[id] and (not spawn or self.project.maps[id].map.spawns[spawn]), "Invalid travel")
		self.actors[player] = { mapId = id, body = Movement.new(2.5, 3.5) }
		self.playerEntered:fire(player, id, spawn)
	end
	function world:destroy()
		self.destroyed = true
		self.playerEntered:destroy()
	end
	local engine = {
		start = function()
			return world
		end,
	}
	local api = loadIsolated(package.Runtime.API, {
		require = function(node)
			if node == package.Runtime.World then
				return engine
			end
			return require(node)
		end,
	})
	local TileMap = api.TileMap
	local map = TileMap.Load("room")
	local object = map:GetObject("lamp-key")
	check(map.Id == "room" and object.Id == "a", "Public handles resolve a key once to stable IDs")
	check(
		map.world == nil and map.runtime == nil and object.map == nil,
		"Public handles do not expose mutable runtime tables"
	)
	local snapshot = map:GetSnapshot()
	refuses(function()
		snapshot.tileObjects.a.properties.count = 5
	end, "Nested snapshots are immutable")
	check(world.project.maps.room.tileObjects.a.properties.count == 0, "Snapshot callers cannot mutate gameplay state")
	check(#map:GetObjects("light") == 1 and #map:GetObjects("missing") == 0, "Tag queries return the expected handles")
	check(map:GetObject("unknown") == nil, "Unknown objects do not create handles")
	check(
		map:GetSize() == 16 and map:GetCamera().cellsHigh == 19 and map:GetView() == "top",
		"Map queries resolve defaults"
	)
	local plain = map:GetSliceImage("slc-a")
	check(
		U.equal(plain, { image = "rbxassetid://0", x = 0, y = 0, w = 16, h = 16 }),
		"A slice on a page with one image resolves to that image and its crop"
	)
	refuses(function()
		plain.x = 1
	end, "Slice images are immutable copies")
	check(
		U.equal(map:GetSliceImage("slc-part"), { image = "rbxassetid://2", x = 4, y = 2, w = 8, h = 12 }),
		"A slice on a parts page resolves to the part that holds it, in that part's pixels"
	)
	check(
		map:GetSliceImage("slc-gone") == nil
			and map:GetSliceImage("slc-empty") == nil
			and map:GetSliceImage("slc-unbound") == nil
			and map:GetSliceImage("slc-none") == nil,
		"Removed, empty, unbound and unknown slices have no image"
	)
	local snapshot = Snapshots.project(world.project, "room")
	engine.join = function()
		return { project = snapshot, doc = snapshot.maps.room }
	end
	local replica = TileMap.OpenReplica()
	check(
		U.equal(replica:GetSliceImage("slc-a"), plain)
			and replica:GetSlice("slc-part") == nil
			and replica:GetSliceImage("slc-part") == nil,
		"A client resolves only the slices that its map reaches"
	)
	replica:Destroy()
	local count = 0
	local callbackObject
	local connection = map:OnInteract("lamp-key", function(_, value)
		count += 1
		callbackObject = value
	end)
	local context = world:context("room")
	check(
		context.callbacks.a ~= nil and context.callbacks["lamp-key"] == nil,
		"Interaction registration stores the stable object ID"
	)
	for _, callback in pairs(context.callbacks.a) do
		callback({ UserId = 1 }, "a")
	end
	check(count == 1 and callbackObject.Id == "a", "Interaction callbacks receive a stable object handle")
	connection:Disconnect()
	check(not connection.Connected and context.callbacks.a == nil, "Disconnect removes empty callback entries")
	local changes = {}
	map:OnStateChanged("lamp-key", function(value, old, new)
		table.insert(changes, { value.Id, old, new })
	end)
	object:SetState("on")
	task.wait()
	check(
		#changes == 1 and U.equal(changes[1], { "a", "off", "on" }),
		"State change callback describes the committed transition"
	)
	local revision = map:GetRevision()
	object:SetState("on")
	task.wait()
	check(map:GetRevision() == revision and #changes == 1, "No-op state changes do not invent revisions or events")
	refuses(function()
		object:SetState("missing")
	end, "Missing states refuse atomically")
	check(object:GetState() == "on" and map:GetRevision() == revision, "Failed state update preserves state/revision")
	local x, y = object:GetPosition()
	object:MoveTo(x + 0.125, y + 0.25)
	local xx, yy = object:GetPosition()
	check(xx == x + 0.125 and yy == y + 0.25, "Public positions and moves use continuous world pixels")
	object:SetCollision({ mode = "off" })
	object:SetCollision(nil)
	check(object:Get().collision == nil, "Clearing public collision restores inheritance")
	map:ApplyCells({ { layerId = "ground", u = 1, v = 2, ref = { definitionId = "sheet-a.0.0" } } })
	check(
		map:GetCell("ground", 1, 2).definitionId == "sheet-a.0.0" and #map:FindTiles(nil, "floor") == 1,
		"Cell API and tag queries use shared placements"
	)
	check(map:GetLayers()[1].tiles == nil, "Layer metadata queries do not expose cell storage")
	check(map:IsClear(2, 2) and map:CanMove(2, 2, 1, 0), "Read-only movement queries use the current collision field")
	local movedX, movedY = map:Move(2, 2, 0.25, 0.5)
	check(math.abs(movedX - 2.25) < 0.001 and math.abs(movedY - 2.5) < 0.001, "Movement query returns cell units")
	local facade = TileMap.GetWorld()
	check(
		facade.project == nil and facade.contexts == nil and #facade:GetMaps() == 1,
		"World facade exposes only the public surface"
	)
	local player = { UserId = 42 }
	local entered = 0
	local enteredConnection = facade.PlayerEnteredMap:Connect(function(value, id)
		if value == player and id == "room" then
			entered += 1
		end
	end)
	facade:Travel(player, "room")
	check(
		TileMap.GetPlayerMap(player) == "room" and facade:GetPlayers("room")[1] == player and entered == 1,
		"Travel and map-entry events use the same runtime world"
	)
	local function readsBody(position)
		local body = world.actors[player].body
		return position.mapId == "room"
			and position.x == body.x
			and position.y == body.y
			and position.facing == body.facing
	end
	check(
		readsBody(TileMap.GetPlayerPosition(player)) and readsBody(facade:GetPlayerPosition(player)),
		"Both player position entry points read the body after travel"
	)
	world.actors[player].body = Movement.new(5.25, 6.75)
	world.actors[player].body.facing = "left"
	local position = TileMap.GetPlayerPosition(player)
	check(
		readsBody(position) and readsBody(facade:GetPlayerPosition(player)),
		"Player position follows the last accepted body"
	)
	refuses(function()
		position.x = 0
	end, "Player positions are immutable copies")
	check(
		TileMap.GetPlayerPosition({ UserId = 7 }) == nil and facade:GetPlayerPosition({ UserId = 7 }) == nil,
		"Player position is nil for a player with no actor"
	)
	enteredConnection:Disconnect()
	local other = TileMap.Load("room")
	map:Destroy()
	map:Destroy()
	refuses(function()
		object:Get()
	end, "Object handles close with their owning map handle")
	refuses(function()
		map:GetSnapshot()
	end, "Destroyed map handles refuse queries")
	refuses(function()
		map:OnChanged(function() end)
	end, "Destroyed map handles refuse subscriptions")
	check(
		other:GetRevision() == world.project.maps.room.revision,
		"Destroying one handle leaves independent callers alive"
	)
	facade:Destroy()
	refuses(function()
		other:GetSnapshot()
	end, "World shutdown invalidates every remaining handle")
	return n
end
return Tests
