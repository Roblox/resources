--# selene: allow(shadowing)
-- The runtime. On the server it loads the saved project, owns each map's live state, checks each
-- player's movement and sends each client its current map. On a client it predicts the player's
-- movement and draws the map. The client's part starts at "Client runtime" below.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local M = require(Shared.Model)
local T = require(Shared.Transform)
local Tree = require(Shared.Tree)
local Library = require(Shared.Library)
local Collision = require(Shared.Collision)
local Movement = require(Shared.Movement)
local PlayerInput = require(Shared.PlayerInput)
local Commands = require(Shared.Commands)
local Codec = require(Shared.Codec)
local NativeStore = require(Shared.NativeStore)
local Snapshots = require(Shared.Snapshots)
local Dress = require(Shared.Dress)
local Renderer = require(script.Parent.Renderer)
local Requirements = require(Shared.Requirements)
local Version = require(Shared.Version)
local Playback = require(Shared.Playback)
local Network = require(Shared.Network)
local Interactions = require(Shared.Interactions)
local Catalog = require(Shared.Catalog)
local Facts = require(Shared.Facts)
local Framing = require(Shared.Framing)
local Signal = require(Shared.Signal)
local Actors = require(Shared.Actors)
local MapChanges = require(Shared.MapChanges)
local Draw = require(Shared.DrawList)
local World = {}
local Server = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Server.__index = Server
local active, clientActive
local function now()
	return workspace:GetServerTimeNow()
end
local function decode(bytes)
	return HttpService:JSONDecode(bytes)
end
local function connect(list, signal, callback)
	local c = signal:Connect(callback)
	table.insert(list, c)
	return c
end
local function transportRemotes(folder)
	local remotes = {}
	for _, entry in ipairs({ { "Request", "RemoteFunction" }, { "Changed", "RemoteEvent" }, { "World", "RemoteEvent" } }) do
		-- Instance members shadow children: folder.Changed is an RBXScriptSignal.
		local remote = folder:FindFirstChild(entry[1])
		assert(remote and remote:IsA(entry[2]), "Studio2D Transport." .. entry[1] .. " must be a " .. entry[2])
		remotes[entry[1]] = remote
	end
	return remotes
end
function Server:publish(remote, player, message)
	local ok, problem = pcall(remote.FireClient, remote, player, message)
	if not ok then
		local actor = self.actors[player]
		if actor and not actor.deliveryError then
			actor.deliveryError = tostring(problem)
			warn("Studio2D delivery: " .. actor.deliveryError)
		end
	end
	return ok
end
local function tracks(project, doc, index, previous, ids)
	local result = if ids then table.clone(previous) else {}
	local c = doc.map.cellSize
	local function add(id, owner, clip, identity, x, y, shown)
		if not clip or clip.removed or owner.removed then
			return
		end
		local mode = owner.playback or "always"
		result[id] = {
			mode = mode,
			duration = if clip.frames then Library.duration(clip.frames, "once") / 1000 else 0,
			identity = identity .. ":" .. U.encode(clip) .. ":" .. mode,
			x = x,
			y = y,
			shown = shown,
		}
	end
	for id in pairs(ids or doc.tileObjects) do
		local object = doc.tileObjects[id]
		result[id] = nil
		local owner, _, _, state = Library.owner(project.library, object)
		local x, y = T.anchor(object, c)
		local clip = if state.art.kind == "character" then owner.clips[state.art.clip] else owner.clip
		add(id, owner, clip, object.state .. ":" .. U.encode(state.art), x / c, y / c, index.shown["object/" .. id])
	end
	for id, layer in pairs(if ids then {} else doc.map.layers) do
		for key, ref in pairs(layer.tiles) do
			local owner = project.library.tiles[ref.definitionId]
			if owner.clip then
				local u, v = U.cell(key)
				add(id .. ":" .. key, owner, owner.clip, ref.definitionId, u + 0.5, v + 1, index.shown["layer/" .. id])
			end
		end
	end
	return result
end

function Server:context(mapId)
	assert(not self.destroyed, "World closed")
	local doc = assert(self.project.maps[mapId], "Map missing")
	local context = self.contexts[mapId]
	if not context then
		context = {
			activations = {},
			playbacks = {},
			once = {},
			callbacks = {},
			stateEvents = {},
			changed = Signal.new(),
			created = now(),
			clockSequence = 0,
		}
		self.contexts[mapId] = context
	end
	if context.revision ~= doc.revision then
		context.collision = Collision.build(self.project, doc)
		context.tree = Tree.index(doc)
		context.revision = doc.revision
		context.pages = nil
		context.editorPages = nil
		context.pagesSnapshot = nil
		context.editorPagesSnapshot = nil
		context.tracks = tracks(self.project, doc, context.tree)
		for id in pairs(context.tracks) do
			context.activations[id] = context.activations[id] or context.created
		end
	end
	return context
end
local function preparedView(context, key, prepared)
	context[key .. "Snapshot"] = prepared
	context[key .. "Hash"] = prepared.wire.manifest
	context[key .. "Entries"] = prepared.entries
end
function Server:pages(mapId, editor)
	local context = self:context(mapId)
	local key = if editor then "editorPages" else "pages"
	if not context[key] then
		if not context[key .. "Snapshot"] then
			preparedView(context, key, Snapshots.prepare(self.project, mapId, self.session, editor))
		end
		context[key] = Codec.renderWire(context[key .. "Snapshot"].wire)
	end
	return context[key], context[key .. "Hash"]
end
function Server:spawn(mapId, name)
	local doc = self.project.maps[mapId]
	local context = self:context(mapId)
	assert(name == nil or doc.map.spawns[name], "Travel spawn is missing")
	local spawn = doc.map.spawns[name or doc.map.defaultSpawn]
		or { u = math.floor(doc.map.width / 2), v = math.floor(doc.map.length / 2) }
	local size = Movement.body(self.project.library, doc.map.view)
	local function clear(u, v)
		local x, y = Movement.arrival(doc, { u = u, v = v })
		if doc.map.view == "top" then
			return context.collision:clear(x * doc.map.cellSize, y * doc.map.cellSize, size.radius * doc.map.cellSize),
				x,
				y
		end
		return Movement.clearSide(context.collision, x, y, size), x, y
	end
	for radius = 0, math.max(doc.map.width, doc.map.length) do
		for v = math.max(0, spawn.v - radius), math.min(doc.map.length - 1, spawn.v + radius) do
			for u = math.max(0, spawn.u - radius), math.min(doc.map.width - 1, spawn.u + radius) do
				if radius == 0 or math.max(math.abs(u - spawn.u), math.abs(v - spawn.v)) == radius then
					local ok, x, y = clear(u, v)
					if ok then
						return Movement.new(x, y)
					end
				end
			end
		end
	end
	error("Map has no clear player spawn")
end
function Server:travel(player, mapId, spawn)
	assert(not self.destroyed, "World closed")
	assert(
		typeof(player) == "Instance" and player:IsA("Player") and player.Parent == Players,
		"Travel requires a connected Player"
	)
	assert(self.project.maps[mapId], "Travel target missing")
	local body = self:spawn(mapId, spawn)
	if self.project.maps[mapId].map.view == "side" then
		body.facing = "right"
	end
	local actor = self.actors[player] or {}
	self.actors[player] = actor
	body.activatedAt = now()
	actor.mapId = mapId
	actor.body = body
	actor.budget = Movement.budget(now())
	actor.cooldown = now() + 0.4
	actor.lastSequence = 0
	actor.acceptedSequence = 0
	actor.generation = 0
	actor.correction = nil
	actor.epoch = (actor.epoch or 0) + 1
	actor.poseSequence = 0
	actor.poseSamples = {}
	Actors.record(actor.poseSamples, body, now(), now(), actor.poseSequence)
	actor.lease = nil
	self:publish(
		self.remotes.World,
		player,
		{ kind = "travel", mapId = mapId, session = self.session, epoch = actor.epoch, body = body }
	)
	if self.playerEntered then
		self.playerEntered:fire(player, mapId, spawn or self.project.maps[mapId].map.defaultSpawn)
	end
	return actor
