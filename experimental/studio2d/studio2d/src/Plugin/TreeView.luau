-- The Layers panel: the tree of a map's layers under the band headings, with its tabs, selection,
-- folding and drag to reorder.
local HttpService = game:GetService("HttpService")

local S = script.Parent.Parent.Shared
local U = require(S.Util)
local Tree = require(S.Tree)
local Browser = require(script.Parent.LibraryView)
local Library = require(S.Library)
local View = {}
function View.placement(doc, selectedKey)
	local index = Tree.index(doc)
	local n = selectedKey and doc.map.tree[selectedKey]
	if not n then
		return nil, index.world
	end
	if n.world then
		return selectedKey, nil
	end
	-- Tile layers cannot be children of an instance; insert beside its subtree.
	while n.parent and doc.map.tree[n.parent].kind == "object" do
		selectedKey = n.parent
		n = doc.map.tree[selectedKey]
	end
	local siblings = index.children[n.parent or ""]
	return n.parent, siblings[table.find(siblings, selectedKey) + 1]
end
-- The tab that shows a layer in Layers; nil for a folder, which every tab shows.
function View.tab(doc, key)
	local n = doc.map.tree[key]
	if n.kind == "layer" then
		return "Terrain"
	elseif n.kind == "object" then
		local object = doc.tileObjects[n.id]
		return if object.states[object.state].art.kind == "character" then "Characters" else "Objects"
	elseif n.kind == "collider" or n.kind == "reference" then
		return "Objects"
	end
	return nil
end
-- The tab that shows a selection. Cells are Terrain. A folder keeps the tab, and so does a
-- mixed selection when the tab shows one of its layers; otherwise the last selected layer decides.
function View.selectionTab(doc, selection, current)
	if selection.cells then
		return "Terrain"
	end
	local last
	for _, key in ipairs(selection.nodes or {}) do
		local tab = View.tab(doc, key)
		if tab == current then
			return current
		end
		last = tab or last
	end
	return last or current
end
-- A selection switches both tabs to its kind, and Layers opens, for this session only, the folders
-- that hold the last selected layer that the tab shows. Returns true when the tab changed.
function View.follow(e)
	local doc = e.c:doc()
	if not doc then
		return false
	end
	local tab = View.selectionTab(doc, e.c.selection, e.c.tab)
	local changed = tab ~= e.c.tab
	if changed then
		e.c.tab = tab
		e.browserPage = 1
	end
	e.revealKey = nil
	for _, key in ipairs(e.c.selection.nodes or {}) do
		local shown = View.tab(doc, key)
		if not doc.map.tree[key].world and (shown == nil or shown == tab) then
			e.revealKey = key
		end
	end
	local opened = e.revealed[doc.id] or {}
	e.revealed[doc.id] = opened
	local parent = e.revealKey and doc.map.tree[e.revealKey].parent
	while parent do
		if doc.map.tree[parent].collapsed then
			opened[parent] = true
		end
		parent = doc.map.tree[parent].parent
	end
	return changed
end
-- One switch for the painting column's tabs and Layers' tabs. Choosing a tab clears the
-- selection, so no tab hides a selected layer.
function View.showTab(e, tab)
	e.c.tab = tab
	e.browserPage = 1
	e.c:select({ nodes = {} })
	e:refresh()
end
local function scroll(e)
	local row = e.revealKey and e.treeRows[e.revealKey]
	local logical = e.revealKey and e.treePositions and e.treePositions[e.revealKey]
	e.revealKey = nil
	if not row and not logical then
		return
	end
	local top, height = logical or row.Position.Y.Offset, e.layers.AbsoluteSize.Y
	local at = e.layers.CanvasPosition.Y
	if top < at then
		at = top
	elseif top + 31 > at + height then
		at = top + 31 - height
	end
	e.layers.CanvasPosition = Vector2.new(0, math.max(0, at))
end
-- A new selection recolors the drawn layers. When Layers has not drawn the layer to reveal, it
-- draws Layers again, which opens its folders and scrolls to it.
function View.highlight(e, color)
	if e.revealKey and not (e.treeRows or {})[e.revealKey] then
		e:treePanel()
		return
	end
	local selected = {}
	for _, key in ipairs(e.c.selection.nodes or {}) do
		selected[key] = true
	end
	for key, row in pairs(e.treeRows or {}) do
		row.BackgroundColor3 = if selected[key] then color.active else color.panel
	end
	scroll(e)
