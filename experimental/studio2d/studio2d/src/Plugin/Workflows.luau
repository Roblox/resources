--# selene: allow(shadowing)
-- The editor's dialogs for Library records and layers: pages, slices, patterns, terrain, clips,
-- characters, the player, states, shapes and collision, and the reviews before a deletion or a
-- large change.
local HttpService = game:GetService("HttpService")

local S = script.Parent.Parent.Shared
local U = require(S.Util)

local Cells = require(S.CellEdits)
local Library = require(S.Library)
local Terrain = require(S:FindFirstChild("Terrain"))
local Facts = require(S.Facts)
local Browser = require(script.Parent.LibraryView)
local CellSelection = require(script.Parent.CellSelection)
local InstanceCollision = require(script.Parent.InstanceCollision)
local ImportView = require(script.Parent.ImportView)
local PageCuts = require(script.Parent.PageCuts)
local PageBinding = require(script.Parent.PageBinding)
local W = {}
local function id(prefix)
	return prefix .. HttpService:GenerateGUID(false)
end
local function fact(kind, owner, path, value)
	return {
		kind = "setLibraryFacts",
		ownerKind = kind,
		id = owner,
		edits = { { path = path, ownership = "studio", value = U.presence(value) } },
	}
end
local function options(dict, label)
	local result = {}
	for _, key in ipairs(U.keys(dict)) do
		table.insert(result, { value = key, label = label and label(dict[key], key) or key })
	end
	return result
