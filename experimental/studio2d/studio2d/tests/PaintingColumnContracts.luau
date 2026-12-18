--# selene: allow(shadowing)
-- The painting column: where each of its commands lives, and page cuts. The GUI is a stand-in,
-- so these checks do not prove drawing, hover or file picking in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local S = package.Shared
	local U = require(S.Util)
	local M = require(S.Model)
	local Facts = require(S.Facts)
	local Catalog = require(S.Catalog)
	local ImportView = require(package.Plugin.ImportView)
	local Browser = require(package.Plugin.LibraryView)
	local PageCuts = require(package.Plugin.PageCuts)
	local gui = { pointer = Vector2.zero, live = 0 }
	local events = U.set(
		"Activated MouseButton2Click MouseEnter MouseLeave MouseMoved AncestryChanged InputBegan InputChanged Focused FocusLost DescendantAdded WindowFocusReleased Changed"
	)
	function gui.signal()
		local listeners = {}
		local s = {}
		function s:Connect(callback)
			local connection = { Connected = true }
			gui.live += 1
			function connection:Disconnect()
				if self.Connected then
					self.Connected = false
					gui.live -= 1
					listeners[self] = nil
				end
			end
			listeners[connection] = callback
			return connection
		end
		function s:Fire(...)
			for connection, callback in pairs(table.clone(listeners)) do
				if connection.Connected then
					callback(...)
				end
			end
		end
		function s:Close()
			for connection in pairs(table.clone(listeners)) do
				connection:Disconnect()
			end
		end
		return s
	end
	function gui.make(class)
		local fields = {
			ClassName = class,
			Name = class,
			children = {},
			AbsoluteSize = Vector2.new(1240, 800),
			AbsolutePosition = Vector2.zero,
		}
		local signals, changes, methods = {}, {}, {}
		local value
		function methods:GetChildren()
			local result = {}
			for _, child in ipairs(fields.children) do
				if child.Parent == value and not child.destroyed then
					table.insert(result, child)
				end
			end
			return result
		end
		function methods:GetDescendants()
			local result = {}
			for _, child in ipairs(methods.GetChildren(value)) do
				table.insert(result, child)
				for _, item in ipairs(child:GetDescendants()) do
					table.insert(result, item)
				end
			end
			return result
		end
		function methods:Destroy()
			if fields.destroyed then
				return
			end
			for _, child in ipairs(methods.GetChildren(value)) do
				child:Destroy()
			end
			fields.destroyed = true
			for _, s in pairs(signals) do
				s:Close()
			end
			for _, s in pairs(changes) do
				s:Close()
			end
			fields.Parent = nil
		end
		function methods:IsA(kind)
			return kind == class or kind == "GuiObject"
		end
		function methods:GetPropertyChangedSignal(name)
			changes[name] = changes[name] or gui.signal()
			return changes[name]
		end
		local attributes = {}
		function methods:SetAttribute(key, item)
			attributes[key] = item
		end
		function methods:GetAttribute(key)
			return attributes[key]
		end
		function methods:GetRelativeMousePosition()
			return gui.pointer
		end
		function methods:ReleaseFocus() end
		value = setmetatable({}, {
			__index = function(_, key)
				if methods[key] then
					return methods[key]
				elseif fields[key] ~= nil then
					return fields[key]
				elseif events[key] then
					signals[key] = signals[key] or gui.signal()
					return signals[key]
				end
				return nil
			end,
			__newindex = function(_, key, item)
				local old = fields[key]
				fields[key] = item
				if key == "Parent" and item then
					table.insert(item.children, value)
				end
				if changes[key] and old ~= item then
					changes[key]:Fire()
				end
			end,
		})
		return value
	end
	local heartbeat = gui.signal()
	-- Drawn marks are parented to the GUI double, so Icons shares it.
	local icons = helpers.loadIsolated(package.Plugin.Icons, { Instance = { new = gui.make } })
	local editor = helpers.loadIsolated(package.Plugin.Editor, {
		Instance = { new = gui.make },
		game = helpers.game({ RunService = { Heartbeat = heartbeat } }),
		DockWidgetPluginGuiInfo = {
			new = function()
				return {}
			end,
		},
		require = function(module)
			if module == package.Runtime.Renderer then
				return {
					new = function()
						return { destroy = function() end }
					end,
				}
			elseif module == package.Plugin.Icons then
				return icons
			end
			return require(module)
		end,
	})

	local function project()
		local p = M.project()
		local library = p.library
		library.pages.atlas = {
			name = "Atlas",
			width = 64,
			height = 32,
			image = "rbxassetid://1",
			grid = { w = 16, h = 16 },
		}
		library.tiles["atlas.0.0"] = { page = "atlas", col = 0, row = 0, name = "Grass" }
		library.tiles["atlas.1.0"] = { page = "atlas", col = 1, row = 0 }
		local function crop(x, y, w, h)
			return {
				kind = "crop",
				page = "atlas",
				rect = { x = x, y = y, w = w, h = h },
				size = { w = w, h = h },
				trim = { x = 0, y = 0 },
			}
		end
		library.slices.crate = { name = "Crate", kind = "prop", pixels = crop(32, 0, 32, 32) }
		library.slices.walk1 = { name = "Walk 1", kind = "prop", pixels = crop(0, 16, 16, 16) }
		library.imports["import-1"] = {
			fileName = "atlas.png",
			pages = { [U.encode({ "import-1", "atlas.png", "page", "", "" })] = "atlas" },
			names = { [U.encode({ "import-1", "atlas.png", "frame", "Hero", "0" })] = Facts.key("slice", "walk1") },
		}
		return p
	end
	local function controller(mode, p)
		return {
			mode = mode,
			tab = "Terrain",
			project = p,
			selection = { nodes = {} },
			selectionGeneration = 0,
			importDrafts = {},
			cancelled = {},
			importJobFor = function()
				return nil
			end,
			returningImportJob = function() end,
			cancelImport = function(self, id)
				table.insert(self.cancelled, id)
				self.importDrafts[id] = nil
			end,
			reviewImport = function(self, id, patch)
				local draft = self.importDrafts[id]
				for key, value in pairs(patch or {}) do
					draft[key] = U.copy(value)
				end
				if self.reading then
					self.reading(draft)
				end
				return draft
			end,
			applyImport = function(self, id)
				self.importDrafts[id] = nil
				self.applied = id
			end,
			acknowledgeOutside = function() end,
			imageFailures = function()
				return {}
			end,
			doc = function() end,
			select = function(self, selection)
				self.selection = selection
			end,
			status = function(self, message)
				self.message = message
			end,
			loadLibraryItem = function() end,
		}
	end
	local function column(mode, p)
		local e = setmetatable({
			root = gui.make("Frame"),
			widget = gui.make("DockWidgetPluginGui"),
			library = gui.make("Frame"),
			c = controller(mode, p or project()),
			search = "",
			browserPage = 1,
			libraryWidth = 226,
			columnWidth = 226,
			connections = {},
			refreshes = 0,
		}, editor)
		e.library.Parent = e.root
		e.options = function() end
		e.refresh = function(self)
			self.refreshes += 1
			self:libraryPanel()
		end
		e:libraryPanel()
		return e
	end
	local function buttons(root, text)
		local found = {}
		for _, item in ipairs(if root then root:GetDescendants() else {}) do
			if item.ClassName == "TextButton" and item.Text == text then
				table.insert(found, item)
			end
		end
		return found
	end
	local function button(root, text)
		return buttons(root, text)[1]
	end
	local function shown(root, text)
		for _, item in ipairs(if root then root:GetDescendants() else {}) do
			if type(item.Text) == "string" and item.Text:find(text, 1, true) then
				return true
			end
		end
		return false
	end
	local function press(item)
		if item then
			item.Activated:Fire()
		end
	end
	-- The heading that collapses is separate from its visible action menu.
	local function heading(root, name)
		for _, item in ipairs(root:GetDescendants()) do
			if item.Name == "CollectionMenu:" .. name then
				return item
			end
		end
		return nil
	end
	local function named(root, name)
		local found
		for _, item in ipairs(root:GetDescendants()) do
			if item.Name == name then
				found = item
			end
		end
		return found
	end

	-- An opaque RGBA PNG, stored uncompressed.
	local function opaquePng(width, height)
		local PNG = require(package.Plugin.PixelPNG)
		local function be(value)
			return string.char(
				math.floor(value / 16777216) % 256,
				math.floor(value / 65536) % 256,
				math.floor(value / 256) % 256,
				value % 256
			)
		end
		local function chunk(kind, bytes)
			return be(#bytes) .. kind .. bytes .. be(PNG.crc32(kind .. bytes))
		end
		local rows = {}
		for _ = 1, height do
			table.insert(rows, string.char(0) .. string.rep(string.char(90, 160, 90, 255), width))
		end
		local raw = table.concat(rows)
		local length = #raw
		return string.char(137)
			.. "PNG\r\n"
			.. string.char(26)
			.. "\n"
			.. chunk("IHDR", be(width) .. be(height) .. string.char(8, 6, 0, 0, 0))
			.. chunk(
				"IDAT",
				string.char(
					120,
					1,
					1,
					length % 256,
					length // 256,
					bit32.bxor(length, 65535) % 256,
					bit32.bxor(length, 65535) // 256
				)
					.. raw
					.. be(PNG.adler32(raw))
			)
			.. chunk("IEND", "")
	end

	-- The column holds tabs, Search and the list; Import is the list's first row in Edit.
	local function homes()
		local gone = {
			"≡",
			"+ Import",
			"Items",
			"Pages",
			"Frames",
			"Groups",
			"+",
			"-",
			"Collapse all",
			"Expand all",
			"All collections",
			"New terrain set…",
			"New character…",
			"Player settings",
			"Import jobs / recovery",
			"Create compatible artwork…",
		}
		for _, mode in ipairs({ "Edit", "Play" }) do
			for _, tab in ipairs({ "Terrain", "Objects", "Characters" }) do
				local view = column(mode)
				if mode == "Play" then
					view.c.dressSession, view.c.mapId = "session", "room"
					view.c.browseLibrary = function()
						return { items = {}, page = 1, pages = 1, total = 0 }
					end
				end
				view.c.tab = tab
				view:refresh()
				local search, art = named(view.library, "LibrarySearch"), named(view.library, "Art")
				check(
					search and art and search.Position.Y.Offset + search.Size.Y.Offset < art.Position.Y.Offset,
					"Search sits immediately before results in every tab and context"
				)
				for _, text in ipairs(gone) do
					check(button(view.library, text) == nil, text .. " has left the column")
				end
				local first
				for _, child in ipairs(art:GetChildren()) do
					if
						child.ClassName == "TextButton"
						and (first == nil or child.Position.Y.Offset < first.Position.Y.Offset)
					then
						first = child
					end
				end
				if mode == "Edit" then
					check(first and first.Text == "Import", "Import is the first list row on " .. tab)
				else
					check(button(view.library, "Import") == nil, "Set Dress shows no import")
				end
				check(
					(named(view.library, "ArtItem:player") ~= nil) == (tab == "Characters"),
					"Characters, and only Characters, lists the Player"
				)
				check(not named(view.library, "LibraryPages").Visible, "One page of results shows no pager")
			end
		end
		check(Browser.menu == nil, "The painting column has no catch-all menu")
		local e = column("Edit")
		local pick = ImportView.pick
		local picked
		ImportView.pick = function(...)
			picked = table.pack(...)
		end
		press(button(e.library, "Import"))
		ImportView.pick = pick
		check(
			picked and picked[1] == e and picked[2] == nil and e.modal == nil,
			"Import opens the file picker for an ordinary new import, with no menu between"
		)
		e.c.tab = "Characters"
		e:refresh()
		press(named(e.library, "ArtItem:player"))
		check(
			e.c.selection.library.kind == "player" and e.brush == nil,
			"The Player row selects the player record for Properties and arms no brush"
		)
		e.c.tab = "Objects"
		e:refresh()
		check(shown(e.library, "Crate") and not shown(e.library, "Walk 1"), "Animation frames start hidden")
		e.search = "walk"
		e:refresh()
		check(shown(e.library, "Walk 1"), "A search lists the frames it matches")
		e.search = ""
		e:refresh()
		check(not shown(e.library, "Walk 1"), "Clearing the search hides frames again")
		local blank = column("Edit", M.project())
		blank.c.tab = "Objects"
		blank:refresh()
		check(shown(blank.library, "Import artwork to start."), "The empty column points to Import")
	end

	-- A collection's heading, the one home of Reimport…, comes from its import record.
	local function collections()
		local p = project()
		local names = p.library.imports["import-1"].names
		names[U.encode({ "import-1", "atlas.png", "slice", "Crate", "" })] = Facts.key("slice", "crate")
		names[U.encode({ "import-1", "atlas.png", "page", "", "" })] = Facts.key("page", "atlas")
		p.library.pages.loose = { name = "Loose", width = 16, height = 16, image = "rbxassetid://2" }
		p.library.imports["import-2"] = { fileName = "empty.zip", pages = {}, names = {} }
		local e = column("Edit", p)
		local placed = { tileObjects = {}, map = { layers = {} } }
		e.c.doc = function()
			return placed
		end
		local pick = ImportView.pick
		local reimported
		ImportView.pick = function(_, importId)
			reimported = importId
		end
		e.c.tab = "Objects"
		e:refresh()
		check(heading(e.library, "atlas.png"), "A collection with unused art shows its heading")
		placed.tileObjects.crate1 = { states = { idle = { art = { kind = "slice", slice = "crate" } } } }
		e:refresh()
		check(
			shown(e.library, "Used on this map") and heading(e.library, "atlas.png"),
			"A collection whose art is all used on the map keeps its heading"
		)
		check(shown(e.library, "All used on this map"), "The kept heading says why it lists no items")
		press(heading(e.library, "atlas.png"))
		press(button(e.modal, "Reimport…"))
		check(reimported == "import-1", "The kept heading's menu reimports its own import")
		reimported = nil
		local kept = heading(e.library, "atlas.png")
		if kept then
			kept.MouseButton2Click:Fire()
		end
		press(button(e.modal, "Reimport…"))
		check(reimported == "import-1", "A right-click on the kept heading offers the same Reimport…")
		e.search = "crate"
		e:refresh()
		check(heading(e.library, "atlas.png"), "A search that finds only used art keeps the heading")
		e.search = ""
		e:refresh()
		local order = {}
		for _, item in ipairs(named(e.library, "Art"):GetDescendants()) do
			if item.ClassName == "TextButton" and item.Text ~= "" or item.ClassName == "TextLabel" then
				for _, wanted in ipairs({ "Used on this map", "Not imported", "Loose", "atlas.png", "empty.zip" }) do
					if
						(item.Text == wanted or item.Text:find(wanted .. " · ", 1, true))
						and not table.find(order, wanted)
					then
						table.insert(order, wanted)
					end
				end
			end
		end
		check(
			U.equal(order, { "Used on this map", "Not imported", "Loose", "atlas.png", "empty.zip" }),
			"A page with nothing cut from it lists under its collection's heading, in the item list's group order"
		)
		check(
			shown(e.library, "page · 16 × 16") and not shown(e.library, "page · 64 × 32"),
			"Only a page with no tile or slice cut from it lists as a page"
		)
		check(shown(e.library, "No pages"), "An import that owns no page still shows its heading")
		for _, tab in ipairs({ "Terrain", "Characters" }) do
			e.c.tab = tab
			e:refresh()
			check(
				shown(e.library, "page · 16 × 16") and heading(e.library, "empty.zip"),
				tab .. " lists the same uncut page and page-less import"
			)
		end
		e.c.tab = "Objects"
		e:refresh()
		press(named(e.library, "ArtItem:page:loose"))
		check(
			e.c.selection.library.kind == "page" and e.c.selection.library.id == "loose" and e.brush == nil,
			"A page row selects its page for Properties and arms no brush"
		)
		e.search = "loose"
		e:refresh()
		check(shown(e.library, "page · 16 × 16"), "Search finds an uncut page by name")
		e.search = ""
		e:refresh()
		reimported = nil
		press(heading(e.library, "empty.zip"))
		press(button(e.modal, "Reimport…"))
		check(reimported == "import-2", "Even an import without pages can be reimported")
		ImportView.pick = pick
		local play = column("Play", p)
		play.c.dressSession, play.c.mapId = "session", "room"
		play.c.browseLibrary = function()
			return {
				items = {
					{ kind = "slice", id = "crate", name = "Crate", group = "atlas.png", collectionId = "import-1" },
					{ kind = "slice", id = "walk1", name = "Walk 1", group = Catalog.unowned },
				},
				page = 1,
				pages = 1,
				total = 2,
			}
		end
		play:refresh()
		check(
			shown(play.library, "atlas.png") and heading(play.library, "atlas.png") == nil,
			"Set Dress shows the same headings without the Reimport menu"
		)
	end

	-- "Library" names the tier and the column, so art that no import owns has its own heading.
	local function unowned()
		local p = project()
		local names = p.library.imports["import-1"].names
		names[U.encode({ "import-1", "atlas.png", "slice", "Crate", "" })] = Facts.key("slice", "crate")
		names[U.encode({ "import-1", "atlas.png", "page", "", "" })] = Facts.key("page", "atlas")
		p.library.pages.loose = { name = "Loose", width = 16, height = 16, image = "rbxassetid://2" }
		p.library.slices.barrel = {
			name = "Barrel",
			kind = "prop",
			pixels = {
				kind = "crop",
				page = "loose",
				rect = { x = 0, y = 0, w = 16, h = 16 },
				size = { w = 16, h = 16 },
				trim = { x = 0, y = 0 },
			},
		}
		p.maps.room = M.newMap("room", "Room")
		local function exactly(root, text)
			local found = 0
			for _, item in ipairs(if root then root:GetDescendants() else {}) do
				if item.Text == text or type(item.Text) == "string" and item.Text:find(text .. " · ", 1, true) then
					found += 1
				end
			end
			return found
		end
		for _, mode in ipairs({ "Edit", "Play" }) do
			local e = column(mode, p)
			if mode == "Play" then
				e.c.dressSession, e.c.mapId = "session", "room"
				e.c.browseLibrary = function(_, request)
					return Catalog.page(p, "room", request)
				end
			end
			e.c.tab = "Objects"
			e:refresh()
			local art = named(e.library, "Art")
			check(
				exactly(art, "Not imported") == 1
					and exactly(art, "Library") == 0
					and shown(art, "Barrel")
					and shown(art, "atlas.png"),
				mode .. " lists art that no import owns under Not imported"
			)
		end
	end

	-- Palette sizing is presentation only: readable crops, not smaller authored art.
	local function selectionArtwork()
		local p = project()
		local doc = {
			id = "room",
			map = { layers = {}, tree = { ["object/copy"] = { kind = "object", id = "copy" } } },
			tileObjects = {
				copy = { state = "idle", states = { idle = { art = { kind = "slice", slice = "crate" } } } },
			},
		}
		local e = column("Edit", p)
		e.c.doc = function()
			return doc
		end
		e.c.tool, e.c.tab, e.search = "move", "Objects", "not the selected art"
		e.collectionCollapsed["import-1"] = true
		e:refresh()
		local selection = { nodes = { "object/copy" } }
		e.c.selection = selection
		check(type(Browser.follow) == "function", "Canvas selection has a Library artwork follow path")
		Browser.follow(e)
		check(e.revealBrush and e.revealBrush.id == "crate", "Selecting a placed object targets its source art")
		e:refresh()
		check(e.c.selection == selection and e.c.tool == "move", "Reveal keeps the copy selected and V active")
		check(e.brush.kind == "slice" and e.brush.id == "crate", "The brush reuses the copy's canonical Library ID")
		check(
			named(e.library, "ArtItem:slice:crate") and e.search == "",
			"Selected artwork is revealed despite a previous search"
		)
		local panel = named(e.library, "Art")
		local generation = e.libraryGeneration
		Browser.follow(e)
		e.libraryReveal()
		check(
			named(e.library, "Art") == panel and e.libraryGeneration == generation,
			"Repeated selection does not rebuild the Library panel"
		)
		press(named(e.library, "ArtItem:slice:crate"))
		check(
			e.c.tool == "place" and e.c.selection.library.id == "crate",
			"Clicking the revealed item continues placing copies"
		)
		p.library.slices.crate.kind = "ground"
		e.c.selection = selection
		Browser.follow(e)
		e:refresh()
		check(
			named(e.library, "ArtItem:slice:crate"),
			"A placed ground slice can still reveal its definition on Objects"
		)
		for i = 1, 120 do
			local id = "early" .. i
			p.library.slices[id] = U.copy(p.library.slices.crate)
			p.library.slices[id].name, p.library.slices[id].kind = "A " .. i, "prop"
			doc.tileObjects[id] = { state = "idle", states = { idle = { art = { kind = "slice", slice = id } } } }
		end
		e.collectionCollapsed["@used"] = true
		Browser.follow(e)
		e:refresh()
		check(
			e.browserPage == 2 and named(e.library, "ArtItem:slice:crate"),
			"Reveal finds the source beyond the first hundred items"
		)
		check(named(e.library, "LibraryPages").Visible, "More than one page of results shows the pager")
		local sourceButton = named(e.library, "ArtItem:slice:crate")
		check(sourceButton.BackgroundColor3 == Color3.fromRGB(43, 84, 125), "The source is visibly highlighted")
		doc.tileObjects.copy.states.idle.art.slice = "walk1"
		Browser.follow(e, false)
		e:refresh()
		check(
			e.brush.id == "walk1" and named(e.library, "ArtItem:slice:walk1"),
			"State/Undo changes follow the current art, including directly used frames"
		)
		Browser.follow(e, false)
		check(not e.revealBrush, "An unchanged data refresh does not reveal the same art again")
		e.c.selection = { nodes = {} }
		Browser.follow(e)
		check(
			e.followedArt == nil and e.revealBrush == nil,
			"Clearing the copy selection clears its derived Library focus"
		)
	end

	local function selectionArtworkRefresh()
		local doc = {
			id = "room",
			map = {
				layers = {},
				tree = {
					["folder/world"] = { kind = "folder", id = "world", world = true, order = 1 },
					["object/copy"] = { kind = "object", id = "copy", parent = "folder/world", order = 1 },
				},
			},
			tileObjects = {
				copy = {
					state = "closed",
					states = {
						closed = { art = { kind = "slice", slice = "crate" } },
						open = { art = { kind = "slice", slice = "walk1" } },
					},
				},
			},
		}
		local e = column("Edit")
		e.c.doc = function()
			return doc
		end
		e.c.mapId, e.c.tab, e.c.tool = doc.id, "Objects", "move"
		e.revealed, e.placementFolders = {}, {}
		-- Keep production refresh and its dependency cache; only unrelated panels are doubles.
		for _, name in ipairs({
			"toolPanel",
			"options",
			"treePanel",
			"properties",
			"updateStatus",
			"contextBar",
			"draw",
		}) do
			e[name] = function() end
		end
		e.refresh = editor.refresh
		local Controller = require(package.Plugin.Controller)
		e.c.listeners = {}
		Controller.onChange(e.c, function(_, kind)
			e:controllerChanged(kind)
		end)
		local selection = { nodes = { "object/copy" } }
		e.c.selection = selection
		e:refresh()
		e:controllerChanged("selection")
		check(named(e.library, "ArtItem:slice:crate"), "Selection reveals the copy's source art")
		local used = Catalog.used(doc)
		for _, state in ipairs({ "open", "closed" }) do
			e.search = "no such art"
			e:libraryPanel()
			check(named(e.library, "ArtItem:slice:crate") == nil, "A search can hide the copy's art")
			-- Undo/Redo replaces the document, but both states already contribute to used art.
			doc = U.copy(doc)
			doc.tileObjects.copy.state = state
			check(U.equal(Catalog.used(doc), used), "Changing an active state does not change catalog usage")
			Controller.changed(e.c)
			check(e.search == "", "State/Undo source-follow clears a search that hides the active art")
			local id = doc.tileObjects.copy.states[state].art.slice
			local item = named(e.library, "ArtItem:slice:" .. id)
			check(
				e.brush.id == id and item and item.BackgroundColor3 == Color3.fromRGB(43, 84, 125),
				"State/Undo source-follow reveals and highlights the active artwork"
			)
		end
		check(e.c.selection == selection and e.c.tool == "move", "Production source-follow keeps copy selection and V")
		e.c.project.library.imports["import-1"].names[U.encode({ "import-1", "atlas.png", "slice", "Crate", "" })] =
			Facts.key("slice", "crate")
		local generation = e.libraryGeneration
		e.c.importCollection = "import-1"
		e.c.tab = "Characters"
		e.search = "no such art"
		e:controllerChanged("imports")
		check(
			e.c.tab == "Objects"
				and e.search == ""
				and e.libraryGeneration ~= generation
				and named(e.library, "CollectionMenu:atlas.png"),
			"After an import, the column shows the new collection on a tab that lists its art"
		)
	end

	local function searchableGroups()
		local p = project()
		p.library.slices.crate.tags = { "Furniture" }
		local e = column("Edit", p)
		e.c.tab, e.search = "Objects", "furniture"
		e:refresh()
		check(named(e.library, "ArtItem:slice:crate"), "Library search finds artwork by tags")
		check(
			named(e.library, "LibrarySearch") and named(e.library, "LibraryGroups") == nil,
			"Search is the column's one way to find a group"
		)
	end

	local function readableArt()
		local p = project()
		for i = 1, 5 do
			p.library.slices["prop" .. i] = U.copy(p.library.slices.crate)
			p.library.slices["prop" .. i].name = "Prop " .. i
		end
		local before = U.copy(p)
		local e = column("Edit", p)
		e.c.tab, e.columnWidth = "Objects", 380
		e:refresh()
		local card = named(e.library, "ArtItem:slice:crate")
		check(card ~= nil, "Objects uses individually selectable artwork cards")
		local function crop(parent)
			for _, child in ipairs(parent:GetDescendants()) do
				if child.ClassName == "ImageLabel" then
					return child
				end
			end
		end
		check(crop(card).Size == UDim2.fromOffset(80, 80), "Object crops keep a readable 80 pixels")
		check(crop(card).ImageRectSize == Vector2.new(32, 32), "Enlarging the preview keeps the original crop")
		local nextCard = named(e.library, "ArtItem:slice:prop1")
		local wrapped = named(e.library, "ArtItem:slice:prop3")
		check(
			nextCard.Position.Y == card.Position.Y and nextCard.Position.X.Offset > card.Position.X.Offset,
			"Cards share a row"
		)
		check(wrapped.Position.Y.Offset > card.Position.Y.Offset, "Cards wrap inside the column")
		press(card)
		check(e.brush.id == "crate" and e.c.tool == "place", "Clicking a card chooses the existing place brush")
		local wide = card.Size.X.Offset
		e.columnWidth = 226
		e:refresh()
		card = named(e.library, "ArtItem:slice:crate")
		check(
			card.Position.X.Offset + card.Size.X.Offset <= 218
				and card.Size.X.Offset ~= wide
				and crop(card).Size == UDim2.fromOffset(80, 80),
			"A card's width follows the column while its crop keeps its size"
		)
		check(
			named(e.library, "ItemSize") == nil and button(e.library, "+") == nil,
			"The column has no thumbnail size control"
		)
		check(U.equal(p, before), "Viewing and selecting never edit Library or map records")
	end

	-- Review focuses a page's own cut tools; Edit cuts… opens the shared workspace on Library data.
	local function adjusting()
		local review = helpers.loadIsolated(package.Plugin.ImportView, { Instance = { new = gui.make } })
		local Adapter = require(package.Plugin.IntakeAdapter)
		local opened, status = {}, nil
		review.grid = function(_, _, member)
			table.insert(opened, "grid:" .. member)
		end
		review.cuts = function(_, _, member)
			table.insert(opened, "cuts:" .. member)
		end
		local e = {
			c = {
				status = function(_, message)
					status = message
				end,
			},
		}
		review.focus(
			e,
			{ members = { ["a.png"] = {} }, settings = { pages = { ["a.png"] = { mode = "grid" } } } },
			"a.png"
		)
		review.focus(e, { members = { ["b.png"] = {} }, settings = {} }, "b.png")
		review.focus(e, {
			members = { ["k.png"] = {} },
			settings = {},
			plan = { report = { structuredPages = { ["k.png"] = "kit.json" } } },
		}, "k.png")
		review.focus(e, { members = {}, settings = {} }, "gone.png")
		check(
			U.equal(opened, { "grid:a.png", "cuts:b.png" }),
			"Review opens the grid tools for a grid page and the cut tools otherwise"
		)
		check(status and status:find("gone.png", 1, true), "A page missing from the picked files is named")
		local pick = Adapter.pick
		Adapter.pick = function()
			return { { name = "a.png", bytes = "" } }, {}
		end
		local started
		local draft = { id = "draft-1", members = { ["a.png"] = {} }, settings = {}, ui = {} }
		e.c = {
			mode = "Edit",
			importBaseline = require(package.Plugin.Controller).importBaseline,
			tx = {
				read = function()
					return { library = { imports = {} } }
				end,
			},
			project = {
				library = {
					imports = {
						["import-1"] = { pages = { [U.encode({ "import-1", "a.png", "page", "", "" })] = "atlas" } },
					},
				},
			},
			startCutReview = function(_, pageId, editor)
				started = { pageId, editor }
				return draft
			end,
			status = e.c.status,
		}
		local reviewed = 0
		review.show = function()
			reviewed += 1
		end
		opened = {}
		review.adjust(e, "import-1", "a.png")
		Adapter.pick = pick
		check(
			started and started[1] == "atlas" and started[2] == true and reviewed == 1 and #opened == 0,
			"Edit cuts opens the shared workspace on current Library data, not file cut tools"
		)
	end

	-- A new grid moves crops under the same tile IDs, so prepare refuses it where that shows other art.
	local function grids()
		local Commands = require(S.Commands)
		local Transactions = require(S.Transactions)
		local Codec = require(S.Codec)
		local Intake = require(package.Plugin.Intake)
		local Controller = helpers.loadIsolated(package.Plugin.Controller, {
			game = helpers.game({ StudioTestService = { EditModeActive = true } }),
		})
		local function refusal(callback)
			local ok, problem = pcall(callback)
			return not ok and tostring(problem) or nil
		end
		local function atlas()
			local p = M.project()
			p.library.pages.atlas = {
				name = "Atlas",
				width = 64,
				height = 32,
				image = "rbxassetid://1",
				grid = { w = 16, h = 16 },
			}
			for col = 0, 3 do
				p.library.tiles["atlas." .. col .. ".0"] = { page = "atlas", col = col, row = 0 }
			end
			p.maps.room = M.newMap("room", "Room", "top", 8, 8, 16)
			p.startMapId = "room"
			return p
		end
		local before = atlas()
		before.maps.room.map.layers.ground.tiles["0:0"] = { definitionId = "atlas.0.0" }
		local after = U.copy(before)
		after.library.pages.atlas.grid = { w = 16, h = 16, marginY = 4 }
		local problem = refusal(function()
			PageCuts.guard(after, before, false)
		end)
		check(
			problem and problem:find("moves 1 tile in use 1 time, such as Room · Ground 0:0", 1, true),
			"A grid that moves a painted tile is refused and names the first use"
		)
		check(
			refusal(function()
				PageCuts.guard(after, before, true)
			end),
			"Import activation cannot move a painted tile either"
		)
		after.library.sources.pattern =
			{ name = "Steps", width = 1, length = 1, cells = { ["0:0"] = { definitionId = "atlas.1.0" } } }
		after.library.terrainSets.path = { name = "Path", mode = "edge", variants = { ["0"] = "atlas.2.0" } }
		after.library.tiles["atlas.3.0"].clip = { frames = { { tile = "atlas.3.0", ms = 100 } }, loop = "loop" }
		problem = refusal(function()
			PageCuts.guard(after, before, false)
		end)
		check(
			problem and problem:find("moves 4 tiles in use 4 times", 1, true),
			"Patterns, terrain sets and clips count as uses"
		)
		local unused, moved = atlas(), atlas()
		moved.library.pages.atlas.grid = { w = 16, h = 16, marginY = 4 }
		check(not refusal(function()
			PageCuts.guard(moved, unused, false)
		end), "Unused tiles without pixel evidence may move")
		unused.library.tiles["atlas.3.0"].alpha = { fingerprint = "x", any = true, full = true }
		moved.library.tiles["atlas.3.0"].alpha = { fingerprint = "x", any = true, full = true }
		check(
			(refusal(function()
				PageCuts.guard(moved, unused, false)
			end) or ""):find("pixel evidence", 1, true),
			"A direct grid edit cannot move a tile whose evidence came from its file"
		)
		check(not refusal(function()
			PageCuts.guard(moved, unused, true)
		end), "Import activation measures the moved tiles again")
		check(not refusal(function()
			PageCuts.guard(U.copy(unused), unused, false)
		end), "An unchanged grid passes")
		local tx = Transactions.new(Transactions.memory(Codec.pack(before)), {
			decode = helpers.decode,
			preflight = Controller.preflight,
		})
		local move = {
			{
				kind = "setLibraryFacts",
				ownerKind = "page",
				id = "atlas",
				edits = {
					{ path = { "grid" }, ownership = "studio", value = U.presence({ w = 16, h = 16, marginY = 4 }) },
				},
			},
		}
		problem = refusal(function()
			tx:prepare(move, "Edit page")
		end)
		check(
			problem and problem:find("Room · Ground 0:0", 1, true),
			"The editor's and agents' prepare refuses the grid edit"
		)
		local quiet = atlas()
		local free = Transactions.new(Transactions.memory(Codec.pack(quiet)), {
			decode = helpers.decode,
			preflight = Controller.preflight,
		})
		check(free:prepare(move, "Edit page") ~= nil, "Prepare accepts a grid edit that moves no tile in use")

		local png = opaquePng(32, 16)
		local serial = 0
		local function options(grid, importId)
			return {
				importId = importId,
				allocate = function(prefix)
					serial += 1
					return prefix .. serial
				end,
				decode = helpers.decode,
				settings = { pages = { ["grass.png"] = { mode = "grid", grid = grid } } },
				bindings = { ["grass.png"] = { image = "rbxassetid://7", confirmed = true } },
				probe = function(_, _, r)
					return { loaded = true, width = r.w, height = r.h }
				end,
			}
		end
		local files = { { name = "grass.png", bytes = png } }
		local base = M.project()
		base.maps.room = M.newMap("room", "Room", "top", 8, 8, 16)
		base.startMapId = "room"
		local first = Intake.prepare(base, files, options({ w = 16, h = 16 }))
		check(first.ready, "A grid import is ready: " .. U.encode(first.report.issues))
		local imported = Commands.apply(
			base,
			{ { kind = "activateImport", planId = first.id, digest = first.digest } },
			{ importPlans = { [first.id] = first } }
		)
		local tileId = next(imported.library.tiles)
		check(imported.library.tiles[tileId].alpha, "Imported grid tiles carry alpha evidence")
		local painted = U.copy(imported)
		painted.maps.room.map.layers.ground.tiles["2:3"] = { definitionId = tileId }
		local regrid = Intake.prepare(painted, files, options({ w = 8, h = 16 }, first.report.importId))
		local blocked
		for _, issue in ipairs(regrid.report.issues) do
			if issue.code == "grid" and issue.blocking and issue.message:find("Room · Ground 2:3", 1, true) then
				blocked = issue
			end
		end
		check(
			not regrid.ready and blocked,
			"Import review blocks a reimport whose grid moves a painted tile, before Apply"
		)
		local clean = Intake.prepare(imported, files, options({ w = 8, h = 16 }, first.report.importId))
		check(clean.ready, "A reimport may move unpainted tiles, because it measures them again")
	end

	-- An imported page's binding changes only in Import review, and a reimport never adopts another one.
	local function bindings()
		local Commands = require(S.Commands)
		local Transactions = require(S.Transactions)
		local Codec = require(S.Codec)
		local Intake = require(package.Plugin.Intake)
		local adapter = helpers.loadIsolated(package.Plugin.IntakeAdapter, {
			game = helpers.game({
				ContentProvider = {
					PreloadAsync = function(_, ids, done)
						done(ids[1], { Name = "Success" })
					end,
				},
				AssetService = {
					CreateEditableImageAsync = function()
						return { Size = Vector2.new(32, 16), Destroy = function() end }
					end,
				},
			}),
			Content = {
				fromUri = function(uri)
					return uri
				end,
			},
		})
		local Controller = helpers.loadIsolated(package.Plugin.Controller, {
			game = {
				GetService = function()
					return { EditModeActive = true }
				end,
			},
			require = function(module)
				if module == package.Plugin.IntakeAdapter then
					return adapter
				end
				return require(module)
			end,
		})
		local png = opaquePng(32, 16)
		local files = { { name = "grass.png", bytes = png } }
		local serial = 0
		local function options(importId, binding)
			return {
				importId = importId,
				allocate = function(prefix)
					serial += 1
					return prefix .. serial
				end,
				decode = helpers.decode,
				settings = { pages = { ["grass.png"] = { mode = "grid", grid = { w = 16, h = 16 } } } },
				bindings = { ["grass.png"] = binding },
				probe = function(_, _, r)
					return { loaded = true, width = r.w, height = r.h }
				end,
			}
		end
		local base = M.project()
		base.maps.room = M.newMap("room", "Room", "top", 8, 8, 16)
		base.startMapId = "room"
		local first = Intake.prepare(base, files, options(nil, { image = "rbxassetid://7", confirmed = true }))
		local imported = Commands.apply(
			base,
			{ { kind = "activateImport", planId = first.id, digest = first.digest } },
			{ importPlans = { [first.id] = first } }
		)
		local importId = first.report.importId
		local pageId = next(imported.library.pages)
		local imageKey = Facts.key("page", pageId, { "image" })
		local function refusal(callback)
			local ok, problem = pcall(callback)
			return if ok then nil else tostring(problem)
		end
		local function rebind(project, image)
			local tx = Transactions.new(Transactions.memory(Codec.pack(project)), {
				decode = helpers.decode,
				preflight = Controller.preflight,
			})
			return refusal(function()
				tx:prepare({
					{
						kind = "setLibraryFacts",
						ownerKind = "page",
						id = pageId,
						edits = { { path = { "image" }, ownership = "studio", value = U.presence(image) } },
					},
				}, "Edit page")
			end)
		end
		local problem = rebind(imported, "rbxassetid://8")
		check(
			problem and problem:find("Adjust binding…", 1, true),
			"Prepare refuses a direct rebinding of an imported page and names Adjust binding…"
		)
		local drifted = U.copy(imported)
		drifted.library.pages[pageId].image = "rbxassetid://8"
		drifted.library.overrides[imageKey] = true
		check(rebind(drifted, "rbxassetid://7") == nil, "Restoring the reviewed image is allowed")
		local loose = U.copy(imported)
		loose.library.pages.loose = { name = "Loose", width = 32, height = 16, image = "rbxassetid://2" }
		local tx = Transactions.new(Transactions.memory(Codec.pack(loose)), {
			decode = helpers.decode,
			preflight = Controller.preflight,
		})
		check(refusal(function()
			tx:prepare({
				{
					kind = "setLibraryFacts",
					ownerKind = "page",
					id = "loose",
					edits = { { path = { "image" }, ownership = "studio", value = U.presence("rbxassetid://3") } },
				},
			}, "Edit page")
		end) == nil, "A page that no import owns keeps its direct rebinding")

		local again = Intake.prepare(imported, files, options(importId))
		check(
			again.ready and again.library.pages[pageId].image == "rbxassetid://7",
			"A reimport of the unchanged file keeps its reviewed binding"
		)
		local adopted = Intake.prepare(drifted, files, options(importId))
		local blocked
		for _, issue in ipairs(adopted.report.issues) do
			if issue.code == "binding" and issue.blocking and issue.message:find("rbxassetid://8", 1, true) then
				blocked = issue
			end
		end
		check(
			not adopted.ready and blocked and blocked.message:find("rbxassetid://7", 1, true),
			"A reimport blocks instead of adopting a binding that review never accepted"
		)
		local chosen = Intake.prepare(drifted, files, options(importId, { image = "rbxassetid://9", confirmed = true }))
		check(
			chosen.ready
				and chosen.library.pages[pageId].image == "rbxassetid://9"
				and chosen.library.overrides[imageKey] == nil,
			"Binding the page in review takes that image and clears the older Studio pin"
		)
		local kept = Intake.prepare(drifted, files, options(importId, { image = "rbxassetid://8", confirmed = true }))
		check(
			kept.ready and kept.library.pages[pageId].image == "rbxassetid://8",
			"Entering the current image in review keeps it as the reviewed binding"
		)

		local e = column("Edit", imported)
		local executed
		e.c.execute = function(_, operations)
			executed = operations
		end
		local adjust = ImportView.adjust
		local adjusted
		ImportView.adjust = function(_, target, member, screen)
			adjusted = { target, member, screen }
		end
		e:pageDialog(pageId)
		check(
			not shown(e.modal, "Image asset ID") and shown(e.modal, "rbxassetid://7"),
			"Binding and grid… shows an imported page's image read-only"
		)
		press(button(e.modal, "Adjust binding…"))
		check(
			adjusted and adjusted[1] == importId and adjusted[2] == "grass.png" and adjusted[3] == "binding",
			"Adjust binding… reimports the page's file into its image association"
		)
		ImportView.adjust = adjust
		e:pageDialog(pageId)
		press(button(e.modal, "Apply grid") or button(e.modal, "Apply binding and grid"))
		check(executed == nil, "Applying an unchanged grid writes and pins nothing")
		local plain = column("Edit", loose)
		plain.c.execute = function(_, operations)
			executed = operations
		end
		plain:pageDialog("loose")
		check(
			shown(plain.modal, "Image asset ID") and button(plain.modal, "Apply binding and grid"),
			"A page that no import owns keeps its image field"
		)
		local review = helpers.loadIsolated(package.Plugin.ImportView, { Instance = { new = gui.make } })
		local opened = {}
		review.binding = function(_, _, member)
			table.insert(opened, "binding:" .. member)
		end
		review.cuts = function(_, _, member)
			table.insert(opened, "cuts:" .. member)
		end
		review.focus(e, {
			members = { ["k.png"] = {} },
			settings = {},
			plan = { report = { structuredPages = { ["k.png"] = "kit.json" } } },
		}, "k.png", "binding")
		check(
			U.equal(opened, { "binding:k.png" }),
			"Adjust binding… opens the image association, even for a page from a kit"
		)
	end

	-- The column's edge drags its width, which is a plugin setting clamped to keep the canvas usable.
	local function width()
		local saved = {}
		local e = setmetatable({
			root = gui.make("Frame"),
			widget = gui.make("DockWidgetPluginGui"),
			library = gui.make("Frame"),
			header = gui.make("Frame"),
			canvas = gui.make("Frame"),
			libraryEdge = gui.make("TextButton"),
			panels = true,
			libraryWidth = 226,
			columnWidth = 226,
			rendered = 0,
			plugin = {
				GetSetting = function(_, key)
					return saved[key]
				end,
				SetSetting = function(_, key, value)
					saved[key] = value
				end,
			},
		}, editor)
		e.libraryPanel = function(self)
			self.rendered += 1
		end
		local function canvas()
			return e.root.AbsoluteSize.X + e.canvas.Size.X.Offset
		end
		e.root.AbsoluteSize = Vector2.new(1240, 800)
		e:layout()
		check(
			e.columnWidth == 226 and e.canvas.Position == UDim2.fromOffset(270, 72) and canvas() == 690,
			"The default layout is unchanged"
		)
		gui.pointer = Vector2.new(268, 300)
		local input = {
			UserInputType = Enum.UserInputType.MouseButton1,
			UserInputState = Enum.UserInputState.Begin,
			Changed = gui.signal(),
		}
		e:dragColumn(input)
		gui.pointer = Vector2.new(468, 300)
		heartbeat:Fire()
		check(
			e.columnWidth == 426
				and e.library.Size == UDim2.new(0, 426, 1, -24)
				and e.libraryEdge.Position == UDim2.fromOffset(465, 0)
				and e.canvas.Position == UDim2.fromOffset(470, 72),
			"Dragging the edge widens the column and moves the canvas"
		)
		check(
			saved[editor.column.setting] == nil and e.rendered == 0,
			"The width is saved and redrawn once, at the end"
		)
		input.UserInputState = Enum.UserInputState.End
		input.Changed:Fire()
		check(
			saved[editor.column.setting] == 426 and e.rendered == 1 and e.columnDrag == nil,
			"Releasing the edge keeps the width in the plugin's settings"
		)
		local before = gui.live
		gui.pointer = Vector2.new(468, 300)
		e:dragColumn({
			UserInputType = Enum.UserInputType.MouseButton1,
			UserInputState = Enum.UserInputState.Begin,
			Changed = gui.signal(),
		})
		gui.pointer = Vector2.new(5000, 300)
		heartbeat:Fire()
		check(e.columnWidth == 596 and canvas() == 320, "The column stops where the canvas would drop below 320 pixels")
		e:endColumnDrag()
		check(
			e.columnWidth == 426 and saved[editor.column.setting] == 426 and gui.live == before,
			"Focus loss cancels the drag, keeps the saved width and releases its listeners"
		)
		e.root.AbsoluteSize = Vector2.new(920, 560)
		e:layout()
		check(e.columnWidth == 276 and canvas() == 320, "A small window narrows the column, not the canvas")
		e.root.AbsoluteSize = Vector2.new(600, 400)
		e:layout()
		check(e.columnWidth == 226 and canvas() == 50, "Below that, the column keeps its minimum as before")
		e.root.AbsoluteSize = Vector2.new(1240, 800)
		e:layout()
		check(e.columnWidth == 426, "A larger window restores the chosen width")
		e.panels = false
		e:layout()
		check(
			e.libraryEdge.Visible == false and e.canvas.Position == UDim2.fromOffset(42, 72) and canvas() == 1196,
			"Hidden panels hide the edge and give the canvas the column's space"
		)
		e.panels = true
		e:layout()
		for value, expected in pairs({ [500] = 500, [5000] = 720, [10] = 226, wide = 426 }) do
			saved[editor.column.setting] = value
			check(e:savedColumnWidth() == expected, "A saved width of " .. tostring(value) .. " reads as " .. expected)
		end
		check(e.c == nil, "Resizing the column writes no project data")
	end

	-- An editor import draft lives only while its review is open.
	local function drafts()
		local review = helpers.loadIsolated(package.Plugin.ImportView, { Instance = { new = gui.make } })
		review.show = review.details -- Shared owner/lifetime contract, without a fake native image canvas.
		local Adapter = require(package.Plugin.IntakeAdapter)
		local function draft(id, extra)
			local value = {
				id = id,
				editor = true,
				files = { { name = "grass.png" } },
				members = {},
				settings = {},
				bindings = {},
				choices = {},
				plan = {
					ready = true,
					digest = "digest-" .. id,
					library = { imports = {} },
					report = {
						definitions = 1,
						conflicts = 0,
						removed = {},
						issues = {},
						geometryGroups = {},
						facts = {
							{
								key = Facts.key("slice", "s", { "kind" }),
								reader = "pixels",
								choice = "file",
								before = "prop",
								source = "decor",
							},
						},
						skipped = {},
						structuredPages = {},
						gridProposals = {},
					},
				},
			}
			for key, item in pairs(extra or {}) do
				value[key] = item
			end
			return value
		end
		local e = column("Edit")
		local c = e.c
		local function open(id, extra)
			local value = draft(id, extra)
			c.importDrafts[id] = value
			review.show(e, value)
			return value
		end
		local function cancelled(id)
			return table.find(c.cancelled, id) ~= nil
		end
		local function asked()
			return e.popup ~= nil and shown(e.popup, "Discard this import?")
		end
		local function shut()
			press(button(e.modal, "×"))
		end

		open("plain")
		shut()
		check(
			cancelled("plain") and e.modal == nil and not asked(),
			"Closing an unchanged review cancels its draft through import_cancel's path, without asking"
		)
		local changed = open("changed")
		review.rebuild(e, changed, { settings = { mode = "grid", grid = { w = 16, h = 16 } } })
		shut()
		check(
			asked() and e.modal and not cancelled("changed"),
			"Closing a changed review asks first and keeps the draft meanwhile"
		)
		press(button(e.popup, "Keep reviewing"))
		check(e.popup == nil and e.modal and c.importDrafts.changed, "Keep reviewing keeps the review and its draft")
		e:closeDialog()
		check(asked(), "Esc asks the same question")
		e:closeDialog()
		check(e.popup == nil and e.modal and c.importDrafts.changed, "A second Esc keeps reviewing")
		shut()
		press(button(e.popup, "Discard import"))
		check(cancelled("changed") and e.modal == nil and e.popup == nil, "Discard import cancels the draft and closes")

		open("moving")
		press(button(e.modal, "kind · 1"))
		check(
			shown(e.modal, "1 changes") and c.importDrafts.moving and not cancelled("moving"),
			"Moving to another review screen keeps the draft"
		)
		press(button(e.modal, "Back to import review"))
		press(button(e.modal, "Retry review"))
		check(c.importDrafts.moving and e.modal, "Rereading the review keeps the draft")
		press(button(e.modal, "Cancel import"))
		check(cancelled("moving") and e.modal == nil, "Cancel import discards an unchanged draft at once")

		local cutting = open("cutting", { members = { ["grass.png"] = { bytes = opaquePng(32, 16) } } })
		review.cuts(e, cutting, "grass.png")
		press(button(e.modal, "Add a rectangle…"))
		press(button(e.modal, "Keep this cut"))
		shut()
		check(asked() and not cancelled("cutting"), "Cuts drawn but not yet reviewed count as changes")
		press(button(e.popup, "Keep reviewing"))
		press(button(e.modal, "Back without using these cuts"))
		shut()
		check(cancelled("cutting") and not asked(), "Leaving the cut tools without their cuts drops them knowingly")

		open("background", { job = { state = "uploading" } })
		shut()
		check(
			c.importDrafts.background and e.modal == nil and not asked() and not cancelled("background"),
			"Dismissing started work leaves its job running without a discard prompt"
		)
		c.importDrafts.background = nil

		c.importDrafts.agent = { id = "agent" }
		open("beside")
		shut()
		check(
			cancelled("beside") and c.importDrafts.agent and not cancelled("agent"),
			"Closing a review leaves agent drafts alone"
		)
		c.importDrafts.agent = nil

		local noticed = open("noticed")
		review.rebuild(e, noticed, { bindings = { ["grass.png"] = { image = "rbxassetid://9" } } })
		e:outsideDialog({ message = "Removed Maps/room/Metadata", readable = true })
		check(
			cancelled("noticed") and not asked() and shown(e.modal, "Removed Maps/room/Metadata"),
			"The outside-change notice takes the review's place and discards its draft without asking"
		)
		e:closeDialog()

		local reading = open("reading")
		local thread
		c.reading = function(value)
			value.busy = true
			thread = coroutine.running()
			coroutine.yield()
			value.busy = false
		end
		press(button(e.modal, "Retry review"))
		shut()
		check(
			not cancelled("reading") and reading.closed and e.modal == nil,
			"Closing during a read marks the draft instead of cancelling it mid-read"
		)
		c.reading = nil
		coroutine.resume(thread)
		check(cancelled("reading"), "The draft is cancelled when its read returns")

		local focused = open("focused")
		review.rebuild(e, focused, { choices = { [Facts.key("slice", "s", { "kind" })] = "studio" } })
		e.canvas, e.keys, e.seenInputs = gui.make("Frame"), {}, {}
		e.canvas.Parent = e.root
		e:input()
		e.widget.WindowFocusReleased:Fire()
		check(e.modal and c.importDrafts.focused and not asked(), "Losing window focus keeps the review and its draft")
		e.c.tab = "Characters"
		e:refresh()
		check(e.modal and c.importDrafts.focused, "Redrawing the column, as a tab change does, keeps the review")
		e:destroy()
		check(cancelled("focused") and not asked(), "Destroying the editor discards the draft without asking")

		local late = column("Edit")
		local pick = Adapter.pick
		Adapter.pick = function()
			return { { name = "grass.png", bytes = "" } }, {}
		end
		late.c.mode = "Edit"
		late.c.importBaseline = require(package.Plugin.Controller).importBaseline
		late.c.tx = {
			read = function()
				return { library = { imports = {} } }
			end,
		}
		local flagged
		late.c.startImport = function(self, _, _, _, _, editorDraft)
			flagged = editorDraft
			local value = draft("late")
			self.importDrafts.late = value
			late:dialog("Other", function() end)
			return value
		end
		review.pick(late)
		check(
			flagged == true and table.find(late.c.cancelled, "late") and shown(late.modal, "Other"),
			"A review that can no longer open after its read discards the draft it started"
		)
		late.c.startImport = function(self)
			local value = draft("unloaded")
			self.importDrafts.unloaded = value
			late.destroyed = true
			return value
		end
		late:closeDialog()
		review.pick(late)
		check(table.find(late.c.cancelled, "unloaded"), "An editor closed during the read discards the draft")

		local repick = column("Edit")
		repick.c.importBaseline = late.c.importBaseline
		repick.c.tx = late.c.tx
		local destroyed = 0
		Adapter.pick = function()
			return { { name = "grass.png", bytes = "" } }, {
				{
					Destroy = function()
						destroyed += 1
					end,
				},
			}
		end
		repick.c.importJobFor = function(_, files)
			return if files[1].name == "grass.png" then "running" else nil
		end
		repick.c.startImport = function()
			error("A job's own source batch must not start a second review")
		end
		local show = review.show
		local opened
		review.show = function(_, value)
			opened = value
		end
		local running = draft("running", { job = { state = "uploading" } })
		repick.c.importDrafts.running = running
		review.pick(repick)
		check(
			opened == running and destroyed == 1,
			"Picking a running job's files again reopens its window and releases the second handles"
		)
		repick.c.importDrafts.running = nil
		local restored, restoredWith = draft("running"), nil
		repick.c.restoreImport = function(_, id, files, handles)
			restoredWith = { id = id, files = files, handles = handles }
			return restored
		end
		opened, destroyed = nil, 0
		review.pick(repick)
		check(
			opened == restored
				and restoredWith.id == "running"
				and restoredWith.files[1].name == "grass.png"
				and #restoredWith.handles == 1
				and destroyed == 0,
			"After a restart, picking a job's files again restores the job, which keeps the handles"
		)
		local stopped = {
			id = "stopped",
			editor = true,
			completed = 1,
			total = 3,
			identities = { [U.encode({ "new", "grass.png", "page", "", "" })] = "page" },
		}
		repick.c.returningImportJob = function()
			return stopped
		end
		local picks = 0
		Adapter.pick = function()
			picks += 1
			return {}, {}
		end
		opened = nil
		repick.c.importDrafts.stopped = running
		review.pick(repick)
		check(opened == running and picks == 0, "Import opens the editor's own job before it picks files")
		repick.c.importDrafts.stopped = nil
		opened = nil
		review.pick(repick)
		check(
			opened == nil
				and picks == 0
				and shown(repick.modal, "grass.png needs its source files. 1 of 3 image parts are uploaded."),
			"Import opens a job with no draft as a window that names its files and its progress"
		)
		press(button(repick.modal, "Choose files…"))
		check(picks == 1 and repick.modal == nil, "Choose files… picks files instead of opening the job again")
		review.pick(repick)
		press(button(repick.modal, "Cancel import"))
		check(
			table.find(repick.c.cancelled, "stopped")
				and repick.modal == nil
				and repick.c.message == "Import cancelled.",
			"Cancel import cancels a job whose files are gone"
		)
		repick.c.returningImportJob = function() end
		review.show = show
		Adapter.pick = pick

		local Controller = helpers.loadIsolated(package.Plugin.Controller, {
			game = {
				GetService = function()
					return { EditModeActive = true }
				end,
			},
		})
		local serial = 0
		local owner = setmetatable({
			mode = "Edit",
			importDrafts = {},
			tx = {
				read = function()
					return { library = { imports = {} } }
				end,
				id = function(_, prefix)
					serial += 1
					return prefix .. serial
				end,
			},
		}, Controller)
		owner.reviewImport = function(self, id)
			return self.importDrafts[id]
		end
		local files = { { name = "grass.png", bytes = "" } }
		owner:startImport(files)
		owner:startImport(files)
		check(not pcall(owner.startImport, owner, files), "Agents keep their limit of two drafts")
		local mine = owner:startImport(files, nil, {}, nil, true)
		check(mine.editor == true, "Two agent drafts never block the editor's import")
		check(
			not pcall(owner.startImport, owner, files, nil, {}, nil, true),
			"The editor holds only the draft its review shows"
		)
	end

	-- The editor names a bound image that Roblox does not deliver, with a PreloadAsync double.
	local function images()
		local ImageCheck = require(package.Plugin.ImageCheck)
		local Endpoint = require(package.Plugin.Endpoint)
		local Controller = helpers.loadIsolated(package.Plugin.Controller, {
			game = {
				GetService = function()
					return { EditModeActive = true }
				end,
			},
		})
		local p = project()
		p.library.pages.big = {
			name = "Big",
			width = 32,
			height = 16,
			parts = {
				left = { image = "rbxassetid://2", rect = { x = 0, y = 0, w = 16, h = 16 } },
				right = { image = "rbxassetid://3", rect = { x = 16, y = 0, w = 16, h = 16 } },
			},
		}
		local c = setmetatable({
			mode = "Edit",
			listeners = {},
			selection = { nodes = {} },
			saveReceipts = {},
			connections = {},
			importDrafts = {},
			importPlans = {},
		}, Controller)
		c.tx = {
			plans = {},
			read = function()
				return p
			end,
		}
		local asked = {}
		local results =
			{ ["rbxassetid://1"] = "Failure", ["rbxassetid://2"] = "Success", ["rbxassetid://3"] = "TimedOut" }
		c.images = ImageCheck.new(function(ids, done)
			for _, id in ipairs(ids) do
				table.insert(asked, id)
				done(id, { Name = results[id] })
			end
		end, function()
			c:imagesChecked()
		end)
		c:refresh()
		c:refresh()
		table.sort(asked)
		check(
			table.concat(asked, " ") == "rbxassetid://1 rbxassetid://2 rbxassetid://3",
			"Each bound image and part is asked about once per session"
		)
		local failures = c:imageFailures()
		check(
			#failures == 2
				and failures[1].pageId == "atlas"
				and failures[1].status == "Failure"
				and failures[1].imported
				and failures[2].pageId == "big"
				and failures[2].part == "right"
				and failures[2].status == "TimedOut"
				and not failures[2].imported,
			"Failure and TimedOut are findings, with their page and part; a loaded part is not"
		)
		check(
			c.message:find("Atlas: image rbxassetid://1 did not load (Roblox reports Failure)", 1, true)
				and c.message:find("moderation status in Creator Hub", 1, true)
				and c.message:find("Binding and grid… › Adjust binding…", 1, true)
				and c.message:find("1 more image did not load; the Library column marks their art.", 1, true),
			"The status bar names the page, asset ID and status, with the next step"
		)
		check(
			failures[2].message:find("Big, part right: image rbxassetid://3", 1, true)
				and failures[2].message:find("rebind it with Binding and grid… in Properties", 1, true),
			"A page that no import owns names its part and rebinds through Binding and grid…"
		)
		check(
			failures[1].message:find("select the page (Select page, on anything cut from it)", 1, true),
			"The failure text names Select page, the way to a page that has cuts"
		)
		local diagnosis = setmetatable({ controller = c, delivery = { sequence = 0 }, inputs = {} }, Endpoint):perform(
			{ command = "diagnostics" },
			{}
		)
		check(
			#diagnosis.images == 2
				and diagnosis.images[1].image == "rbxassetid://1"
				and diagnosis.images[1].message == failures[1].message,
			"diagnostics lists the same findings for agents"
		)
		local seen = ImageCheck.new(function() end, function() end)
		seen.status["rbxassetid://1"] = "Failure"
		local e = column("Edit")
		e.c.imageFailures = function(self)
			return seen:failures(self.project.library)
		end
		e:libraryPanel()
		check(shown(e.library, "Image did not load · Atlas"), "A Library item cut from the image says so")
		e.c.project.library.pages.bare = { name = "Bare", width = 16, height = 16, image = "rbxassetid://4" }
		seen.status["rbxassetid://4"] = "Failure"
		e:libraryPanel()
		check(shown(e.library, "Image did not load · Bare"), "A page with nothing cut from it says so on its own row")
		e.c.project.library.pages.wide = {
			name = "Wide",
			width = 32,
			height = 16,
			parts = {
				left = { image = "rbxassetid://5", rect = { x = 0, y = 0, w = 16, h = 16 } },
				right = { image = "rbxassetid://6", rect = { x = 16, y = 0, w = 16, h = 16 } },
			},
		}
		seen.status["rbxassetid://6"] = "TimedOut"
		e:libraryPanel()
		check(
			shown(e.library, "Image did not load · Wide"),
			"A page bound as parts with nothing cut from it says so on its own row"
		)
		seen.status["rbxassetid://6"] = "Success"
		seen.status["rbxassetid://1"], seen.status["rbxassetid://4"] = "Success", "Success"
		e:libraryPanel()
		check(not shown(e.library, "did not load"), "A loaded image is named nowhere")
	end
	do
		local e = column("Edit")
		e:libraryActions({ kind = "tile", id = "atlas.0.0" })
		press(button(e.modal, "Select page"))
		check(
			e.modal == nil
				and e.c.selection.library
				and e.c.selection.library.kind == "page"
				and e.c.selection.library.id == "atlas",
			"A tile's right-click menu selects the page it is cut from"
		)
		e:libraryActions({ kind = "page", id = "atlas" })
		check(button(e.modal, "Select page") == nil, "A page's own menu offers no Select page")
		e:closeDialog()
	end
	do
		local e = column("Edit")
		local image, hit
		e:dialog("Canvas layers", function(body)
			image, hit = gui.make("ImageLabel"), gui.make("TextButton")
			image:SetAttribute("Studio2DDialogLayer", 1)
			hit:SetAttribute("Studio2DDialogLayer", 4)
			image.Parent, hit.Parent = body, body
		end)
		check(
			image.ZIndex == 100003 and hit.ZIndex == 100006,
			"Modal raising preserves the artwork canvas input layer above its pixels"
		)
		e:closeDialog(true)
	end
	homes()
	collections()
	unowned()
	selectionArtwork()
	selectionArtworkRefresh()
	searchableGroups()
	readableArt()
	adjusting()
	grids()
	bindings()
	width()
	drafts()
	images()
	return n
end
return Tests