end
-- Where layers dropped at a fraction of the target layer's height go: the middle of a folder or
-- instance nests them, the lower half puts them below the target and the upper half above it.
function View.drop(doc, keys, target, fraction)
	local n = doc.map.tree[target]
	if fraction > 0.25 and fraction < 0.75 and (n.kind == "folder" or n.kind == "object") then
		return target, nil
	end
	if fraction >= 0.5 then
		return n.parent, target
	end
	local siblings = Tree.index(doc).children[n.parent or ""]
	local at = table.find(siblings, target)
	local before = siblings[at + 1]
	while before and table.find(keys, before) do
		at += 1
		before = siblings[at + 1]
	end
	return n.parent, before
end
-- Layers shows the bands as headings, not as a World entry. Band 0 is Ground, 1 is World
-- and 2 is Foreground, as in Tree.index. The draw band chooser uses the same words.
local bandNames = { [0] = "Ground", [1] = "World", [2] = "Foreground" }
function View.band(view, band)
	local meaning = if band == 0
		then "under the player"
		elseif band == 2 then "over the player"
		elseif view == "side" then "instances, then the player"
		else "sorted with the player"
	return bandNames[band] .. " · " .. meaning, bandNames[band]
end
-- A drop on a band heading puts the layers at the top of that band.
function View.headingDrop(doc, band)
	local world = Tree.index(doc).world
	if band == 1 then
		return world, nil
	end
	return nil, if band == 0 then world else nil
end
-- The band of layers that a move to (parent, before) puts them in, read before the move.
function View.bandAt(doc, index, parent, before)
	if parent then
		return index.band[parent]
	end
	if not before then
		return 2
	end
	return if doc.map.tree[before].order > doc.map.tree[index.world].order then 2 else 0
end
local function name(doc, n)
	if n.kind == "folder" then
		return n.name
	end
	if n.kind == "object" then
		return doc.tileObjects[n.id].name
	end
	local record = doc.map[({ layer = "layers", collider = "collision", reference = "referenceImages" })[n.kind]][n.id]
	return record.name or n.id
