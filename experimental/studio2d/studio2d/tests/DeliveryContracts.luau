-- Makes the plugin's steps fail on purpose and checks what each failure leaves behind. Studio's
-- own Undo history, widgets and PluginConnectionService are stand-ins here; only a session in
-- Studio can prove them.
local Tests = {}
function Tests.run(package, helpers)
	local decode = helpers.decode
	local loadIsolated = helpers.loadIsolated
	local S = package.Shared
	local U = require(S.Util)
	local M = require(S.Model)
	local Codec = require(S.Codec)
	local Dress = require(S.Dress)
	local Transactions = require(S.Transactions)
	local Tools = require(package.Plugin.CanvasTools)
	local Collision = require(S.Collision)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(fn, message)
		local ok = pcall(fn)
		check(not ok, message)
	end
	local warnings = {}
	local controller = loadIsolated(package.Plugin.Controller, {
		game = helpers.game({ StudioTestService = { EditModeActive = true } }),
		task = { defer = function() end },
		warn = function(message)
			table.insert(warnings, message)
		end,
	})
	local c = setmetatable({ mode = "Edit", listeners = {}, selection = { nodes = {} }, saveReceipts = {} }, controller)
	local heard = 0
	c:onChange(function()
		error("Injected view failure")
	end)
	local disconnect = c:onChange(function()
		heard += 1
	end)
	c:changed()
	check(heard == 1 and #warnings == 1, "A failed view listener leaves other listeners active")
	disconnect()
	c:changed()
	check(heard == 1 and #warnings == 2, "Unsubscribed listeners stay disconnected")
	c:status("Repeated")
	local serial = c.messageSerial
	c:status("Repeated")
	check(c.messageSerial == serial + 1, "Repeated status messages receive a new presentation serial")

	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 8, 8, 16)
	p.startMapId = "room"
	-- A committed edit emits one document refresh with its final status already set.
	local refreshAdapter = Transactions.memory(Codec.pack(p))
	local refreshController = setmetatable({
		mode = "Edit",
		listeners = {},
		selection = { nodes = {} },
		project = p,
		mapId = "room",
		tx = Transactions.new(refreshAdapter, { decode = decode }),
	}, controller)
	local notifications = {}
	refreshController:onChange(function(sender, kind)
		table.insert(notifications, { kind = kind, message = sender.message })
	end)
	local refreshPlan = refreshController:prepare({
		{ kind = "setMap", mapId = "room", patch = { name = "Renamed" } },
	}, "Rename map")
	refreshController:commit(refreshPlan)
	check(#notifications == 1 and notifications[1].kind == "document", "One document notification per commit")
	check(notifications[1].message == "Rename map", "Refresh observers see the completed action's status")
	check(refreshController:doc().map.name == "Renamed", "The one refresh reads the committed document")
	check(#refreshAdapter.undoStack == 1, "Refresh consolidation keeps one native recording")
	refreshPlan = refreshController:prepare({
		{ kind = "setMap", mapId = "room", patch = { name = "Renamed" } },
	}, "Rename again")
	notifications = {}
	refreshController:commit(refreshPlan)
	check(
		#notifications == 1 and notifications[1].message == "No change",
		"No-op commit refreshes once with final status"
	)
	refreshAdapter:undo()
	refreshController.tx:invalidate()
	refreshController:refresh()
	check(refreshController:doc().map.name == "Room", "Undo still restores the exact preimage")
	local adapter = Transactions.memory(Codec.pack(p))
	local memoryCommit = adapter.commit
	function adapter:commit(plan)
		assert(not self.busy, "Native history is busy")
		return memoryCommit(self, plan)
	end
	c.tx = Transactions.new(adapter, { decode = decode })
	c.mapId = "room"
	c.project = p
	local prepared = 0
	local prepare = c.tx.prepare
	function c.tx:prepare(...)
		prepared += 1
		return prepare(self, ...)
	end
	local dress = Dress.new(p, "dress-one", 1)
	dress:apply(p, { { kind = "setMap", mapId = "room", patch = { name = "Dressed" } } }, 1, "dress-one", 1)
	local payload = dress:save(1, "dress-one")
	refuses(function()
		c:acceptSave(payload)
	end, "An unreceived Dress payload cannot be saved")
	check(prepared == 0, "Unreceived saves do not prepare writes")
	c.pendingDraft = payload
	adapter.busy = true
	refuses(function()
		c:acceptSave(payload)
	end, "Busy history retains the received Dress draft")
	local pending = c.pendingSavePlan.plan
	refuses(function()
		c:acceptSave(payload)
	end, "The same draft can retry history contention")
	check(c.pendingSavePlan.plan == pending and prepared == 1, "Save retry reuses its prepared IDs and preimage")
	check(
		Codec.manifest(adapter.entries) == Codec.manifest(Codec.pack(p)),
		"History contention writes no authored bytes"
	)
	adapter.busy = false
	local receipt = c:acceptSave(payload)
	check(
		c.pendingDraft == nil and c.pendingSavePlan == nil and c.project.maps.room.map.name == "Dressed",
		"Successful Save clears the pending draft only after commit"
	)
	check(prepared == 1 and #adapter.undoStack == 1, "Received Save commits once despite retries")
	adapter:undo()
	c.tx:invalidate()
	c:refresh()
	check(
		c:acceptSave(payload) == receipt and c.project.maps.room.map.name == "Room",
		"A delayed Save receipt cannot reapply a transaction after Undo"
	)
	for i = 1, 129 do
		local draft = Dress.new(c.tx:read(), "receipt-" .. i, 1):save(1, "receipt-" .. i)
		c.pendingDraft = draft
		c:acceptSave(draft)
	end
	check(U.count(c.saveReceipts) == 128 and #c.saveReceiptOrder == 128, "Retained Save receipts have a fixed bound")
	refuses(function()
		c:acceptSave(payload)
	end, "An expired Save receipt cannot be replayed without a received draft")

	-- Snap is a placement preference; raster gestures retain the actual pointer. Place and move snap later, by the placement rule.
	for _, kind in ipairs({ "fill", "select", "paint", "erase", "cells", "gizmo", "place", "move" }) do
		local x, y, dx, dy = Tools.dragCoordinates(kind, 1.25, 2.5, 21.75, 29.125, 16, true)
		check(
			x == 21.75 and y == 29.125 and dx == 20.5 and dy == 26.625,
			"Snap leaves " .. kind .. " pointer coordinates unchanged"
		)
	end
	local x, y, _, _, sx, sy = Tools.dragCoordinates("newCollider", 1.25, 18.5, 29.75, 45.125, 16, true)
	check(sx == 0 and sy == 16 and x == 32 and y == 48, "New collision snaps both endpoints to grid edges")
	x, y, _, _, sx, sy = Tools.dragCoordinates("newCollider", 1.25, 18.5, 29.75, 45.125, 16, false)
	check(
		sx == 1.25 and sy == 18.5 and x == 29.75 and y == 45.125,
		"Collision endpoints remain continuous when Snap is off"
	)
	x, y = Tools.placeAnchor("top", 16, { -8, -16, 8, 0 }, 29.75, 45.125, true)
	check(x == 24 and y == 48, "A one-cell prop centred on the pointer fills the cell under it")
	x, y = Tools.placeAnchor("top", 16, { -16, -32, 16, 0 }, 29.75, 45.125, true)
	check(x == 32 and y == 64, "A two-cell crate's drawn bounds land on grid lines, not half a cell off")
	x, y = Tools.placeAnchor("top", 16, { -16, -32, 16, 0 }, 29.75, 45.125, false)
	check(x == 29.75 and y == 61.125, "Without Snap the pointer marks the art's centre")
	x, y = Tools.placeAnchor("side", 16, { -16, -32, 16, 0 }, 29.75, 45.125, true)
	check(x == 24 and y == 64, "Side view keeps the pivot on a cell's bottom centre")
	local dx, dy = Tools.moveDelta("top", 16, { bounds = { 37, 41, 69, 73 } }, 20.5, 26.625)
	check(dx == 27 and dy == 23, "Move aligns an off-grid crate's drawn bounds with the grid")
	dx, dy = Tools.moveDelta("top", 16, {}, 20.5, 26.625)
	check(dx == 16 and dy == 32, "A selection with no art moves in whole cells")
	dx, dy = Tools.moveDelta("side", 16, { anchor = { x = 40, y = 48 } }, 20.5, 26.625)
	check(dx == 16 and dy == 32, "Side-view Move returns the pivot to a cell's bottom centre")
	local blank = M.project()
	blank.maps.side = M.newMap("side", "Side", "side", 8, 8, 16)
	blank.library.slices.empty = { name = "Timed empty", pixels = { kind = "empty", size = { w = 16, h = 16 } } }
	local object = {
		id = "one",
		key = "one",
		name = "Empty",
		u = 2,
		v = 2,
		state = "idle",
		states = { idle = { art = { kind = "slice", slice = "empty" } } },
	}
	check(
		next(Collision.object(blank.library, object, "side", 16, 8, 8).cells) == nil,
		"An empty frame contributes no implicit side-view occupancy"
	)

	-- Allocate actual Roblox Instances, with controlled allocation/publication faults.
	local allocated, attempts, failAt = {}, 0, nil
	local endpoint = loadIsolated(package.Plugin.Endpoint, {
		Instance = {
			new = function(class)
				attempts += 1
				assert(attempts ~= failAt, "Injected artifact allocation failure")
				local value = Instance.new(class)
				table.insert(allocated, value)
				return value
			end,
		},
	})
	local root = Instance.new("Folder")
	root.Name = "EndpointFixture"
	local response = Instance.new("StringValue")
	response.Parent = root
	local e = setmetatable(
		{ root = root, response = response, controller = { session = "editor" }, artifacts = {}, artifactSerial = 0 },
		endpoint
	)
	local large = { ok = true, nextSequence = 2, result = { text = string.rep("x", 40000) } }
	failAt = 4
	refuses(function()
		e:reply("allocation", large)
	end, "Partial artifact allocation fails delivery")
	check(
		root:FindFirstChild("Artifacts") == nil and #e.artifacts == 0 and response.Value == "",
		"Failed allocation exposes no partial artifact or receipt"
	)
	for _, value in ipairs(allocated) do
		refuses(function()
			value.Parent = root
		end, "Every partially allocated Instance is destroyed")
	end
	failAt = nil
	allocated = {}
	attempts = 0
	e.response = setmetatable({}, {
		__newindex = function()
			error("Injected response failure")
		end,
	})
	refuses(function()
		e:reply("publication", large)
	end, "A failed response publication fails delivery")
	check(
		root:FindFirstChild("Artifacts") == nil and #e.artifacts == 0,
		"Publication failure removes its staged artifact"
	)
	e.response = response
	for i = 1, 5 do
		e:reply("success-" .. i, large)
	end
	check(#e.artifacts == 4 and #root.Artifacts:GetChildren() == 4, "Successful artifacts evict to their fixed bound")
	e.destroyed = true
	refuses(function()
		e:reply("closed", { ok = true })
	end, "A closed endpoint cannot publish a receipt")
	root:Destroy()
	local play = setmetatable({ mode = "Play", session = "play-editor", dressSession = "dress" }, controller)
	local operations = { { kind = "setState", mapId = "room", id = "door", state = "open" } }
	local called
	function play:execute(ops, label, digest)
		called = { ops = ops, label = label, digest = digest }
		return { sequence = 1 }
	end
	local liveEndpoint = setmetatable({ controller = play, delivery = { sequence = 0 } }, endpoint)
	local advertised = liveEndpoint:perform({ command = "describe" }, {})
	check(
		table.find(advertised.endpointCommands, "apply") and not table.find(advertised.endpointCommands, "setup"),
		"Play advertises live actions and omits Edit-only endpoint commands"
	)
	check(
		table.find(advertised.commands, "setState") and not table.find(advertised.commands, "createMap"),
		"Play describes only the server journal operation allowlist"
	)
	liveEndpoint:perform(
		{ command = "apply", operations = operations, label = "Open door", reviewDigest = "reviewed" },
		{}
	)
	check(
		called.ops == operations and called.digest == "reviewed",
		"Play automation uses the same controller and reviewed digest as UI"
	)
	refuses(function()
		liveEndpoint:perform({ command = "prepare" }, {})
	end, "Play cannot prepare an Edit storage transaction")
	refuses(function()
		liveEndpoint:perform({ command = "import_prepare" }, {})
	end, "Play cannot prepare Library imports")
	local gameUI = require(package.Plugin.GameWorkflows)
	local selectedId
	local map = {
		GetObject = function(_, id)
			return { Id = id }
		end,
		OnInteract = function(_, id)
			selectedId = id
			return {}
		end,
	}
	loadIsolated({ Name = "GeneratedPublicScript", Source = gameUI.script("room", "door") }, {
		game = helpers.game({ ReplicatedStorage = { Studio2D = { TileMap = "public-api" } } }),
		require = function(value)
			assert(value == "public-api", 'value == "public-api"')
			return {
				Load = function(id)
					assert(id == "room", 'id == "room"')
					return map
				end,
			}
		end,
	})
	check(selectedId == "door", "The generated hookup script uses the public stable handle ID")
	p.library.slices.blank = { name = "Blank", pixels = { kind = "empty", size = { w = 16, h = 16 } } }
	p = require(S.Commands).apply(
		p,
		{ { kind = "createInstance", mapId = "room", id = "door", art = { kind = "slice", slice = "blank" } } }
	)
	local beforeBrief = U.encode(p)
	local brief = gameUI.brief(p, "room", { nodes = { "object/door" } }, advertised, "Open on E", 123)
	check(
		brief:find("door", 1, true) and brief:find("Open on E", 1, true) and brief:find("mapRevision", 1, true),
		"The behavior brief includes selected IDs, request and current revisions"
	)
	check(U.encode(p) == beforeBrief, "Preparing a behavior brief writes no authored values")
	refuses(function()
		gameUI.brief(p, "room", { nodes = {} }, advertised, "", 123)
	end, "A behavior brief requires selected instances")

	local Library = require(S.Library)
	local art = M.project().library
	art.pages.page = { name = "Page", width = 32, height = 16, grid = { w = 16, h = 16 } }
	art.tiles["page.0.0"] = { page = "page", col = 0, row = 0 }
	local origin = Library.tileSortOrigin(art, art.tiles["page.0.0"])
	check(
		origin.x == 8 and origin.y == 16 and art.tiles["page.0.0"].sortOrigin == nil,
		"The displayed default sort origin is bottom centre without saving a value"
	)
	check(
		Library.tileSortY(art, { definitionId = "page.0.0" }, 2, 2, 16) == 48,
		"The displayed default matches the renderer sort point"
	)
	art.tiles["page.0.0"].sortOrigin = { x = 3, y = 7 }
	check(Library.tileSortOrigin(art, art.tiles["page.0.0"]).y == 7, "An explicit sort origin remains authoritative")

	local Browser = require(package.Plugin.LibraryView)
	local browserController = setmetatable(
		{ mode = "Play", project = p, mapId = "room", tab = "Objects", listeners = {}, selection = { nodes = {} } },
		controller
	)
	local browserEditor = { c = browserController, options = function() end }
	function browserController:loadLibraryItem(_, _, current)
		self:select({ nodes = { "object/door" } })
		check(not current(), "A newer canvas/tree selection supersedes a yielding Library read")
	end
	check(
		Browser.select(browserEditor, { kind = "slice", id = "blank" }) == false
			and browserController.selection.nodes[1] == "object/door",
		"A stale Library response cannot overwrite current selection"
	)
	function browserController:loadLibraryItem(_, _, current)
		self.tab = "Terrain"
		check(not current(), "Changing tabs invalidates a pending Library selection")
	end
	check(not Browser.select(browserEditor, { kind = "slice", id = "blank" }), "A stale tab response places no brush")
	local released = 0
	browserEditor.libraryDrag = {
		Disconnect = function()
			released += 1
		end,
	}
	Browser.cancel(browserEditor)
	Browser.cancel(browserEditor)
	check(
		released == 1 and browserEditor.libraryDrag == nil,
		"Library drag listeners release once on panel/unload cancellation"
	)
	function browserController:loadLibraryItem() end
	check(
		Browser.select(browserEditor, { kind = "slice", id = "blank" })
			and browserController.selection.library.id == "blank",
		"A current Library response selects its definition normally"
	)

	local lateAdapter = Transactions.memory(Codec.pack(p))
	local late = setmetatable(
		{ mode = "Edit", project = p, mapId = "room", listeners = {}, selection = { nodes = {} } },
		controller
	)
	late.tx = Transactions.new(lateAdapter, {
		decode = decode,
		preflight = function()
			late.destroyed = true
		end,
	})
	refuses(function()
		late:prepare({ { kind = "setMap", mapId = "room", patch = { name = "Too late" } } }, "Late edit")
	end, "A prepare resumed after unload cannot commit")
	check(
		next(late.tx.plans) == nil and #lateAdapter.undoStack == 0,
		"A late plan is released and makes no authored write"
	)
	refuses(function()
		late:commit({ id = "expired" })
	end, "An unloaded controller refuses commit before reading a plan")
	refuses(function()
		late:select({ nodes = {} })
	end, "An unloaded controller refuses selection updates")
	refuses(function()
		late:startImport({}, nil, {})
	end, "An unloaded controller cannot retain picked files as a new draft")
	local importView = require(package.Plugin.ImportView)
	local panel = {}
	local closes = { modal = panel }
	closes.c = {
		reviewImport = function()
			closes.modal = nil
		end,
	}
	importView.rebuild(closes, { id = "draft" })
	check(closes.modal == nil, "A yielding import review does not restore a closed dialog")
	local catalog = require(S.Catalog)
	local facts = require(S.Facts)
	local collections = M.project()
	collections.maps.room = M.newMap("room", "Room", "top", 8, 8, 16)
	for _, id in ipairs({ "one", "two" }) do
		collections.library.slices[id] = { name = "Tree", pixels = { kind = "empty", size = { w = 16, h = 16 } } }
		collections.library.imports[id] = {
			fileName = "pack.zip",
			names = { [U.encode({ id, "art.png", "slice", "Tree", "" })] = facts.key("slice", id) },
		}
	end
	local labels = catalog.collections(collections.library)
	check(
		labels.one ~= labels.two and labels.one:find("pack.zip", 1, true),
		"Equal import file names retain distinct collection labels"
	)
	local rows = catalog.page(collections, "room", { kind = "slice" })
	check(
		rows.items[1].collectionId ~= rows.items[2].collectionId,
		"Catalog rows retain their existing import identity"
	)
	check(
		rows.items[1].base == nil and rows.items[1].members == nil,
		"Collection browse metadata contains no source history"
	)
	-- Agents restore through the same controller command as Recovery.
	local restoreCalls = {}
	local recovering = setmetatable({
		mode = "Edit",
		problem = "Missing storage header: map Maps/room has 2 entries but no Maps/room/Metadata",
		listeners = {},
		selection = { nodes = {} },
		storage = {
			pending = function()
				return nil
			end,
		},
	}, controller)
	function recovering:refresh() end
	function recovering:recoveryReview()
		return { manifest = "current-manifest", backups = { { id = "tx-a", restorable = true } } }
	end
	function recovering:restoreBackup(backupId, expected)
		table.insert(restoreCalls, { backupId, expected })
	end
	local editEndpoint = setmetatable({ controller = recovering, delivery = { sequence = 0 }, inputs = {} }, endpoint)
	local diagnosis = editEndpoint:perform({ command = "diagnostics" }, {})
	check(
		diagnosis.recovery.manifest == "current-manifest" and diagnosis.recovery.backups[1].id == "tx-a",
		"Diagnostics returns the backup review when the project cannot be read"
	)
	editEndpoint:perform({ command = "restore", backupId = "tx-a", expected = "current-manifest" }, {})
	check(
		restoreCalls[1] and restoreCalls[1][1] == "tx-a" and restoreCalls[1][2] == "current-manifest",
		"Agent restore calls the same controller command as Recovery"
	)
	refuses(function()
		liveEndpoint:perform({ command = "restore", backupId = "tx-a", expected = "current-manifest" }, {})
	end, "Play cannot restore a backup")
	local readable = setmetatable({ mode = "Edit", listeners = {}, selection = { nodes = {} } }, controller)
	readable.tx = Transactions.new(Transactions.memory(Codec.pack(p)), { decode = decode })
	readable.storage = {
		restore = function()
			error("A readable project must not be replaced")
		end,
	}
	refuses(function()
		readable:restoreBackup("tx-a", "current-manifest")
	end, "Restore refuses a project that reads normally")
	return n
end
return Tests