end
function Server:notify(mapIds, previous)
	local patches = {}
	for player, actor in pairs(self.actors) do
		if mapIds[actor.mapId] then
			local id = actor.mapId
			local editor = actor.editor == true
			local key = if editor then "editorPages" else "pages"
			local cacheKey = id .. ":" .. key
			if patches[cacheKey] == nil then
				local context = self:context(id)
				local old = previous and previous[id] and previous[id][key .. "Entries"]
				patches[cacheKey] = if old
					then Network.patch(
						old,
						context[key .. "Entries"],
						self.session,
						id,
						self.project.maps[id].revision,
						self.project.libraryRevision,
						Network.clockPages(context.activations, context.playbacks),
						context.clockSequence
					) or false
					else false
			end
			local parts = patches[cacheKey]
			if parts then
				for _, part in ipairs(parts) do
					self:publish(self.remotes.Changed, player, {
						kind = "patch",
						session = self.session,
						mapId = id,
						epoch = actor.epoch,
						editor = editor,
						part = part,
					})
				end
			else
				self:publish(self.remotes.Changed, player, {
					kind = "reload",
					session = self.session,
					mapId = id,
					epoch = actor.epoch,
					editor = editor,
					revision = self.project.maps[id].revision,
				})
			end
		end
	end
end
function Server:prepareLive(candidate, changed)
	U.freeze(candidate)
	local maps, prepared = {}, {}
	local editorMaps = {}
	for _, actor in pairs(self.actors) do
		if actor.editor then
			editorMaps[actor.mapId] = true
		end
	end
	for _, delta in ipairs(changed) do
		if delta.path[1] == "maps" then
			maps[delta.path[2]] = true
		end
	end
	for id in pairs(maps) do
		local doc = candidate.maps[id]
		if doc then
			local previous = self.contexts[id]
			local before = self.project.maps[id]
			local ids = if previous
					and before
					and self.project.library == candidate.library
				then MapChanges.affected(before, doc)
				else nil
			local record = {
				collision = if ids
					then Collision.update(candidate, before, doc, previous.collision)
					else Collision.build(candidate, doc),
				tree = Tree.index(doc),
				revision = doc.revision,
			}
			record.tracks = tracks(candidate, doc, record.tree, previous and previous.tracks, ids)
			local clocks = {}
			for key in pairs(record.tracks) do
				clocks[key] = 0
			end
			Network.clockPages(clocks, {})
			preparedView(
				record,
				"pages",
				Snapshots.prepare(candidate, id, self.session, false, previous and previous.pagesSnapshot, changed)
			)
			if editorMaps[id] then
				preparedView(
					record,
					"editorPages",
					Snapshots.prepare(
						candidate,
						id,
						self.session,
						true,
						previous and previous.editorPagesSnapshot,
						changed
					)
				)
			end
			prepared[id] = record
		end
	end
	return { maps = maps, contexts = prepared }
end
function Server:replaceLive(candidate, changed, prepared)
	prepared = prepared or self:prepareLive(candidate, changed)
	local previous = self.project
	local previousViews = {}
	for id in pairs(prepared.contexts) do
		local context = self.contexts[id]
		if previous.maps[id] and context then
			previousViews[id] = { pagesEntries = context.pagesEntries, editorPagesEntries = context.editorPagesEntries }
		end
	end
	self.project = U.freeze(candidate)
	for id, record in pairs(prepared.contexts) do
		local context = self.contexts[id]
			or {
				activations = {},
				playbacks = {},
				once = {},
				callbacks = {},
				stateEvents = {},
				changed = Signal.new(),
				created = now(),
				clockSequence = 0,
			}
		self.contexts[id] = context
		local oldTracks = context.tracks or {}
		-- The on-demand editor projection belongs to the old revision even
		-- when gameplay did not need to prepare a replacement for it.
		context.pages, context.editorPages, context.editorPagesSnapshot = nil, nil, nil
		context.editorPagesHash, context.editorPagesEntries = nil, nil
		for key, value in pairs(record) do
			context[key] = value
		end
		for key, track in pairs(context.tracks) do
			if not oldTracks[key] or oldTracks[key].identity ~= track.identity then
				context.activations[key] = now()
				context.playbacks[key] = nil
			end
		end
		for key in pairs(context.activations) do
			if not context.tracks[key] then
				context.activations[key] = nil
				context.playbacks[key] = nil
			end
		end
		context.clockSequence += 1
	end
	local notified, problem = pcall(self.notify, self, prepared.maps, previousViews)
	if not notified then
		warn("Studio2D committed change awaits snapshot recovery: " .. tostring(problem))
	end
	for id in pairs(prepared.maps) do
		local context = self.contexts[id]
		local before, after = previous.maps[id], candidate.maps[id]
		if context and before and after then
			context.changed:fire(after.revision)
			for objectId, event in pairs(context.stateEvents) do
				local a, b = before.tileObjects[objectId], after.tileObjects[objectId]
				if a and b and a.state ~= b.state then
					event:fire(a.state, b.state)
				end
			end
		end
	end
	return prepared.maps
end
function Server:apply(operations)
	assert(not self.destroyed, "World closed")
	for _, op in ipairs(operations) do
		assert(Commands.gameplayKinds[op.kind], "Gameplay cannot run this authoring command")
	end
	local candidate = Commands.apply(self.project, operations, { gameplay = true, validated = true })
	local delta = U.diff(self.project, candidate)
	local touched = {}
	for _, d in ipairs(delta) do
		if d.path[1] == "maps" then
			touched[d.path[2]] = true
		end
	end
	for id in pairs(touched) do
		candidate.maps[id].revision += 1
	end
	return self:replaceLive(candidate, delta)
end
function Server:target(player, requested)
	local actor = self.actors[player]
	if not actor then
		return nil
	end
	local doc = self.project.maps[actor.mapId]
	local context = self:context(actor.mapId)
	local height = if doc.map.view == "side" then Movement.body(self.project.library, "side").h else nil
	return Interactions.choose(doc, actor.body, context.callbacks, context.once, requested, height)
end
function Server:interact(player, requested)
	local actor = assert(self.actors[player], "Player has not joined")
	local target = self:target(player, requested)
	if not target then
		return
	end
	local doc = self.project.maps[actor.mapId]
	local context = self:context(actor.mapId)
	if target.bindingId then
		self:apply(Interactions.operations(doc, doc.map.bindings[target.bindingId]))
		context.once[target.bindingId] = true
	end
	if target.kind == "object" then
		local epoch = actor.epoch
		local callbacks = context.callbacks[target.id] or {}
		for _, token in ipairs(U.keys(callbacks)) do
			local callback = callbacks[token]
			if callback then
				task.spawn(function()
					local ok, problem = xpcall(function()
						callback(player, target.id)
					end, debug.traceback)
					if not ok then
						warn("Studio2D interaction callback: " .. tostring(problem))
					end
				end)
			end
		end
		if self.actors[player] == actor and actor.epoch == epoch then
			self:exits(player, true, target.id)
		end
	else
		self:exits(player, true, nil, target.exitId)
	end