end
function View.draw(e, ui)
	ui.clear(e.layers)
	ui.clear(e.layerActions)
	e.treeRows = {}
	e.treeTargets = {}
	local doc = e.c:doc()
	if not doc then
		return
	end
	local index = Tree.index(doc)
	local selected = {}
	for _, key in ipairs(e.c.selection.nodes or {}) do
		selected[key] = true
	end
	local opened = e.revealed[doc.id] or {}
	local matches = {}
	for _, key in ipairs(index.order) do
		local tab = View.tab(doc, key)
		matches[key] = e.c.tool == "collision" or tab == nil or tab == e.c.tab
	end
	for key, yes in pairs(matches) do
		if yes then
			local parent = doc.map.tree[key].parent
			while parent do
				matches[parent] = true
				parent = doc.map.tree[parent].parent
			end
		end
	end
	-- Keep the complete logical order, but allocate GUI rows only near the viewport.
	local layout, positions = {}, {}
	local function plan(key, depth)
		if not matches[key] then
			return
		end
		positions[key] = #layout * 32
		table.insert(layout, { key = key, depth = depth })
		local n = doc.map.tree[key]
		if not n.collapsed or opened[key] then
			local children = index.children[key] or {}
			for i = #children, 1, -1 do
				plan(children[i], depth + 1)
			end
		end
	end
	local roots = index.children[""] or {}
	local at = table.find(roots, index.world)
	table.insert(layout, { band = 2 })
	for i = #roots, at + 1, -1 do
		plan(roots[i], 0)
	end
	table.insert(layout, { band = 1 })
	local inside = index.children[index.world] or {}
	for i = #inside, 1, -1 do
		plan(inside[i], 0)
	end
	table.insert(layout, { band = 0 })
	for i = at - 1, 1, -1 do
		plan(roots[i], 0)
	end
	e.treePositions = positions
	local wasScrolling = e.treeScrolling
	e.treeScrolling = true
	e.layers.CanvasSize = UDim2.fromOffset(0, #layout * 32)
	-- Scrolling to a selection is resolved before its row is materialized.
	scroll(e)
	e.treeScrolling = wasScrolling
	local low = math.max(0, e.layers.CanvasPosition.Y - 64)
	local high = e.layers.CanvasPosition.Y + e.layers.AbsoluteSize.Y + 64
	if e.layers.AbsoluteSize.Y <= 0 then
		low, high = 0, math.huge
	end
	if not e.treeScrollConnection and e.layers.GetPropertyChangedSignal then
		local function redraw()
			if not e.treeScrolling and not e.destroyed then
				e.treeScrolling = true
				local ok, problem = pcall(function()
					e:treePanel()
				end)
				e.treeScrolling = false
				if not ok then
					warn(problem)
				end
			end
		end
		e.treeScrollConnection = e.layers:GetPropertyChangedSignal("CanvasPosition"):Connect(redraw)
		table.insert(e.connections, e.treeScrollConnection)
		table.insert(e.connections, e.layers:GetPropertyChangedSignal("AbsoluteSize"):Connect(redraw))
	end
	local y = 0
	local function toggles(parent, key, n)
		local shown = n.visible ~= false
		local eye = e:iconButton(
			parent,
			if shown then "eye" else "hidden",
			UDim2.new(1, -56, 0, 3),
			UDim2.fromOffset(24, 25),
			function()
				e.c:execute(
					{ { kind = "setNode", mapId = doc.id, key = key, patch = { visible = not shown } } },
					"Toggle visibility"
				)
			end,
			false,
			if shown then ui.color.text else ui.color.muted
		)
		e:tooltip(eye, "Show artwork · collision is unchanged")
		local lock = e:iconButton(
			parent,
			if n.locked then "lock" else "unlock",
			UDim2.new(1, -28, 0, 3),
			UDim2.fromOffset(24, 25),
			function()
				e.c:execute(
					{ { kind = "setNode", mapId = doc.id, key = key, patch = { locked = not n.locked } } },
					"Toggle lock"
				)
			end,
			false,
			if n.locked then ui.color.text else ui.color.muted
		)
		e:tooltip(lock, "Lock this layer and the layers inside it")
	end
	-- A band heading is a drop target. Only World is a record, so only its heading has toggles.
	local function heading(band)
		local frame = ui.frame(e.layers, "Band-" .. band, UDim2.fromOffset(4, y), UDim2.new(1, -8, 0, 31))
		frame.BackgroundTransparency = 1
		local label =
			ui.text(frame, View.band(doc.map.view, band), UDim2.fromOffset(6, 2), UDim2.new(1, -66, 0, 27), 13)
		label.Font = Enum.Font.SourceSansSemibold
		label.TextColor3 = ui.color.muted
		table.insert(e.treeTargets, { frame = frame, band = band })
		y += 32
		return frame
	end
	local function visit(key, depth)
		local n = doc.map.tree[key]
		if not matches[key] then
			return
		end
		local row = ui.frame(
			e.layers,
			"Layer-" .. n.id,
			UDim2.fromOffset(4, y),
			UDim2.new(1, -8, 0, 31),
			if selected[key] then ui.color.active else ui.color.panel
		)
		e.treeRows[key] = row
		table.insert(e.treeTargets, { frame = row, key = key })
		local open = not n.collapsed or opened[key] == true
		if n.kind == "folder" then
			e:iconButton(
				row,
				if open then "down" else "right",
				UDim2.fromOffset(2 + depth * 12, 2),
				UDim2.fromOffset(20, 27),
				function()
					opened[key] = nil
					-- Open only for the selection: folding it is presentation, not an edit.
					if n.collapsed and open then
						e:treePanel()
					else
						e.c:execute(
							{ { kind = "setNode", mapId = doc.id, key = key, patch = { collapsed = open } } },
							"Fold folder"
						)
					end
				end
			)
		end
		local left = if n.kind == "folder" then 24 + depth * 12 else 6 + depth * 12
		local art
		if n.kind == "object" then
			art = Library.art(e.c.project.library, doc.tileObjects[n.id], doc.map.view, 0)
		elseif n.kind == "reference" then
			art = Library.static(e.c.project.library, e.c.project.library.slices[doc.map.referenceImages[n.id].slice])
		elseif n.kind == "layer" then
			local cell = doc.map.layers[n.id].tiles[U.keys(doc.map.layers[n.id].tiles)[1]]
			if cell then
				art = Library.tile(e.c.project.library, cell, 0)
			end
		end
		local thumbnail = ui.frame(row, "Thumbnail", UDim2.fromOffset(left, 3), UDim2.fromOffset(24, 24))
		thumbnail.BackgroundTransparency = 1
		if art then
			Browser.thumbnail(e, thumbnail, { thumbnail = art }, ui, 20)
		else
			require(script.Parent.Icons).draw(thumbnail, n.kind, ui.color.muted, 24)
		end
		left += 28
		local caption = if n.kind == "collider"
			then (if doc.map.collision[n.id].kind == "open" then "Open · " else "Block · ") .. name(doc, n)
			else name(doc, n)
		local button = e:button(row, caption, UDim2.fromOffset(left, 2), UDim2.new(1, -left - 60, 0, 27), function()
			if e.suppressTreeClick and os.clock() < e.suppressTreeClick then
				return
			end
			local keys = if e:modifier("shift") then U.copy(e.c.selection.nodes or {}) else {}
			if not table.find(keys, key) then
				table.insert(keys, key)
			end
			e.c:select({ nodes = keys })
			if n.kind == "layer" then
				e.layerId = n.id
			end
		end, selected[key])
		button.TextXAlignment = Enum.TextXAlignment.Left
		button.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				View.begin(e, key, input)
			end
		end)
		button.MouseButton2Click:Connect(function()
			e.c:select({ nodes = { key } })
			e:rowMenu()
		end)
		toggles(row, key, n)
		y += 32
	end
	-- From the top: root layers above World, World's own layers, then root layers below World.
	for i, entry in ipairs(layout) do
		y = (i - 1) * 32
		if y + 31 >= low and y <= high then
			if entry.key then
				visit(entry.key, entry.depth)
			elseif entry.band == 1 then
				toggles(heading(1), index.world, doc.map.tree[index.world])
			else
				heading(entry.band)
			end
		end
	end
	e.layerTitle.Text = e.c.tab .. " · " .. U.count(doc.map.layers) .. " / 32 tile layers"
	if e.treeTabs then
		ui.clear(e.treeTabs)
		for i, tab in ipairs({ "Terrain", "Objects", "Characters" }) do
			e:button(e.treeTabs, tab, UDim2.new((i - 1) / 3, 3, 0, 3), UDim2.new(1 / 3, -6, 0, 26), function()
				View.showTab(e, tab)
			end, e.c.tab == tab)
		end
	end
	local addLayer = e:button(e.layerActions, "+ Layer", UDim2.fromOffset(6, 3), UDim2.fromOffset(76, 28), function()
		assert(
			U.count(doc.map.layers) < 32,
			"This map has 32 / 32 tile layers. Merge or delete a tile layer before adding one."
		)
		local parent, before = View.placement(doc, e.c.selection.nodes[1])
		local id = "layer-" .. HttpService:GenerateGUID(false)
		local ops = { { kind = "createLayer", mapId = doc.id, id = id, name = "Tile layer", parent = parent } }
		table.insert(
			ops,
			{ kind = "moveNodes", mapId = doc.id, keys = { "layer/" .. id }, parent = parent, before = before }
		)
		e.c:execute(ops, "New tile layer")
		e.layerId = id
		e.c:select({ nodes = { "layer/" .. id } })
		e:refresh()
	end)
	e:tooltip(addLayer, "New tile layer above the selected layer")
	e:button(e.layerActions, "+ Folder", UDim2.fromOffset(86, 3), UDim2.fromOffset(80, 28), function()
		local key = e.c.selection.nodes[1]
		local n = key and doc.map.tree[key]
		local parent = if n and n.kind == "folder" then key else index.world
		local result =
			e.c:execute({ { kind = "addFolder", mapId = doc.id, name = "Folder", parent = parent } }, "New folder")
		if result.report then
			e.c:select({ nodes = { "folder/" .. result.report.created[1].id } })
		end
	end)
	e:iconButton(e.layerActions, "menu", UDim2.fromOffset(170, 3), UDim2.fromOffset(48, 28), function()
		e:rowMenu()
	end)
	e:button(e.layerActions, "×", UDim2.fromOffset(222, 3), UDim2.fromOffset(48, 28), function()
		e:delete()
	end)
