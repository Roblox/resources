--# selene: allow(shadowing)
-- The painting column: the tabs, Search and the list of Library art that a person picks to paint
-- or place, under a heading for each import.
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local M = require(S.Model)

local Catalog = require(S.Catalog)
local Library = require(S.Library)
local ImportView = require(script.Parent.ImportView)
local CollectionView = require(script.Parent.CollectionView)
local Browser = {}
local stores = {
	slice = "slices",
	tile = "tiles",
	character = "characters",
	source = "sources",
	terrainSet = "terrainSets",
	page = "pages",
}
local tabs = { "Terrain", "Objects", "Characters" }
-- Crops keep one readable size; a card's width, not its crop, follows the column.
local cardPixels = 80
local function tabOf(kind, record)
	if kind == "character" then
		return "Characters"
	end
	if
		kind == "source"
		or kind == "terrainSet"
		or record.kind == "ground"
		or record.kind == "wall"
		or kind == "tile" and not record.kind
	then
		return "Terrain"
	end
	return "Objects"
end
local function key(item)
	return if item.id then item.kind .. ":" .. item.id else item.kind
end
function Browser.cancel(e)
	e.librarySelectionGeneration = (e.librarySelectionGeneration or 0) + 1
	if e.libraryDrag then
		e.libraryDrag:Disconnect()
		e.libraryDrag = nil
	end
end
function Browser.choices(editor, kind, includeRemoved, includeFrames)
	includeFrames = includeFrames == true
	if editor.c.mode == "Play" then
		return function(query, page)
			local result = editor.c:browseLibrary({
				kind = kind,
				query = query,
				page = page,
				includeRemoved = includeRemoved == true,
				includeFrames = includeFrames,
			})
			local choices = {}
			for _, item in ipairs(result.items) do
				table.insert(choices, {
					value = item.id,
					label = item.name,
					prepare = function()
						editor.c:loadLibraryItem(kind, item.id)
					end,
				})
			end
			return choices, result.total, result.pages
		end
	end
	local result = {}
	local counts = {}
	local frames, used = {}, {}
	if kind == "slice" and not includeFrames then
		local _, frameIndex = Catalog.sourceIndex(editor.c.project.library)
		local doc = editor.c:doc()
		frames, used = frameIndex, if doc then Catalog.used(doc) else {}
	end
	for id, record in pairs(editor.c.project.library[assert(stores[kind], "Unknown Library kind")]) do
		local name = record.name or id
		counts[name] = (counts[name] or 0) + 1
	end
	for id, record in pairs(editor.c.project.library[assert(stores[kind], "Unknown Library kind")]) do
		local name = record.name or id
		if (includeRemoved or not record.removed) and (not frames[id] or used["slice:" .. id]) then
			table.insert(result, { value = id, label = name .. (if counts[name] > 1 then " · " .. id else "") })
		end
	end
	table.sort(result, function(a, b)
		return a.label < b.label
	end)
	return result
end
function Browser.first(editor, kind)
	local options = Browser.choices(editor, kind)
	if type(options) == "function" then
		options = options("", 1)
	end
	local first = assert(options[1], "Create " .. kind .. " artwork in the Library first")
	if first.prepare then
		first.prepare()
	end
	return first.value
end
-- A placed copy still owns Properties/Move. Its source is a derived palette focus,
-- not a second canonical selection or an authored change to the Library.
function Browser.follow(e, forceReveal)
	local previous = e.followedArt
	e.followedArt, e.revealBrush = nil, nil
	local selection, doc = e.c.selection, e.c:doc()
	if not doc or selection.library or #(selection.nodes or {}) ~= 1 then
		return
	end
	local node = doc.map.tree[selection.nodes[1]]
	local object = node and node.kind == "object" and doc.tileObjects[node.id]
	local art = object and object.states[object.state].art
	if not art then
		return
	end
	local item = { kind = art.kind, id = art.slice or art.sprite }
	local record = e.c.project.library[stores[item.kind]][item.id]
	if not record then
		return
	end
	e.followedArt, e.revealBrush = item, item
	e.brush = if not record.removed then item else nil
	if forceReveal == false and previous and previous.kind == item.kind and previous.id == item.id then
		e.revealBrush = nil
	end