end
function Server:exits(player, interaction, objectId, exitId)
	local actor = self.actors[player]
	if not actor or now() < actor.cooldown then
		return
	end
	local doc = self.project.maps[actor.mapId]
	local index = self:context(actor.mapId).tree
	local x, y = actor.body.x, actor.body.y
	if doc.map.view == "side" then
		y -= Movement.body(self.project.library, "side").h / 2
	end
	for _, id in ipairs(U.keys(doc.map.exits)) do
		local exit = doc.map.exits[id]
		local matches = if interaction
			then exit.mode == "interact" and (exitId == id or objectId ~= nil and exit.objectId == objectId)
			else exit.mode == "walk"
		if matches and Interactions.enabled(doc, exit, index) and Interactions.atExit(exit, x, y, interaction) then
			self:travel(player, exit.targetMap, exit.targetSpawn)
			return
		end
	end
end
function Server:report(player, message)
	local actor = self.actors[player]
	if not actor or message.session ~= self.session or message.mapId ~= actor.mapId or message.epoch ~= actor.epoch then
		return
	end
	if
		message.generation ~= actor.generation
		or not U.integer(message.sequence, 1, 2 ^ 31 - 1)
		or message.sequence <= actor.lastSequence
	then
		return
	end
	local baseSequence = actor.lastSequence
	actor.lastSequence = message.sequence
	local time = now()
	local doc = self.project.maps[actor.mapId]
	local size = Movement.body(self.project.library, doc.map.view)
	local settings = Movement.settings(doc.map)
	actor.budget = Movement.refill(actor.budget, time, doc.map.view, settings)
	local admitted = actor.budget.reports >= 1 - 1e-9
	if admitted then
		actor.budget.reports = math.max(0, actor.budget.reports - 1)
	end
	local ok, result, cost = pcall(function()
		assert(admitted, "Movement report rate exceeded")
		assert(message.baseSequence == baseSequence, "Movement report base missing")
		local context = self:context(actor.mapId)
		if doc.map.view == "top" then
			return Movement.checkTop(
				context.collision,
				actor.body,
				message,
				actor.budget,
				doc.map.cellSize,
				size.radius
			)
		end
		return Movement.checkSide(context.collision, actor.body, message, actor.budget, size, settings)
	end)
	if ok then
		Movement.spend(actor.budget, cost)
		actor.acceptedSequence = message.sequence
		actor.correction = nil
		local context = self:context(actor.mapId)
		local moved = math.abs(result.x - actor.body.x) + math.abs(result.y - actor.body.y) > 0.0001
		result.facing = if ({ up = true, down = true, left = true, right = true })[message.facing]
			then message.facing
			else actor.body.facing
		result.motion = if doc.map.view == "top"
			then (if moved then "walk" else "idle")
			else (if Movement.ladder(context.collision, result.x, result.y, size)
					and message.motion == "climb"
				then "climb"
				elseif not result.grounded then (if result.y < actor.body.y then "jump" else "fall")
				elseif moved then "walk"
				else "idle")
		result.activatedAt = if result.motion ~= actor.body.motion then time else actor.body.activatedAt or time
		actor.body = result
		actor.poseSequence += 1
		Actors.record(actor.poseSamples, result, message.sampleTime, time, actor.poseSequence)
		self:exits(player, false)
	else
		actor.generation += 1
		actor.correction = {
			kind = "correct",
			body = U.copy(actor.body),
			reason = tostring(result),
			sequence = message.sequence,
			acceptedSequence = actor.acceptedSequence,
			generation = actor.generation,
			session = self.session,
			mapId = actor.mapId,
			epoch = actor.epoch,
		}
		-- A rate-limited request gets the bounded heartbeat response, not amplification.
		if admitted then
			self:publish(self.remotes.World, player, actor.correction)
		end
	end
