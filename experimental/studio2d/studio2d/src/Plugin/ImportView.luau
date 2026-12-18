-- The Import review window: the picked files, the pages and facts that the import would change,
-- and the progress of an import that has started.
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local Facts = require(S.Facts)
local Adapter = require(script.Parent.IntakeAdapter)
local PNG = require(script.Parent.PixelPNG)
local Jobs = require(script.Parent.ImportJobs)
local V = {}
local function label(parent, value, y, height)
	local text = Instance.new("TextLabel")
	text.Text = value
	text.Position = UDim2.fromOffset(10, y)
	text.Size = UDim2.new(1, -20, 0, height or 28)
	text.BackgroundTransparency = 1
	text.TextColor3 = Color3.fromRGB(214, 221, 232)
	text.Font = Enum.Font.SourceSans
	text.TextSize = 15
	text.TextWrapped = true
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.Parent = parent
	return y + (height or 28) + 6
end
V.label = label
function V.source(draft)
	return draft.plan and draft.plan.library.imports[draft.importId or draft.newImportId]
end
function V.pageId(draft, member)
	local record = V.source(draft)
	for key, id in pairs(record and record.pages or {}) do
		if Facts.parse(key)[2] == member then
			return id
		end
	end
	return nil
end
-- An editor draft lives only while its review is open.
local function reviewed(draft)
	return U.copy({ settings = draft.settings, bindings = draft.bindings, choices = draft.choices })
end
function V.changed(draft)
	if draft.job then
		return false
	end
	local ui = draft.ui
	if draft.cutReview then
		return not U.equal(draft.baseline.library, draft.cutState.library)
	end
	return not U.equal(reviewed(draft), ui.initial)
		or (ui.cuts ~= nil and not U.equal(ui.cuts.rectangles, ui.cuts.initial))
end
function V.discard(editor, draft)
	if draft.job then
		return
	end -- Closing the view does not cancel work that has started.
	if editor.c.importDrafts[draft.id] ~= draft then
		return
	end
	if draft.busy then
		draft.closed = true
		return
	end
	editor.c:cancelImport(draft.id)
end
function V.own(editor, draft)
	local ui = draft.ui
	ui.owner = ui.owner
		or {
			question = if draft.cutReview then "Discard cut changes?" else "Discard this import?",
			yes = if draft.cutReview then "Discard changes" else "Discard import",
			no = "Keep reviewing",
			changed = function()
				return editor.c.importDrafts[draft.id] == draft and V.changed(draft)
			end,
			discard = function()
				V.discard(editor, draft)
			end,
		}
	ui.initial = ui.initial or reviewed(draft)
	editor:own(ui.owner)
end
function V.rebuild(editor, draft, patch)
	if draft.ui and not draft.ui.replaying and patch and not draft.job then
		local ui = draft.ui
		ui.undo = ui.undo or {}
		ui.redo = {}
		table.insert(ui.undo, reviewed(draft))
		while #ui.undo > 32 or #U.encode(ui.undo) > 524288 do
			table.remove(ui.undo, 1)
		end
	end
	if patch and patch.settings and not patch.choices then
		patch.choices = {}
	end
	local panel = editor.modal
	editor.c:reviewImport(draft.id, patch)
	if draft.closed then
		editor.c:cancelImport(draft.id)
	elseif not editor.destroyed and editor.modal == panel then
		V.show(editor, draft)
		return true
	end
	return false
end
-- Bindings reacquire source; Library cuts reopen the shared workspace.
function V.adjust(editor, importId, member, screen)
	if screen == "binding" then
		V.pick(editor, importId, member, screen)
		return
	end
	for key, pageId in pairs(editor.c.project.library.imports[importId].pages) do
		if Facts.parse(key)[2] == member then
			V.editPage(editor, pageId)
			return
		end
	end
	error("The imported page is missing")
end
function V.editPage(editor, pageId, sliceId)
	local draft = editor.c:startCutReview(pageId, true)
	draft.ui.focusSlice = sliceId
	V.show(editor, draft)