end
function W.extend(E, ui)
	-- Draft forms read every visible field synchronously at Apply. Blur never commits a partial draft.
	local function form(e, title, build, width, height)
		local show
		show = function()
			e:dialog(title, function(body, close)
				local f = { y = 0, readers = {}, body = body, close = close, show = show }
				function f:flush()
					for _, read in ipairs(self.readers) do
						read()
					end
				end
				function f:heading(label)
					self.y = e:heading(body, label, self.y + 4)
				end
				function f:label(label, heightPixels)
					local t =
						ui.text(body, label, UDim2.fromOffset(10, self.y), UDim2.new(1, -20, 0, heightPixels or 42), 15)
					t.TextWrapped = true
					t.TextYAlignment = Enum.TextYAlignment.Top
					self.y += heightPixels or 42
				end
				function f:field(label, value, setter, number)
					local box
					self.y, box = e:field(body, label, value, self.y, function() end)
					table.insert(self.readers, function()
						local v = if number then tonumber(box.Text) else box.Text
						if number then
							assert(U.finite(v), "Enter a number for " .. label)
						end
						setter(v)
					end)
				end
				function f:choice(label, value, items, setter)
					self.y = e:choice(body, label, value, items, self.y, function(v)
						self:flush()
						setter(v)
						show()
					end)
				end
				function f:toggle(label, value, setter)
					self.y = e:toggle(body, label, value, self.y, function(v)
						self:flush()
						setter(v)
						show()
					end)
				end
				function f:action(label, callback)
					self.y = e:sectionButton(body, label, self.y, function()
						self:flush()
						callback(show, close)
					end)
				end
				function f:save(label, callback)
					self.y = e:sectionButton(body, label, self.y + 12, function()
						self:flush()
						callback()
						close()
					end)
				end
				build(f)
			end, width or 620, height or 650)
		end
		show()
		return show
	end
	function E:draftForm(title, build, width, height)
		return form(self, title, build, width, height)
	end
	function E:showValues(title, entries, back)
		local pages = {}
		local page = 1
		for _, entry in ipairs(entries) do
			local bytes = U.encode(entry.value)
			local first = 1
			repeat
				local last = math.min(#bytes, first + 1999)
				while last < #bytes and bytes:byte(last + 1) >= 128 and bytes:byte(last + 1) < 192 do
					last -= 1
				end
				table.insert(pages, { label = entry.label, bytes = bytes:sub(first, last) })
				first = last + 1
			until first > #bytes
		end
		local show
		show = function()
			self:dialog(title, function(body, close)
				local entry = pages[page]
				ui.text(
					body,
					entry.label .. " · " .. page .. " / " .. #pages,
					UDim2.fromOffset(10, 0),
					UDim2.new(1, -20, 0, 28),
					16
				)
				self:button(body, "‹ Previous", UDim2.fromOffset(10, 34), UDim2.fromOffset(120, 28), function()
					page = math.max(1, page - 1)
					show()
				end)
				self:button(body, "Next ›", UDim2.fromOffset(140, 34), UDim2.fromOffset(120, 28), function()
					page = math.min(#pages, page + 1)
					show()
				end)
				self:button(body, "Back", UDim2.fromOffset(270, 34), UDim2.fromOffset(100, 28), function()
					if back then
						back()
					end
					close()
				end)
				ui.node("TextBox", body, {
					Text = entry.bytes,
					TextEditable = false,
					ClearTextOnFocus = false,
					MultiLine = true,
					TextWrapped = true,
					Position = UDim2.fromOffset(10, 76),
					Size = UDim2.new(1, -20, 0, 28),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundColor3 = ui.color.field,
					TextColor3 = ui.color.text,
					BorderSizePixel = 0,
					Font = Enum.Font.Code,
					TextSize = 14,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextYAlignment = Enum.TextYAlignment.Top,
				})
			end, 820, 700)
		end
		show()
	end
	function E:libraryActions(item)
		self:dialog("Artwork actions", function(body, close)
			local y = 0
			if self.c.mode == "Edit" and (item.kind == "slice" or item.kind == "tile" or item.kind == "character") then
				y = self:sectionButton(body, "Organize artwork…", y, function()
					close()
					require(script.Parent.LibraryGroups).open(self)
				end)
			end
			if self.c.mode == "Edit" and (item.kind == "slice" or item.kind == "page" or item.kind == "tile") then
				local pageId = PageCuts.page(self.c.project.library, item)
				if pageId then
					y = self:sectionButton(body, "Edit cuts…", y, function()
						close()
						ImportView.editPage(self, pageId, if item.kind == "slice" then item.id else nil)
					end)
				end
				if pageId and item.kind ~= "page" then
					y = self:sectionButton(body, "Select page", y, function()
						close()
						Browser.select(self, { kind = "page", id = pageId })
					end)
				end
			end
			if item.kind == "slice" or item.kind == "tile" then
				y = self:sectionButton(body, "Replace uses…", y, function()
					close()
					self:replaceDialog(item)
				end)
			end
			if item.kind == "slice" then
				y = self:sectionButton(body, "Place as reference image", y, function()
					close()
					local x, ypos = self:world(self.canvas.AbsoluteSize / 2)
					local d = assert(self.c:doc(), "Create a map first")
					self.c:execute(
						{ { kind = "setReferenceImage", mapId = d.id, record = { slice = item.id, x = x, y = ypos } } },
						"Place reference image"
					)
				end)
			end
			if self.c.mode == "Edit" then
				self:sectionButton(body, "Delete unused definition", y, function()
					self.c:execute(
						{ { kind = "removeLibrary", ownerKind = item.kind, id = item.id } },
						"Delete Library definition"
					)
					close()
				end)
			end
		end)
	end
	function E:pageDialog(pageId)
		local original = self.c.project.library.pages[pageId]
		local grid = U.copy(original.grid or { w = 16, h = 16 })
		local asset = original.image and original.image:match("%d+$") or ""
		local importId, member = PageCuts.owner(self.c.project.library, pageId)
		form(self, "Page · " .. original.name, function(f)
			if importId then
				f:label(
					"Image "
						.. PageBinding.describe(PageBinding.of(original))
						.. ". Import review binds an imported page's image.",
					48
				)
				f:action("Adjust binding…", function(_, close)
					close()
					ImportView.adjust(self, importId, member, "binding")
				end)
			else
				f:field("Image asset ID", asset, function(v)
					asset = v
				end)
			end
			f:heading("Grid")
			for _, entry in ipairs({
				{ "Width", "w" },
				{ "Height", "h" },
				{ "Margin X", "marginX" },
				{ "Margin Y", "marginY" },
				{ "Spacing X", "spacingX" },
				{ "Spacing Y", "spacingY" },
			}) do
				f:field(entry[1], grid[entry[2]] or 0, function(v)
					grid[entry[2]] = v
				end, true)
			end
			f:save(if importId then "Apply grid" else "Apply binding and grid", function()
				local edits = {}
				if not importId then
					assert(asset:match("^%d+$"), "Enter one image ID; reimport large pages to bind parts")
					edits = {
						{
							path = { "image" },
							ownership = "studio",
							value = U.presence("rbxassetid://" .. asset),
						},
						{ path = { "parts" }, ownership = "studio", value = U.presence(nil) },
					}
				end
				local function normal(g)
					local result = U.copy(g or {})
					for _, key in ipairs({ "marginX", "marginY", "spacingX", "spacingY" }) do
						if result[key] == 0 then
							result[key] = nil
						end
					end
					return result
				end
				if not importId or not U.equal(normal(grid), normal(original.grid)) then
					table.insert(edits, { path = { "grid" }, ownership = "studio", value = U.presence(normal(grid)) })
				end
				if #edits == 0 then
					self.c:status("No change")
					return
				end
				self.c:execute(
					{ { kind = "setLibraryFacts", ownerKind = "page", id = pageId, edits = edits } },
					"Edit page"
				)
			end)
			f:action("Create a slice from this page…", function(_, close)
				close()
				self:sliceDialog(pageId)
			end)
		end)
	end
	function E:sliceDialog(pageId)
		local page = self.c.project.library.pages[pageId]
		local draft = { name = "Slice", x = 0, y = 0, w = math.min(16, page.width), h = math.min(16, page.height) }
		form(self, "New slice", function(f)
			f:field("Name", draft.name, function(v)
				draft.name = v
			end)
			for _, name in ipairs({ "x", "y", "w", "h" }) do
				f:field(({ x = "Left", y = "Top", w = "Width", h = "Height" })[name], draft[name], function(v)
					draft[name] = v
				end, true)
			end
			f:save("Create slice", function()
				local result = self.c:execute({
					{
						kind = "createSlice",
						record = {
							name = draft.name,
							pixels = {
								kind = "crop",
								page = pageId,
								rect = { x = draft.x, y = draft.y, w = draft.w, h = draft.h },
								size = { w = draft.w, h = draft.h },
								trim = { x = 0, y = 0 },
							},
						},
					},
				}, "Create Library slice")
				self.c:select({ nodes = {}, library = { kind = "slice", id = result.report.created[1].id } })
			end)
		end)
	end
	function E:savePattern(layerId)
		local selection = assert(self.c.selection.cells, "Select painted cells first")
		local doc = self.c:doc()
		if not layerId and U.count(selection) > 1 then
			local choices = {}
			for _, key in ipairs(CellSelection.layers(doc, selection)) do
				table.insert(choices, { value = key, label = doc.map.layers[key].name })
			end
			self:choose("Choose one layer for the Library pattern", choices, nil, function(key)
				self:savePattern(key)
			end)
			return
		end
		layerId = layerId or U.keys(selection)[1]
		local pattern = Cells.capture(doc.map.layers[layerId], U.keys(selection[layerId]))
		local name = "Pattern"
		form(self, "Save Library pattern", function(f)
			f:field("Name", name, function(v)
				name = v
			end)
			f:label(pattern.width .. " × " .. pattern.length .. " cells · " .. U.count(pattern.cells) .. " painted")
			f:save("Save pattern", function()
				local result = self.c:execute({
					{
						kind = "createSource",
						record = { name = name, width = pattern.width, length = pattern.length, cells = pattern.cells },
					},
				}, "Save Library pattern")
				self.c:select({ nodes = {}, library = { kind = "source", id = result.report.created[1].id } })
			end)
		end)
	end
	function E:pasteLayersDialog(clipboard, u, v)
		local doc = assert(self.c:doc(), "Choose a destination map")
		local destinations = {}
		local choices = { { value = "new", label = "New tile layer" } }
		for _, layerId in ipairs(U.keys(doc.map.layers)) do
			table.insert(choices, { value = layerId, label = doc.map.layers[layerId].name })
		end
		for i, layer in ipairs(clipboard.layers) do
			destinations[i] = if clipboard.mapId == doc.id and doc.map.layers[layer.id] then layer.id else "new"
		end
		form(self, "Paste layers", function(f)
			f:label(
				"Choose a different destination for each copied layer. New layers are inserted above the selected layer. One Undo restores the whole paste.",
				70
			)
			for i, layer in ipairs(clipboard.layers) do
				f:choice(layer.name, destinations[i], choices, function(value)
					destinations[i] = value
				end)
			end
			f:save("Paste layers", function()
				assert(self.c:doc() and self.c:doc().id == doc.id, "The destination map changed")
				local ops, used = {}, {}
				local parent, before = require(script.Parent.TreeView).placement(doc, self.c.selection.nodes[1])
				for i, layer in ipairs(clipboard.layers) do
					local target = destinations[i]
					if target == "new" then
						target = id("layer-")
						table.insert(
							ops,
							{ kind = "createLayer", mapId = doc.id, id = target, name = layer.name, parent = parent }
						)
						table.insert(ops, {
							kind = "moveNodes",
							mapId = doc.id,
							keys = { "layer/" .. target },
							parent = parent,
							before = before,
						})
					end
					assert(
						not used[target],
						"Choose distinct destination layers; overlapping layers cannot be flattened by Paste"
					)
					used[target] = true
					table.insert(
						ops,
						{ kind = "pasteCells", mapId = doc.id, layerId = target, u = u, v = v, pattern = layer.pattern }
					)
				end
				self.c:execute(ops, "Paste layers")
			end)
		end)
	end
	function E:terrainDialog(terrainId, firstTile)
		local draft = U.copy(
			terrainId and self.c.project.library.terrainSets[terrainId]
				or { name = "Terrain", mode = "edge", variants = {} }
		)
		local function fill(tileId)
			for _, mask in ipairs(Terrain.masks(draft.mode)) do
				draft.variants[tostring(mask)] = draft.variants[tostring(mask)] or tileId
			end
		end
		if firstTile and not terrainId then
			fill(firstTile)
		end
		local labels = {
			{ 1, "north" },
			{ 2, "east" },
			{ 4, "south" },
			{ 8, "west" },
			{ 16, "NE" },
			{ 32, "SE" },
			{ 64, "SW" },
			{
				128,
				"NW",
			},
		}
		form(self, "Terrain set", function(f)
			f:field("Name", draft.name, function(v)
				draft.name = v
			end)
			f:choice("Neighbors", draft.mode, {
				{ value = "edge", label = "4 sides · 16 variants" },
				{
					value = "blob",
					label = "Sides and corners · 47 variants",
				},
			}, function(v)
				draft.mode = v
				local valid = {}
				for _, mask in ipairs(Terrain.masks(v)) do
					valid[tostring(mask)] = draft.variants[tostring(mask)]
				end
				draft.variants = valid
			end)
			f:action("Fill empty variants with a tile…", function(show)
				self:pickLibrary("tile", function(tileId)
					fill(tileId)
					show()
				end)
			end)
			for _, mask in ipairs(Terrain.masks(draft.mode)) do
				local sides = {}
				for _, entry in ipairs(labels) do
					if bit32.band(mask, entry[1]) ~= 0 then
						table.insert(sides, entry[2])
					end
				end
				f:choice(
					if mask == 0 then "Isolated" else table.concat(sides, " + "),
					draft.variants[tostring(mask)],
					Browser.choices(self, "tile"),
					function(v)
						draft.variants[tostring(mask)] = v
					end
				)
			end
			f:save("Save terrain set", function()
				local operations = if terrainId
					then {
						fact("terrainSet", terrainId, { "name" }, draft.name),
						fact("terrainSet", terrainId, { "mode" }, draft.mode),
						fact("terrainSet", terrainId, { "variants" }, draft.variants),
					}
					else { { kind = "createTerrainSet", record = draft } }
				self.c:execute(operations, "Save terrain set")
			end)
		end)
	end
	function E:dataDialog(title, record, accept, allowTags)
		local tags = table.concat(record.tags or {}, ", ")
		local properties = U.copy(record.properties or {})
		form(self, title, function(f)
			if allowTags ~= false then
				f:field("Tags (comma separated)", tags, function(v)
					tags = v
				end)
			end
			f:heading("Properties")
			for _, key in ipairs(U.keys(properties)) do
				local value = properties[key]
				if type(value) == "boolean" then
					f:toggle(key, value, function(v)
						properties[key] = v
					end)
				else
					f:field(key, value, function(v)
						properties[key] = v
					end, type(value) == "number")
				end
				f:action("Remove " .. key, function(show)
					properties[key] = nil
					show()
				end)
			end
			f:action("Add property…", function(show)
				local key, typeName, value = "property", "text", ""
				form(self, "New property", function(p)
					p:field("Name", key, function(v)
						key = v
					end)
					p:choice("Type", typeName, { "text", "number", "boolean" }, function(v)
						typeName = v
					end)
					p:field("Value", value, function(v)
						value = v
					end)
					p:action("Add", function()
						assert(properties[key] == nil, "That property already exists")
						properties[key] = if typeName == "text"
							then value
							elseif typeName == "number" then assert(tonumber(value), "Enter a number")
							else value == "true"
						show()
					end)
				end)
			end)
			f:save("Apply properties", function()
				local parsed = {}
				for raw in tags:gmatch("[^,]+") do
					local tag = raw:match("^%s*(.-)%s*$")
					if tag ~= "" then
						table.insert(parsed, tag)
					end
				end
				accept(parsed, properties)
			end)
		end)
	end
	local function editTrack(e, title, initial, kind, accept, filter)
		local draft = U.copy(initial or { frames = {}, loop = "loop" })
		return form(e, title, function(f)
			f:choice("Loop", draft.loop, { "loop", "once", "pingpong" }, function(v)
				draft.loop = v
			end)
			local choices = Browser.choices(e, kind, false, true)
			if filter then
				local filtered = {}
				for _, choice in ipairs(choices) do
					if filter(choice.value) then
						table.insert(filtered, choice)
					end
				end
				choices = filtered
			end
			for i, frame in ipairs(draft.frames) do
				f:heading("Frame " .. i)
				f:choice("Artwork", frame[kind], choices, function(v)
					frame[kind] = v
				end)
				f:field("Milliseconds", frame.ms, function(v)
					frame.ms = v
				end, true)
				if i > 1 then
					f:action("Move frame earlier", function(show)
						draft.frames[i - 1], draft.frames[i] = draft.frames[i], draft.frames[i - 1]
						show()
					end)
				end
				f:action("Remove frame", function(show)
					table.remove(draft.frames, i)
					show()
				end)
			end
			f:action("Add frame…", function(show)
				assert(#draft.frames < 128, "A clip has at most 128 frames")
				e:choose("Choose frame", choices, nil, function(value)
					table.insert(draft.frames, { [kind] = value, ms = 100 })
					show()
				end)
			end)
			f:save("Apply clip", function()
				assert(#draft.frames > 0, "Add at least one frame")
				accept(draft)
			end)
		end)
	end
	function E:clipDialog(owner)
		local record = self.c.project.library[Facts.stores[owner.kind]][owner.id]
		editTrack(
			self,
			"Animation · " .. (record.name or owner.id),
			record.clip,
			if owner.kind == "tile" then "tile" else "slice",
			function(clip)
				self.c:execute({ fact(owner.kind, owner.id, { "clip" }, clip) }, "Edit animation clip")
			end
		)
	end
	function E:characterDialog(characterId, firstSlice)
		assert(self.c.mode == "Edit", "Edit characters after Stop")
		local library = self.c.project.library
		local original = characterId and library.characters[characterId]
		local draft = U.copy(original or { name = "Character", clips = { idle = { loop = "loop", facings = {} } } })
		local clipKey = "idle"
		if not draft.clips[clipKey] then
			clipKey = U.keys(draft.clips)[1]
		end
		local facing = if self.c:doc() and self.c:doc().map.view == "side" then "right" else "down"
		local function firstFrame(sliceId)
			local slice = library.slices[sliceId]
			draft.size = U.copy(slice.pixels.size)
			draft.pivot = U.copy(Library.pivot(slice))
			draft.clips[clipKey].facings[facing] = { { slice = sliceId, ms = 100 } }
		end
		if firstSlice and not original then
			firstFrame(firstSlice)
		end
		form(self, "Character sprite", function(f)
			f:field("Name", draft.name, function(v)
				draft.name = v
			end)
			if not draft.size then
				f:action("Choose the first frame…", function(show)
					self:pickLibrary("slice", function(sliceId)
						firstFrame(sliceId)
						show()
					end, nil, true)
				end)
				return
			end
			f:label(
				draft.size.w
					.. " × "
					.. draft.size.h
					.. " logical pixels · feet at "
					.. draft.pivot.x
					.. ", "
					.. draft.pivot.y
			)
			f:choice("Clip", clipKey, options(draft.clips), function(v)
				clipKey = v
			end)
			f:choice("Facing", facing, { "up", "down", "left", "right" }, function(v)
				facing = v
			end)
			local clip = draft.clips[clipKey]
			f:action("Edit " .. facing .. " frames…", function(show)
				editTrack(
					self,
					"Frames · " .. clipKey .. " · " .. facing,
					{ frames = U.copy(clip.facings[facing] or {}), loop = clip.loop },
					"slice",
					function(track)
						clip.facings[facing] = track.frames
						clip.loop = track.loop
						task.defer(show)
					end,
					function(sliceId)
						local s = library.slices[sliceId]
						return U.equal(s.pixels.size, draft.size) and U.equal(Library.pivot(s), draft.pivot)
					end
				)
			end)
			if clip.facings[facing] then
				f:action("Remove this facing", function(show)
					clip.facings[facing] = nil
					show()
				end)
			end
			f:action("Add clip…", function(show)
				self:form("Clip name", { { "Name", "walk" } }, function(v)
					assert(
						#v.Name <= 64 and v.Name:match("^[A-Za-z0-9_-]+$") and not draft.clips[v.Name],
						"Use a unique clip key with letters, digits, hyphens or underscores"
					)
					draft.clips[v.Name] = { loop = "loop", facings = {} }
					clipKey = v.Name
					task.defer(show)
				end)
			end)
			if U.count(draft.clips) > 1 then
				f:action("Remove this clip", function(show)
					draft.clips[clipKey] = nil
					clipKey = U.keys(draft.clips)[1]
					show()
				end)
			end
			f:save("Save character", function()
				local operations = if characterId
					then {
						fact("character", characterId, { "name" }, draft.name),
						fact("character", characterId, { "clips" }, draft.clips),
					}
					else { { kind = "createCharacterSprite", record = draft } }
				self.c:execute(operations, "Edit character sprite")
			end)
		end)
	end
	function E:playerDialog()
		local library = self.c.project.library
		local draft = U.copy(library.player or {
			sprite = "",
			clips = { top = {}, side = {} },
			body = {
				top = { radius = 0.17 },
				side = { w = 0.6, h = 0.9 },
			},
		})
		form(self, "Player", function(f)
			f:choice("Character", draft.sprite, Browser.choices(self, "character"), function(v)
				draft.sprite = v
				draft.clips = { top = {}, side = {} }
			end)
			local sprite = library.characters[draft.sprite]
			if sprite then
				for _, view in ipairs({ "top", "side" }) do
					f:heading(if view == "top" then "Top-down movement" else "Side-view movement")
					for _, motion in
						ipairs(
							if view == "top" then { "idle", "walk" } else { "idle", "walk", "jump", "fall", "climb" }
						)
					do
						local choices = {}
						for _, key in ipairs(U.keys(sprite.clips)) do
							local clip = sprite.clips[key]
							local valid = not clip.removed
							for _, direction in
								ipairs(if view == "top" then { "up", "down", "left", "right" } else { "left", "right" })
							do
								valid = valid and clip.facings[direction] ~= nil
							end
							if valid then
								table.insert(choices, key)
							end
						end
						f:choice(motion, draft.clips[view][motion], choices, function(v)
							draft.clips[view][motion] = v
						end)
					end
				end
			end
			f:heading("Movement body in cells")
			f:field("Top radius", draft.body.top.radius, function(v)
				draft.body.top.radius = v
			end, true)
			f:field("Side width", draft.body.side.w, function(v)
				draft.body.side.w = v
			end, true)
			f:field("Side height", draft.body.side.h, function(v)
				draft.body.side.h = v
			end, true)
			f:save("Apply Player", function()
				self.c:execute({ { kind = "setPlayer", record = draft } }, "Configure Player")
			end)
		end)
	end
	function E:stateDialog(object)
		local doc = self.c:doc()
		local states = U.copy(object.states)
		local initial = object.state
		local selected = initial
		form(self, "States · " .. object.name, function(f)
			f:choice("State", selected, options(states), function(v)
				selected = v
			end)
			f:choice("Initial state", initial, options(states), function(v)
				initial = v
			end)
			local state = states[selected]
			local kind = state.art.kind
			f:choice("Artwork type", kind, { "slice", "character" }, function(v)
				local first = Browser.first(self, v)
				if v == "slice" then
					state.art = { kind = v, slice = first }
				else
					state.art =
						{ kind = v, sprite = first, clip = U.keys(self.c.project.library.characters[first].clips)[1] }
				end
			end)
			f:choice("Artwork", state.art.slice or state.art.sprite, Browser.choices(self, kind), function(v)
				if kind == "slice" then
					state.art.slice = v
				else
					state.art.sprite = v
					state.art.clip = U.keys(self.c.project.library.characters[v].clips)[1]
				end
			end)
			if kind == "character" then
				if self.c.mode == "Play" then
					self.c:loadLibraryItem("character", state.art.sprite)
				end
				f:choice(
					"Clip",
					state.art.clip,
					options(self.c.project.library.characters[state.art.sprite].clips),
					function(v)
						state.art.clip = v
					end
				)
			end
			f:choice(
				"Collision",
				state.collision and state.collision.mode or "inherit",
				{ "inherit", "on", "off" },
				function(v)
					state.collision = if v == "inherit" then nil else { mode = v }
				end
			)
			f:action("State collision shapes…", function(show)
				self:collisionChoiceDialog(
					"State collision · " .. selected,
					state.collision or { mode = "inherit" },
					nil,
					function(choice)
						state.collision = if choice.mode == "inherit" then nil else choice
						task.defer(show)
					end
				)
			end)
			f:action("Add state…", function(show)
				self:form("New state", { { "Name", "open" } }, function(v)
					assert(U.id(v.Name) and not states[v.Name], "Use a unique state key")
					states[v.Name] = U.copy(state)
					selected = v.Name
					task.defer(show)
				end)
			end)
			if selected ~= initial then
				f:action("Remove state", function(show)
					states[selected] = nil
					selected = initial
					show()
				end)
			end
			f:save("Apply states", function()
				self.c:execute({
					{ kind = "setInstance", mapId = doc.id, id = object.id, patch = { states = states } },
					{ kind = "setState", mapId = doc.id, id = object.id, state = initial },
				}, "Edit instance states")
			end)
		end)
	end
	function E:shapeDialog(owner)
		local record = self.c.project.library[Facts.stores[owner.kind]][owner.id]
		local key = if owner.kind == "tile" then "shapes" else "hit"
		local shapes = U.copy(record[key] or {})
		form(self, "Collision shapes · " .. (record.name or owner.id), function(f)
			f:label(
				"Coordinates are local artwork pixels. The red canvas shapes edit one placed instance; these shapes affect inheriting copies.",
				60
			)
			for i, g in ipairs(shapes) do
				f:heading("Shape " .. i)
				if owner.kind == "tile" then
					for _, name in ipairs({ "x", "y", "w", "h" }) do
						f:field(name, g[name], function(v)
							g[name] = v
						end, true)
					end
				else
					f:choice("Shape", g.shape, { "rect", "circle" }, function(v)
						shapes[i] = if v == "rect"
							then { shape = "rect", offset = U.copy(g.offset), size = { w = 16, h = 16 } }
							else { shape = "circle", offset = U.copy(g.offset), radius = 8 }
					end)
					f:field("Center X", g.offset.x, function(v)
						g.offset.x = v
					end, true)
					f:field("Center Y", g.offset.y, function(v)
						g.offset.y = v
					end, true)
					if g.shape == "circle" then
						f:field("Radius", g.radius, function(v)
							g.radius = v
						end, true)
					else
						f:field("Width", g.size.w, function(v)
							g.size.w = v
						end, true)
						f:field("Height", g.size.h, function(v)
							g.size.h = v
						end, true)
						f:field("Rotation", g.rotation or 0, function(v)
							g.rotation = U.rotation(v)
						end, true)
					end
				end
				f:action("Remove shape", function(show)
					table.remove(shapes, i)
					show()
				end)
			end
			if #shapes < 4 then
				f:action("Add rectangle", function(show)
					table.insert(
						shapes,
						if owner.kind == "tile"
							then { x = 0, y = 0, w = 8, h = 8 }
							else { shape = "rect", offset = { x = 8, y = 8 }, size = { w = 16, h = 16 } }
					)
					show()
				end)
			end
			f:save("Apply shapes", function()
				self.c:execute(
					{ fact(owner.kind, owner.id, { key }, if #shapes > 0 then shapes else nil) },
					"Edit Library collision"
				)
			end)
		end)
	end
	function E:instanceCollisionDialog(object)
		local doc = self.c:doc()
		local resolved = InstanceCollision.choice(self.c.project.library, object, doc.map.view)
		self:collisionChoiceDialog(
			"Collision · " .. object.name,
			object.collision or { mode = "inherit" },
			resolved.shapes,
			function(choice)
				self.c:execute({
					{
						kind = "setInstance",
						mapId = doc.id,
						id = object.id,
						patch = if choice.mode == "inherit" then {} else { collision = choice },
						clear = if choice.mode == "inherit" then { "collision" } else nil,
					},
				}, "Edit instance collision")
			end
		)
	end
	function E:collisionChoiceDialog(title, initial, resolved, accept, origin)
		local draft = U.copy(initial)
		local custom = draft.shapes ~= nil
		local shapes = U.copy(draft.shapes or resolved or {})
		form(self, title, function(f)
			f:choice("Collision", draft.mode, { "inherit", "off", "on" }, function(v)
				draft.mode = v
			end)
			if draft.mode == "on" then
				f:choice("Kind", draft.kind or "inherit", { "inherit", "solid", "platform", "ladder" }, function(v)
					draft.kind = if v ~= "inherit" then v else nil
				end)
				f:toggle("Use custom shapes", custom, function(v)
					custom = v
				end)
				if custom then
					f:label(
						"Shape coordinates are pixels from "
							.. (origin or "this instance’s pivot")
							.. ". Artwork stays in place.",
						48
					)
					for i, g in ipairs(shapes) do
						f:heading("Shape " .. i)
						f:choice("Shape", g.shape, { "rect", "circle" }, function(v)
							shapes[i] = if v == "rect"
								then { shape = "rect", offset = U.copy(g.offset), size = { w = 8, h = 8 } }
								else { shape = "circle", offset = U.copy(g.offset), radius = 4 }
						end)
						f:field("Center X", g.offset.x, function(v)
							g.offset.x = v
						end, true)
						f:field("Center Y", g.offset.y, function(v)
							g.offset.y = v
						end, true)
						if g.shape == "circle" then
							f:field("Radius", g.radius, function(v)
								g.radius = v
							end, true)
						else
							f:field("Width", g.size.w, function(v)
								g.size.w = v
							end, true)
							f:field("Height", g.size.h, function(v)
								g.size.h = v
							end, true)
							f:field("Rotation", g.rotation or 0, function(v)
								g.rotation = U.rotation(v)
							end, true)
						end
						f:action("Remove shape", function(show)
							table.remove(shapes, i)
							show()
						end)
					end
					if #shapes < 4 then
						f:action("Add rectangle", function(show)
							table.insert(
								shapes,
								{ shape = "rect", offset = { x = 0, y = -4 }, size = { w = 8, h = 8 } }
							)
							show()
						end)
					end
				end
			end
			f:save("Apply collision", function()
				if draft.mode ~= "on" then
					accept({ mode = draft.mode })
				else
					draft.shapes = if custom then shapes else nil
					accept(draft)
				end
			end)
		end)
	end
	function E:tileGridDialog(pageId)
		local page = self.c.project.library.pages[pageId]
		local grid = assert(page.grid, "Set the page grid first")
		local cols =
			math.floor((page.width - (grid.marginX or 0) + (grid.spacingX or 0)) / (grid.w + (grid.spacingX or 0)))
		local rows =
			math.floor((page.height - (grid.marginY or 0) + (grid.spacingY or 0)) / (grid.h + (grid.spacingY or 0)))
		form(self, "Create tiles from grid", function(f)
			f:label(
				cols
					.. " columns × "
					.. rows
					.. " rows. Creates definitions for every unassigned grid cell. Import the PNG to skip transparent cells and infer pixel facts.",
				80
			)
			f:save("Create missing tiles", function()
				local ops = {}
				for row = 0, rows - 1 do
					for col = 0, cols - 1 do
						local tileId = pageId .. "." .. col .. "." .. row
						if not self.c.project.library.tiles[tileId] then
							table.insert(ops, { kind = "createTile", record = { page = pageId, col = col, row = row } })
						end
					end
				end
				assert(#ops > 0, "Every grid cell already has a tile")
				self.c:execute(ops, "Create grid tiles")
			end)
		end)
	end
	function E:replaceDialog(from)
		local doc = assert(self.c:doc(), "Create a map first")
		if not from then
			local selected = self.c.selection
			from = selected.library
			if not from and selected.nodes[1] then
				local node = doc.map.tree[selected.nodes[1]]
				if node.kind == "object" then
					local art = doc.tileObjects[node.id].states[doc.tileObjects[node.id].state].art
					if art.kind == "slice" then
						from = { kind = "slice", id = art.slice }
					end
				end
			end
			if not from and selected.cells then
				for _, layerId in ipairs(CellSelection.layers(doc, selected.cells)) do
					for _, key in ipairs(U.keys(selected.cells[layerId])) do
						local ref = doc.map.layers[layerId].tiles[key]
						if ref then
							from = { kind = "tile", id = ref.definitionId }
							break
						end
					end
					if from then
						break
					end
				end
			end
		end
		assert(from and (from.kind == "slice" or from.kind == "tile"), "Choose a slice or painted tile to replace")
		local sourceId = from.id
		local destination = sourceId
		local scope = if self.c.selection.cells or #self.c.selection.nodes > 0 then "selection" else "map"
		form(self, "Replace artwork", function(f)
			f:choice("From", sourceId, Browser.choices(self, from.kind, true, true), function(v)
				sourceId = v
			end)
			f:choice("To", destination, Browser.choices(self, from.kind), function(v)
				destination = v
			end)
			local scopes = {
				{ value = "selection", label = "Selection" },
				{ value = "subtree", label = "Selected folder / layer" },
				{ value = "map", label = "This map" },
			}
			if self.c.mode == "Edit" then
				table.insert(scopes, { value = "project", label = "Every map" })
			end
			f:choice("Where", scope, scopes, function(v)
				scope = v
			end)
			f:action("Review replacements", function(_, close)
				local op = {
					kind = "replaceArtwork",
					from = { kind = from.kind, id = sourceId },
					to = { kind = from.kind, id = destination },
					scope = scope,
					mapId = if scope ~= "project" then doc.id else nil,
				}
				if scope == "subtree" or scope == "selection" then
					if from.kind == "tile" and self.c.selection.cells and scope == "selection" then
						op.cells = {}
						for layerId, keys in pairs(self.c.selection.cells) do
							op.cells[layerId] = U.keys(keys)
						end
					else
						op.keys = U.copy(self.c.selection.nodes)
					end
				end
				close()
				self.c:execute({ op }, "Replace artwork")
			end)
		end)
	end
	local function removalRows(report)
		local rows, seen = {}, {}
		local function append(items, live)
			for _, row in ipairs(items or {}) do
				local key = U.encode(row)
				if not seen[key] then
					seen[key] = true
					table.insert(rows, { row = row, live = live })
				end
			end
		end
		append(report.removed)
		-- Dress's live dependencies can differ from its authoring overlay.
		if report.live then
			append(report.live.removed, true)
		end
		return rows
	end
	function E:reviewDeletion(plan)
		local report, rows = plan.report, {}
		local kinds = {
			object = "Object",
			folder = "Folder",
			layer = "Tile layer",
			collider = "Collider",
			reference = "Reference image",
			exit = "Exit",
			binding = "Behavior",
		}
		for _, item in ipairs(removalRows(report)) do
			local row = item.row
			local label = (kinds[row.kind] or row.kind) .. " · " .. (row.name or row.id)
			if row.kind == "exit" then
				label ..= " → " .. (row.targetName or row.targetMap)
			end
			table.insert(rows, (if item.live then "Live game: " else "") .. label)
		end
		local page = 1
		form(self, "Delete selection?", function(f)
			f:label("Delete these layers and their linked exits or behaviors?", 40)
			f:label("Destination maps and Library artwork will be kept.", 40)
			for i = (page - 1) * 30 + 1, math.min(#rows, page * 30) do
				f:label(rows[i], 48)
			end
			if page > 1 then
				f:action("Previous", function(show)
					page -= 1
					show()
				end)
			end
			if page * 30 < #rows then
				f:action("More", function(show)
					page += 1
					show()
				end)
			end
			f:action("Cancel", function(_, close)
				close()
			end)
			f:save("Delete · one Undo step", function()
				self.c:commit(plan, report.digest)
			end)
		end, 560, 420)
	end
	function E:reviewChanges(plan)
		if plan.report.deletion then
			return self:reviewDeletion(plan)
		end
		local page = 1
		local report = plan.report
		local removed = removalRows(report)
		local details = {}
		local function add(summary, value)
			table.insert(details, { summary = summary, value = value })
		end
		local function effects(row)
			local changed = {}
			for _, effect in ipairs({
				{ "collisionChanged", "collision contribution" },
				{ "deckChanged", "deck" },
				{ "sortChanged", "depth" },
				{ "transformChanged", "transform" },
				{ "animationChanged", "animation" },
			}) do
				if row[effect[1]] then
					table.insert(changed, effect[2])
				end
			end
			if
				row.before
				and row.after
				and (
					not U.equal(row.before.pixels, row.after.pixels)
					or not U.equal(row.before.pivot, row.after.pivot)
					or not U.equal(row.before.size, row.after.size)
				)
			then
				table.insert(changed, "art geometry")
			end
			if row.after and row.after.outsideMap then
				table.insert(changed, "collision outside map")
			end
			return if #changed > 0 then " · changes: " .. table.concat(changed, ", ") else ""
		end
		for _, row in ipairs(report.discarded or {}) do
			add(
				string.format(
					"%s · cell %s: remove %s from %s%s%s",
					row.mapId or "",
					row.cell,
					row.reference.definitionId,
					row.layerId,
					if row.pixelLoss then " · visible pixels may be lost" else "",
					effects(row)
				),
				row
			)
		end
		for _, item in ipairs(removed) do
			local row = item.row
			add((if item.live then "Live game: " else "") .. "Remove " .. row.kind .. " " .. (row.name or row.id), row)
		end
		for _, row in ipairs(report.notes or {}) do
			if type(row) == "string" then
				add(row)
			else
				add(
					(row.mapId or "")
						.. " · "
						.. (row.objectId and "instance " .. row.objectId .. " / " .. row.state or "layer " .. (row.layerId or "") .. " / cell " .. (row.cell or ""))
						.. (if row.inactive then " (inactive state)" else "")
						.. effects(row),
					row
				)
			end
		end
		for _, row in ipairs(report.excluded or {}) do
			add("Shared dependency kept · " .. row.kind .. " " .. row.id, row)
		end
		local show
		show = form(self, "Review changes", function(f)
			f:label(
				string.format(
					"%d replacements · %d discarded cells · %d removed rows",
					report.replaced or 0,
					#(report.discarded or {}),
					#removed
				),
				36
			)
			f:label(
				"A changed collision contribution may be covered by another shape. Details include the complete before and after values.",
				48
			)
			for i = (page - 1) * 30 + 1, math.min(#details, page * 30) do
				local row = details[i]
				f:label(row.summary, 74)
				if row.value then
					f:action("Details " .. i, function()
						self:showValues("Change details", { { label = row.summary, value = row.value } }, show)
					end)
				end
			end
			if page > 1 then
				f:action("Previous details", function(show)
					page -= 1
					show()
				end)
			end
			if page * 30 < #details then
				f:action("More details", function(show)
					page += 1
					show()
				end)
			end
			f:save("Apply · one Undo step", function()
				self.c:commit(plan, report.digest)
			end)
		end, 800, 700)
	end
end
return W
