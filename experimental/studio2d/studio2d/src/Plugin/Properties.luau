--# selene: allow(shadowing)
-- The Properties panel: the facts of the selected Library item or placed copy, and Collision mode.
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local T = require(S.Transform)
local Tree = require(S.Tree)
local Library = require(S.Library)
local Facts = require(S.Facts)
local CanvasTools = require(script.Parent.CanvasTools)
local CellSelection = require(script.Parent.CellSelection)
local InstanceCollision = require(script.Parent.InstanceCollision)
local PageCuts = require(script.Parent.PageCuts)
local ImportView = require(script.Parent.ImportView)
local LibraryGroups = require(script.Parent.LibraryGroups)
local Properties = {}
function Properties.extend(E, ui)
	function E:organizeButton(rows)
		local targets = LibraryGroups.targets(self.c.project.library, self.c:doc(), self.c.selection)
		if self.c.mode == "Edit" and #targets > 0 then
			rows:button("Organize artwork…", function()
				LibraryGroups.open(self)
			end)
		end
	end
	function E:properties()
		ui.clear(self.props)
		local doc = self.c:doc()
		local selection = self.c.selection
		local rows = self:rows(self.props)
		local function label(value, height)
			rows:label(value, height)
		end
		local function heading(value)
			rows:heading(value)
		end
		local function field(name, value, callback)
			rows:field(name, value, callback)
		end
		local function numeric(name, value, callback)
			rows:numeric(name, value, callback)
		end
		local function choice(name, value, values, callback)
			rows:choice(name, value, values, callback)
		end
		local function button(name, callback, active)
			rows:button(name, callback, active)
		end
		local function toggle(name, value, callback)
			rows:toggle(name, value, callback)
		end
		if self.c.outside then
			heading("Project changed outside Studio2D")
			label(self.c.outside.message, 150)
			button("Review…", function()
				self:outsideDialog(self.c.outside)
			end)
			if not self.c.problem then
				return
			end
		end
		if self.c.problem then
			heading("Project needs attention")
			label(self.c.problem, 130)
			button("Recovery…", function()
				self:recoveryDialog()
			end)
			return
		end
		if selection.library then
			self:libraryInspector(rows, selection.library)
			return
		end
		if not doc then
			heading("Start a map")
			label("Import artwork at any time. Maps share one Library.", 52)
			button("New map…", function()
				self:newMapDialog()
			end)
			return
		end
		local index = Tree.index(doc)
		local key = (selection.nodes or {})[1]
		local n = key and doc.map.tree[key]
		local function name(node)
			if node.kind == "object" then
				return doc.tileObjects[node.id].name
			elseif node.kind == "folder" then
				return node.name
			end
			local store = ({ layer = "layers", collider = "collision", reference = "referenceImages" })[node.kind]
			return doc.map[store][node.id].name or node.kind
		end
		local breadcrumb = { doc.map.name }
		local ancestors = {}
		local at = key
		while at do
			table.insert(ancestors, 1, name(doc.map.tree[at]))
			at = doc.map.tree[at].parent
		end
		for _, part in ipairs(ancestors) do
			table.insert(breadcrumb, part)
		end
		label(table.concat(breadcrumb, " › "), 42)
		if selection.collision or n and n.kind == "collider" then
			self:collisionInspector(rows, doc, selection)
			self:codeMode(rows, doc, selection)
			return
		end
		if selection.cells then
			local cells = selection.cells
			heading("Painted selection")
			label(CellSelection.count(cells) .. " cells on " .. U.count(cells) .. " layer(s)")
			button("Fill selection", function()
				self:fillSelection()
			end)
			button("Erase selection", function()
				self:delete()
			end)
			button("Replace artwork…", function()
				self:replaceDialog()
			end)
			button("Copy", function()
				self:copyCells(false)
			end)
			button("Cut", function()
				self:copyCells(true)
			end)
			button("Rotate 90°", function()
				self:cellAction({ turns = 1 })
			end)
			button("Flip horizontal", function()
				self:cellAction({ flipX = true })
			end)
			button("Flip vertical", function()
				self:cellAction({ flipY = true })
			end)
			button("Layer via copy", function()
				self:cellAction({ copy = true, newLayerName = "Selection copy" })
			end)
			button("Layer via cut", function()
				self:cellAction({ newLayerName = "Selection" })
			end)
			if self.c.mode == "Edit" then
				button("Save Library pattern…", function()
					self:savePattern()
				end)
			end
			self:organizeButton(rows)
			local occupied = {}
			local first
			for _, layerId in ipairs(CellSelection.layers(doc, cells)) do
				local keys = {}
				for _, cellKey in ipairs(U.keys(cells[layerId])) do
					local ref = doc.map.layers[layerId].tiles[cellKey]
					if ref then
						first = first or ref
						table.insert(keys, cellKey)
					end
				end
				if #keys > 0 then
					occupied[layerId] = keys
				end
			end
			if first then
				button("Tile definition…", function()
					self.c:select({ nodes = {}, library = { kind = "tile", id = first.definitionId } })
				end)
				if doc.map.view == "side" then
					choice(
						"Cell collision",
						first.collision or "inherit",
						{ "inherit", "none", "solid", "platform", "ladder" },
						function(v)
							local ops = {}
							for _, layerId in ipairs(U.keys(occupied)) do
								table.insert(ops, {
									kind = "setCellCollision",
									mapId = doc.id,
									layerId = layerId,
									keys = occupied[layerId],
									collision = if v ~= "inherit" then v else nil,
									clear = if v == "inherit" then true else nil,
								})
							end
							self.c:execute(ops, "Edit selected collision")
						end
					)
				end
			end
			self:codeMode(rows, doc, selection)
			return
		end
		if #(selection.nodes or {}) > 1 then
			heading(#selection.nodes .. " selected layers")
			for _, item in ipairs({
				{
					"Group",
					function()
						self:group()
					end,
				},
				{
					"Duplicate",
					function()
						self:duplicate()
					end,
				},
				{
					"Replace…",
					function()
						self:replaceDialog()
					end,
				},
				{
					"Merge tile layers…",
					function()
						self:merge()
					end,
				},
				{
					"Move into…",
					function()
						self:parentDialog()
					end,
				},
				{
					"Delete",
					function()
						self:delete()
					end,
				},
			}) do
				button(item[1], item[2])
			end
			self:organizeButton(rows)
			self:codeMode(rows, doc, selection)
			return
		end
		if n then
			heading(name(n))
			if index.locked[key] then
				label("This layer or a parent is locked. Unlock it in Layers before editing.", 55)
			end
			if not n.world then
				label("Draw band: " .. ({ "Ground", "World", "Foreground" })[index.band[key] + 1], 26)
				button("Change draw band…", function()
					self:bandDialog(key)
				end)
			end
		end
		if n and n.kind == "object" then
			self:instanceInspector(rows, doc, doc.tileObjects[n.id])
		elseif n and n.kind == "layer" then
			local layer = doc.map.layers[n.id]
			local function patch(values)
				self.c:execute({ { kind = "setLayer", mapId = doc.id, id = n.id, patch = values } }, "Edit tile layer")
			end
			field("Name", layer.name, function(v)
				patch({ name = v })
			end)
			numeric("Opacity", layer.opacity or 1, function(v)
				patch({ opacity = v })
			end)
			numeric("Parallax", layer.parallax or 1, function(v)
				patch({ parallax = v })
			end)
			button("Tags and properties…", function()
				self:dataDialog(layer.name, layer, function(tags, properties)
					patch({ tags = tags, properties = properties })
				end)
			end)
			button("Paint on this layer", function()
				self.layerId = n.id
				self.c.tool = "paint"
				self:refresh()
			end)
		elseif n and n.kind == "folder" then
			local function patch(values, clear)
				self.c:execute(
					{ { kind = "setNode", mapId = doc.id, key = key, patch = values, clear = clear } },
					"Edit folder"
				)
			end
			field("Name", n.name, function(v)
				patch({ name = v })
			end)
			local ancestor = n.parent
			local nested = false
			while ancestor do
				local parent = doc.map.tree[ancestor]
				nested = nested or parent.together ~= nil
				ancestor = parent.parent
			end
			if doc.map.view == "top" and index.band[key] == 1 and not n.world and not nested then
				toggle("Render together", n.together ~= nil, function(v)
					patch(if v then { together = {} } else {}, if v then nil else { "together" })
				end)
				if n.together then
					choice(
						"Base",
						if n.together.anchorV then "fixed" else "lowest",
						{ { value = "lowest", label = "Lowest child base" }, { value = "fixed", label = "Fixed row" } },
						function(v)
							patch({ together = if v == "fixed" then { anchorV = doc.map.length / 2 } else {} })
						end
					)
					if n.together.anchorV then
						numeric("Fixed base row", n.together.anchorV, function(v)
							patch({ together = { anchorV = v } })
						end)
					end
				end
			end
		elseif n and n.kind == "reference" then
			local reference = doc.map.referenceImages[n.id]
			local function change(k, v)
				local record = U.copy(reference)
				record[k] = v
				self.c:execute(
					{ { kind = "setReferenceImage", mapId = doc.id, id = n.id, record = record } },
					"Edit reference image"
				)
			end
			label("Reference image · editor only")
			for _, fieldName in ipairs({ "x", "y", "scale", "rotation", "opacity" }) do
				numeric(
					fieldName,
					reference[fieldName] or (if fieldName == "scale" or fieldName == "opacity" then 1 else 0),
					function(v)
						change(fieldName, v)
					end
				)
			end
			button("Choose artwork…", function()
				self:pickLibrary("slice", function(v)
					change("slice", v)
				end, reference.slice)
			end)
		else
			heading("Map properties")
			local function patch(values)
				self.c:execute({ { kind = "setMap", mapId = doc.id, patch = values } }, "Edit map")
			end
			field("Name", doc.map.name, function(v)
				patch({ name = v })
			end)
			numeric("Width (cells)", doc.map.width, function(v)
				patch({ width = v })
			end)
			numeric("Height (cells)", doc.map.length, function(v)
				patch({ length = v })
			end)
			numeric("Cell pixels", doc.map.cellSize, function(v)
				patch({ cellSize = v })
			end)
			choice(
				"View",
				doc.map.view,
				{ { value = "top", label = "Top-down" }, { value = "side", label = "Side view" } },
				function(v)
					self:changeView(v)
				end
			)
			numeric("Camera height", (doc.map.camera or self.c.project.camera or {}).cellsHigh or 19, function(v)
				patch({ camera = { cellsHigh = v } })
			end)
			button("Spawns and exits…", function()
				self:playDataDialog()
			end)
			if doc.map.view == "side" then
				button("Movement…", function()
					self:movementDialog()
				end)
			end
			button("Map properties…", function()
				self:mapPropertiesDialog()
			end)
			if self.c.mode == "Edit" then
				button("Walk preview (P)", function()
					self:walkPreview()
				end)
			end
		end
		if not (n and n.kind == "object") then
			self:codeMode(rows, doc, selection)
		end
	end
	-- One column of Properties rows, laid out from the top.
	function E:rows(parent)
		local editor = self
		local rows = { y = 0 }
		function rows:label(value, height)
			local text = ui.text(parent, value, UDim2.fromOffset(10, self.y), UDim2.new(1, -20, 0, height or 38), 14)
			text.TextWrapped = true
			text.TextYAlignment = Enum.TextYAlignment.Top
			text.TextColor3 = ui.color.muted
			self.y += height or 38
			return text
		end
		function rows:heading(value)
			self.y = editor:heading(parent, value, self.y)
		end
		function rows:field(name, value, callback)
			self.y = editor:field(parent, name, value, self.y, callback)
		end
		function rows:numeric(name, value, callback)
			self:field(name, value, function(v)
				local n = tonumber(v)
				assert(U.finite(n), "Enter a number for " .. name)
				callback(n)
			end)
		end
		function rows:choice(name, value, values, callback)
			self.y = editor:choice(parent, name, value, values, self.y, callback)
		end
		function rows:button(name, callback, active, icon)
			self.y = editor:sectionButton(parent, name, self.y, callback, active, icon)
		end
		function rows:toggle(name, value, callback)
			self.y = editor:toggle(parent, name, value, self.y, callback)
		end
		-- A value button with an optional drawn mark, and an optional action button at the right of the same line.
		function rows:value(name, caption, callback, action, icon)
			ui.text(parent, name, UDim2.fromOffset(10, self.y), UDim2.new(0.44, -10, 0, 26), 14).TextColor3 =
				ui.color.muted
			local pos, size = UDim2.new(0.44, 0, 0, self.y), UDim2.new(0.56, if action then -72 else -10, 0, 26)
			if icon then
				editor:markedButton(parent, caption, icon, pos, size, callback)
			else
				editor:button(parent, caption, pos, size, callback)
			end
			if action then
				editor:button(parent, action[1], UDim2.new(1, -66, 0, self.y), UDim2.fromOffset(56, 26), action[2])
			end
			self.y += 32
		end
		return rows
	end
	-- A Library definition, how many placed copies use it, and its facts in task order.
	function E:libraryInspector(rows, selected)
		local library = self.c.project.library
		local store = Facts.stores[selected.kind]
		local record = store and library[store][selected.id]
		local reach = if record and (selected.kind == "slice" or selected.kind == "character")
			then InstanceCollision.reach(self.c.project, selected)
			else nil
		if selected.kind == "player" then
			rows:heading("Player")
			rows:label("Library player settings", 26)
		elseif record then
			rows:heading(record.name or selected.id)
			rows:label(
				"Library "
					.. ({
						page = "page",
						tile = "tile",
						slice = "slice",
						character = "character",
						source = "pattern",
						terrainSet = "terrain set",
					})[selected.kind]
					.. (if reach then " · " .. InstanceCollision.uses(reach, self.c.mode ~= "Edit") else ""),
				40
			)
		end
		local pageId = record and PageCuts.page(library, selected)
		for _, failure in ipairs(if pageId then self.c:imageFailures() else {}) do
			if failure.pageId == pageId then
				rows:label(failure.message, 96).TextColor3 = ui.color.red
			end
		end
		if self.c.mode ~= "Edit" then
			rows:label("Library definitions are shared by every map. Edit them after Stop.", 64)
			return
		end
		if selected.kind == "player" then
			rows:button("Configure Player…", function()
				self:playerDialog()
			end)
			if library.player then
				rows:button("Use diagnostic marker", function()
					self.c:execute({ { kind = "setPlayer", clear = true } }, "Clear Player art")
				end)
			end
			return
		end
		if not record then
			return
		end
		local function facts(values)
			local edits = {}
			for _, name in ipairs(U.keys(values)) do
				table.insert(edits, { path = { name }, value = values[name], ownership = "studio" })
			end
			self.c:execute(
				{ { kind = "setLibraryFacts", ownerKind = selected.kind, id = selected.id, edits = edits } },
				"Edit Library artwork"
			)
		end
		local function fact(name, value)
			facts({ [name] = U.presence(value) })
		end
		rows:field("Name", record.name or "", function(v)
			fact("name", v)
		end)
		if record.removed then
			rows:label("Removed from source · existing uses show a placeholder.", 52)
		end
		if selected.kind == "page" then
			rows:label(record.width .. " × " .. record.height .. " pixels")
			rows:button("Binding and grid…", function()
				self:pageDialog(selected.id)
			end)
			rows:button("Edit cuts…", function()
				ImportView.editPage(self, selected.id)
			end)
			rows:button("Create a slice…", function()
				self:sliceDialog(selected.id)
			end)
			rows:button("Create tiles from grid…", function()
				self:tileGridDialog(selected.id)
			end)
		elseif selected.kind == "source" then
			rows:label(record.width .. " × " .. record.length .. " cells · " .. U.count(record.cells) .. " painted")
			rows:button("Paint this pattern", function()
				self.brush = U.copy(selected)
				self:setTool("paint")
			end)
		elseif selected.kind == "terrainSet" then
			rows:label((if record.mode == "blob" then "47" else "16") .. " neighbor variants")
			rows:button("Edit variants…", function()
				self:terrainDialog(selected.id)
			end)
			rows:button("Paint this terrain", function()
				self.brush = U.copy(selected)
				self:setTool("paint")
			end)
		else
			if selected.kind ~= "character" then
				rows:choice("Kind", record.kind or (if selected.kind == "tile" then "ground" else "prop"), {
					{ value = "prop", label = "Prop" },
					{ value = "decor", label = "Decor" },
					{ value = "wall", label = "Wall" },
					{ value = "ground", label = "Ground" },
				}, function(v)
					fact("kind", v)
				end)
			end
			rows:heading("Collision")
			local art = if selected.kind == "character"
				then { kind = "character", sprite = selected.id, clip = "" }
				else { kind = "slice", slice = selected.id }
			local probe = { state = "probe", states = { probe = { art = art } } }
			local default = "Default for kind"
			if not record.collision then
				-- The side view resolves the kind without building a pixel base.
				local kind = if selected.kind == "tile"
					then Library.tileCollisionKind(record, nil)
					else Library.collision(library, probe, "side").kind
				default = "Default (" .. kind .. ")"
			end
			rows:choice("Collision", record.collision or "inherit", {
				{ value = "inherit", label = default },
				{ value = "none", label = "None" },
				{ value = "solid", label = "Solid" },
				{ value = "platform", label = "Platform" },
				{ value = "ladder", label = "Ladder" },
			}, function(v)
				fact("collision", if v == "inherit" then nil else v)
			end)
			local shapes = if selected.kind == "tile" then record.shapes else record.hit
			rows:value(
				"Shapes",
				(if shapes then #shapes .. (if #shapes == 1 then " shape" else " shapes") else "From the art") .. " ›",
				function()
					self:shapeDialog(selected)
				end
			)
			local doc = self.c:doc()
			if reach and doc and doc.map.view == "top" and Library.collision(library, probe, "top").needsReview then
				rows:label(InstanceCollision.reviewLabel("definition"), 44)
			end
			if reach and reach.copies > 0 then
				rows:label(InstanceCollision.follows(reach), 40)
				rows:button("Draw on all copies", function()
					self:drawShapes()
				end)
			end
			rows:heading("Placement")
			if selected.kind == "slice" or selected.kind == "character" then
				local pivot = if selected.kind == "character" then record.pivot else Library.pivot(record)
				rows:numeric("Pivot X", pivot.x, function(v)
					fact("pivot", { x = v, y = pivot.y })
				end)
				rows:numeric("Pivot Y", pivot.y, function(v)
					fact("pivot", { x = pivot.x, y = v })
				end)
			end
			if selected.kind ~= "character" then
				local origin = record.sortOrigin
					or (
						if selected.kind == "slice"
							then Library.pivot(record)
							else Library.tileSortOrigin(library, record)
					)
				rows:numeric("Sort origin X", origin.x, function(v)
					fact("sortOrigin", { x = v, y = origin.y })
				end)
				rows:numeric("Sort origin Y", origin.y, function(v)
					fact("sortOrigin", { x = origin.x, y = v })
				end)
			end
			rows:heading("Animation")
			if selected.kind == "character" then
				rows:button("Clips and facings…", function()
					self:characterDialog(selected.id)
				end)
			else
				rows:choice("Playback", record.playback or "always", { "always", "near", "hold" }, function(v)
					fact("playback", v)
				end)
				rows:button("Animation clip…", function()
					self:clipDialog(selected)
				end)
				if record.clip then
					rows:button("Remove animation", function()
						fact("clip", nil)
					end)
				end
			end
			rows:heading("Artwork")
			rows:button("Tags and properties…", function()
				self:dataDialog("Library facts", record, function(tags, properties)
					facts({ tags = U.presence(tags), properties = U.presence(properties) })
				end)
			end)
			self:organizeButton(rows)
			if pageId then
				rows:button("Edit cuts…", function()
					ImportView.editPage(self, pageId, if selected.kind == "slice" then selected.id else nil)
				end)
				rows:button("Select page", function()
					require(script.Parent.LibraryView).select(self, { kind = "page", id = pageId })
				end)
			end
			if selected.kind == "tile" then
				rows:button("New terrain set…", function()
					self:terrainDialog(nil, selected.id)
				end)
			elseif selected.kind == "slice" then
				rows:button("New character…", function()
					self:characterDialog(nil, selected.id)
				end)
			end
		end
		if not self:more(rows) then
			return
		end
		local reset = {}
		local seen = {}
		for pin in pairs(library.overrides) do
			local path = Facts.parse(pin)
			if path[1] == selected.kind and path[2] == selected.id and not seen[path[3]] then
				local key = Facts.key(selected.kind, selected.id, { path[3] })
				local owned = false
				for _, source in pairs(library.imports) do
					for base in pairs(source.base) do
						if Facts.prefix(key, base) then
							owned = true
							break
						end
					end
				end
				if owned then
					table.insert(reset, { path = { path[3] }, ownership = "file" })
					seen[path[3]] = true
				end
			end
		end
		if #reset > 0 then
			rows:button("Restore overridden file values", function()
				self.c:execute(
					{ { kind = "setLibraryFacts", ownerKind = selected.kind, id = selected.id, edits = reset } },
					"Use file values"
				)
			end)
		end
		rows:button("Artwork actions…", function()
			self:libraryActions(selected)
		end)
	end
	function E:collisionInspector(rows, doc, selection)
		local target = CanvasTools.target(self.c.project, doc, selection, true)
		if not target then
			rows:label("This collision is locked. Unlock its layer to edit.")
			return
		end
		if target.kind == "hit" then
			rows:heading("Collision · " .. target.object.name)
			if not InstanceCollision.source(target.object).instance then
				rows:label(
					"Edits change this copy only. Apply to all copies then changes every copy that follows the Library.",
					60
				)
			end
		else
			rows:heading("Collider")
			local col = target.collider
			local function edit(values)
				local record = U.copy(col)
				for k, v in pairs(values) do
					record[k] = v
				end
				self.c:execute(
					{ { kind = "setCollider", mapId = doc.id, id = col.id, record = record } },
					"Edit collider"
				)
			end
			rows:field("Name", col.name or "", function(v)
				edit({ name = v })
			end)
			rows:choice("Kind", col.kind, { "block", "open" }, function(v)
				edit({ kind = v })
			end)
			rows:toggle("Enabled", col.enabled ~= false, function(v)
				edit({ enabled = v })
			end)
		end
		local g = target.shape
		local function change(values)
			local shape = U.copy(g)
			for k, v in pairs(values) do
				shape[k] = v
			end
			self.c:execute({ CanvasTools.shapeCommand(target, shape) }, "Edit collision shape")
		end
		rows:numeric("World X", g.x, function(v)
			change({ x = v })
		end)
		rows:numeric("World Y", g.y, function(v)
			change({ y = v })
		end)
		if g.shape == "circle" then
			rows:numeric("Radius", g.r, function(v)
				change({ r = v })
			end)
		else
			rows:numeric("Width", g.w, function(v)
				change({ w = v })
			end)
			rows:numeric("Height", g.h, function(v)
				change({ h = v })
			end)
			rows:numeric("Rotation", g.rotation or 0, function(v)
				change({ rotation = U.rotation(v) })
			end)
		end
		if target.kind == "hit" and #target.choice.shapes < 4 then
			rows:button("Draw on this copy", function()
				self:drawShapes()
			end)
		end
		rows:button("Delete shape", function()
			self:delete()
		end)
		if target.kind == "hit" then
			self:collisionScope(rows, doc, target.object)
		end
	end
	-- Where a copy's collision comes from, how many copies follow its definition, and both scopes.
	function E:collisionScope(rows, doc, object)
		if Library.collision(self.c.project.library, object, doc.map.view).needsReview then
			rows:label(InstanceCollision.reviewLabel("copy"), 44)
		end
		local source = InstanceCollision.source(object)
		local reach = InstanceCollision.reach(self.c.project, InstanceCollision.definition(object))
		local where = if source.instance
			then "This copy has its own collision."
			elseif source.state then "Its state “" .. object.state .. "” sets its collision."
			else "This copy follows the Library."
		rows:label(
			where
				.. " "
				.. InstanceCollision.uses(reach, self.c.mode ~= "Edit")
				.. ": "
				.. InstanceCollision.follows(reach),
			64
		)
		if not source.instance then
			return
		end
		if InstanceCollision.canApply(object) then
			if self.c.mode == "Edit" then
				rows:button("Apply to all copies", function()
					self.c:execute(
						InstanceCollision.applyToAll(self.c.project, doc, object),
						"Apply collision to all copies"
					)
				end)
			else
				rows:label("Apply to all copies after Stop.", 26)
			end
		elseif not source.state then
			rows:label(
				"Apply to all copies needs every state of this copy to show this artwork and set no collision.",
				44
			)
		end
		rows:button(if source.state then "Use state collision" else "Use Library collision", function()
			self.c:execute({ InstanceCollision.useLibrary(doc, object) }, "Use Library collision")
			self.c:select({ nodes = { "object/" .. object.id } })
		end)
	end
	-- A placed copy's facts in task order. Rare facts wait behind More.
	function E:instanceInspector(rows, doc, object)
		local function patch(values, clear)
			self.c:execute(
				{ { kind = "setInstance", mapId = doc.id, id = object.id, patch = values, clear = clear } },
				"Edit " .. object.name
			)
		end
		local function transform(values)
			values.kind = "setObjectTransform"
			values.mapId = doc.id
			values.id = object.id
			self.c:execute({ values }, "Transform " .. object.name)
		end
		rows:field("Name", object.name, function(v)
			patch({ name = v })
		end)
		local definition = InstanceCollision.definition(object)
		local owner = Library.owner(self.c.project.library, object)
		rows:value("Artwork", (owner.name or definition.id) .. " ›", function()
			self.c:select({ nodes = {}, library = definition })
		end)
		rows:button("Replace artwork…", function()
			self:replaceDialog()
		end)
		local directions = { up = true, down = true, left = true, right = true }
		local character = false
		for _, state in pairs(object.states) do
			if state.art.kind == "character" then
				character = true
				local clip = self.c.project.library.characters[state.art.sprite].clips[state.art.clip]
				for facing in pairs(directions) do
					if not clip.facings[facing] then
						directions[facing] = nil
					end
				end
			end
		end
		if character then
			rows:choice(
				"Facing",
				object.facing or (if doc.map.view == "side" then "right" else "down"),
				U.keys(directions),
				function(v)
					patch({ facing = v })
				end
			)
		end
		rows:heading("Transform")
		local x, yy = T.anchor(object, doc.map.cellSize)
		rows:numeric("X (pixels)", x, function(v)
			transform({ x = v })
		end)
		rows:numeric("Y (pixels)", yy, function(v)
			transform({ y = v })
		end)
		rows:numeric("Rotation", object.rotation or 0, function(v)
			transform({ rotation = v })
		end)
		rows:numeric("Scale", object.scale or 1, function(v)
			transform({ scale = v })
		end)
		if doc.map.view == "top" then
			rows:numeric("Depth offset", object.zOffset or 0, function(v)
				transform({ zOffset = v })
			end)
		else
			rows:label("Side collision stays at the cell anchor while artwork moves.", 48)
		end
		rows:toggle("Flip horizontal", object.flipX == true, function(v)
			transform({ flipX = v })
		end)
		rows:toggle("Flip vertical", object.flipY == true, function(v)
			transform({ flipY = v })
		end)
		rows:heading("Collision")
		local mode = object.collision and object.collision.mode or "inherit"
		rows:value("Collision", ({ inherit = "Library", on = "On", off = "Off" })[mode], function()
			self:choose(
				"Collision",
				{
					{ value = "inherit", label = "Library" },
					{ value = "on", label = "On for this copy" },
					{ value = "off", label = "Off for this copy" },
				},
				mode,
				function(v)
					patch(
						if v == "inherit" then {} else { collision = { mode = v } },
						if v == "inherit" then { "collision" } else nil
					)
				end
			)
		end, {
			"Edit",
			function()
				self:editCollision(object)
			end,
		}, "down")
		self:collisionScope(rows, doc, object)
		rows:heading("Gameplay")
		rows:choice("Initial state", object.state, U.keys(object.states), function(v)
			self.c:execute({ { kind = "setState", mapId = doc.id, id = object.id, state = v } }, "Edit initial state")
		end)
		rows:button("States…", function()
			self:stateDialog(object)
		end)
		rows:button("Code hookup…", function()
			self:codeDialog(object)
		end)
		rows:button("Add exit…", function()
			self:exitDialog(object)
		end)
		rows:button("Tags and properties…", function()
			self:dataDialog(object.name, object, function(tags, props)
				patch({ tags = tags, properties = props })
			end)
		end)
		self:organizeButton(rows)
		self:codeMode(rows, doc, self.c.selection)
		if self.code then
			rows:field("Key", object.key, function(v)
				patch({ key = v })
			end)
			rows:label("ID: " .. object.id, 28)
		end
		if self:more(rows) then
			rows:toggle("Lock movement", object.lockMove == true, function(v)
				patch({ lockMove = v })
			end)
			rows:toggle("Hidden at game start", object.hidden == true, function(v)
				patch({ hidden = v })
			end)
			rows:button("Collision details…", function()
				self:instanceCollisionDialog(object)
			end)
		end
	end
	-- Edit on a copy's Collision line turns on Collision mode with the copy's first shape selected.
	function E:editCollision(object)
		self.collisionMode = "select"
		self:setCollision(true)
		local doc = self.c:doc()
		local hit = Library.collision(self.c.project.library, object, "top")
		if doc.map.view == "top" and hit.enabled and hit.shapes then
			self.c:select({ nodes = {}, collision = { objectId = object.id, index = 1 } })
		end
	end
	-- Collision mode, drawing on the selection: this copy, or every copy of the selected Library item.
	function E:drawShapes()
		self.collisionMode = "shape"
		self:setCollision(true)
	end
	-- The closed More group for rare facts: its button, and whether it is open.
	function E:more(rows)
		rows:button("More", function()
			self.moreOpen = not self.moreOpen
			self:properties()
		end, nil, if self.moreOpen then "down" else "right")
		return self.moreOpen == true
	end
	-- Code mode closes a selection's facts.
	function E:codeMode(rows, doc, selection)
		rows:toggle("Code mode", self.code == true, function(v)
			self.code = v
			self:refresh()
		end)
		if not self.code then
			return
		end
		for _, nodeKey in ipairs(Tree.descendants(doc, selection.nodes or {}, true)) do
			if doc.map.tree[nodeKey].kind == "object" then
				rows:button("Copy brief for an agent…", function()
					self:codeBrief()
				end)
				return
			end
		end
		rows:label("Select an instance to prepare a behavior brief.", 48)
	end
end
return Properties