end
local function under(e, point)
	for _, target in ipairs(e.treeTargets or {}) do
		local p, s = target.frame.AbsolutePosition, target.frame.AbsoluteSize
		if point.X >= p.X and point.X <= p.X + s.X and point.Y >= p.Y and point.Y <= p.Y + s.Y then
			return target
		end
	end
	return nil
end
-- Where a drop at point on a layer or a band heading puts the dragged layers.
local function landing(doc, keys, target, point)
	if not target.key then
		return View.headingDrop(doc, target.band)
	end
	local fraction = (point.Y - target.frame.AbsolutePosition.Y) / target.frame.AbsoluteSize.Y
	return View.drop(doc, keys, target.key, fraction)
end
function View.begin(e, key, input)
	if e.treeDrag or e.modal or e.popup then
		return
	end
	local doc = e.c:doc()
	local start = e.widget:GetRelativeMousePosition()
	local keys = if table.find(e.c.selection.nodes or {}, key) then U.copy(e.c.selection.nodes) else { key }
	local drag = { start = start, keys = keys, doc = doc, input = input }
	e.treeDrag = drag
	local connection
	connection = input.Changed:Connect(function()
		if input.UserInputState ~= Enum.UserInputState.End and input.UserInputState ~= Enum.UserInputState.Cancel then
			return
		end
		connection:Disconnect()
		if e.treeDrag ~= drag then
			return
		end
		e.treeDrag = nil
		if
			input.UserInputState == Enum.UserInputState.Cancel
			or (e.widget:GetRelativeMousePosition() - start).Magnitude < 5
		then
			return
		end
		e.suppressTreeClick = os.clock() + 0.15
		e:run(function()
			assert(
				e.c:doc() and e.c:doc().id == doc.id and e.c:doc().revision == doc.revision,
				"The tree changed during the drag"
			)
			local point = e.widget:GetRelativeMousePosition() + e.root.AbsolutePosition
			local target = under(e, point)
			if not target or target.key and table.find(keys, target.key) then
				e:treePanel()
				return
			end
			local parent, before = landing(doc, keys, target, point)
			e.c:execute(
				{ { kind = "moveNodes", mapId = doc.id, keys = keys, parent = parent, before = before } },
				"Move layers"
			)
			e.c:select({ nodes = keys })
		end)
	end)
	drag.connection = connection
