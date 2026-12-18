-- The API that game scripts call (docs/studio2d-tilemap-api.md). A script gets handles to maps,
-- layers and objects. A handle holds only an ID. The runtime's own state stays private, so a
-- script can change it only through these functions.
local Engine = require(script.Parent.World)
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local T = require(S.Transform)
local Tree = require(S.Tree)
local Library = require(S.Library)
local Movement = require(S.Movement)
local Signal = require(S.Signal)
local Version = require(S.Version)
local TileMap = { version = Version.runtime }
local PublicWorld = {}
local Handle = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Handle.__index = Handle
local Object = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Object.__index = Object
local handles = setmetatable({}, { __mode = "k" })
local objects = setmetatable({}, { __mode = "k" })
local function frozen(value)
	return U.freeze(U.copy(value))
end
local function state(handle, write)
	local s = handles[handle]
	assert(s and not s.closed and not s.runtime.destroyed, "Map closed")
	assert(not write or s.server, "Gameplay changes are server-only")
	local doc = s.runtime.project and s.runtime.project.maps[s.id]
	assert(doc, "Map is not available on this client")
	return s, doc
end
local function objectState(object, write)
	local link = assert(objects[object], "Invalid object handle")
	local s, doc = state(link.map, write)
	local record = assert(doc.tileObjects[link.id], "Instance removed")
	return s, doc, record, link.map
end
local function own(handle, raw)
	local s = state(handle)
	local connection = { Connected = true }
	s.connections[connection] = true
	function connection:Disconnect()
		if not self.Connected then
			return
		end
		self.Connected = false
		raw:Disconnect()
		s.connections[self] = nil
	end
	return connection
end
local function changed(handle, callback)
	local s = state(handle)
	assert(type(callback) == "function", "Callback must be a function")
	if s.server then
		return own(
			handle,
			s.runtime:context(s.id).changed.Event:Connect(function(revision)
				if not s.closed then
					callback(revision)
				end
			end)
		)
	end
	return own(
		handle,
		s.runtime.gui:GetAttributeChangedSignal("MapRevision"):Connect(function()
			if not s.closed and s.runtime.doc and s.runtime.doc.id == s.id then
				callback(s.runtime.doc.revision)
			end
		end)
	)
end
local function makeHandle(runtime, id, server)
	assert(runtime.project and runtime.project.maps[id], "Map does not exist")
	local handle = setmetatable({ Id = id }, Handle)
	handles[handle] = { id = id, runtime = runtime, server = server, connections = {} }
	handle.Changed = table.freeze({
		Connect = function(_, callback)
			return changed(handle, callback)
		end,
	})
	return table.freeze(handle)
end
function TileMap.Load(mapId)
	assert(U.id(mapId), "A stable map ID is required")
	return makeHandle(Engine.start(), mapId, true)
end
function TileMap.OpenReplica(mapId)
	local runtime = Engine.join()
	assert(runtime.doc and (mapId == nil or mapId == runtime.doc.id), "Only the current player map is available")
	return makeHandle(runtime, runtime.doc.id, false)
end
function Handle:GetSnapshot()
	local _, doc = state(self)
	return frozen(doc)
end
function Handle:GetSize()
	local _, d = state(self)
	return d.map.width, d.map.length, d.map.cellSize
end
function Handle:GetRevision()
	local _, d = state(self)
	return d.revision
end
function Handle:GetView()
	local _, d = state(self)
	return d.map.view
end
function Handle:GetProperties()
	local _, d = state(self)
	return frozen(d.map.properties or {})
end
function Handle:GetCamera()
	local s, d = state(self)
	return frozen({ cellsHigh = (d.map.camera or s.runtime.project.camera or {}).cellsHigh or 19 })
end
function Handle:GetMovementSettings()
	local _, d = state(self)
	return frozen(Movement.settings(d.map))
end
function Handle:GetLayerTree()
	local _, d = state(self)
	return frozen(d.map.tree)
