-- The editor's bars and standard dialogs: the options bar, the map and layer menus, the status
-- bar, and the dialogs for backups, for changes made outside Studio2D and for Game setup.
local S = script.Parent.Parent.Shared
local U = require(S.Util)

local CanvasTools = require(script.Parent.CanvasTools)
local CellSelection = require(script.Parent.CellSelection)
local Chrome = {}
function Chrome.extend(E, ui)
	function E:options()
		ui.clear(self.header)
		local doc = self.c:doc()
		self:markedButton(
			self.header,
			doc and doc.map.name or "Maps",
			"down",
			UDim2.fromOffset(8, 4),
			UDim2.new(1, -172, 0, 28),
			function()
				self:mapMenu()
			end
		)
		self:button(self.header, "Undo", UDim2.new(1, -158, 0, 4), UDim2.fromOffset(54, 28), function()
			self.c:undo(false)
		end)
		self:button(self.header, "Redo", UDim2.new(1, -100, 0, 4), UDim2.fromOffset(54, 28), function()
			self.c:undo(true)
		end)
		self:button(self.header, "?", UDim2.new(1, -42, 0, 4), UDim2.fromOffset(34, 28), function()
			self:shortcuts()
		end)
		local bar = ui.node("ScrollingFrame", self.header, {
			Position = UDim2.fromOffset(4, 36),
			Size = UDim2.new(1, -8, 0, 34),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollingDirection = Enum.ScrollingDirection.X,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.X,
		})
		local x = 4
		local function button(label, width, callback, active)
			self:button(bar, label, UDim2.fromOffset(x, 0), UDim2.fromOffset(width, 26), callback, active)
			x += width + 5
		end
		local function choose(label, value, values, callback, width)
			width = width or 88
			self:markedButton(bar, label, "down", UDim2.fromOffset(x, 0), UDim2.fromOffset(width, 26), function()
				self:choose(label, values, value, callback)
			end)
			x += width + 5
		end
		button("Grid", 44, function()
			self.grid = not self.grid
			self:options()
		end, self.grid)
		button("Collision", 64, function()
			self:setCollision(self.c.tool ~= "collision")
		end, self.c.tool == "collision")
		local tool = self.c.tool
		if tool == "place" then
			button("Done (V)", 70, function()
				self:setTool("move")
			end)
		end
		if tool == "move" or tool == "place" or tool == "collision" then
			button("Snap", 46, function()
				self.c.snap = not self.c.snap
				self:options()
			end, self.c.snap)
		end
		if tool == "select" then
			choose(
				if self.selectAll then "All layers" else "This layer",
				self.selectAll and "all" or "layer",
				{ { value = "layer", label = "This layer" }, { value = "all", label = "All visible tile layers" } },
				function(v)
					self.selectAll = v == "all"
					self:options()
				end,
				100
			)
		elseif tool == "paint" or tool == "erase" or tool == "collision" and doc and doc.map.view == "side" then
			choose("Size " .. self.brushSize, self.brushSize, { 1, 2, 3, 4, 8, 16, 32 }, function(v)
				self.brushSize = v
				self:options()
			end, 68)
			if tool == "erase" then
				choose(
					if self.eraseAll then "All layers" else "This layer",
					self.eraseAll and "all" or "layer",
					{ { value = "layer", label = "This layer" }, { value = "all", label = "All unlocked layers" } },
					function(v)
						self.eraseAll = v == "all"
						self:options()
					end,
					88
				)
			end
		elseif tool == "fill" then
			choose(self.fillMode or "contiguous", self.fillMode or "contiguous", {
				{ value = "contiguous", label = "Contiguous area" },
				{ value = "matching", label = "All matching tiles" },
				{ value = "rectangle", label = "Rectangle" },
			}, function(v)
				self.fillMode = v
				self:options()
			end, 104)
		elseif tool == "sample" then
			choose(
				if self.sampleLayer then "This layer" else "Top artwork",
				self.sampleLayer and "layer" or "top",
				{ { value = "top", label = "Top artwork" }, { value = "layer", label = "This tile layer" } },
				function(v)
					self.sampleLayer = v == "layer"
					self:options()
				end,
				104
			)
		elseif tool == "hand" or tool == "zoom" then
			button("Fit", 42, function()
				self:fit()
			end)
			button("100%", 48, function()
				self:zoom(self.canvas.AbsoluteSize / 2, 1 / self.camera.scale)
			end)
		end
		if tool == "collision" then
			if doc and doc.map.view == "side" then
				choose(self.sideKind, self.sideKind, { "inherit", "none", "solid", "platform", "ladder" }, function(v)
					self.sideKind = v
					self:options()
				end, 90)
			else
				-- The fourth mode draws on the selection, so its name says which target that is.
				local target = CanvasTools.drawTarget(doc, self.c.selection, self.c.mode)
				local onSelection = if target and target.kind == "definition"
					then "Draw on all copies"
					elseif target then "Draw on this copy"
					else "Draw on a copy"
				choose(
					({ select = "Select shape", block = "Draw Block", open = "Draw Open", shape = onSelection })[self.collisionMode],
					self.collisionMode,
					{
						{ value = "select", label = "Select shape" },
						{ value = "block", label = "Draw Block" },
						{ value = "open", label = "Draw Open" },
						{ value = "shape", label = onSelection },
					},
					function(v)
						self.collisionMode = v
						self:options()
					end,
					136
				)
				if self.collisionMode ~= "select" then
					choose(
						if self.collisionShape == "rect" then "Rectangle" else "Circle",
						self.collisionShape,
						{ { value = "rect", label = "Rectangle" }, { value = "circle", label = "Circle" } },
						function(v)
							self.collisionShape = v
							self:options()
						end,
						86
					)
				end
			end
		end
		if self.c.mode == "Play" then
			button("Resume Play", 96, function()
				self:setDress(false)
			end)
			button(if self.c.locked then "Retry save" else "Save and Lock", 106, function()
				self.c:saveDress()
			end)
		elseif doc then
			button(if self.walk then "Stop walk" else "Walk", 74, function()
				self:walkPreview()
			end, self.walk)
		end
	end
	function E:mapMenu()
		self:dialog("Maps", function(body, close)
			local y = 0
			for _, id in ipairs(U.keys(self.c:mapCatalog())) do
				local map = self.c:mapCatalog()[id]
				y = self:sectionButton(
					body,
					map.name .. (if id == self.c.project.startMapId then " · start" else ""),
					y,
					function()
						self.c:switch(id)
						self:fit()
						close()
					end
				)
			end
			if self.c.mode == "Edit" then
				y = self:sectionButton(body, "New map…", y + 8, function()
					close()
					self:newMapDialog()
				end)
				if self.c.mapId then
					y = self:sectionButton(body, "Use this map at game start", y, function()
						self.c:execute(
							{ { kind = "setProject", patch = { startMapId = self.c.mapId } } },
							"Choose start map"
						)
						close()
					end)
					y = self:sectionButton(body, "Delete this map…", y, function()
						local doc = self.c:doc()
						self:draftForm("Delete " .. doc.map.name, function(f)
							f:label(
								"Deletes this map. References from other maps must be removed first. Native Undo restores the map.",
								70
							)
							f:save("Delete map", function()
								local nextId
								for id in pairs(self.c.project.maps) do
									if id ~= doc.id then
										nextId = id
										break
									end
								end
								self.c:execute(
									{ { kind = "removeMap", mapId = doc.id, startMapId = nextId } },
									"Delete map"
								)
							end)
						end)
					end)
				end
				y = self:sectionButton(body, "Recovery…", y + 8, function()
					close()
					self:recoveryDialog()
				end)
			end
		end)
	end
	function E:rowMenu()
		local doc = self.c:doc()
		if not doc then
			return
		end
		self:dialog("Selection actions", function(body, close)
			local y = 0
			local cells = self.c.selection.cells
			local actions = if cells
				then {
					{
						"Copy",
						function()
							self:copyCells(false)
						end,
					},
					{
						"Cut",
						function()
							self:copyCells(true)
						end,
					},
					{
						"Fill",
						function()
							self:fillSelection()
						end,
					},
					{
						"Erase",
						function()
							self:delete()
						end,
					},
					{
						"Replace…",
						function()
							self:replaceDialog()
						end,
					},
					{
						"Layer via copy",
						function()
							self:cellAction({ copy = true, newLayerName = "Selection copy" })
						end,
					},
					{
						"Layer via cut",
						function()
							self:cellAction({ newLayerName = "Selection" })
						end,
					},
				}
				else {
					{
						"Duplicate",
						function()
							self:duplicate()
						end,
					},
					{
						"Delete",
						function()
							self:delete()
						end,
					},
					{
						"Group",
						function()
							self:group()
						end,
					},
					{
						"Ungroup",
						function()
							self:ungroup()
						end,
					},
					{
						"Move up",
						function()
							self:reorder(1)
						end,
					},
					{
						"Move down",
						function()
							self:reorder(-1)
						end,
					},
					{
						"Merge tile layers…",
						function()
							self:merge()
						end,
					},
					{
						"Replace artwork…",
						function()
							self:replaceDialog()
						end,
					},
					{
						"Move into / follow…",
						function()
							self:parentDialog()
						end,
					},
					{
						"Move to top level",
						function()
							self.c:execute(
								{ { kind = "moveNodes", mapId = doc.id, keys = self.c.selection.nodes } },
								"Move to top level"
							)
						end,
					},
				}
			for _, action in ipairs(actions) do
				y = self:sectionButton(body, action[1], y, function()
					close()
					action[2]()
				end)
			end
			if self.clipboard then
				self:sectionButton(body, "Paste in place", y + 6, function()
					close()
					self:pasteCells(true)
				end)
			end
		end)
	end
	function E:contextBar()
		ui.clear(self.context)
		local selection = self.c.selection
		local doc = self.c:doc()
		local actions = {}
		if selection.cells then
			actions = {
				{
					"Fill",
					function()
						self:fillSelection()
					end,
				},
				{
					"Erase",
					function()
						self:delete()
					end,
				},
				{
					"Replace",
					function()
						self:replaceDialog()
					end,
				},
				{
					"Copy",
					function()
						self:copyCells(false)
					end,
				},
			}
		elseif selection.collision then
			actions = { {
				"Delete shape",
				function()
					self:delete()
				end,
			} }
		elseif doc and #selection.nodes == 1 then
			local node = doc.map.tree[selection.nodes[1]]
			if node and node.kind == "object" then
				local object = doc.tileObjects[node.id]
				actions = {
					{
						"Add exit",
						function()
							self:exitDialog(object)
						end,
					},
					{
						if self.code then "Code on" else "Code",
						function()
							if self.code then
								self.code = false
								self:refresh()
							else
								self:codeDialog(object)
							end
						end,
						self.code,
					},
					{
						"States",
						function()
							self:stateDialog(object)
						end,
					},
					{
						"Replace",
						function()
							self:replaceDialog()
						end,
					},
				}
			end
		elseif #selection.nodes > 1 then
			actions = {
				{
					"Group",
					function()
						self:group()
					end,
				},
				{
					"Replace",
					function()
						self:replaceDialog()
					end,
				},
			}
		end
		self.context.Visible = #actions > 0 and not self.modal
		local width = math.max(120, math.min(360, self.canvas.AbsoluteSize.X - 16))
		self.context.Size = UDim2.fromOffset(width, 32)
		for i, action in ipairs(actions) do
			local button = self:button(
				self.context,
				action[1],
				UDim2.new((i - 1) / #actions, 2, 0, 0),
				UDim2.new(1 / #actions, -4, 0, 30),
				action[2],
				action[3]
			)
			button.ZIndex = 90001
		end
		self:positionContext()
	end
	function E:positionContext()
		if not self.context.Visible then
			return
		end
		local b = self.contextBounds
		local shape = self.selectionBounds or self.gizmo and self.gizmo.shape
		if shape then
			local w, h = shape.w or shape.r * 2, shape.h or shape.r * 2
			b = { shape.x - w / 2, shape.y - h / 2, shape.x + w / 2, shape.y + h / 2 }
		end
		local size = self.canvas.AbsoluteSize
		local width = self.context.Size.X.Offset
		local x, y = size.X / 2 - width / 2, size.Y - 42
		if b then
			x = ((b[1] + b[3]) / 2 - self.camera.x) * self.camera.scale - width / 2
			y = (b[4] - self.camera.y) * self.camera.scale + 10
			if y + 32 > size.Y - 8 then
				y = (b[2] - self.camera.y) * self.camera.scale - 42
			end
		end
		self.context.Position = UDim2.fromOffset(
			math.clamp(x, 8, math.max(8, size.X - width - 8)),
			math.clamp(y, 8, math.max(8, size.Y - 40))
		)
	end
	function E:updateStatus()
		if not self.status then
			return
		end
		local doc = self.c:doc()
		local function bounded(text)
			local cells = self.c.selection.cells
			if not cells then
				return text
			end
			if cells[self:paintLayer()] or self.c.tool == "erase" and self.eraseAll then
				return text .. " · only inside the selection"
			end
			return "The selection is on another layer · Ctrl+D deselects"
		end
		local hint
		if self.c.problem then
			hint = self.c.problem
		elseif self.messageUntil and os.clock() < self.messageUntil then
			hint = self.c.message
		elseif not doc then
			hint = "Import artwork into the Library, or create a map"
		elseif self.walk then
			hint = "Walk with WASD or arrows · P returns to editing"
		elseif
			self.c.tool == "place"
			and (not self.brush or (self.brush.kind ~= "slice" and self.brush.kind ~= "character"))
		then
			hint = "Choose an object or character in the Library to place · V returns to Move"
		elseif self.c.tool == "place" then
			local folder, problem = self:placementFolder(doc)
			hint = problem
				or "Click or drag to place independent copies in "
					.. (if folder then doc.map.tree[folder].name else "a new Objects folder")
					.. (if self.c.snap then " · Snap aligns them to the grid" else " · Snap is off")
					.. " · V returns to Move"
		elseif self.c.tool == "select" then
			hint = if self.c.tab == "Terrain"
				then (if self.selectAll
					then "Drag to select cells on all visible layers"
					else "Drag to select cells on this layer")
				else "Drag to select instances"
		elseif self.c.tool == "collision" then
			hint = if doc.map.view == "side"
				then bounded("Paint " .. self.sideKind .. " collision on occupied cells")
				elseif self.collisionMode == "select" then "Select a red or green shape to move, resize or delete it"
				elseif self.collisionMode == "shape" then CanvasTools.drawHint(
					self.c.project,
					doc,
					self.c.selection,
					self.c.mode
				)
				else "Drag to draw " .. self.collisionMode .. " collision · coordinates are free"
		elseif self.c.tool == "paint" then
			hint = if self.brush
				then bounded("Drag to paint on " .. doc.map.layers[self:paintLayer()].name)
				else "Choose artwork in the Library to paint"
		elseif self.c.tool == "erase" then
			hint =
				bounded(if self.eraseAll then "Drag to erase on all unlocked layers" else "Drag to erase on this layer")
		elseif self.c.tool == "fill" then
			hint = bounded("Click to fill with the chosen tile or terrain set")
		elseif self.c.tool == "sample" then
			hint = "Click artwork to use it as the brush"
		elseif self.c.tool == "hand" then
			hint = "Drag to pan the canvas"
		elseif self.c.tool == "zoom" then
			hint = "Click to zoom in · Option/Alt-click zooms out"
		else
			hint =
				"Click to select · drag art to move it · drag elsewhere to select instances · Option/Alt-drag duplicates"
		end
		local point = self:pointer()
		local location = ""
		if
			doc
			and point.X >= 0
			and point.Y >= 0
			and point.X < self.canvas.AbsoluteSize.X
			and point.Y < self.canvas.AbsoluteSize.Y
		then
			local x, y = self:world(point)
			local u, v = math.floor(x / doc.map.cellSize), math.floor(y / doc.map.cellSize)
			location = if u >= 0
					and v >= 0
					and u < doc.map.width
					and v < doc.map.length
				then " · cell " .. u .. ", " .. v
				else " · outside map"
		end
		local value = (hint or "Ready") .. location .. " · " .. math.floor(self.camera.scale * 100 + 0.5) .. "%"
		if self.status.Text ~= value then
			self.status.Text = value
			self.widget:SetAttribute("Studio2DStatus", value)
		end
	end
	function E:fillSelection()
		local selection = assert(self.c.selection.cells, "Select cells to fill")
		local doc = self.c:doc()
		local reference = self:brushReference()
		local ops = {}
		for _, id in ipairs(CellSelection.layers(doc, selection)) do
			local cells = {}
			for _, key in ipairs(U.keys(selection[id])) do
				local u, v = U.cell(key)
				table.insert(cells, { u = u, v = v, ref = U.copy(reference) })
			end
			table.insert(ops, { kind = "paint", mapId = doc.id, layerId = id, cells = cells })
		end
		self.c:execute(ops, "Fill selected cells")
	end
	function E:nudge(dx, dy)
		local doc = self.c:doc()
		if not doc then
			return
		end
		if self.c.selection.cells then
			self:cellAction({ dx = dx, dy = dy })
			return
		end
		if self.c.selection.collision then
			local target = CanvasTools.target(self.c.project, doc, self.c.selection, true)
			assert(target, "Unlock the collision to move it")
			local shape = U.copy(target.shape)
			shape.x += dx
			shape.y += dy
			self.c:execute({ CanvasTools.shapeCommand(target, shape) }, "Nudge collision")
			return
		end
		local ops = self:moveOps(self.c.selection.nodes or {}, dx, dy, doc)
		if #ops > 0 then
			self.c:execute(ops, "Nudge selection")
		end
	end
	local function listed(list)
		if list.count == 0 then
			return "none"
		end
		local more = list.count - #list.paths
		return table.concat(list.paths, "\n") .. (if more > 0 then "\n… and " .. more .. " more" else "")
	end
	local function savedAt(milliseconds)
		local ok, text = pcall(function()
			return DateTime.fromUnixTimestampMillis(math.floor(milliseconds)):FormatLocalTime("HH:mm:ss", "en-us")
		end)
		return if ok then text else "unknown time"
	end
	function E:backupRecovery(f)
		f:label("The saved project cannot be read. Restore one saved backup, or undo an outside change.", 42)
		local reviewed, review = pcall(self.c.recoveryReview, self.c)
		if not reviewed then
			f:label("Backups cannot be reviewed: " .. tostring(review), 62)
			return
		end
		if review.outsideUndo then
			f:label(
				"Studio's newest undo step is “"
					.. review.outsideUndo
					.. "”. Studio2D did not make it. If it removed project entries, Undo restores them exactly and keeps later edits.",
				62
			)
		end
		if not review.backups[1] then
			f:label("No complete Studio2D backup is available.")
		end
		for _, backup in ipairs(review.backups) do
			local title = savedAt(backup.createdAt or 0) .. " · " .. backup.id
			if not backup.restorable then
				f:label(title .. "\nCannot restore: " .. tostring(backup.problem), 62)
				continue
			end
			f:label(
				string.format(
					"%s\nRemoves %d, puts back %d, changes %d entries",
					title,
					backup.removes.count,
					backup.restores.count,
					backup.changes.count
				),
				42
			)
			f:action("Review restore…", function()
				self:draftForm("Restore backup", function(g)
					g:label(title, 28)
					g:label(
						"Removes " .. backup.removes.count .. " entries now in the project:\n" .. listed(backup.removes),
						150
					)
					g:label("Puts back " .. backup.restores.count .. " entries:\n" .. listed(backup.restores), 150)
					g:label("Changes " .. backup.changes.count .. " entries:\n" .. listed(backup.changes), 150)
					g:label("Studio2D keeps the current store as a backup. Undo returns it exactly.", 42)
					g:save("Restore this backup", function()
						self.c:restoreBackup(backup.id, review.manifest)
					end)
				end)
			end)
		end
	end
	function E:outsideDialog(outside)
		self:closeDialog(true)
		self:draftForm("Project changed outside Studio2D", function(f)
			f:label(outside.message, 150)
			if outside.readable then
				f:save("Continue editing", function()
					self.c:acknowledgeOutside()
				end)
			else
				f:action("Recovery…", function()
					self:recoveryDialog()
				end)
			end
		end)
		self.outsideModal = self.modal
	end
	function E:recoveryDialog()
		assert(self.c.mode == "Edit", "Recovery is available after Stop")
		self:draftForm("Recovery", function(f)
			local pending = self.c.storage:pending()
			if pending then
				f:label("An interrupted transaction is present. Restore its exact saved preimage before editing.", 62)
				f:save("Restore interrupted transaction", function()
					self.c:recover(pending)
				end)
			elseif self.c.problem then
				self:backupRecovery(f)
			elseif not self.c.pendingDraft then
				f:label("No interrupted transaction or retained Set Dress draft.")
			end
			if self.c.pendingDraft then
				f:label(
					"A complete Set Dress draft is held in plugin memory. Retry after resolving the conflict. Closing or reloading the plugin discards this unsaved draft.",
					86
				)
				f:save("Retry Set Dress save", function()
					self.c:acceptSave(self.c.pendingDraft)
					self.c.pendingDraft = nil
				end)
				f:save("Discard retained draft", function()
					if self.c.pendingSavePlan then
						self.c.tx:cancel(self.c.pendingSavePlan.plan.id)
						self.c.pendingSavePlan = nil
					end
					self.c.pendingDraft = nil
					self.c:status("Retained draft discarded")
				end)
			end
			if self.c.setupProblem then
				f:label(self.c.setupProblem, 90)
				f:save("Retry game setup", function()
					self.c:setup()
				end)
			end
		end)
	end
	function E:setupPrompt()
		self:closeDialog(true)
		self:draftForm("Make this a Studio2D game?", function(f)
			f:label(
				"Adds the Studio2D engine and turns off Roblox avatars during Play. Your own scripts stay in place.",
				70
			)
			f:save("Set up game", function()
				self.c.setupConsent = true
				self.c:setup()
			end)
			f:action("Later", function(_, close)
				self.c.setupDeferred = true
				close()
			end)
		end)
	end
end
return Chrome