end
function View.drag(e)
	local d = e.treeDrag
	if not d then
		return
	end
	local point = e.widget:GetRelativeMousePosition() + e.root.AbsolutePosition
	if (e.widget:GetRelativeMousePosition() - d.start).Magnitude < 5 then
		return
	end
	local p, s = e.layers.AbsolutePosition, e.layers.AbsoluteSize
	if point.X >= p.X and point.X <= p.X + s.X then
		local delta = if point.Y < p.Y + 24 then -8 elseif point.Y > p.Y + s.Y - 24 then 8 else 0
		e.layers.CanvasPosition = Vector2.new(
			0,
			math.clamp(e.layers.CanvasPosition.Y + delta, 0, math.max(0, e.layers.AbsoluteCanvasSize.Y - s.Y))
		)
	end
	local hovered = under(e, point)
	for _, target in ipairs(e.treeTargets) do
		target.frame.BackgroundColor3 = if target == hovered
			then Color3.fromRGB(43, 84, 125)
			else Color3.fromRGB(32, 36, 43)
		if not target.key then
			target.frame.BackgroundTransparency = if target == hovered then 0 else 1
		end
	end
	if not hovered or hovered.key and table.find(d.keys, hovered.key) then
		return
	end
	-- Name the band before the drop changes it.
	local index = Tree.index(d.doc)
	local band = View.bandAt(d.doc, index, landing(d.doc, d.keys, hovered, point))
	for _, key in ipairs(d.keys) do
		if index.band[key] ~= band then
			e.status.Text = "Drop to move to " .. select(2, View.band(d.doc.map.view, band))
			return
		end
	end
	local n = hovered.key and d.doc.map.tree[hovered.key]
	e.status.Text = if not n
		then "Drop to move to the top of " .. select(2, View.band(d.doc.map.view, hovered.band))
		elseif n.kind == "folder" or n.kind == "object" then "Drop in the middle to nest; at an edge to reorder"
		else "Drop above or below this layer"
end
return View