end
function V.focus(editor, draft, member, screen)
	if not (draft.members and draft.members[member]) then
		editor.c:status(member .. " is not among the picked files; pick it to adjust that page")
		return
	end
	if screen == "binding" then
		V.binding(editor, draft, member)
		return
	end
	if draft.plan and draft.plan.report.structuredPages[member] then
		return
	end
	local config = (draft.settings.pages or {})[member] or {}
	if (config.mode or draft.settings.mode) == "grid" then
		V.grid(editor, draft, member)
	else
		V.cuts(editor, draft, member)
	end
end
-- A job with no draft has no review to show, so its window offers only the steps that need none.
function V.unfinished(editor, job, choose)
	local c = editor.c
	local members = Jobs.members(job)
	local named = table.concat(members, ", ", 1, math.min(#members, 3))
	if #members > 3 then
		named ..= " and " .. (#members - 3) .. " more"
	end
	local text = (if job.editor then "" else "An agent started this import. ")
		.. (if named ~= "" then named else "This import")
		.. " needs its source files."
	if (job.total or 0) > 0 then
		text ..= string.format(" %d of %d image parts are uploaded.", job.completed or 0, job.total)
	end
	editor:dialog("Unfinished import", function(body, close)
		local y = label(body, text .. " Choose the same files to resume it, or cancel it.", 0, 64)
		y = editor:sectionButton(body, "Choose files…", y, function()
			close()
			choose()
		end)
		editor:sectionButton(body, "Cancel import", y, function()
			close()
			c:cancelImport(job.id)
			c:status("Import cancelled.")
		end)
	end)
end
function V.pick(editor, importId, focus, screen, returned)
	local c = editor.c
	assert(c.mode == "Edit" and not c.playing, "Import is available after Stop")
	local job = not returned and c:returningImportJob()
	if job then
		local draft = c.importDrafts[job.id]
		if draft then
			V.show(editor, draft)
		else
			V.unfinished(editor, job, function()
				V.pick(editor, importId, focus, screen, true)
			end)
		end
		return
	end
	local panel = editor.modal
	local baseline, token = c:importBaseline()
	local files, handles = Adapter.pick()
	local held = true
	local function release()
		if held then
			held = false
			for _, file in pairs(handles) do
				file:Destroy()
			end
		end
	end
	if #files == 0 or editor.destroyed or c.destroyed or editor.modal ~= panel then
		release()
		return
	end
	local jobId = c:importJobFor(files)
	if jobId then
		local draft = c.importDrafts[jobId]
		if draft then
			release()
		else
			held = false
			draft = c:restoreImport(jobId, files, handles)
		end
		if draft then
			V.show(editor, draft)
		end
		return
	end
	local function start(target)
		local currentPanel = editor.modal
		local ok, draft =
			pcall(c.startImport, c, files, target, handles, baseline, true, token, { requireIntent = true })
		if not ok then
			release()
			error(draft, 0)
		end
		held = false
		if not editor.destroyed and editor.modal == currentPanel then
			V.show(editor, draft)
			if focus then
				V.focus(editor, draft, focus, screen)
			end
		else
			c:cancelImport(draft.id)
		end
	end
	if not importId then
		local same = {}
		for id, record in pairs(baseline.library.imports) do
			if record.fileName == files[1].name then
				table.insert(same, { id = id, record = record })
			end
		end
		table.sort(same, function(a, b)
			return a.id < b.id
		end)
		if #same > 0 then
			editor:dialog("This source was imported before", function(body, close)
				local function choose(target)
					editor.modalCleanup = nil
					close()
					start(target)
				end
				local y = 0
				for _, entry in ipairs(same) do
					y = editor:sectionButton(body, "Reimport " .. entry.record.fileName, y, function()
						choose(entry.id)
					end)
				end
				y = editor:sectionButton(body, "Import as new artwork", y + 8, function()
					choose(nil)
				end)
				editor:sectionButton(body, "Cancel", y, close)
			end)
			editor.modalCleanup = release
			return
		end
	end
	start(importId)
end
local function factName(key)
	local p = Facts.parse(key)
	local path = {}
	for i = 3, #p do
		table.insert(path, p[i])
	end
	return p[2] .. " · " .. table.concat(path, "."), p, path
end
local function brief(value)
	local s = U.encode(value)
	return if #s > 220 then s:sub(1, 216) .. " …" else s
end
function V.values(editor, row, back)
	editor:showValues("Complete fact values", {
		{ label = "Studio", value = row.before },
		{ label = "Previous source", value = row.base },
		{ label = "New source", value = row.source },
	}, back)
end
function V.geometry(editor, draft, group)
	local function choose(value)
		local choices = U.copy(draft.choices)
		for _, key in ipairs(group.keys) do
			choices[key] = value
		end
		V.rebuild(editor, draft, { choices = choices })
	end
	editor:draftForm("Image and crop geometry", function(f)
		f:label(
			"Binding, crop, alpha and frame registration move together. Mixing an old image with new crop coordinates can show the wrong art.",
			70
		)
		local names = {}
		for _, id in ipairs(group.pages) do
			table.insert(names, (draft.plan.library.pages[id] or {}).name or id)
		end
		f:label(table.concat(names, ", ") .. " · " .. #group.keys .. " facts · " .. group.choice, 48)
		f:action("Use file geometry", function()
			choose("file")
		end)
		f:action("Keep Studio geometry", function()
			choose("studio")
		end)
		f:label(
			"If newly imported art has no previous geometry, Keep Studio remains a draft. Choose File or cancel that import.",
			54
		)
		f:action("Back to import review", function()
			V.show(editor, draft)
		end)
	end)
end
function V.facts(editor, draft, title, rows)
	local page = 1
	local function geometryFor(key)
		for _, group in ipairs(draft.plan.report.geometryGroups or {}) do
			if table.find(group.keys, key) then
				return group
			end
		end
	end
	local function choose(value, one)
		local choices = U.copy(draft.choices)
		for _, row in ipairs(one and { one } or rows) do
			local _, p, path = factName(row.key)
			if geometryFor(row.key) then
				for _, key in ipairs(geometryFor(row.key).keys) do
					choices[key] = value
				end
			elseif Facts.editable[p[1]][path[1]] and path[#path] ~= "removed" then
				choices[row.key] = value
			end
		end
		V.rebuild(editor, draft, { choices = choices })
	end
	local show
	show = function()
		editor:draftForm(title, function(f)
			f:label(#rows .. " changes · page " .. page .. " / " .. math.max(1, math.ceil(#rows / 15)), 30)
			f:action("Keep Studio for this group", function()
				choose("studio")
			end)
			f:action("Use file for this group", function()
				choose("file")
			end)
			for i = (page - 1) * 15 + 1, math.min(#rows, page * 15) do
				local row = rows[i]
				local name, p, path = factName(row.key)
				local geometry = geometryFor(row.key)
				f:heading(name)
				f:label(
					(row.reader or "source omission")
						.. " · "
						.. row.choice
						.. (if row.conflict then " · conflict" else "")
						.. "\nStudio: "
						.. brief(row.before)
						.. "\nFile: "
						.. brief(row.source),
					100
				)
				f:action("Read complete values", function()
					V.values(editor, row, show)
				end)
				if geometry then
					f:action("Choose image/crop geometry together…", function()
						V.geometry(editor, draft, geometry)
					end)
				elseif Facts.editable[p[1]][path[1]] and path[#path] ~= "removed" then
					f:action("Keep this Studio value", function()
						choose("studio", row)
					end)
					f:action("Use this file value", function()
						choose("file", row)
					end)
				end
			end
			if page > 1 then
				f:action("Previous changes", function()
					page -= 1
					show()
				end)
			end
			if page * 15 < #rows then
				f:action("More changes", function()
					page += 1
					show()
				end)
			end
			f:action("Back to import review", function()
				V.show(editor, draft)
			end)
		end, 850, 700)
	end
	show()
end
function V.show(editor, draft)
	if editor.destroyed or editor.c.destroyed or editor.c.importDrafts[draft.id] ~= draft then
		return
	end
	local plan = draft.plan
	draft.ui = draft.ui or { page = 1 }
	draft.ui.cuts = nil
	V.own(editor, draft)
	editor:dialog(if draft.importId then "Review reimport" else "Import artwork", function(body, close)
		local y = label(
			body,
			"Advanced source details. Return to the workspace to import; publishing and binding are handled by the plugin.",
			0,
			66
		)
		y = editor:sectionButton(body, "Back to workspace", y, function()
			V.show(editor, draft)
		end)
		if not (plan and plan.ready) then
			y = label(
				body,
				"Apply is unavailable until the blocking issues and image bindings below are resolved.",
				y,
				44
			)
		end
		if draft.problem then
			y = label(body, draft.problem, y, 80)
		end
		if plan then
			y = label(
				body,
				string.format(
					"%d definitions · %d Studio conflicts · %d removed records",
					plan.report.definitions,
					plan.report.conflicts,
					#plan.report.removed
				),
				y
			)
			y = label(
				body,
				"Pixel-derived kind, base and collision are proposals. Inspect openings and supports before Apply. Changing cut settings resets draft conflict choices.",
				y,
				48
			)
			for _, issue in ipairs(plan.report.issues) do
				if issue.member and (draft.members or {})[issue.member] and issue.member:lower():match("%.png$") then
					continue
				end
				y = label(
					body,
					(if issue.blocking then "Needs attention: " else "Review: ")
						.. (issue.member and issue.member .. " · " or "")
						.. issue.message,
					y,
					48
				)
			end
		end
		local collisionMembers = {}
		for _, member in pairs(draft.settings.collisionImages or {}) do
			collisionMembers[member] = true
		end
		local pages = {}
		for _, member in ipairs(U.keys(draft.members or {})) do
			if member:lower():match("%.png$") then
				table.insert(pages, member)
			end
		end
		draft.ui.page = math.clamp(draft.ui.page, 1, math.max(1, math.ceil(#pages / 8)))
		y = editor:heading(body, "Pages · " .. draft.ui.page .. " / " .. math.max(1, math.ceil(#pages / 8)), y + 6)
		for i = (draft.ui.page - 1) * 8 + 1, math.min(#pages, draft.ui.page * 8) do
			local member = pages[i]
			local valid, header = pcall(PNG.header, draft.members[member].bytes)
			local excluded = (draft.settings.exclude or {})[member] == true
			y = editor:heading(
				body,
				member
					.. (
						if excluded
							then " · excluded"
							elseif valid then " · " .. header.width .. " × " .. header.height
							else " · invalid PNG"
					),
				y + 6
			)
			y = editor:sectionButton(body, (if excluded then "Include · " else "Exclude · ") .. member, y, function()
				local settings = U.copy(draft.settings)
				settings.exclude = settings.exclude or {}
				settings.exclude[member] = if excluded then nil else true
				V.rebuild(editor, draft, { settings = settings })
			end)
			for _, issue in ipairs(plan and plan.report.issues or {}) do
				if issue.member == member then
					y = label(
						body,
						(if issue.blocking then "Needs attention: " else "Review: ") .. issue.message,
						y,
						56
					)
				end
			end
			if excluded then
				y = label(
					body,
					"Not imported. Required metadata or collision dependencies must still be included.",
					y,
					42
				)
				continue
			elseif not valid then
				y = label(
					body,
					"This PNG cannot be read. Exclude it if optional, or cancel and pick a repaired source file.",
					y,
					48
				)
				continue
			elseif collisionMembers[member] then
				y = label(body, "Local collision source only; not uploaded as artwork.", y)
				continue
			end
			y = editor:sectionButton(body, "Bind Asset Manager image / page parts…", y, function()
				V.binding(editor, draft, member)
			end)
			y = editor:sectionButton(body, "Preview page and slice outlines", y, function()
				V.page(editor, draft, member)
			end)
			local structured = plan and plan.report.structuredPages[member]
			if structured then
				y = label(
					body,
					"Geometry comes from " .. tostring(structured) .. ". Use its source export and mappings below.",
					y,
					42
				)
			else
				local config = (draft.settings.pages or {})[member] or {}
				local mode = config.mode or draft.settings.mode or "objects"
				local content = config.content or (if mode == "grid" then "tiles" else "objects")
				y = label(
					body,
					"Content: "
						.. content
						.. " · Slicing: "
						.. mode
						.. " · Bare-art collision: "
						.. (
							config.collision
							or draft.settings.rawCollision
							or (if draft.importId then "suggested" else "none")
						),
					y,
					44
				)
				y = editor:sectionButton(body, "Tiles / Objects / Animation · slicing settings…", y, function()
					V.configure(editor, draft, member)
				end)
				y = editor:sectionButton(body, "Named cuts / merge / split…", y, function()
					V.cuts(editor, draft, member)
				end)
				if content == "animation" then
					y = editor:sectionButton(body, "Animation order / timing / local preview…", y, function()
						V.animation(editor, draft, member)
					end)
				end
			end
			y = editor:sectionButton(body, "Collision image / overflow choices…", y, function()
				V.collision(editor, draft, member)
			end)
		end
		if draft.ui.page > 1 then
			y = editor:sectionButton(body, "Previous pages", y, function()
				draft.ui.page -= 1
				V.show(editor, draft)
			end)
		end
		if draft.ui.page * 8 < #pages then
			y = editor:sectionButton(body, "More pages", y, function()
				draft.ui.page += 1
				V.show(editor, draft)
			end)
		end
		for _, member in ipairs(U.keys(draft.members or {})) do
			if member:lower():match("%.json$") then
				y = editor:sectionButton(body, "Character mappings · " .. member, y, function()
					V.characters(editor, draft, member)
				end)
			end
		end
		if plan then
			for _, group in ipairs(plan.report.geometryGroups or {}) do
				if group.mixed or group.choice == "studio" then
					y = editor:sectionButton(body, "Image/crop geometry · " .. group.choice, y, function()
						V.geometry(editor, draft, group)
					end)
				end
			end
			local groups = {}
			for _, row in ipairs(plan.report.facts) do
				local parts = Facts.parse(row.key)
				local name = parts[3] .. (if row.conflict then " · Studio conflicts" else "")
				groups[name] = groups[name] or {}
				table.insert(groups[name], row)
			end
			y = editor:heading(body, "Changes by fact", y + 10)
			for _, name in ipairs(U.keys(groups)) do
				local rows = groups[name]
				y = editor:sectionButton(body, name .. " · " .. #rows, y, function()
					V.facts(editor, draft, name, rows)
				end)
			end
			if #plan.report.skipped > 0 then
				y = editor:sectionButton(body, "Skipped files · " .. #plan.report.skipped, y, function()
					local page = 1
					editor:draftForm("Skipped source files", function(f)
						for i = (page - 1) * 30 + 1, math.min(#plan.report.skipped, page * 30) do
							local row = plan.report.skipped[i]
							f:label(row.name .. " · " .. row.reason, 48)
						end
						if page > 1 then
							f:action("Previous", function(show)
								page -= 1
								show()
							end)
						end
						if page * 30 < #plan.report.skipped then
							f:action("More", function(show)
								page += 1
								show()
							end)
						end
						f:action("Back", function()
							V.show(editor, draft)
						end)
					end)
				end)
			end
		end
		y = editor:sectionButton(body, "Refresh review after scene edits", y + 6, function()
			V.rebuild(editor, draft, { refresh = true })
		end)
		y = editor:sectionButton(body, "Retry review", y + 6, function()
			V.rebuild(editor, draft)
		end)
		y = editor:sectionButton(body, "Reset draft conflict choices", y, function()
			V.rebuild(editor, draft, { choices = {} })
		end)
		editor:sectionButton(body, "Cancel import", y, close)
	end, 850, 700)
end
require(script.Parent.ImportWorkflows).extend(V)
require(script.Parent.ImportControls).extend(V)
require(script.Parent.ImportWorkspace).extend(V)
return V