end
function Browser.select(e, item)
	e.librarySelectionGeneration = (e.librarySelectionGeneration or 0) + 1
	local generation = e.librarySelectionGeneration
	local selectionGeneration = e.c.selectionGeneration
	local tab, mapId, tool = e.c.tab, e.c.mapId, e.c.tool
	local function current()
		return not e.destroyed
			and not e.c.destroyed
			and generation == e.librarySelectionGeneration
			and selectionGeneration == e.c.selectionGeneration
			and tab == e.c.tab
			and mapId == e.c.mapId
			and tool == e.c.tool
	end
	local player = item.kind == "player"
	if e.c.mode == "Play" and not player then
		e.c:loadLibraryItem(item.kind, item.id, current)
	end
	if not current() then
		return false
	end
	local record = not player and assert(e.c.project.library[stores[item.kind]][item.id], "Artwork disappeared")
	e.brush = if record and item.kind ~= "page" and not record.removed then { kind = item.kind, id = item.id } else nil
	if e.brush then
		e.c.tool = if item.kind == "slice" or item.kind == "character" then "place" else "paint"
	elseif e.c.tool == "place" then
		e.c.tool = "move"
	end
	e.c:select({ nodes = {}, library = if player then { kind = "player" } else { kind = item.kind, id = item.id } })
	e:options()
	return true
end
function Browser.setTab(e, tab)
	e.c.tab = tab
	if tab ~= "Terrain" and ({ select = true, paint = true, erase = true, fill = true })[e.c.tool] then
		e.c.tool = "move"
	end
	e.browserPage = 1
end
-- An import shows its new collection expanded, on a tab that lists its art.
function Browser.revealCollection(e, collectionId)
	local library = e.c.project.library
	local owners, frames = Catalog.sourceIndex(library)
	local holding = {}
	for kind, store in pairs(stores) do
		if kind ~= "page" then
			for id, record in pairs(library[store]) do
				local owner = owners[kind .. ":" .. id]
				if owner and owner.id == collectionId and not (kind == "slice" and frames[id]) then
					holding[tabOf(kind, record)] = true
				end
			end
		end
	end
	if next(holding) and not holding[e.c.tab] then
		for _, tab in ipairs(tabs) do
			if holding[tab] then
				Browser.setTab(e, tab)
				break
			end
		end
	end
	if e.collectionCollapsed then
		e.collectionCollapsed[collectionId] = nil
	end
	e.revealedCollection, e.search, e.browserPage = collectionId, "", 1
end
local function characterArt(library, sprite)
	local clip = sprite.clips[U.keys(sprite.clips)[1]]
	local facing = U.keys(clip.facings)[1]
	return Library.static(library, library.slices[clip.facings[facing][1].slice])
end
function Browser.thumbnail(e, parent, item, ui, pixels)
	local extent = pixels or 40
	local center = extent / 2 + 4
	local library = e.c.project.library
	local art = item.thumbnail
	-- A read-only catalog thumbnail needs no definition download.
	if not art then
		if item.kind == "slice" then
			art = Library.static(library, library.slices[item.id])
		elseif item.kind == "tile" then
			art = Library.tile(library, { definitionId = item.id }, 0)
		elseif item.kind == "character" then
			art = characterArt(library, library.characters[item.id])
		elseif item.kind == "player" then
			local sprite = library.player and library.characters[library.player.sprite]
			art = sprite and characterArt(library, sprite)
		elseif item.kind == "page" then
			local page = library.pages[item.id]
			local image, x, y = M.crop(page, { x = 0, y = 0, w = page.width, h = page.height })
			if image then
				art = { kind = "crop", image = image, rect = { x = x, y = y, w = page.width, h = page.height } }
			end
		elseif item.kind == "source" then
			local source = library.sources[item.id]
			local cell = source.cells[U.keys(source.cells)[1]]
			if cell then
				art = Library.tile(library, cell, 0)
			end
		elseif item.kind == "terrainSet" then
			art = Library.tile(library, { definitionId = library.terrainSets[item.id].variants["0"] }, 0)
		end
	end
	if not art or art.kind ~= "crop" then
		local mark = ui.text(
			parent,
			if art and art.kind == "missing" then "×" else "◊",
			UDim2.fromOffset(4, 3),
			UDim2.fromOffset(extent, extent),
			math.min(24, extent)
		)
		mark.TextXAlignment = Enum.TextXAlignment.Center
		return
	end
	local r = art.rect
	local scale = math.min(extent / r.w, extent / r.h)
	ui.node("ImageLabel", parent, {
		Position = UDim2.fromOffset(center - r.w * scale / 2, center - r.h * scale / 2),
		Size = UDim2.fromOffset(r.w * scale, r.h * scale),
		BackgroundTransparency = 1,
		Image = art.image,
		ImageRectOffset = Vector2.new(r.x, r.y),
		ImageRectSize = Vector2.new(r.w, r.h),
		ResampleMode = Enum.ResamplerMode.Pixelated,
	})
	return art
