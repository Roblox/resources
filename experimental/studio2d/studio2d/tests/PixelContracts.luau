-- Pixel art on whole screen pixels, through renderer and editor doubles that record the raw
-- offsets handed to Roblox. These checks do not prove what Studio draws, or how the floor looks to
-- a person.
local Tests = {}
function Tests.run(package, helpers)
	local S = package.Shared
	local U = require(S.Util)
	local M = require(S.Model)
	local T = require(S.Transform)
	local Movement = require(S.Movement)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	-- Roblox keeps a UDim2 offset as a whole number, so this double keeps the raw number instead.
	local function udim2(xs, xo, ys, yo)
		return { X = { Scale = xs or 0, Offset = xo or 0 }, Y = { Scale = ys or 0, Offset = yo or 0 } }
	end
	local Offsets = {
		new = udim2,
		fromOffset = function(x, y)
			return udim2(0, x, 0, y)
		end,
		fromScale = function(x, y)
			return udim2(x, 0, y, 0)
		end,
	}
	local children = setmetatable({}, { __mode = "k" })
	local fakeMeta = {
		__index = function(self, key)
			return children[self] and children[self][key]
		end,
		__newindex = function(self, key, value)
			rawset(self, key, value)
			if key == "Parent" and value then
				children[value] = children[value] or {}
				children[value][rawget(self, "Name") or rawget(self, "ClassName")] = self
			end
		end,
	}
	local view = Vector2.new(640, 368)
	local function fake(class)
		return setmetatable(
			{ ClassName = class, AbsoluteSize = view, IsLoaded = true, Destroy = function() end },
			fakeMeta
		)
	end
	local Renderer = helpers.loadIsolated(package.Runtime.Renderer, { Instance = { new = fake }, UDim2 = Offsets })
	local function whole(value)
		return value.X.Offset % 1 == 0 and value.Y.Offset % 1 == 0
	end
	-- What Roblox draws: the offsets it keeps (Lune's Roblox types cut the fraction), less the anchor share.
	local function drawn(gui)
		local position = UDim2.fromOffset(gui.Position.X.Offset, gui.Position.Y.Offset)
		local size = UDim2.fromOffset(gui.Size.X.Offset, gui.Size.Y.Offset)
		local left = position.X.Offset - gui.AnchorPoint.X * size.X.Offset
		local top = position.Y.Offset - gui.AnchorPoint.Y * size.Y.Offset
		return { left, top, left + size.X.Offset, top + size.Y.Offset }
	end
	-- The contract's rounding: an art coordinate to a whole screen pixel.
	local function pixelOf(x, scale)
		return math.floor(U.round(x) * scale + 0.5)
	end

	local c = 16
	local p = M.project()
	p.library.pages.sheet =
		{ name = "Synthetic", width = 64, height = 64, image = "rbxassetid://1", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet.0.0"] = { page = "sheet", col = 0, row = 0 }
	p.library.tiles["sheet.1.0"] = { page = "sheet", col = 1, row = 0, collision = "solid" }
	local function slice(name, w, h, alpha)
		return {
			name = name,
			kind = "prop",
			pixels = {
				kind = "crop",
				page = "sheet",
				rect = { x = 0, y = 0, w = w, h = h },
				size = { w = w, h = h },
				trim = { x = 0, y = 0 },
			},
			alpha = alpha,
		}
	end
	p.library.slices.wall = slice("Wall", 64, 64, { fingerprint = "full", any = true, full = true })
	p.library.slices.sign = slice("Sign", 15, 10)
	local doc = M.newMap("room", "Room", "top", 32, 20, c)
	doc.map.layers.far = { name = "Far", tiles = {}, parallax = 0.5 }
	doc.map.tree["layer/far"] = { kind = "layer", id = "far", order = 3 }
	for v = 0, 19 do
		for u = 0, 31 do
			doc.map.layers.ground.tiles[u .. ":" .. v] = { definitionId = "sheet.0.0" }
			doc.map.layers.far.tiles[u .. ":" .. v] = { definitionId = "sheet.0.0" }
		end
	end
	p.maps.room = doc
	local function tiles(renderer, layer)
		local out = {}
		for id, label in pairs(renderer.items) do
			local v, u = id:match("^tile:" .. layer .. ":(%d+):(%d+)$")
			if u then
				out[tonumber(u) .. ":" .. tonumber(v)] = { u = tonumber(u), v = tonumber(v), label = label }
			end
		end
		return out
	end

	-- The floor at whole Play scales and at fractional editor zooms, over many sub-pixel camera positions.
	local renderer = Renderer.new(fake("Frame"))
	local allWhole, anchored, shared, rigid, parallax, panned = true, true, true, true, true, true
	local drawnTiles = 0
	for _, scale in ipairs({ 3, 2, 736 / 304, 1.953125, 0.7, 5.5 }) do
		local integral = scale % 1 == 0
		for i = 0, 23 do
			local camera = { x = 37 + i * 0.173 + i * i * 0.0011, y = 21 + i * 0.137, scale = scale }
			if i % 6 == 5 then
				camera.x, camera.y = -13.37 - i * 0.01, -2.05
			end
			renderer:draw(p.library, doc, camera, 0, {})
			local origin = { x = pixelOf(camera.x, scale), y = pixelOf(camera.y, scale) }
			for layer, factor in pairs({ ground = 1, far = 0.5 }) do
				local layerX = math.floor(origin.x * factor + 0.5)
				local layerY = math.floor(origin.y * factor + 0.5)
				local cells = tiles(renderer, layer)
				for _, cell in pairs(cells) do
					drawnTiles += 1
					local label = cell.label
					local r = drawn(label)
					allWhole = allWhole and whole(label.Position) and whole(label.Size)
					anchored = anchored and label.AnchorPoint == Vector2.zero
					local right = cells[(cell.u + 1) .. ":" .. cell.v]
					local below = cells[cell.u .. ":" .. (cell.v + 1)]
					shared = shared
						and (not right or drawn(right.label)[1] == r[3])
						and (not below or drawn(below.label)[2] == r[4])
					local expected = {
						pixelOf(cell.u * c, scale) - layerX,
						pixelOf(cell.v * c, scale) - layerY,
						pixelOf((cell.u + 1) * c, scale) - layerX,
						pixelOf((cell.v + 1) * c, scale) - layerY,
					}
					local exact = U.equal(r, expected)
					if layer == "ground" then
						rigid = rigid and exact and (not integral or r[3] - r[1] == c * scale)
					else
						parallax = parallax and exact
					end
				end
			end
			if scale == 736 / 304 and i < 6 then
				local before = tiles(renderer, "ground")
				for _, cell in pairs(before) do
					cell.rect = drawn(cell.label)
				end
				renderer:draw(
					p.library,
					doc,
					{ x = camera.x + 7 / scale, y = camera.y - 3 / scale, scale = scale },
					0,
					{}
				)
				for key, cell in pairs(tiles(renderer, "ground")) do
					local old = before[key]
					local r = drawn(cell.label)
					panned = panned and (not old or (r[1] == old.rect[1] - 7 and r[2] == old.rect[2] + 3))
				end
			end
		end
	end
	check(drawnTiles > 10000, "The floor double draws many tiles across scales and camera positions")
	check(allWhole, "The renderer hands Roblox only whole-pixel positions and sizes")
	check(anchored, "Every label anchors at its top-left corner, so it covers exactly its whole pixels")
	check(shared, "Neighbouring tiles share every drawn edge at every camera position and zoom")
	check(
		rigid,
		"The floor moves as one picture: each tile edge is its rounded world edge less one whole camera origin"
	)
	check(parallax, "A parallax layer's origin is the camera origin times its parallax, rounded to a whole pixel")
	check(panned, "At a fractional zoom, a whole-pixel pan moves every tile by exactly that many pixels")

	-- The player marker has a fractional size and pivot; it must still move as one piece.
	local W, k = view.X, 3
	local steady, sized = true, true
	local first
	for i = 0, 23 do
		local x, y = 12.3 + i * 0.0137, 9.2 + i * 0.0119
		local anchorX, anchorY = pixelOf(x * c, k), pixelOf(y * c, k)
		local camera = { x = (anchorX - math.floor(W / 2)) / k, y = (anchorY - math.floor(view.Y / 2)) / k, scale = k }
		renderer:draw(p.library, doc, camera, 0, { actors = { me = { id = "me", x = x, y = y, localActor = true } } })
		local label = renderer.items["actor:me"]
		local r = drawn(label)
		first = first or r
		steady = steady and U.equal(r, first) and whole(label.Position) and whole(label.Size)
		sized = sized and r[3] - r[1] == first[3] - first[1] and r[4] - r[2] == first[4] - first[2]
	end
	check(sized, "An actor keeps its whole-pixel size while it moves by sub-pixels")
	check(steady, "A camera that centres an actor's rounded anchor holds that actor still on the screen")

	-- A wall covers the player, so the occlusion cue shows on the player's rounded anchor.
	local scene = U.copy(doc)
	scene.tileObjects.wall =
		{ u = 12, v = 10, state = "s", states = { s = { art = { kind = "slice", slice = "wall" } } } }
	scene.map.tree["object/wall"] = { kind = "object", id = "wall", parent = "folder/world", order = 1 }
	scene.tileObjects.sign = {
		u = 14,
		v = 8,
		dx = 0.3,
		rotation = 30,
		scale = 1.3,
		state = "s",
		states = { s = { art = { kind = "slice", slice = "sign" } } },
	}
	scene.map.tree["object/sign"] = { kind = "object", id = "sign", parent = "folder/world", order = 2 }
	local x, y = 12.47, 10.4
	local camera = { x = 151.37, y = 94.81, scale = k }
	renderer:draw(p.library, scene, camera, 0, { actors = { me = { id = "me", x = x, y = y, localActor = true } } })
	local cue = renderer.cue
	local box = drawn(cue)
	local actor = { T.anchor(T.position({}, x * c, y * c, c), c) }
	check(cue.Visible == true, "The wall in front of the player shows the occlusion cue")
	check(
		whole(cue.Position) and whole(cue.Size) and cue.AnchorPoint == Vector2.zero,
		"The occlusion cue gets whole-pixel offsets from its top-left corner"
	)
	check(
		math.abs((box[1] + box[3]) / 2 - (pixelOf(actor[1], k) - pixelOf(camera.x, k))) <= 0.5
			and math.abs((box[2] + box[4]) / 2 - (pixelOf(actor[2], k) - pixelOf(camera.y, k))) <= 0.5,
		"The occlusion cue centres on the player's rounded anchor"
	)
	local sign = renderer.items["object:sign"]
	check(
		sign and whole(sign.Position) and whole(sign.Size) and sign.Rotation == 30,
		"A turned, scaled instance gets whole-pixel offsets and keeps its turn"
	)

	-- The editor: its overlays and Walk preview round as the canvas does.
	local editorModule = helpers.loadIsolated(package.Plugin.Editor, {
		Instance = { new = fake },
		UDim2 = Offsets,
		require = function(module)
			if module == package.Runtime.Renderer then
				return Renderer
			end
			return require(module)
		end,
		workspace = {
			GetServerTimeNow = function()
				return 0
			end,
		},
		game = helpers.game({
			HttpService = {
				GenerateGUID = function()
					return "GUID"
				end,
			},
		}),
	})
	local side = M.newMap("side", "Side", "side", 32, 20, c)
	for v = 0, 19 do
		for u = 0, 31 do
			side.map.layers.ground.tiles[u .. ":" .. v] = { definitionId = "sheet.1.0" }
		end
	end
	p.maps.side = side
	local canvas = fake("Frame")
	local e = setmetatable({
		widget = { Enabled = true, SetAttribute = function() end },
		c = {
			project = p,
			mapId = "side",
			tool = "collision",
			selection = { nodes = {} },
			doc = function()
				return p.maps.side
			end,
			status = function() end,
		},
		camera = { x = 3.37, y = 2.11, scale = 736 / 304 },
		canvas = canvas,
		renderer = Renderer.new(canvas),
		overlays = {},
		overlayRoot = fake("Frame"),
		handles = {},
		gizmoHandles = {},
		grid = false,
		positionContext = function() end,
		updateStatus = function() end,
	}, editorModule)
	e:draw()
	local tileRects = {}
	for _, cell in pairs(tiles(e.renderer, "ground")) do
		tileRects[table.concat(drawn(cell.label), ",")] = true
	end
	local boxes, onTiles, overlaysWhole = 0, true, true
	for i, overlay in ipairs(e.overlays) do
		local r = drawn(overlay)
		if overlay.Visible and i > 1 and r[3] > 0 and r[4] > 0 and r[1] < view.X and r[2] < view.Y then
			boxes += 1
			onTiles = onTiles and tileRects[table.concat(r, ",")] == true
			overlaysWhole = overlaysWhole and whole(overlay.Position) and whole(overlay.Size)
		end
	end
	check(boxes > 50, "The editor double draws a collision box for each visible solid cell")
	check(overlaysWhole, "Editor overlays get whole-pixel offsets at a fractional zoom")
	check(onTiles, "Each side-view collision box covers exactly the pixels of its tile at a fractional zoom")
	local border = drawn(e.overlays[1])
	local corner = tiles(e.renderer, "ground")["0:0"]
	check(
		corner and border[1] == drawn(corner.label)[1] and border[2] == drawn(corner.label)[2],
		"The map border starts on the first tile's drawn corner"
	)

	local walkCanvas = Vector2.new(801, 600)
	local walker = setmetatable({
		c = {
			project = p,
			doc = function()
				return p.maps.room
			end,
		},
		camera = { x = 0, y = 0, scale = 736 / 304 },
		canvas = { AbsoluteSize = walkCanvas },
		keys = {},
	}, editorModule)
	local walkView = Renderer.new(fake("Frame"))
	local walkFirst
	local centred, still = true, true
	for i = 0, 23 do
		walker.walkBody = Movement.new(7.3 + i * 0.0173, 6.1 + i * 0.011)
		walker:stepWalk(0)
		local scale = walker.camera.scale
		local origin = { walker.camera.x * scale, walker.camera.y * scale }
		local wholeOrigin = { math.floor(origin[1] + 0.5), math.floor(origin[2] + 0.5) }
		centred = centred
			and math.abs(origin[1] - wholeOrigin[1]) < 1e-6
			and math.abs(origin[2] - wholeOrigin[2]) < 1e-6
			and pixelOf(walker.walkBody.x * c, scale) - wholeOrigin[1] == math.floor(walkCanvas.X / 2)
			and pixelOf(walker.walkBody.y * c, scale) - wholeOrigin[2] == math.floor(walkCanvas.Y / 2)
		walkView:draw(p.library, doc, walker.camera, 0, {
			editor = true,
			actors = {
				preview = { id = "preview", x = walker.walkBody.x, y = walker.walkBody.y, localActor = true },
			},
		})
		local r = drawn(walkView.items["actor:preview"])
		walkFirst = walkFirst or r
		still = still and U.equal(r, walkFirst)
	end
	check(centred, "Walk preview centres the walking body's rounded anchor on a whole-pixel origin")
	check(still, "The walking body holds still in Walk preview at a fractional zoom")
	return n
end
return Tests
