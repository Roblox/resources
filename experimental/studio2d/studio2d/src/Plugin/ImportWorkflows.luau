-- The dialogs of Import review for one page: its image, grid, collision, cuts and characters.
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local S = script.Parent.Parent.Shared
local U = require(S.Util)

local Intake = require(script.Parent.Intake)
local Adapter = require(script.Parent.IntakeAdapter)
local PNG = require(script.Parent.PixelPNG)
local Parts = require(script.Parent.ImportParts)
local Aseprite = require(script.Parent.AsepriteJSON)
local W = {}
local function imageId(value)
	local trimmed = value:match("^%s*(.-)%s*$")
	local id = trimmed:match("^%d+$") or trimmed:match("^rbxassetid://(%d+)$")
	assert(id and tonumber(id) > 0, "Enter a positive image ID or rbxassetid:// ID from Asset Manager")
	return "rbxassetid://" .. id
end
local function options(keys, empty)
	local result = {}
	if empty then
		table.insert(result, { value = "", label = empty })
	end
	for _, key in ipairs(keys) do
		table.insert(result, { value = key, label = key })
	end
	return result
end
function W.extend(V)
	local function pageSettings(draft, member, value)
		local settings = U.copy(draft.settings)
		settings.pages = settings.pages or {}
		local current = U.copy(settings.pages[member] or {})
		for key, v in pairs(value) do
			current[key] = U.copy(v)
		end
		settings.pages[member] = current
		return settings
	end
	V.pageSettings = pageSettings
	function V.binding(e, draft, member)
		local header = PNG.header(draft.members[member].bytes)
		local pageId = V.pageId(draft, member)
		local page = pageId and draft.plan.library.pages[pageId]
		local current = draft.bindings[member] or page or {}
		local image = (current.image or ""):match("%d+$") or ""
		local mode = if current.parts or header.width > 1024 or header.height > 1024 then "parts" else "single"
		local parts = U.copy(current.parts or {})
		local shown = 1
		e:draftForm("Image association · " .. member, function(f)
			f:label(
				"Optional recovery: associate an existing image ID (digits or rbxassetid://). Ordinary Import publishes the reviewed parts for you. Each image must be at most 1024 × 1024 and usable by this experience.",
				88
			)
			f:choice(
				"Binding",
				mode,
				{ { value = "single", label = "One image" }, { value = "parts", label = "Page parts" } },
				function(v)
					mode = v
				end
			)
			if mode == "single" then
				f:field("Image asset ID", image, function(v)
					image = v
				end)
			else
				f:label(
					"Associate existing uploads with these exact source rectangles. Left/Top are zero-based pixels; images must not be resized or resampled. Ordinary Import prepares and publishes these parts automatically. Asset Manager is an optional recovery route.",
					100
				)
				f:action("Suggest cuts that preserve artwork", function(show)
					parts = Parts.propose(
						header.width,
						header.height,
						if pageId then Parts.crops(draft.plan.library, pageId) else {}
					)
					shown = 1
					show()
				end)
				local keys = U.keys(parts)
				local count = math.max(1, math.ceil(#keys / 8))
				shown = math.clamp(shown, 1, count)
				f:label(#keys .. " parts · page " .. shown .. " / " .. count, 28)
				for i = (shown - 1) * 8 + 1, math.min(#keys, shown * 8) do
					local key = keys[i]
					local part = parts[key]
					local rect = part.rect
					f:heading(key)
					f:field("Image asset ID", (part.image or ""):match("%d+$") or "", function(v)
						part.image = v
					end)
					for _, field in ipairs({ "x", "y", "w", "h" }) do
						f:field(({ x = "Left", y = "Top", w = "Width", h = "Height" })[field], rect[field], function(v)
							rect[field] = v
						end, true)
					end
					f:action("Remove " .. key, function(show)
						parts[key] = nil
						show()
					end)
				end
				if shown > 1 then
					f:action("Previous parts", function(show)
						shown -= 1
						show()
					end)
				end
				if shown < count then
					f:action("More parts", function(show)
						shown += 1
						show()
					end)
				end
				f:action("Add a part", function(show)
					local i = 1
					while parts["part_" .. i] do
						i += 1
					end
					parts["part_" .. i] =
						{ rect = { x = 0, y = 0, w = math.min(1024, header.width), h = math.min(1024, header.height) } }
					show()
				end)
			end
			f:save("Associate these images and check", function()
				local binding = { confirmed = true }
				if mode == "single" then
					binding.image = imageId(image)
				else
					assert(next(parts), "Add or suggest page parts first")
					binding.parts = U.copy(parts)
					for _, part in pairs(binding.parts) do
						part.image = imageId(part.image or "")
					end
				end
				local bindings = U.copy(draft.bindings)
				bindings[member] = binding
				V.rebuild(e, draft, { bindings = bindings })
			end)
			f:action("Back to review", function()
				V.show(e, draft)
			end)
		end, 760, 700)
	end
	function V.grid(e, draft, member)
		V.configure(e, draft, member)
	end
	function V.collision(e, draft, member)
		local settings = U.copy(draft.settings)
		settings.collisionImages = settings.collisionImages or {}
		settings.approximate = settings.approximate or {}
		local choices = {}
		for _, name in ipairs(U.keys(draft.members)) do
			if name ~= member and name:lower():match("%.png$") then
				table.insert(choices, name)
			end
		end
		e:draftForm("Collision source · " .. member, function(f)
			f:label(
				"Nonzero alpha is painted collision. An opaque background blocks the whole crop. Use a same-layout PNG with a transparent background; it is never uploaded.",
				76
			)
			f:choice(
				"Collision PNG",
				settings.collisionImages[member] or "",
				options(choices, "Use artwork/defaults"),
				function(v)
					settings.collisionImages[member] = if v == "" then nil else v
				end
			)
			f:toggle(
				"Accept a box if exact geometry exceeds four shapes",
				settings.approximate[member] == true,
				function(v)
					settings.approximate[member] = if v then true else nil
				end
			)
			f:label(
				"A box can close an arch or doorway. For openings, use the cut editor to split the art or draw up to four collision shapes.",
				64
			)
			f:save("Review collision", function()
				V.rebuild(e, draft, { settings = settings })
			end)
			f:action("Back", function()
				V.show(e, draft)
			end)
		end)
	end
	function V.cuts(e, draft, member, session)
		local config = (draft.settings.pages or {})[member] or {}
		local state = session
			or {
				rectangles = U.copy(
					config.rectangles or (V.source(draft) and Intake.savedCuts(V.source(draft), member)) or {}
				),
				selected = {},
				page = 1,
				gap = config.gap or draft.settings.gap or 1.5,
			}
		state.initial = state.initial or U.copy(state.rectangles)
		draft.ui = draft.ui or { page = 1 }
		draft.ui.cuts = state
		local header = PNG.header(draft.members[member].bytes)
		local function back()
			V.cuts(e, draft, member, state)
		end
		local function edit(index)
			local r = U.copy(state.rectangles[index] or {
				x = 0,
				y = 0,
				w = math.min(16, header.width),
				h = math.min(16, header.height),
			})
			local name = r.name or ""
			e:draftForm("Named cut", function(f)
				f:field("Name (optional)", name, function(v)
					name = v
				end)
				for _, field in ipairs({ "x", "y", "w", "h" }) do
					f:field(({ x = "Left", y = "Top", w = "Width", h = "Height" })[field], r[field], function(v)
						r[field] = v
					end, true)
				end
				f:save("Keep this cut", function()
					assert(
						U.integer(r.x, 0, header.width - 1)
							and U.integer(r.y, 0, header.height - 1)
							and U.integer(r.w, 1, header.width - r.x)
							and U.integer(r.h, 1, header.height - r.y),
						"Cut is outside the image"
					)
					r.name = if name ~= "" then name else nil
					state.rectangles[index] = r
					back()
				end)
				f:action("Back", back)
			end)
		end
		e:draftForm("Object cuts · " .. member, function(f)
			f:label(
				"Named or connected cuts create Objects, or retain Animation when selected. Use grid slicing for Tiles.",
				48
			)
			local count = math.max(1, math.ceil(#state.rectangles / 20))
			state.page = math.clamp(state.page, 1, count)
			f:label(
				#state.rectangles
					.. " cuts · page "
					.. state.page
					.. " / "
					.. count
					.. ". Select rows to merge, split, inspect or edit collision. These are draft changes until reviewed.",
				64
			)
			f:action("Draw / select cuts on the page…", function()
				V.page(e, draft, member, state)
			end)
			f:action("Add a rectangle…", function()
				edit(#state.rectangles + 1)
			end)
			f:field("Gap joining (pixels)", state.gap, function(v)
				state.gap = v
			end, true)
			f:action("Recompute from transparent gaps", function()
				assert(U.finite(state.gap) and state.gap >= 0 and state.gap <= 32, "Gap joining must be 0–32 pixels")
				V.rebuild(e, draft, {
					settings = pageSettings(draft, member, {
						mode = "objects",
						gap = state.gap,
						content = if config.content == "animation" then "animation" else "objects",
					}),
				})
			end)
			for i = (state.page - 1) * 20 + 1, math.min(#state.rectangles, state.page * 20) do
				local r = state.rectangles[i]
				f:toggle(
					(r.name or ("Cut " .. i)) .. " · " .. r.x .. "," .. r.y .. " · " .. r.w .. " × " .. r.h,
					state.selected[i] == true,
					function(v)
						state.selected[i] = if v then true else nil
					end
				)
				f:action("Edit " .. (r.name or ("cut " .. i)), function()
					edit(i)
				end)
			end
			local selected = {}
			for i in pairs(state.selected) do
				if state.rectangles[i] then
					table.insert(selected, i)
				end
			end
			table.sort(selected)
			if #selected > 0 then
				f:action("Delete selected cuts", function(show)
					for i = #selected, 1, -1 do
						table.remove(state.rectangles, selected[i])
					end
					state.selected = {}
					show()
				end)
			end
			if #selected > 1 then
				f:action("Merge selected cuts", function(show)
					local x, y, right, bottom = math.huge, math.huge, 0, 0
					for _, i in ipairs(selected) do
						local r = state.rectangles[i]
						x = math.min(x, r.x)
						y = math.min(y, r.y)
						right = math.max(right, r.x + r.w)
						bottom = math.max(bottom, r.y + r.h)
					end
					for i = #selected, 1, -1 do
						table.remove(state.rectangles, selected[i])
					end
					table.insert(state.rectangles, { x = x, y = y, w = right - x, h = bottom - y })
					state.selected = {}
					show()
				end)
			end
			if #selected == 1 then
				local index = selected[1]
				local r = state.rectangles[index]
				f:action("Split selected cut…", function()
					local axis = "x"
					local cut = math.floor(r.w / 2)
					e:draftForm("Split cut", function(s)
						s:choice(
							"Direction",
							axis,
							{ { value = "x", label = "Vertical" }, { value = "y", label = "Horizontal" } },
							function(v)
								axis = v
								cut = math.floor((if v == "x" then r.w else r.h) / 2)
							end
						)
						s:field("Pixels from cut start", cut, function(v)
							cut = v
						end, true)
						s:save("Split", function()
							local field = if axis == "x" then "w" else "h"
							assert(U.integer(cut, 1, r[field] - 1), "Split must be inside the cut")
							local a, b = U.copy(r), U.copy(r)
							a[field] = cut
							b[axis] += cut
							b[field] -= cut
							a.facts = nil
							b.facts = nil
							if r.name then
								a.name = r.name .. " A"
								b.name = r.name .. " B"
							end
							state.rectangles[index] = a
							table.insert(state.rectangles, index + 1, b)
							state.selected = {}
							back()
						end)
						s:action("Back", back)
					end)
				end)
				f:action("Inspect selected pixels", function()
					V.page(e, draft, member, nil, r, back)
				end)
				f:action("Set selected cut collision…", function()
					local facts = r.facts or {}
					local initial = if facts.collision == "none"
						then { mode = "off" }
						elseif facts.hit then { mode = "on", shapes = facts.hit }
						else { mode = "inherit" }
					e:collisionChoiceDialog(
						"Cut collision",
						initial,
						{ { shape = "rect", offset = { x = r.w / 2, y = r.h / 2 }, size = { w = r.w, h = r.h } } },
						function(choice)
							r.facts = r.facts or {}
							if choice.mode == "inherit" then
								r.facts.collision = nil
								r.facts.hit = nil
							else
								r.facts.collision = if choice.mode == "off" then "none" else "solid"
								r.facts.hit = choice.shapes
							end
							back()
						end,
						"the cut’s top-left"
					)
				end)
			end
			if state.page > 1 then
				f:action("Previous cuts", function(show)
					state.page -= 1
					show()
				end)
			end
			if state.page < count then
				f:action("More cuts", function(show)
					state.page += 1
					show()
				end)
			end
			f:save("Review these cuts", function()
				V.rebuild(e, draft, {
					settings = pageSettings(draft, member, {
						mode = "rectangles",
						rectangles = state.rectangles,
						content = if config.content == "animation" then "animation" else "objects",
					}),
				})
			end)
			f:action("Back without using these cuts", function()
				V.show(e, draft)
			end)
		end, 800, 700)
	end
	function V.page(e, draft, member, editing, region, back)
		if e.destroyed then
			return
		end
		local prior = e.modal
		local rects = editing and editing.rectangles or {}
		if not editing then
			local pageId = V.pageId(draft, member)
			if pageId and not region then
				rects = Parts.crops(draft.plan.library, pageId)
			end
		end
		local image, width, height = Adapter.preview(assert(draft.members[member], "Page missing"), region)
		if e.destroyed or e.modal ~= prior then
			image:Destroy()
			return
		end
		local connections = {}
		local ended = false
		local drag, finish
		local function stopDrag()
			if drag then
				drag:Disconnect()
				drag = nil
			end
			if finish then
				finish:Disconnect()
				finish = nil
			end
		end
		local function cleanup()
			if ended then
				return
			end
			ended = true
			stopDrag()
			for _, connection in ipairs(connections) do
				connection:Disconnect()
			end
			image:Destroy()
		end
		e:dialog(member, function(body, close)
			local scale = math.min(720 / width, 430 / height)
			local preview = Instance.new("ImageLabel")
			preview.Parent = body
			preview.BackgroundColor3 = Color3.fromRGB(42, 45, 52)
			preview.BorderSizePixel = 0
			preview.ImageContent = Content.fromObject(image)
			preview.ResampleMode = Enum.ResamplerMode.Pixelated
			preview.Position = UDim2.fromOffset(10, 0)
			preview.Size = UDim2.fromOffset(width * scale, height * scale)
			local outlines = Instance.new("Frame")
			outlines.Parent = preview
			outlines.BackgroundTransparency = 1
			outlines.Size = UDim2.fromScale(1, 1)
			local function outline(r, selected)
				local box = Instance.new("Frame")
				box.Parent = outlines
				box.BackgroundTransparency = 1
				box.Position = UDim2.fromOffset(r.x * scale, r.y * scale)
				box.Size = UDim2.fromOffset(r.w * scale, r.h * scale)
				local stroke = Instance.new("UIStroke")
				stroke.Parent = box
				stroke.Color = if selected then Color3.fromRGB(255, 213, 95) else Color3.fromRGB(97, 196, 255)
				stroke.Thickness = if selected then 2 else 1
			end
			local function redraw()
				for _, n in ipairs(outlines:GetChildren()) do
					n:Destroy()
				end
				for i = 1, math.min(#rects, 512) do
					outline(rects[i], editing and editing.selected[i])
				end
				if editing then
					for i in pairs(editing.selected) do
						if i > 512 and rects[i] then
							outline(rects[i], true)
						end
					end
				end
			end
			redraw()
			table.insert(
				connections,
				e.widget.WindowFocusReleased:Connect(function()
					stopDrag()
					if not ended then
						redraw()
					end
				end)
			)
			local y = height * scale + 12
			if #rects > 512 then
				y = V.label(
					body,
					"Preview outlines show the first 512 cuts plus selected cuts. Every cut is available in the paged list.",
					y,
					48
				)
			end
			if editing then
				local drawing = false
				local modeButton
				modeButton = e:button(
					body,
					"Mode: select a cut",
					UDim2.fromOffset(10, y),
					UDim2.new(1, -20, 0, 28),
					function()
						drawing = not drawing
						modeButton.Text = if drawing then "Mode: drag a new rectangle" else "Mode: select a cut"
					end
				)
				y += 34
				local hit = Instance.new("TextButton")
				hit.Parent = preview
				hit.Text = ""
				hit.BackgroundTransparency = 1
				hit.Size = UDim2.fromScale(1, 1)
				local function pointer()
					local p = e.widget:GetRelativeMousePosition() - (preview.AbsolutePosition - e.root.AbsolutePosition)
					return math.clamp(math.floor(p.X / scale), 0, width), math.clamp(math.floor(p.Y / scale), 0, height)
				end
				hit.InputBegan:Connect(function(input)
					if ended or input.UserInputType ~= Enum.UserInputType.MouseButton1 then
						return
					end
					stopDrag()
					local x, ypos = pointer()
					if not drawing then
						local best, area
						for i, r in ipairs(rects) do
							if
								x >= r.x
								and x < r.x + r.w
								and ypos >= r.y
								and ypos < r.y + r.h
								and (not area or r.w * r.h < area)
							then
								best = i
								area = r.w * r.h
							end
						end
						editing.selected = if best then { [best] = true } else {}
						redraw()
						return
					end
					drag = RunService.Heartbeat:Connect(function()
						if ended then
							return
						end
						local xx, yy = pointer()
						redraw()
						outline({
							x = math.min(x, xx),
							y = math.min(ypos, yy),
							w = math.abs(xx - x),
							h = math.abs(yy - ypos),
						}, true)
					end)
					finish = input.Changed:Connect(function()
						if
							input.UserInputState ~= Enum.UserInputState.End
							and input.UserInputState ~= Enum.UserInputState.Cancel
						then
							return
						end
						stopDrag()
						if ended then
							return
						end
						local xx, yy = pointer()
						if input.UserInputState ~= Enum.UserInputState.Cancel and xx ~= x and yy ~= ypos then
							table.insert(rects, {
								x = math.min(x, xx),
								y = math.min(ypos, yy),
								w = math.abs(xx - x),
								h = math.abs(yy - ypos),
							})
							editing.selected = { [#rects] = true }
						end
						redraw()
					end)
				end)
			end
			e:sectionButton(body, if editing then "Back to cut tools" else "Back", y, function()
				if back then
					back()
				elseif editing then
					V.cuts(e, draft, member, editing)
				else
					V.show(e, draft)
				end
				close()
			end)
		end, 780, 600, cleanup)
	end
	function V.characters(e, draft, member)
		local data = HttpService:JSONDecode(draft.members[member].bytes)
		if data.format == "studio2d.kit.v1" then
			V.kitCharacters(e, draft, member, data)
			return
		end
		local frames = Aseprite.frames(data)
		local slices = {}
		for _, slice in ipairs(data.meta.slices or {}) do
			if not slice.name:match("%.hit$") then
				table.insert(slices, slice.name)
			end
		end
		if #slices == 0 then
			slices = { member:match("([^/]+)%.json$") or "Sprite" }
		end
		table.sort(slices)
		local tags = {}
		for _, tag in ipairs(data.meta.frameTags or {}) do
			table.insert(tags, tag.name)
		end
		table.sort(tags)
		local mappings = U.copy((draft.settings.characters or {})[member] or {})
		local selected = 1
		local registrations = {}
		for _, name in ipairs(slices) do
			local keys =
				{ { frame = 0, bounds = { x = 0, y = 0, w = frames[1].sourceSize.w, h = frames[1].sourceSize.h } } }
			for _, slice in ipairs(data.meta.slices or {}) do
				if slice.name == name then
					keys = slice.keys
					break
				end
			end
			local samples = Aseprite.samples(frames, keys, "preview")
			local chosen = samples[1]
			for _, sample in ipairs(samples) do
				if sample.pixels.kind == "crop" then
					chosen = sample
					break
				end
			end
			registrations[name] = { size = chosen.pixels.size, pivot = chosen.pivot }
		end
		e:draftForm("Aseprite character mappings", function(f)
			f:label(
				"Choose a source slice, then map exported tags to named clips and facings. No filename or tag suffix determines a facing.",
				64
			)
			if #mappings > 0 then
				local choices = {}
				for i, mapping in ipairs(mappings) do
					table.insert(choices, { value = i, label = mapping.name })
				end
				f:choice("Character", selected, choices, function(v)
					selected = v
				end)
				local mapping = mappings[selected]
				local basis = registrations[mapping.slice] or registrations[slices[1]]
				f:field("Name", mapping.name, function(v)
					mapping.name = v
				end)
				f:choice("Source slice", mapping.slice, options(slices), function(v)
					mapping.slice = v
				end)
				for _, axis in ipairs({ "w", "h" }) do
					f:field("Canvas " .. axis, (mapping.size or basis.size)[axis], function(v)
						mapping.size = mapping.size or U.copy(basis.size)
						mapping.size[axis] = v
					end, true)
				end
				for _, axis in ipairs({ "x", "y" }) do
					f:field("Pivot " .. axis, (mapping.pivot or basis.pivot)[axis], function(v)
						mapping.pivot = mapping.pivot or U.copy(basis.pivot)
						mapping.pivot[axis] = v
					end, true)
				end
				for _, key in ipairs(U.keys(mapping.clips)) do
					f:heading("Clip · " .. key)
					for _, facing in ipairs({ "down", "up", "left", "right" }) do
						f:choice(facing, mapping.clips[key][facing] or "", options(tags, "Not mapped"), function(v)
							mapping.clips[key][facing] = if v ~= "" then v else nil
						end)
					end
					f:action("Remove clip " .. key, function(show)
						mapping.clips[key] = nil
						show()
					end)
				end
				f:action("Add clip…", function(show)
					e:form("Clip name", { { "Name", "idle" } }, function(values)
						local key = values.Name
						assert(
							#key <= 64 and key:match("^[A-Za-z0-9_-]+$") and not mapping.clips[key],
							"Use a unique clip key"
						)
						mapping.clips[key] = {}
						show()
					end)
				end)
				f:action("Remove this character mapping", function(show)
					table.remove(mappings, selected)
					selected = math.max(1, math.min(selected, #mappings))
					show()
				end)
			end
			f:action("Add a character", function(show)
				local size = frames[1].sourceSize
				table.insert(mappings, {
					name = "Character " .. (#mappings + 1),
					slice = slices[1],
					size = U.copy(size),
					pivot = { x = size.w / 2, y = size.h },
					clips = { idle = {} },
				})
				selected = #mappings
				show()
			end)
			f:save("Review character mappings", function()
				local settings = U.copy(draft.settings)
				settings.characters = settings.characters or {}
				settings.characters[member] = mappings
				V.rebuild(e, draft, { settings = settings })
			end)
			f:action("Back", function()
				V.show(e, draft)
			end)
		end, 800, 700)
	end
	function V.kitCharacters(e, draft, _member, data)
		local settings = U.copy(draft.settings)
		settings.kit = settings.kit or {}
		settings.kit.characters = settings.kit.characters or {}
		local characters = data.characters or {}
		local selected = 1
		e:draftForm("Kit character mappings", function(f)
			f:label(
				"Map source facings explicitly and choose the art variant for each state/facing. Front and back default to down and up.",
				64
			)
			if #characters == 0 then
				f:label("This kit contains no character records.", 32)
			else
				local choices = {}
				for i, character in ipairs(characters) do
					table.insert(choices, { value = i, label = character.name })
				end
				f:choice("Character", selected, choices, function(v)
					selected = v
				end)
				local character = characters[selected]
				local config = settings.kit.characters[character.name] or { facings = {}, variants = {} }
				config.facings = config.facings or {}
				config.variants = config.variants or {}
				settings.kit.characters[character.name] = config
				local aliases =
					{ front = "down", back = "up", up = "up", down = "down", left = "left", right = "right" }
				local sourceFacings = {}
				for _, tracks in pairs(character.states) do
					for facing in pairs(tracks) do
						sourceFacings[facing] = true
					end
				end
				for _, facing in ipairs(U.keys(sourceFacings)) do
					f:choice(
						"Facing · " .. facing,
						config.facings[facing] or aliases[facing] or "",
						options({ "up", "down", "left", "right" }, "Choose facing"),
						function(v)
							config.facings[facing] = if v ~= "" then v else nil
						end
					)
				end
				for _, state in ipairs(U.keys(character.states)) do
					f:heading(state)
					config.variants[state] = config.variants[state] or {}
					for _, facing in ipairs(U.keys(character.states[state])) do
						local variants = U.keys(character.states[state][facing].variants)
						f:choice(
							"Variant · " .. facing,
							config.variants[state][facing] or config.variant or (#variants == 1 and variants[1]) or "",
							options(variants, "Choose variant"),
							function(v)
								config.variants[state][facing] = if v ~= "" then v else nil
							end
						)
					end
				end
			end
			f:save("Review kit mappings", function()
				V.rebuild(e, draft, { settings = settings })
			end)
			f:action("Back", function()
				V.show(e, draft)
			end)
		end, 800, 700)
	end
end
return W