end
function Server:request(player, message)
	assert(type(message) == "table", "Invalid request")
	local actor = self.actors[player]
	if not actor then
		local startMapId = assert(self.project.startMapId, "Choose a start map")
		actor = self:travel(player, startMapId)
	end
	local time = now()
	local lease = actor.lease
	if not message.token then
		assert(message.index == nil or message.index == 1, "Begin a snapshot at page one")
		local bucket = self.requests[player] or { at = time, count = 0 }
		self.requests[player] = bucket
		if time - bucket.at >= 1 then
			bucket.at = time
			bucket.count = 0
		end
		bucket.count += 1
		assert(bucket.count <= 4, "Snapshot restart rate exceeded")
		local editor = message.editor == true
		if editor then
			assert(self.dress and self.dress.owner == player.UserId, "Editor snapshot requires the dress owner")
		end
		local pages, manifest = self:pages(actor.mapId, editor)
		local context = self:context(actor.mapId)
		-- Same-map snapshots also establish a new baseline for in-flight movement.
		actor.generation += 1
		actor.correction = nil
		lease = {
			token = HttpService:GenerateGUID(false),
			mapId = actor.mapId,
			epoch = actor.epoch,
			editor = editor,
			pages = pages,
			manifest = manifest,
			clocks = Network.clockPages(context.activations, context.playbacks),
			clockSequence = context.clockSequence,
			at = time,
			requests = 0,
			body = U.copy(actor.body),
			sequence = actor.lastSequence,
			generation = actor.generation,
		}
		actor.lease = lease
		actor.editor = editor
	end
	assert(
		lease
			and (not message.token or message.token == lease.token)
			and lease.mapId == actor.mapId
			and lease.epoch == actor.epoch
			and time - lease.at <= 30,
		"Snapshot lease expired; restart at page one"
	)
	lease.requests += 1
	assert(lease.requests <= (#lease.pages + #lease.clocks) * 3 + 4, "Snapshot request budget exceeded")
	local items = if message.kind == "clocks" then lease.clocks else lease.pages
	local index = message.index or 1
	assert(U.integer(index, 1, #items), "Invalid snapshot page")
	local summaries = {}
	if lease.editor and index == 1 and message.kind ~= "clocks" then
		for id, d in pairs(self.project.maps) do
			summaries[id] = { name = d.map.name, view = d.map.view }
		end
	end
	return {
		page = items[index],
		count = #items,
		token = lease.token,
		manifest = lease.manifest,
		mapId = lease.mapId,
		session = self.session,
		epoch = lease.epoch,
		body = if index == 1 and message.kind ~= "clocks" then lease.body else nil,
		clockCount = #lease.clocks,
		clockSequence = lease.clockSequence,
		maps = summaries,
		sequence = lease.sequence,
		generation = lease.generation,
		editor = lease.editor,
	}
end
function Server:dressRequest(player, message)
	assert(type(message) == "table" and RunService:IsStudio(), "Dress is Studio-only")
	local action = message.action
	if action == "begin" then
		assert(type(message.pluginSession) == "string" and #message.pluginSession <= 128, "Missing plugin handshake")
		if not self.dress then
			self.dress = Dress.new(self.baseline, self.session, player.UserId, {
				validate = function(candidate, previous)
					if previous == self.project then
						self.dressPrepared = self:prepareLive(candidate, U.diff(previous, candidate))
					end
				end,
			})
			self.pluginSession = message.pluginSession
		end
		assert(
			self.dress.owner == player.UserId and self.pluginSession == message.pluginSession,
			"Another client owns Set Dress"
		)
		return {
			session = self.session,
			owner = player.UserId,
			sequence = self.dress.sequence,
			baseline = self.dress.manifest,
			libraryRevision = self.baseline.libraryRevision,
		}
	end
	assert(
		self.dress and self.dress.owner == player.UserId and message.session == self.session,
		"Set Dress owner/session mismatch"
	)
	if action == "catalog" then
		self.catalog = self.catalog or Catalog.build(self.project.library)
		return Catalog.page(self.project, assert(message.mapId, "message.mapId"), message.request, self.catalog)
	end
	if action == "pickPage" then
		self.catalog = self.catalog or Catalog.build(self.project.library)
		return Catalog.pickPage(self.project.library, message.request, self.catalog)
	end
	if action == "library" then
		local lease = self.libraryLease
		if not message.token then
			assert(message.index == nil or message.index == 1, "Begin a Library lease at page one")
			local store = assert(Facts.stores[message.kind], "Unknown Library kind")
			assert(U.id(message.id), "Invalid Library ID")
			local projection = M.project()
			projection.libraryRevision = self.project.libraryRevision
			projection.library = Library.definitions(self.project.library, { { store = store, id = message.id } }, true)
			local entries = Codec.pack(projection)
			local pages, manifest = Codec.wire(entries, self.session, 0, projection.libraryRevision)
			lease = {
				pages = pages,
				manifest = manifest,
				at = now(),
				token = HttpService:GenerateGUID(false),
				requests = 0,
			}
			self.libraryLease = lease
		end
		assert(
			lease and (not message.token or message.token == lease.token) and now() - lease.at <= 30,
			"Library lease expired; select the item again"
		)
		local index = message.index or 1
		assert(U.integer(index, 1, #lease.pages), "Invalid Library page")
		lease.requests += 1
		assert(lease.requests <= #lease.pages * 3 + 4, "Library request budget exceeded")
		return {
			page = lease.pages[index],
			count = #lease.pages,
			token = lease.token,
			manifest = lease.manifest,
			session = self.session,
			libraryRevision = self.project.libraryRevision,
		}
	end
	if action == "spawns" then
		local doc = assert(self.project.maps[message.mapId], "Destination map is missing")
		local result = { spawns = U.copy(doc.map.spawns), revision = doc.revision }
		assert(#U.encode(result) <= 28000, "Spawn catalog exceeds its response bound")
		return result
	end
	if action == "switch" then
		local actor = self:travel(player, message.mapId)
		return { ok = true, mapId = actor.mapId, epoch = actor.epoch }
	end
	if action == "save" then
		local payload = self.dress:save(player.UserId, self.session)
		local bytes = U.encode(payload)
		local index = message.index or 1
		local count = math.ceil(#bytes / 8000)
		assert(U.integer(index, 1, count), "Invalid draft page")
		return {
			session = self.session,
			index = index,
			count = count,
			bytes = #bytes,
			hash = payload.hash,
			chunk = bytes:sub((index - 1) * 8000 + 1, index * 8000),
		}
	end
	local before = self.project
	local nextLive, report
	self.dressPrepared = nil
	if action == "preview" then
		return {
			sequence = self.dress.sequence,
			report = self.dress:preview(before, message.operations, player.UserId, self.session, message.sequence),
		}
	end
	if action == "apply" then
		nextLive, report = self.dress:apply(
			before,
			message.operations,
			player.UserId,
			self.session,
			message.sequence,
			message.reviewDigest
		)
	elseif action == "undo" then
		nextLive = self.dress:undo(before, player.UserId, self.session, message.sequence)
	elseif action == "redo" then
		nextLive = self.dress:redo(before, player.UserId, self.session, message.sequence)
	else
		error("Unknown Set Dress action")
	end
	self:replaceLive(nextLive, U.diff(before, nextLive), self.dressPrepared)
	self.dressPrepared = nil
	local mapId = self.actors[player] and self.actors[player].mapId
	return {
		sequence = self.dress.sequence,
		report = report,
		undo = #self.dress.undoStack,
		redo = #self.dress.redoStack,
		mapId = mapId,
		revision = mapId and self.project.maps[mapId].revision,
	}
end
function Server:proximity(mapId, actors, time)
	local context = self:context(mapId)
	local seen, changed, removed = {}, {}, {}
	for id, track in pairs(context.tracks) do
		if track.shown and track.mode ~= "always" then
			seen[id] = true
			local near = false
			for _, actor in ipairs(actors) do
				if (actor.x - track.x) ^ 2 + (actor.y - track.y) ^ 2 <= 1 then
					near = true
					break
				end
			end
			local state, different = Playback.update(context.playbacks[id], track.mode, track.duration, near, time)
			context.playbacks[id] = state
			if different then
				changed[id] = state
			end
		end
	end
	for key in pairs(context.playbacks) do
		if not seen[key] then
			context.playbacks[key] = nil
			removed[key] = true
		end
	end
	if next(changed) or next(removed) then
		context.clockSequence = (context.clockSequence or 0) + 1
		local pages = Network.clockPages({}, changed, removed)
		for player, actor in pairs(self.actors) do
			if actor.mapId == mapId then
				for index, page in ipairs(pages) do
					self:publish(self.remotes.World, player, {
						kind = "clocks",
						mapId = mapId,
						session = self.session,
						epoch = actor.epoch,
						revision = context.revision,
						index = index,
						count = #pages,
						sequence = context.clockSequence,
						page = page,
					})
				end
			end
		end
	end
end
function Server:tick(dt)
	self.elapsed += dt
	if self.elapsed < 0.05 then
		return
	end
	self.elapsed %= 0.05
	local maps = {}
	for player, actor in pairs(self.actors) do
		maps[actor.mapId] = maps[actor.mapId] or {}
		table.insert(maps[actor.mapId], {
			id = tostring(player.UserId),
			userId = player.UserId,
			x = actor.body.x,
			y = actor.body.y,
			facing = actor.body.facing,
			motion = actor.body.motion,
			activatedAt = actor.body.activatedAt,
			epoch = actor.epoch,
			samples = U.copy(actor.poseSamples),
		})
		actor.poseSamples = { actor.poseSamples[#actor.poseSamples] }
	end
	local time = now()
	for mapId in pairs(self.contexts) do
		self:proximity(mapId, maps[mapId] or {}, time)
	end
	for player, actor in pairs(self.actors) do
		local context = self:context(actor.mapId)
		if actor.correction then
			self:publish(self.remotes.World, player, actor.correction)
		end
		self:publish(self.remotes.World, player, {
			kind = "actors",
			session = self.session,
			mapId = actor.mapId,
			epoch = actor.epoch,
			generation = actor.generation,
			sequence = actor.acceptedSequence,
			revision = context.revision,
			clockSequence = context.clockSequence,
			actors = maps[actor.mapId],
			time = time,
		})
	end
end
function World.start()
	if active then
		return active
	end
	assert(RunService:IsServer(), "World.start is server-only")
	local project = Codec.unpack(
		assert(NativeStore.entries(ServerStorage:FindFirstChild("Studio2DProject")), "Set up a Studio2D project first"),
		decode
	)
	assert(project.startMapId, "Choose a start map before Play")
	Requirements.check(Version, Requirements.from(project))
	-- Preflight every active map before exposing a transport endpoint.
	for id, d in pairs(project.maps) do
		Collision.build(project, d)
		Snapshots.pages(project, id, "preflight", false)
		local clocks = {}
		for key in pairs(tracks(project, d, Tree.index(d))) do
			clocks[key] = 0
		end
		Network.clockPages(clocks, {})
	end
	local root = script.Parent.Parent
	local self = setmetatable({
		project = U.freeze(project),
		baseline = U.freeze(U.copy(project)),
		contexts = {},
		actors = {},
		requests = {},
		connections = {},
		elapsed = 0,
		playerEntered = Signal.new(),
		session = HttpService:GenerateGUID(false),
		transport = root.Transport,
	}, Server)
	self.characterAutoLoads = Players.CharacterAutoLoads
	local initialized, problem = xpcall(function()
		self.remotes = transportRemotes(self.transport)
		Players.CharacterAutoLoads = false
		self.remotes.Request.OnServerInvoke = function(player, message)
			local ok, value = pcall(self.request, self, player, message)
			return if ok then { ok = true, value = value } else { ok = false, error = tostring(value) }
		end
		self.requestOwned = true
		connect(self.connections, self.remotes.World.OnServerEvent, function(player, message)
			if type(message) ~= "table" then
				return
			end
			if message.kind == "move" then
				local ok, err = pcall(self.report, self, player, message)
				if not ok then
					warn("Studio2D movement: " .. tostring(err))
				end
			elseif message.kind == "interact" and message.session == self.session then
				local actor = self.actors[player]
				if
					actor
					and message.epoch == actor.epoch
					and message.mapId == actor.mapId
					and (not actor.lastInteract or now() - actor.lastInteract >= 0.15)
				then
					actor.lastInteract = now()
					local ok, err = pcall(self.interact, self, player, message.objectId)
					if not ok then
						warn("Studio2D interaction: " .. tostring(err))
					end
				end
			end
		end)
		connect(self.connections, Players.PlayerRemoving, function(player)
			self.actors[player] = nil
			self.requests[player] = nil
		end)
		connect(self.connections, RunService.Heartbeat, function(dt)
			local ok, err = pcall(self.tick, self, dt)
			if not ok and not self.tickError then
				self.tickError = tostring(err)
				warn("Studio2D world: " .. self.tickError)
			end
		end)
		if RunService:IsStudio() then
			assert(not self.transport:FindFirstChild("SetDress"), "Set Dress transport name is occupied")
			local remote = Instance.new("RemoteFunction")
			self.dressRemote = remote
			remote.Name = "SetDress"
			remote.Parent = self.transport
			remote.OnServerInvoke = function(player, message)
				local ok, value = pcall(self.dressRequest, self, player, message)
				return if ok then { ok = true, value = value } else { ok = false, error = tostring(value) }
			end
		end
		root:SetAttribute("Studio2DStartupError", nil)
		root:SetAttribute("Studio2DReady", true)
	end, debug.traceback)
	if not initialized then
		self:destroy()
		error(problem, 0)
	end
	active = self
	return self
end
function World.get()
	return active
end
function World.getClient()
	return clientActive
end
function Server:destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true
	for _, connection in ipairs(self.connections) do
		connection:Disconnect()
	end
	self.connections = {}
	if self.requestOwned then
		self.remotes.Request.OnServerInvoke = nil
		self.requestOwned = false
	end
	if self.dressRemote then
		self.dressRemote:Destroy()
	end
	self.transport.Parent:SetAttribute("Studio2DReady", false)
	Players.CharacterAutoLoads = self.characterAutoLoads
	self.playerEntered:destroy()
	for _, context in pairs(self.contexts) do
		context.changed:destroy()
		for _, event in pairs(context.stateEvents) do
			event:destroy()
		end
	end
	self.contexts = {}
	self.actors = {}
	self.requests = {}
	self.dress = nil
	if active == self then
		active = nil
	end
end

-- Client runtime. The plugin supplies authoring UI; this module draws and plays only.
local Client = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Client.__index = Client
local pendingLimit = 8 * 1024 * 1024
function Client:matches(message)
	return (not self.session or message.session == self.session)
		and (not self.expectedEpoch or message.epoch == self.expectedEpoch)
		and (not self.expectedMap or message.mapId == self.expectedMap)
end
function Client:scheduleLoad(reason)
	if self.destroyed then
		return
	end
	if reason then
		self.gui:SetAttribute("SyncStatus", reason)
	end
	if self.loading then
		self.reload = true
		return
	end
	if self.loadScheduled then
		return
	end
	self.loadScheduled = true
	task.delay(0.3, function()
		self.loadScheduled = false
		if not self.destroyed then
			self:load(self.wantEditor)
		end
	end)
end
function Client:clearPending()
	self.pending = {}
	self.frames = {}
	self.pendingBytes = 0
	self.frameBytes = 0
end
function Client:enqueue(event)
	assert(self.pendingBytes + self.frameBytes + event.bytes <= pendingLimit, "Pending map changes exceed 8 MiB")
	assert(#self.pending < 256, "Too many pending map changes")
	self.pendingBytes += event.bytes
	table.insert(self.pending, event)
	if not self.loading then
		self:drain()
	end
end
function Client:drain()
	if not self.doc or self.loading or self.destroyed then
		return
	end
	local events = self.pending
	self.pending = {}
	self.pendingBytes = 0
	table.sort(events, function(a, b)
		if a.kind ~= b.kind then
			return a.kind == "patch"
		end
		return (if a.kind == "patch" then a.payload.revision else a.sequence)
			< (if b.kind == "patch" then b.payload.revision else b.sequence)
	end)
	for _, event in ipairs(events) do
		if self:matches(event) then
			if event.kind == "patch" and event.editor == self.editor then
				local payload = event.payload
				if payload.revision > self.doc.revision then
					local entries = Network.apply(self.entries, payload, self.session, self.doc.id)
					local project = Codec.readPatch(self.project, self.entries, entries, decode)
					local doc = assert(project.maps[self.doc.id], "Patched map is missing")
					assert(
						U.count(project.maps) == 1
							and doc.revision == payload.revision
							and project.libraryRevision == payload.libraryRevision,
						"Patch revision differs from its contents"
					)
					local clocks = Network.readClocks(payload.clocks, decode)
					assert(not next(clocks.removed), "Complete patch clocks contain removals")
					U.freeze(project)
					local field = if project.library == self.project.library
						then Collision.update(project, self.doc, doc, self.field)
						else Collision.build(project, doc)
					Draw.reuse(project.library, self.doc, doc)
					self.entries, self.project, self.doc, self.field, self.manifest =
						entries, U.freeze(project), doc, field, payload.after
					if payload.clockSequence >= self.clockSequence then
						self.activations, self.playbacks = clocks.activations, clocks.playbacks
						self.clockSequence = payload.clockSequence
					end
					self.gui:SetAttribute("MapRevision", doc.revision)
				elseif payload.revision == self.doc.revision then
					assert(payload.after == self.manifest, "Conflicting duplicate map revision")
				end
			elseif event.kind == "clocks" and event.sequence > self.clockSequence then
				if event.revision > self.doc.revision then
					self.pendingBytes += event.bytes
					table.insert(self.pending, event)
				elseif event.revision == self.doc.revision then
					assert(event.sequence == self.clockSequence + 1, "Animation clock gap; reload the snapshot")
					local clocks = Network.readClocks(event.pages, decode)
					for id, value in pairs(clocks.activations) do
						self.activations[id] = value
					end
					for id, value in pairs(clocks.playbacks) do
						self.playbacks[id] = value
					end
					for id in pairs(clocks.removed) do
						self.activations[id] = nil
						self.playbacks[id] = nil
					end
					self.clockSequence = event.sequence
				end
			end
		end
	end
end
function Client:receive(message)
	if self.destroyed or type(message) ~= "table" or not self:matches(message) then
		return
	end
	if message.kind == "reload" then
		if message.editor == self.wantEditor and (not self.doc or message.revision > self.doc.revision) then
			self:scheduleLoad("Loading changed map")
		end
		return
	end
	if message.kind == "patch" and message.editor ~= self.wantEditor then
		return
	end
	local key
	if message.kind == "patch" then
		assert(type(message.part) == "table" and type(message.part.id) == "string", "Invalid patch frame")
		key = "patch:" .. message.part.id
	elseif message.kind == "clocks" then
		assert(
			U.integer(message.sequence, 1, 2 ^ 53 - 1) and U.integer(message.revision, 0, 2 ^ 53 - 1),
			"Invalid clock revision"
		)
		if not self.loading and self.doc and message.sequence <= self.clockSequence then
			return
		end
		assert(
			U.integer(message.count, 1, 256)
				and U.integer(message.index, 1, message.count)
				and type(message.page) == "string"
				and #message.page <= 16000,
			"Invalid clock page"
		)
		key = "clocks:" .. message.sequence
	else
		return
	end
	local state = self.frames[key]
	if not state then
		assert(U.count(self.frames) < 4, "Too many incomplete runtime messages")
		state = {
			at = now(),
			size = 0,
			envelope = {
				session = message.session,
				mapId = message.mapId,
				epoch = message.epoch,
				editor = message.editor,
			},
		}
		self.frames[key] = state
	end
	assert(
		state.envelope.session == message.session
			and state.envelope.mapId == message.mapId
			and state.envelope.epoch == message.epoch
			and state.envelope.editor == message.editor,
		"Mixed runtime message context"
	)
	local complete, event
	if message.kind == "patch" then
		state.parts = state.parts or {}
		local previous = state.parts.chunks and state.parts.chunks[message.part.index]
		if not previous then
			state.size += #message.part.chunk
			self.frameBytes += #message.part.chunk
		end
		assert(self.pendingBytes + self.frameBytes <= pendingLimit, "Runtime receive budget exceeded")
		complete = Framing.accept(state.parts, message.part)
		if complete then
			local payload = decode(complete)
			assert(type(payload) == "table" and U.integer(payload.revision, 0, 2 ^ 53 - 1), "Invalid patch revision")
			event = { kind = "patch", payload = payload, editor = message.editor }
		end
	else
		if not state.pages then
			state.pages = {}
			state.count = message.count
			state.revision = message.revision
			state.received = 0
		end
		assert(state.count == message.count and state.revision == message.revision, "Mixed animation clock pages")
		if state.pages[message.index] then
			assert(state.pages[message.index] == message.page, "Conflicting clock page")
		else
			state.pages[message.index] = message.page
			state.received += 1
			state.size += #message.page
			self.frameBytes += #message.page
		end
		assert(self.pendingBytes + self.frameBytes <= pendingLimit, "Runtime receive budget exceeded")
		if state.received == state.count then
			event = { kind = "clocks", pages = state.pages, sequence = message.sequence, revision = message.revision }
		end
	end
	if event then
		self.frames[key] = nil
		self.frameBytes -= state.size
		event.session = message.session
		event.mapId = message.mapId
		event.epoch = message.epoch
		event.bytes = state.size
		event.at = state.at
		self:enqueue(event)
	end
end
function Client:load(editor)
	if self.destroyed then
		return
	end
	if editor == nil then
		editor = self.gui:GetAttribute("DressActive") == true
	end
	self.wantEditor = editor == true
	if self.loading then
		self.reload = true
		return
	end
	self.loading = true
	self.gui:SetAttribute("SyncStatus", "Loading map")
	local ok, problem = xpcall(function()
		local lastProblem
		for _attempt = 1, 4 do
			local attemptOk, result = pcall(function()
				local first = self.remotes.Request:InvokeServer({ index = 1, editor = self.wantEditor })
				assert(first.ok, first.error)
				local header = first.value
				assert(
					U.integer(header.count, 1, 512) and U.integer(header.clockCount, 0, 256),
					"Invalid snapshot page count"
				)
				assert(
					U.integer(header.generation, 1, 2 ^ 31 - 1) and U.integer(header.sequence, 0, 2 ^ 31 - 1),
					"Snapshot movement baseline missing"
				)
				assert(
					header.editor == self.wantEditor and self:matches(header),
					"Snapshot belongs to an obsolete visit"
				)
				local pages = { header.page }
				local clockPages = {}
				local function request(index, kind)
					local response =
						self.remotes.Request:InvokeServer({ index = index, token = header.token, kind = kind })
					assert(response.ok, response.error)
					local value = response.value
					assert(
						value.token == header.token
							and value.manifest == header.manifest
							and value.mapId == header.mapId
							and value.session == header.session
							and value.epoch == header.epoch
							and value.generation == header.generation,
						"Mixed snapshot lease"
					)
					assert(
						value.count == (if kind == "clocks" then header.clockCount else header.count),
						"Snapshot page count changed"
					)
					return value.page
				end
				for index = 2, header.count do
					pages[index] = request(index, "map")
				end
				for index = 1, header.clockCount do
					clockPages[index] = request(index, "clocks")
				end
				assert(
					not self.destroyed and self:matches(header) and header.editor == self.wantEditor,
					"Travel interrupted the snapshot"
				)
				local staged = Network.snapshot(pages, header, clockPages, decode)
				local field = Collision.build(staged.project, staged.doc)
				assert(
					type(header.body) == "table" and U.finite(header.body.x) and U.finite(header.body.y),
					"Snapshot body missing"
				)
				self.entries, self.project, self.doc, self.field =
					staged.entries, U.freeze(staged.project), staged.doc, field
				self.session, self.epoch, self.expectedEpoch, self.expectedMap =
					header.session, header.epoch, header.epoch, header.mapId
				self.body = U.copy(header.body)
				self.body.path = {}
				self.path = {}
				self.inputs = {}
				self.movementBlocked = false
				self.sequence = header.sequence
				self.generation = header.generation
				self.reportBase = self.sequence
				self.lastCorrection = self.sequence
				self.activations, self.playbacks, self.clockSequence =
					staged.clocks.activations, staged.clocks.playbacks, header.clockSequence
				self.editor, self.manifest, self.mapSummaries = header.editor, header.manifest, header.maps or {}
				self.actors = {}
				self.actorSamples = Actors.new()
				self.elapsed = 0
				self.gui:SetAttribute("MapId", self.doc.id)
				self.gui:SetAttribute("MapLoaded", true)
				self.gui:SetAttribute("MapRevision", self.doc.revision)
			end)
			if attemptOk then
				return
			end
			lastProblem = result
			if self.destroyed then
				return
			end
			task.wait(0.3)
		end
		error(tostring(lastProblem))
	end, debug.traceback)
	self.loading = false
	if self.destroyed then
		return
	end
	if ok then
		local applied, err = pcall(self.drain, self)
		if not applied then
			self:clearPending()
			self.reload = true
			self.gui:SetAttribute("SyncStatus", tostring(err))
		end
		self.gui:SetAttribute("Studio2DError", nil)
		if applied then
			self.gui:SetAttribute("SyncStatus", "Ready")
		end
	else
		self.gui:SetAttribute("Studio2DError", tostring(problem))
		self.gui:SetAttribute("SyncStatus", "Map could not load")
		warn(problem)
		self:diagnostic(
			"The map could not load. " .. (tostring(problem):match("^[^\n]+") or tostring(problem)):sub(1, 300)
		)
	end
	if ok then
		self:diagnostic(nil)
	end
	if self.reload then
		self.reload = false
		self:scheduleLoad()
	end
end
function Client:diagnostic(message)
	if not message then
		if self.errorLabel then
			self.errorLabel:Destroy()
			self.errorLabel = nil
		end
		return
	end
	if not self.errorLabel then
		local label = Instance.new("TextLabel")
		label.Name = "SyncProblem"
		label.AnchorPoint = Vector2.new(0.5, 0)
		label.Position = UDim2.new(0.5, 0, 0, 16)
		label.Size = UDim2.new(0.85, 0, 0, 100)
		label.BackgroundColor3 = Color3.fromRGB(42, 36, 43)
		label.TextColor3 = Color3.fromRGB(246, 220, 224)
		label.Font = Enum.Font.SourceSans
		label.TextSize = 18
		label.TextWrapped = true
		label.BorderSizePixel = 0
		label.ZIndex = 100000
		label.Parent = self.gui
		self.errorLabel = label
	end
	self.errorLabel.Text = message
end
function Client:sync(target)
	assert(type(target) == "table" and type(target.mapId) == "string", "Missing sync target")
	local deadline = now() + 3
	repeat
		if
			self.doc
			and self.doc.id == target.mapId
			and (not target.revision or self.doc.revision >= target.revision)
			and (not target.epoch or self.epoch == target.epoch)
			and not self.loading
		then
			return true
		end
		if self.destroyed then
			return false
		end
		task.wait()
	until now() >= deadline
	self:load(self.wantEditor)
	assert(
		self.doc
			and self.doc.id == target.mapId
			and (not target.revision or self.doc.revision >= target.revision)
			and (not target.epoch or self.epoch == target.epoch),
		"Live map did not reach the acknowledged revision"
	)
	return true
end
local function playCamera(map, settings, frame, body)
	if frame.X <= 0 or frame.Y <= 0 then
		return nil
	end
	local cell = map.cellSize
	local scale = math.max(1, math.floor(frame.Y / ((settings.cellsHigh or 19) * cell)))
	local function origin(at, view, extent)
		if extent > view then
			return math.clamp(Renderer.follow(at * cell, view, scale), 0, extent - view)
		end
		return -math.floor((view - extent) / 2)
	end
	return {
		x = origin(body.x, frame.X, map.width * cell * scale) / scale,
		y = origin(body.y, frame.Y, map.length * cell * scale) / scale,
		scale = scale,
	}
end
function Client:acknowledge(message)
	if message.generation ~= self.generation or not U.integer(message.sequence, 0, self.sequence) then
		return
	end
	local pending = {}
	for _, step in ipairs(self.inputs) do
		if step.sequence > message.sequence then
			table.insert(pending, step)
		end
	end
	self.inputs = pending
end
function Client:resyncMovement(reason)
	self.movementBlocked = true
	self.path = {}
	self.inputs = {}
	self:scheduleLoad(reason)
end
function Client:correct(message)
	if
		self.movementBlocked
		or not U.integer(message.generation, 1, 2 ^ 31 - 1)
		or message.generation <= self.generation
		or not U.integer(message.sequence, 1, self.sequence)
		or not U.integer(message.acceptedSequence, 0, message.sequence - 1)
	then
		return
	end
	self.generation = message.generation
	self.lastCorrection = message.sequence
	self.reportBase = message.sequence
	self.body = U.copy(message.body)
	self.body.path = {}
	self.path = {}
	local inputs = self.inputs
	self.inputs = {}
	local doc = self.doc
	local size = Movement.body(self.project.library, doc.map.view)
	local replayTime = 0
	for _, step in ipairs(inputs) do
		if step.sequence > message.sequence then
			replayTime += step.dt
			if replayTime > 0.5 + 1e-9 then
				self:resyncMovement("Movement replay exceeded catch-up budget")
				return
			end
			local nextBody = if doc.map.view == "top"
				then Movement.top(self.field, self.body, step.input, step.dt, doc.map.cellSize, size.radius)
				else Movement.side(self.field, self.body, step.input, step.dt, size, Movement.settings(doc.map))
			if #self.path + #nextBody.path > 128 then
				self:resyncMovement("Movement replay exceeded path budget")
				return
			end
			for _, point in ipairs(nextBody.path) do
				table.insert(self.path, point)
			end
			self.body = nextBody
			table.insert(self.inputs, { sequence = self.sequence + 1, input = step.input, dt = step.dt })
		end
	end
	self.gui:SetAttribute("LastCorrection", message.reason)
end
function Client:step(dt)
	local time = now()
	for _, state in pairs(self.frames) do
		if time - state.at > 5 then
			self:clearPending()
			self:scheduleLoad("Incomplete change timed out")
			break
		end
	end
	-- Complete events wait deliberately while the immutable snapshot loads.
	-- Their age is not a revision gap until that baseline can be installed and
	-- drained. Byte/count limits still apply while loading.
	if not self.loading then
		for _, event in ipairs(self.pending) do
			if time - event.at > 5 then
				self:clearPending()
				self:scheduleLoad("Waiting for a missing map revision")
				break
			end
		end
	end
	if not self.loading and self.announced and self.doc then
		if self.doc.revision >= self.announced.revision and self.clockSequence >= self.announced.clockSequence then
			self.announced = nil
		elseif time - self.announced.at > 0.75 then
			self.announced = nil
			self:scheduleLoad("Recovering a missing map update")
		end
	end
	if not self.doc or self.loading or self.destroyed or self.movementBlocked or self.epoch ~= self.expectedEpoch then
		return
	end
	local body = self.body
	local doc = self.doc
	local size = Movement.body(self.project.library, doc.map.view)
	local paused = self.gui:GetAttribute("DressActive") == true or UserInputService:GetFocusedTextBox() ~= nil
	if not paused and #self.path < 125 then
		if #self.inputs >= 256 then
			self:resyncMovement("Movement acknowledgment timed out")
			return
		end
		local input = PlayerInput.intent(self.keys)
		local nextBody = if doc.map.view == "top"
			then Movement.top(self.field, body, input, dt, doc.map.cellSize, size.radius)
			else Movement.side(self.field, body, input, dt, size, Movement.settings(doc.map))
		if #self.path + #nextBody.path <= 128 then
			table.insert(self.inputs, { sequence = self.sequence + 1, input = input, dt = math.clamp(dt, 0, 0.05) })
			nextBody.activatedAt = if nextBody.motion ~= body.motion then time else body.activatedAt
			for _, point in ipairs(nextBody.path) do
				table.insert(self.path, point)
			end
			body = nextBody
			self.body = body
		end
	end
	self.elapsed += dt
	if self.elapsed >= 0.05 then
		self.elapsed %= 0.05
		self.sequence += 1
		local path, baseSequence = self.path, self.reportBase
		self.path = {}
		self.reportBase = self.sequence
		self.remotes.World:FireServer({
			kind = "move",
			session = self.session,
			mapId = doc.id,
			epoch = self.epoch,
			sequence = self.sequence,
			baseSequence = baseSequence,
			generation = self.generation,
			sampleTime = time,
			x = body.x,
			y = body.y,
			path = path,
			facing = body.facing,
			motion = body.motion,
			drop = (body.drop or 0) > 0,
		})
	end
	local camera =
		playCamera(doc.map, doc.map.camera or self.project.camera or {}, self.renderer.root.AbsoluteSize, body)
	if not camera then
		return
	end
	if self.gui:GetAttribute("DressActive") and self.dressCamera then
		camera = { x = self.dressCamera.x, y = self.dressCamera.y, scale = self.dressCamera.scale }
	end
	local actors = self.actorSamples:sample(time)
	local id = tostring(Players.LocalPlayer.UserId)
	actors[id] = {
		id = id,
		x = body.x,
		y = body.y,
		facing = body.facing,
		motion = body.motion,
		activatedAt = body.activatedAt,
		localActor = true,
	}
	self.renderer:draw(
		self.project.library,
		doc,
		camera,
		time,
		{ actors = actors, activations = self.activations, playbacks = self.playbacks, editor = self.editor }
	)
	self.gui:SetAttribute("PlayerX", body.x)
	self.gui:SetAttribute("PlayerY", body.y)
	self.gui:SetAttribute("CameraX", camera.x)
	self.gui:SetAttribute("CameraY", camera.y)
	self.gui:SetAttribute("CameraScale", camera.scale)
end
function World.join()
	assert(RunService:IsClient(), "World.join is client-only")
	if clientActive and not clientActive.destroyed then
		return clientActive
	end
	local player = Players.LocalPlayer
	-- Roblox makes PlayerGui for each player at run time, so this wait is necessary.
	local playerGui = player:WaitForChild("PlayerGui")
	assert(not playerGui:FindFirstChild("Studio2DMap"), "A different Studio2D view already exists")
	local self = setmetatable({
		transport = script.Parent.Parent.Transport,
		keys = {},
		actors = {},
		actorSamples = Actors.new(),
		connections = {},
		elapsed = 0,
		path = {},
		sequence = 0,
		clockSequence = 0,
		wantEditor = false,
	}, Client)
	local initialized, problem = xpcall(function()
		self.remotes = transportRemotes(self.transport)
		local gui = Instance.new("ScreenGui")
		self.gui = gui
		gui.Name = "Studio2DMap"
		gui.IgnoreGuiInset = true
		gui.ResetOnSpawn = false
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
		gui.DisplayOrder = 0
		gui.Parent = playerGui
		local background = Instance.new("Frame")
		background.Name = "Canvas"
		background.Size = UDim2.fromScale(1, 1)
		background.BackgroundColor3 = Color3.fromRGB(22, 25, 30)
		background.BorderSizePixel = 0
		background.Parent = gui
		self.renderer = Renderer.new(background)
		clientActive = self
		self:clearPending()
		local function safely(callback, ...)
			local ok, problem = pcall(callback, ...)
			if not ok and not self.destroyed then
				self:clearPending()
				self:scheduleLoad(tostring(problem))
			end
		end
		connect(self.connections, UserInputService.InputBegan, function(key, processed)
			if processed or UserInputService:GetFocusedTextBox() then
				return
			end
			if
				PlayerInput.press(self.keys, key)
				and PlayerInput.bound("interact", key.KeyCode.Name)
				and gui:GetAttribute("DressActive") ~= true
				and self.doc
			then
				self.remotes.World:FireServer({
					kind = "interact",
					session = self.session,
					mapId = self.doc.id,
					epoch = self.epoch,
				})
			end
		end)
		connect(self.connections, UserInputService.InputEnded, function(key)
			PlayerInput.release(self.keys, key)
		end)
		connect(self.connections, UserInputService.WindowFocusReleased, function()
			self.keys = {}
		end)
		connect(self.connections, self.remotes.World.OnClientEvent, function(message)
			if type(message) ~= "table" then
				return
			end
			if
				message.kind == "travel"
				or message.kind == "actors"
					and (not self.expectedEpoch or U.integer(message.epoch, 1, 2 ^ 31 - 1) and message.epoch > self.expectedEpoch)
			then
				if
					self.session and message.session ~= self.session
					or not U.integer(message.epoch, 1, 2 ^ 31 - 1)
					or self.expectedEpoch and message.epoch <= self.expectedEpoch
				then
					return
				end
				self.expectedEpoch = message.epoch
				self.expectedMap = message.mapId
				self.path = {}
				self.inputs = {}
				self.keys = {}
				self.actorSamples = Actors.new()
				self.announced = nil
				self:clearPending()
				if not self.loading then
					self:scheduleLoad("Travelling")
				end
			elseif self:matches(message) then
				if message.kind == "correct" and self.doc and not self.loading and self.epoch == message.epoch then
					self:correct(message)
				elseif message.kind == "actors" and self.doc and message.mapId == self.doc.id then
					self:acknowledge(message)
					if
						U.integer(message.revision, 0, 2 ^ 53 - 1)
						and U.integer(message.clockSequence, 0, 2 ^ 53 - 1)
						and (message.revision > self.doc.revision or message.clockSequence > self.clockSequence)
					then
						local at = self.announced and self.announced.at or now()
						self.announced = { revision = message.revision, clockSequence = message.clockSequence, at = at }
					end
					local accepted = self.actorSamples:push(message.actors, message.time, now())
					if not accepted then
						return
					end
					self.actors = {}
					for _, actor in ipairs(message.actors) do
						self.actors[actor.id] = actor
						if actor.id == tostring(player.UserId) and self.body and actor.motion == self.body.motion then
							self.body.activatedAt = actor.activatedAt
						end
					end
				elseif message.kind == "clocks" then
					safely(self.receive, self, message)
				end
			end
		end)
		connect(self.connections, self.remotes.Changed.OnClientEvent, function(message)
			safely(self.receive, self, message)
		end)
		connect(self.connections, RunService.RenderStepped, function(dt)
			safely(self.step, self, dt)
		end)
		if RunService:IsStudio() then
			local control = Instance.new("BindableFunction")
			control.Name = "Studio2DControl"
			control.Parent = gui
			control.OnInvoke = function(action, value)
				if action == "snapshot" then
					return U.copy(self.project), self.doc and self.doc.id, U.copy(self.mapSummaries)
				end
				if action == "renderState" then
					local actors = U.copy(self.actors)
					if self.body then
						actors[tostring(player.UserId)] = {
							id = tostring(player.UserId),
							x = self.body.x,
							y = self.body.y,
							motion = self.body.motion,
							facing = self.body.facing,
							activatedAt = self.body.activatedAt,
							localActor = true,
						}
					end
					return {
						actors = actors,
						activations = U.copy(self.activations or {}),
						playbacks = U.copy(self.playbacks or {}),
					}
				end
				if action == "camera" then
					assert(
						gui:GetAttribute("DressActive")
							and type(value) == "table"
							and U.finite(value.x)
							and U.finite(value.y)
							and U.finite(value.scale)
							and value.scale >= 0.1
							and value.scale <= 32,
						"Invalid Set Dress camera"
					)
					self.dressCamera = U.copy(value)
					return true
				end
				if action == "dress" then
					gui:SetAttribute("DressActive", value == true)
					self.keys = {}
					if value ~= true then
						self.dressCamera = nil
					end
					if self.editor ~= (value == true) then
						self:clearPending()
						self:load(value == true)
					end
					return true
				end
				if action == "reload" then
					self:load(gui:GetAttribute("DressActive") == true)
					return true
				end
				if action == "sync" then
					return self:sync(value)
				end
				return nil
			end
		end
		self:load(false)
		if not self.doc then
			error(self.gui:GetAttribute("Studio2DError") or "Initial map snapshot was unavailable", 0)
		end
	end, debug.traceback)
	if not initialized then
		self:destroy()
		error(problem, 0)
	end
	return self
end
function Client:destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true
	for _, connection in ipairs(self.connections) do
		connection:Disconnect()
	end
	self.connections = {}
	self:clearPending()
	if self.renderer then
		self.renderer:destroy()
	end
	if self.gui then
		self.gui:Destroy()
	end
	if clientActive == self then
		clientActive = nil
	end
end
return World