end
function Handle:GetLayer(id)
	local _, d = state(self)
	local record = d.map.layers[id]
	if not record then
		return nil
	end
	local result = U.copy(record)
	result.tiles = nil
	result.id = id
	local tree = Tree.index(d)
	local node = d.map.tree["layer/" .. id]
	result.parent = node.parent
	result.order = node.order
	result.visible = tree.visible["layer/" .. id] and tree.shown["layer/" .. id]
	result.locked = tree.locked["layer/" .. id]
	result.band = tree.band["layer/" .. id]
	return U.freeze(result)
end
function Handle:GetLayers(tag)
	local _, d = state(self)
	local result = {}
	for _, key in ipairs(Tree.index(d).order) do
		local node = d.map.tree[key]
		if node.kind == "layer" and (not tag or table.find(d.map.layers[node.id].tags or {}, tag)) then
			table.insert(result, self:GetLayer(node.id))
		end
	end
	return table.freeze(result)
end
function Handle:GetLayerState(id)
	local _, d = state(self)
	local node = d.map.tree["layer/" .. id]
	if not node then
		return nil
	end
	local tree = Tree.index(d)
	return frozen({
		visible = tree.visible["layer/" .. id] and tree.shown["layer/" .. id],
		locked = tree.locked["layer/" .. id],
		band = tree.band["layer/" .. id],
		parent = node.parent,
	})
end
function Handle:GetCell(layerId, u, v)
	local _, d = state(self)
	local layer = assert(d.map.layers[layerId], "Layer missing")
	assert(U.integer(u, -512, 1024) and U.integer(v, -512, 1024), "Cell coordinates must be integers")
	return frozen(layer.tiles[U.key(u, v)])
end
function Handle:GetCellStack(u, v)
	local result = {}
	local layers = self:GetLayers()
	for i = #layers, 1, -1 do
		local row = U.copy(layers[i])
		row.cell = self:GetCell(row.id, u, v)
		table.insert(result, row)
	end
	return U.freeze(result)
end
function Handle:GetTile(id)
	local s = state(self)
	return frozen(s.runtime.project.library.tiles[id])
end
function Handle:GetSlice(id)
	local s = state(self)
	return frozen(s.runtime.project.library.slices[id])
end
function Handle:GetSliceImage(id)
	local s = state(self)
	local library = s.runtime.project.library
	local slice = library.slices[id]
	local art = slice and Library.static(library, slice)
	if not art or art.kind ~= "crop" then
		return nil
	end
	return table.freeze({ image = art.image, x = art.rect.x, y = art.rect.y, w = art.rect.w, h = art.rect.h })
end
function Handle:GetCharacter(id)
	local s = state(self)
	return frozen(s.runtime.project.library.characters[id])
end
function Handle:GetPlayer()
	local s = state(self)
	return frozen(s.runtime.project.library.player)
end
function Handle:GetSpawns()
	local _, d = state(self)
	return frozen(d.map.spawns)
end
function Handle:GetExits()
	local _, d = state(self)
	return frozen(d.map.exits)
end
function Handle:FindTiles(definitionId, tag)
	local s, d = state(self)
	local result = {}
	for _, key in ipairs(Tree.index(d).order) do
		local node = d.map.tree[key]
		if node.kind == "layer" then
			for _, cell in ipairs(U.keys(d.map.layers[node.id].tiles)) do
				local ref = d.map.layers[node.id].tiles[cell]
				local tile = s.runtime.project.library.tiles[ref.definitionId]
				if
					(definitionId and ref.definitionId == definitionId)
					or (tag and table.find(tile.tags or {}, tag))
					or not definitionId and not tag
				then
					local u, v = U.cell(cell)
					table.insert(result, { layerId = node.id, u = u, v = v, cell = U.copy(ref) })
				end
			end
		end
	end
	return U.freeze(result)
end
function Handle:GetObject(idOrKey)
	local _, doc = state(self)
	assert(type(idOrKey) == "string", "Instance ID or key is required")
	local id = if doc.tileObjects[idOrKey] then idOrKey else nil
	if not id then
		for key, o in pairs(doc.tileObjects) do
			if o.key == idOrKey then
				id = key
				break
			end
		end
	end
	if not id then
		return nil
	end
	local object = setmetatable({ Id = id }, Object)
	objects[object] = { id = id, map = self }
	return table.freeze(object)