end
function Browser.import(e)
	ImportView.pick(e)
end
function Browser.collection(e, id)
	assert(e.c.mode == "Edit", "Reimport is available after Stop")
	local title = assert(Catalog.collections(e.c.project.library)[id], "Collection disappeared")
	e:dialog(title, function(body, close)
		e:sectionButton(body, "Reimport…", 0, function()
			close()
			ImportView.pick(e, id)
		end)
	end)
end
function Browser.draw(e, ui)
	Browser.cancel(e)
	local _, placeId = pcall(function()
		return game.PlaceId
	end)
	local settingsKey = CollectionView.settingsKey(placeId)
	if not e.collectionCollapsed then
		e.collectionCollapsed = {}
		if e.plugin and settingsKey then
			local ok, saved = pcall(e.plugin.GetSetting, e.plugin, settingsKey)
			if ok and type(saved) == "table" then
				for _, collapsedKey in ipairs(saved) do
					if type(collapsedKey) == "string" and #collapsedKey <= 256 and #saved <= 128 then
						e.collectionCollapsed[collapsedKey] = true
					end
				end
			end
		end
	end
	local function saveCollapsed()
		local keys = U.keys(e.collectionCollapsed)
		while #keys > 128 do
			e.collectionCollapsed[table.remove(keys, 1)] = nil
		end
		if e.plugin and settingsKey then
			pcall(e.plugin.SetSetting, e.plugin, settingsKey, keys)
		end
	end
	e.libraryGeneration = (e.libraryGeneration or 0) + 1
	local generation = e.libraryGeneration
	ui.clear(e.library)
	for i, tab in ipairs(tabs) do
		e:button(e.library, tab, UDim2.fromOffset(4 + (i - 1) * 74, 6), UDim2.fromOffset(70, 28), function()
			Browser.setTab(e, tab)
			e.c:select({ nodes = {} })
			e:refresh()
		end, e.c.tab == tab)
	end
	local search = ui.node("TextBox", e.library, {
		Name = "LibrarySearch",
		Text = e.search or "",
		PlaceholderText = "Search names, tags, collections",
		ClearTextOnFocus = false,
		Position = UDim2.fromOffset(8, 42),
		Size = UDim2.new(1, -16, 0, 28),
		BackgroundColor3 = ui.color.field,
		TextColor3 = ui.color.text,
		Font = Enum.Font.SourceSans,
		TextSize = 16,
		BorderSizePixel = 0,
	})
	search.Focused:Connect(function()
		e.typing = search
	end)
	search.FocusLost:Connect(function()
		if e.typing == search then
			e.typing = nil
		end
	end)
	local cards = e.c.tab ~= "Terrain"
	local top = 78
	local scroll = ui.node("ScrollingFrame", e.library, {
		Name = "Art",
		Position = UDim2.fromOffset(4, top),
		Size = UDim2.new(1, -8, 1, -(top + 4)),
		CanvasSize = UDim2.new(),
		CanvasPosition = Vector2.zero,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
	})
	local footer = ui.frame(e.library, "LibraryPages", UDim2.new(0, 8, 1, -34), UDim2.new(1, -16, 0, 30))
	footer.Visible = false
	if e.c.mode == "Play" and (not e.c.dressSession or not e.c.mapId) then
		ui.text(scroll, "Enter Set Dress to browse artwork.", UDim2.fromOffset(12, 18), UDim2.new(1, -24, 0, 70), 16).TextWrapped =
			true
		return
	end
	local fillGeneration = 0
	local function active(captured)
		return not e.destroyed
			and e.libraryGeneration == generation
			and captured == fillGeneration
			and scroll.Parent ~= nil
	end
	local library = e.c.project.library
	local doc = e.c:doc()
	local owners, frames = Catalog.sourceIndex(library)
	local used = if doc then Catalog.used(doc) else {}
	local failedImages, failedPages = {}, {}
	for _, failure in ipairs(e.c:imageFailures()) do
		failedImages[failure.image] = failure
		failedPages[failure.pageId] = failedPages[failure.pageId] or failure
	end
	local itemButtons, headingButtons = {}, {}
	local function reveal()
		local selected = e.followedArt or e.c.selection.library or e.brush
		local chosen = selected and key(selected)
		for id, button in pairs(itemButtons) do
			button.BackgroundColor3 = if id == chosen then ui.color.active else ui.color.field
		end
		local target = e.revealBrush
		local button = target and itemButtons[key(target)]
		if button then
			local y, height, at = button.Position.Y.Offset, button.Size.Y.Offset, scroll.CanvasPosition.Y
			local room = scroll.AbsoluteSize.Y
			if y < at or y + height > at + room then
				scroll.CanvasPosition = Vector2.new(0, math.max(0, if y < at then y else y + height - room))
			end
			e.revealBrush = nil
		end
	end
	local function row(item, y, x, width)
		local card = width ~= nil
		local pixels = if card then cardPixels else 40
		local height = if card then pixels + 48 else 54
		local button = e:button(
			scroll,
			"",
			UDim2.fromOffset(x or 4, y),
			if card then UDim2.fromOffset(width, height) else UDim2.new(1, -8, 0, height),
			function()
				Browser.select(e, item)
			end,
			e.brush and e.brush.kind == item.kind and e.brush.id == item.id
		)
		button.Name = "ArtItem:" .. key(item)
		itemButtons[key(item)] = button
		local preview = if card
			then ui.frame(
				button,
				"Preview",
				UDim2.fromOffset((width - pixels - 8) / 2, 0),
				UDim2.fromOffset(pixels + 8, pixels + 8)
			)
			else button
		if card then
			preview.BackgroundTransparency = 1
		end
		local art = Browser.thumbnail(e, preview, item, ui, pixels)
		local failed = if item.kind == "page" then failedPages[item.id] else art and failedImages[art.image]
		local left = if card then 4 else 52
		local nameY = if card then pixels + 8 else 4
		local name = ui.text(button, item.name, UDim2.fromOffset(left, nameY), UDim2.new(1, -(left + 6), 0, 22), 16)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		local detail = ui.text(
			button,
			if item.removed
				then "Removed · placeholder"
				elseif failed then "Image did not load · " .. failed.page
				else item.detail or item.kind,
			UDim2.fromOffset(left, nameY + 22),
			UDim2.new(1, -(left + 6), 0, 18),
			13
		)
		detail.TextColor3 = if failed then ui.color.red else ui.color.muted
		detail.TextTruncate = Enum.TextTruncate.AtEnd
		e:tooltip(button, item.name .. " · " .. detail.Text)
		button.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
				return
			end
			if e.libraryDrag then
				e.libraryDrag:Disconnect()
			end
			local start = e.widget:GetRelativeMousePosition()
			local connection
			connection = input.Changed:Connect(function()
				if
					input.UserInputState ~= Enum.UserInputState.End
					and input.UserInputState ~= Enum.UserInputState.Cancel
				then
					return
				end
				connection:Disconnect()
				if e.libraryDrag == connection then
					e.libraryDrag = nil
				end
				if
					e.destroyed
					or e.libraryGeneration ~= generation
					or input.UserInputState == Enum.UserInputState.Cancel
				then
					return
				end
				local position = e:pointer()
				if
					(e.widget:GetRelativeMousePosition() - start).Magnitude > 6
					and position.X >= 0
					and position.Y >= 0
					and position.X < e.canvas.AbsoluteSize.X
					and position.Y < e.canvas.AbsoluteSize.Y
				then
					e:run(function()
						if Browser.select(e, item) and e.brush then
							local x, y = e:world(position)
							e:dropBrush(x, y)
						end
					end)
				end
			end)
			e.libraryDrag = connection
		end)
		if item.kind ~= "player" then
			button.MouseButton2Click:Connect(function()
				e:run(function()
					if Browser.select(e, item) then
						e:libraryActions(item)
					end
				end)
			end)
		end
		return y + height + 4
	end
	local function playerRow(y)
		local player = library.player
		local sprite = player and library.characters[player.sprite]
		return row({
			kind = "player",
			name = "Player",
			detail = if sprite then sprite.name or player.sprite elseif player then "player" else "Diagnostic marker",
		}, y)
	end
	-- A collection's heading holds its menu, the one home of Reimport…, in Edit.
	local fill
	local function collectionHeading(label, collectionId, y, headingKey, count)
		local expanded = e.search ~= "" or not e.collectionCollapsed[headingKey]
		local heading = e:markedButton(
			scroll,
			label .. " · " .. count,
			if expanded then "down" else "right",
			UDim2.fromOffset(10, y + 6),
			UDim2.new(1, -52, 0, 28),
			function()
				e.collectionCollapsed[headingKey] = if e.collectionCollapsed[headingKey] then nil else true
				e.browserPage = 1
				saveCollapsed()
				fill()
			end
		)
		headingButtons[headingKey] = heading
		if e.c.mode ~= "Edit" or not collectionId then
			return y + 40
		end
		local menu = e:markedButton(
			scroll,
			"",
			"menu",
			UDim2.new(1, -38, 0, y + 6),
			UDim2.fromOffset(28, 28),
			function()
				Browser.collection(e, collectionId)
			end
		)
		menu.MouseButton2Click:Connect(function()
			e:run(function()
				Browser.collection(e, collectionId)
			end)
		end)
		menu.Name = "CollectionMenu:" .. label
		heading.MouseButton2Click:Connect(function()
			e:run(function()
				Browser.collection(e, collectionId)
			end)
		end)
		return y + 40
	end
	fill = function()
		fillGeneration += 1
		local captured = fillGeneration
		if not active(captured) then
			return
		end
		ui.clear(scroll)
		ui.clear(footer)
		itemButtons, headingButtons = {}, {}
		local target = e.revealBrush
		if target then
			e.search = if e.c.mode == "Play" then target.id else ""
			search.Text = e.search
			e.browserPage = 1
		end
		local y = 0
		local query = e.search:lower()
		local items = {}
		if e.c.mode == "Edit" then
			y = e:sectionButton(scroll, "Import", y, function()
				Browser.import(e)
			end)
		end
		if e.c.tab == "Characters" then
			y = playerRow(y)
		end
		local remote
		if e.c.mode == "Play" then
			remote = e.c:browseLibrary({
				tab = e.c.tab,
				kind = target and target.kind,
				query = query,
				page = e.browserPage,
				includeFrames = query ~= "",
				includeRemoved = true,
			})
			if not active(captured) then
				return
			end
			items = remote.items
			e.browserPage = remote.page
		else
			local listed, usedBy, owning, cut = {}, {}, {}, {}
			for _, tile in pairs(library.tiles) do
				cut[tile.page] = true
			end
			for _, slice in pairs(library.slices) do
				if slice.pixels.page then
					cut[slice.pixels.page] = true
				end
			end
			for kind, store in pairs(stores) do
				if kind ~= "page" then
					for id, record in pairs(library[store]) do
						local name = record.name or id
						local owner = owners[kind .. ":" .. id]
						local followed = e.followedArt and e.followedArt.kind == kind and e.followedArt.id == id
						if
							(tabOf(kind, record) == e.c.tab or followed)
							and (query ~= "" or kind ~= "slice" or not frames[id] or used["slice:" .. id])
							and Catalog.matches(
								{ id = id, name = name, tags = record.tags, group = owner and owner.label },
								query
							)
						then
							table.insert(items, {
								kind = kind,
								id = id,
								name = name,
								removed = record.removed,
								group = if used[kind .. ":" .. id]
									then "Used on this map"
									elseif owner then owner.label
									else Catalog.unowned,
								collectionId = owner and owner.id,
								used = used[kind .. ":" .. id],
							})
							if owner then
								if used[kind .. ":" .. id] then
									usedBy[owner.id] = owner.label
								else
									listed[owner.id] = true
								end
							end
						end
					end
				end
			end
			for id, page in pairs(library.pages) do
				local owner = owners["page:" .. id]
				if owner then
					owning[owner.id] = true
				end
				if
					not cut[id]
					and Catalog.matches({ id = id, name = page.name, group = owner and owner.label }, query)
				then
					table.insert(items, {
						kind = "page",
						id = id,
						name = page.name,
						detail = "page · " .. page.width .. " × " .. page.height,
						removed = page.removed,
						group = if owner then owner.label else Catalog.unowned,
						collectionId = owner and owner.id,
					})
					if owner then
						listed[owner.id] = true
					end
				end
			end
			for collectionId, label in pairs(usedBy) do
				if not listed[collectionId] then
					table.insert(items, {
						id = collectionId,
						name = "",
						group = label,
						collectionId = collectionId,
						note = "All used on this map",
					})
				end
			end
			if query == "" then
				for collectionId, label in pairs(Catalog.collections(library)) do
					if not owning[collectionId] then
						table.insert(items, {
							id = collectionId,
							name = "",
							group = label,
							collectionId = collectionId,
							note = "No pages",
						})
					end
				end
			end
			table.sort(items, function(a, b)
				if (a.used == true) ~= (b.used == true) then
					return a.used == true
				end
				if a.group ~= b.group then
					return a.group < b.group
				end
				if a.name ~= b.name then
					return a.name < b.name
				end
				return a.id < b.id
			end)
		end
		local counts
		if target then
			for _, item in ipairs(items) do
				if item.kind == target.kind and item.id == target.id then
					e.collectionCollapsed[CollectionView.key(item)] = nil
					break
				end
			end
		end
		items, counts = CollectionView.visible(items, e.collectionCollapsed, query)
		local perPage = 100
		local count = if remote then remote.pages else math.max(1, math.ceil(#items / perPage))
		local revealing = not target and e.revealedCollection
		if not remote and (target or revealing) then
			for i, item in ipairs(items) do
				if
					target and item.kind == target.kind and item.id == target.id
					or revealing and not item.used and item.collectionId == revealing
				then
					e.browserPage = math.ceil(i / perPage)
					break
				end
			end
		end
		e.browserPage = math.clamp(e.browserPage, 1, count)
		local group
		local columns = if cards then math.max(1, math.floor((e.columnWidth - 10) / (cardPixels + 14))) else 1
		local cardWidth = (e.columnWidth - 16 - (columns - 1) * 6) / columns
		local column = 0
		local function finishRow()
			if column > 0 then
				y += cardPixels + 54
				column = 0
			end
		end
		for i = if remote then 1 else (e.browserPage - 1) * perPage + 1, if remote then #items else math.min(#items, e.browserPage * perPage) do
			local item = items[i]
			if not active(captured) then
				return
			end
			local groupKey = CollectionView.key(item)
			if group ~= groupKey and item.group then
				finishRow()
				group = groupKey
				y = collectionHeading(
					item.group,
					if item.used then nil else item.collectionId,
					y,
					groupKey,
					counts[groupKey]
				)
			end
			if item.collapsed then
				continue
			elseif item.note then
				finishRow()
				local note = ui.text(scroll, item.note, UDim2.fromOffset(12, y), UDim2.new(1, -24, 0, 22), 14)
				note.TextColor3 = ui.color.muted
				y += 26
			elseif cards then
				row(item, y, 4 + column * (cardWidth + 6), cardWidth)
				column += 1
				if column == columns then
					finishRow()
				end
			else
				y = row(item, y)
			end
		end
		finishRow()
		reveal()
		local revealed = e.revealedCollection and headingButtons[e.revealedCollection]
		e.revealedCollection = nil
		if revealed then
			scroll.CanvasPosition = Vector2.new(0, math.max(0, revealed.Position.Y.Offset - 6))
		end
		if not active(captured) then
			return
		end
		if #items == 0 then
			local label = ui.text(
				scroll,
				if query ~= "" then "No matching artwork." else "Import artwork to start.",
				UDim2.fromOffset(12, y + 18),
				UDim2.new(1, -24, 0, 90),
				17
			)
			label.TextWrapped = true
			label.TextColor3 = ui.color.muted
		end
		local paged = count > 1
		footer.Visible = paged
		scroll.Size = UDim2.new(1, -8, 1, -(top + if paged then 40 else 4))
		if not paged then
			return
		end
		e:button(footer, "‹", UDim2.new(), UDim2.fromOffset(32, 28), function()
			e.browserPage = math.max(1, e.browserPage - 1)
			fill()
		end)
		ui.text(footer, e.browserPage .. " / " .. count, UDim2.fromOffset(40, 0), UDim2.new(1, -80, 0, 28), 14).TextXAlignment =
			Enum.TextXAlignment.Center
		e:button(footer, "›", UDim2.new(1, -32, 0, 0), UDim2.fromOffset(32, 28), function()
			e.browserPage = math.min(count, e.browserPage + 1)
			fill()
		end)
	end
	e.libraryReveal = function()
		if e.libraryGeneration ~= generation or not scroll.Parent then
			return
		end
		local target = e.revealBrush
		if target and not itemButtons[key(target)] then
			e:run(fill)
		else
			reveal()
		end
	end
	search:GetPropertyChangedSignal("Text"):Connect(function()
		if e.search == search.Text then
			return
		end
		if #search.Text > 128 then
			e.c:status("Keep Library searches to 128 characters")
			return
		end
		e.search, e.revealBrush = search.Text, nil
		e.browserPage = 1
		fillGeneration += 1
		local captured = fillGeneration
		task.delay(0.15, function()
			if active(captured) then
				e:run(fill)
			end
		end)
	end)
	e:run(fill)
end
return Browser