end
function Handle:GetObjects(tag)
	local _, d = state(self)
	local result = {}
	for _, id in ipairs(U.keys(d.tileObjects)) do
		if not tag or table.find(d.tileObjects[id].tags or {}, tag) then
			table.insert(result, self:GetObject(id))
		end
	end
	return table.freeze(result)
end
function Handle:OnChanged(callback)
	return changed(self, callback)
end
function Handle:OnInteract(idOrKey, callback)
	local s = state(self, true)
	local object = assert(self:GetObject(idOrKey), "Instance missing")
	assert(type(callback) == "function", "Callback must be a function")
	local context = s.runtime:context(s.id)
	local id = object.Id
	context.callbacks[id] = context.callbacks[id] or {}
	context.callbackSequence = (context.callbackSequence or 0) + 1
	local token = string.format("%012d", context.callbackSequence)
	local connected = true
	context.callbacks[id][token] = function(player)
		if connected and not s.closed then
			callback(player, object)
		end
	end
	return own(self, {
		Disconnect = function()
			connected = false
			local list = context.callbacks[id]
			if list then
				list[token] = nil
				if not next(list) then
					context.callbacks[id] = nil
				end
			end
		end,
	})
end
function Handle:OnStateChanged(idOrKey, callback)
	local s = state(self, true)
	local object = assert(self:GetObject(idOrKey), "Instance missing")
	assert(type(callback) == "function", "Callback must be a function")
	local context = s.runtime:context(s.id)
	context.stateEvents[object.Id] = context.stateEvents[object.Id] or Signal.new()
	return own(
		self,
		context.stateEvents[object.Id].Event:Connect(function(old, new)
			if not s.closed then
				callback(object, old, new)
			end
		end)
	)
end
function Handle:Apply(operations)
	local s = state(self, true)
	U.list(operations, 1, 4096, "Gameplay operations")
	local ops = U.copy(operations)
	for _, op in ipairs(ops) do
		assert(op.mapId == nil or op.mapId == s.id, "A map handle cannot change another map")
		op.mapId = s.id
	end
	s.runtime:apply(ops)
	return self:GetRevision()
end
function Handle:ApplyCells(edits)
	U.list(edits, 1, 4096, "Cell edits")
	local groups = {}
	for _, edit in ipairs(edits) do
		U.fields(edit, U.set("layerId u v ref"), "Cell edit")
		groups[edit.layerId] = groups[edit.layerId] or {}
		table.insert(groups[edit.layerId], { u = edit.u, v = edit.v, ref = edit.ref })
	end
	local ops = {}
	for _, id in ipairs(U.keys(groups)) do
		table.insert(ops, { kind = "paint", layerId = id, cells = groups[id] })
	end
	return self:Apply(ops)
end
function Handle:SetExitEnabled(id, enabled)
	local _, d = state(self, true)
	assert(type(enabled) == "boolean", "Enabled must be boolean")
	local exit = U.copy(assert(d.map.exits[id], "Exit missing"))
	exit.enabled = enabled
	return self:Apply({ { kind = "setExit", id = id, record = exit } })
end
function Handle:Travel(player, spawn)
	local s = state(self, true)
	s.runtime:travel(player, s.id, spawn)
	return s.id
end
local function field(handle)
	local s, d = state(handle)
	return if s.server then s.runtime:context(s.id).collision else s.runtime.field, d, s.runtime.project.library
end
function Handle:IsClear(x, y, radius)
	local collision, d, library = field(self)
	assert(U.finite(x) and U.finite(y), "Position must be finite cells")
	if d.map.view == "side" then
		return Movement.clearSide(collision, x, y, Movement.body(library, "side"))
	end
	radius = radius or Movement.body(library, "top").radius
	assert(U.finite(radius) and radius >= 0 and radius <= 2, "Radius must be 0–2 cells")
	return collision:clear(x * d.map.cellSize, y * d.map.cellSize, radius * d.map.cellSize)
end
function Handle:CanMove(x, y, dx, dy, radius)
	local collision, d, library = field(self)
	assert(d.map.view == "top", "CanMove is top-down only")
	assert(U.finite(x) and U.finite(y) and U.finite(dx) and U.finite(dy), "Movement must be finite cells")
	radius = radius or Movement.body(library, "top").radius
	assert(U.finite(radius) and radius >= 0 and radius <= 2, "Radius must be 0–2 cells")
	local c = d.map.cellSize
	return collision:canMove(x * c, y * c, dx * c, dy * c, radius * c)
end
function Handle:Move(x, y, dx, dy, radius)
	local collision, d, library = field(self)
	assert(d.map.view == "top", "Move is top-down only")
	assert(U.finite(x) and U.finite(y) and U.finite(dx) and U.finite(dy), "Movement must be finite cells")
	radius = radius or Movement.body(library, "top").radius
	assert(U.finite(radius) and radius >= 0 and radius <= 2, "Radius must be 0–2 cells")
	local c = d.map.cellSize
	local nx, ny = collision:move(x * c, y * c, dx * c, dy * c, radius * c)
	return nx / c, ny / c
end
function Handle:NewSideBody(x, y)
	local _, d = state(self)
	assert(d.map.view == "side", "Side-view map required")
	if x == nil and y == nil then
		x, y = Movement.arrival(
			d,
			d.map.spawns[d.map.defaultSpawn] or { u = math.floor(d.map.width / 2), v = math.floor(d.map.length / 2) }
		)
	end
	assert(
		U.finite(x) and U.finite(y) and x >= 0 and y >= 0 and x <= d.map.width and y <= d.map.length,
		"Position is outside the map"
	)
	local body = Movement.new(x, y)
	body.facing = "right"
	return body
end
function Handle:StepSide(body, input, dt)
	local collision, d, library = field(self)
	assert(d.map.view == "side", "Side-view map required")
	return Movement.side(collision, U.copy(body), input, dt, Movement.body(library, "side"), Movement.settings(d.map))
end
function Handle:GetDiagnostics()
	local s, d = state(self)
	return frozen({
		id = s.id,
		revision = d.revision,
		server = s.server,
		view = d.map.view,
		session = s.runtime.session,
	})
end
function Handle:Destroy()
	local s = handles[self]
	if not s or s.closed then
		return
	end
	s.closed = true
	for connection in pairs(s.connections) do
		connection:Disconnect()
	end
	s.connections = {}
end
function Object:Get()
	local _, _, record = objectState(self)
	return frozen(record)
end
Object.GetInfo = Object.Get
function Object:GetPosition()
	local _, d, record = objectState(self)
	return T.anchor(record, d.map.cellSize)
end
function Object:GetState()
	local _, _, record = objectState(self)
	return record.state
end
function Object:GetProperties()
	local _, _, record = objectState(self)
	return frozen(record.properties or {})
end
function Object:GetTags()
	local _, _, record = objectState(self)
	return frozen(record.tags or {})
end
function Object:IsVisible()
	local _, d, record = objectState(self)
	local tree = Tree.index(d)
	return tree.visible["object/" .. record.id] and tree.shown["object/" .. record.id] == true
end
local function objectApply(object, op)
	local _, _, record, map = objectState(object, true)
	op.id = record.id
	return map:Apply({ op })
end
function Object:SetState(value)
	return objectApply(self, { kind = "setState", state = value })
end
Object.PlayState = Object.SetState
function Object:MoveTo(x, y)
	return objectApply(self, { kind = "setObjectTransform", x = x, y = y })
end
function Object:SetTransform(transform)
	U.fields(transform, U.set("x y scale rotation flipX flipY zOffset"), "Object transform")
	local op = U.copy(transform)
	op.kind = "setObjectTransform"
	return objectApply(self, op)
end
function Object:SetVisible(visible)
	assert(type(visible) == "boolean", "Visible must be boolean")
	return objectApply(self, { kind = "setInstance", patch = { hidden = not visible } })
end
function Object:SetCollision(choice)
	if choice == nil or choice.mode == "inherit" then
		return objectApply(self, { kind = "setInstance", patch = {}, clear = { "collision" } })
	end
	return objectApply(self, { kind = "setInstance", patch = { collision = choice } })
end
function Object:SetProperties(properties)
	return objectApply(self, { kind = "setInstance", patch = { properties = properties } })
end
function Object:SetTags(tags)
	return objectApply(self, { kind = "setInstance", patch = { tags = tags } })
end

local function playerPosition(runtime, player)
	local actor = runtime.actors[player]
	return actor
		and table.freeze({ mapId = actor.mapId, x = actor.body.x, y = actor.body.y, facing = actor.body.facing })
end
local function interactionTarget(runtime, player)
	local target = runtime:target(player)
	if not target then
		return nil
	end
	local mapId = runtime.actors[player].mapId
	local object = if target.kind == "object" then runtime.project.maps[mapId].tileObjects[target.id] else nil
	return table.freeze({
		mapId = mapId,
		kind = target.kind,
		id = target.id,
		key = if object then object.key else nil,
		exitId = target.exitId,
	})
end
local function serverFacade(runtime)
	local function alive()
		assert(not runtime.destroyed, "World closed")
	end
	return table.freeze({
		GetMap = function(_, id)
			alive()
			return makeHandle(runtime, id, true)
		end,
		GetMaps = function()
			alive()
			local result = {}
			for _, id in ipairs(U.keys(runtime.project.maps)) do
				local d = runtime.project.maps[id]
				table.insert(result, { id = id, name = d.map.name, view = d.map.view })
			end
			return U.freeze(result)
		end,
		GetPlayerMap = function(_, player)
			alive()
			local actor = runtime.actors[player]
			return actor and actor.mapId
		end,
		GetPlayerPosition = function(_, player)
			alive()
			return playerPosition(runtime, player)
		end,
		GetInteractionTarget = function(_, player)
			alive()
			return interactionTarget(runtime, player)
		end,
		GetPlayers = function(_, mapId)
			alive()
			local result = {}
			for player, actor in pairs(runtime.actors) do
				if not mapId or actor.mapId == mapId then
					table.insert(result, player)
				end
			end
			table.sort(result, function(a, b)
				return a.UserId < b.UserId
			end)
			return table.freeze(result)
		end,
		Travel = function(_, player, id, spawn)
			alive()
			runtime:travel(player, id, spawn)
			return id
		end,
		PlayerEnteredMap = runtime.playerEntered.Event,
		Destroy = function()
			runtime:destroy()
		end,
	})
end
function PublicWorld.start()
	return serverFacade(Engine.start())
end
function PublicWorld.join()
	local runtime = Engine.join()
	local function alive()
		assert(not runtime.destroyed, "World closed")
	end
	return table.freeze({
		GetMap = function()
			alive()
			return makeHandle(runtime, assert(runtime.doc, "Map is loading").id, false)
		end,
		GetMapId = function()
			alive()
			return runtime.doc and runtime.doc.id
		end,
		GetDiagnostics = function()
			alive()
			return frozen({
				mapId = runtime.doc and runtime.doc.id,
				session = runtime.session,
				loading = runtime.loading,
				error = runtime.gui:GetAttribute("Studio2DError"),
			})
		end,
		Destroy = function()
			runtime:destroy()
		end,
	})
end
TileMap.GetWorld = PublicWorld.start
function TileMap.Travel(player, id, spawn)
	Engine.start():travel(player, id, spawn)
	return id
end
function TileMap.GetPlayerMap(player)
	local actor = Engine.start().actors[player]
	return actor and actor.mapId
end
function TileMap.GetPlayerPosition(player)
	return playerPosition(Engine.start(), player)
end
function TileMap.GetInteractionTarget(player)
	return interactionTarget(Engine.start(), player)
end
TileMap.PlayerEnteredMap = table.freeze({
	Connect = function(_, callback)
		return Engine.start().playerEntered.Event:Connect(callback)
	end,
})
return table.freeze({ TileMap = table.freeze(TileMap), World = table.freeze(PublicWorld) })
