-- Draws a map with ImageLabels: for each item of the draw list, a crop of a page image, placed on
-- a whole screen pixel. The editor's canvas and the game both draw through it.
local ContentProvider = game:GetService("ContentProvider")

local Shared = script.Parent.Parent.Shared
local T = require(Shared.Transform)
local U = require(Shared.Util)
local Draw = require(Shared.DrawList)
local undelivered = require(Shared.Undelivered)
local Renderer = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Renderer.__index = Renderer
local round = U.round
-- Roblox keeps only whole UDim2 offsets, and it cuts a label's position and size separately. Every
-- drawn edge, origin and followed point rounds here, so one art coordinate lands on one screen pixel.
local function pixel(x, scale)
	return math.floor(round(x) * scale + 0.5)
end
-- Screen edges of the art span [low, high]. Map art registers at the world origin, so neighbours round
-- a shared edge once. An actor registers at its own anchor, so its art moves as one piece.
local function span(low, high, scale, origin, from)
	if not from or from == 0 then
		return pixel(low, scale) - origin, pixel(high, scale) - origin
	end
	local base = pixel(from, scale) - origin
	return base + pixel(low - from, scale), base + pixel(high - from, scale)
end
-- The screen origin that holds art coordinate x on the middle pixel of a view. The half view is whole,
-- so an odd view size cannot alternate the point between two pixels.
function Renderer.follow(x, view, scale)
	return pixel(x, scale) - math.floor(view / 2)
end
Renderer.pixel, Renderer.span = pixel, span
local function unturned(item, c)
	local art = item.art
	local fit = art.fit or { x = 1, y = 1 }
	local trim = art.trim or { x = 0, y = 0 }
	local r = art.rect or { x = 0, y = 0, w = art.size.w, h = art.size.h }
	local px, py = T.point(
		item.transform,
		c,
		{ x = art.pivot.x * fit.x, y = art.pivot.y * fit.y },
		(trim.x + r.w / 2) * fit.x,
		(trim.y + r.h / 2) * fit.y
	)
	local s = item.transform.scale or 1
	return px, py, r.w * fit.x * s, r.h * fit.y * s, r
end
function Renderer.new(parent)
	local root = Instance.new("Frame")
	root.Name = "MapPixels"
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Size = UDim2.fromScale(1, 1)
	root.ClipsDescendants = true
	root.Parent = parent
	local cue = Instance.new("Frame")
	cue.Name = "PlayerOcclusionCue"
	cue.AnchorPoint = Vector2.zero
	cue.BackgroundTransparency = 1
	cue.Visible = false
	cue.Parent = root
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = cue
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(132, 213, 255)
	stroke.Thickness = 2
	stroke.Parent = cue
	return setmetatable({ root = root, cue = cue, items = {}, pool = {}, frameCount = 0 }, Renderer)
end
function Renderer:_label(id)
	local view = self.items[id]
	if view then
		return view
	end
	view = table.remove(self.pool)
	if not view then
		local image = Instance.new("ImageLabel")
		image.AnchorPoint = Vector2.zero
		image.BorderSizePixel = 0
		image.ResampleMode = Enum.ResamplerMode.Pixelated
		image.BackgroundTransparency = 1
		view = image
	end
	view.Name = id
	view.Visible = true
	view.Parent = self.root
	self.items[id] = view
	return view
end
function Renderer:draw(library, doc, camera, now, options)
	self.propertyWrites = 0
	local function set(label, key, value)
		if label[key] ~= value then
			label[key] = value
			self.propertyWrites += 1
		end
	end
	options = table.clone(options or {})
	local seen = {}
	local c = doc.map.cellSize
	local scale = camera.scale
	local view = self.root.AbsoluteSize
	local ox, oy = pixel(camera.x, scale), pixel(camera.y, scale)
	options.camera = { x = ox / scale, y = oy / scale }
	options.viewport = { x = view.X / scale, y = view.Y / scale }
	local list = Draw.build(library, doc, now, options)
	for _, item in ipairs(list) do
		local originX, originY = ox, oy
		if item.parallax ~= 1 then
			originX, originY = math.floor(ox * item.parallax + 0.5), math.floor(oy * item.parallax + 0.5)
		end
		local b = item.bounds
		if
			b[3] * scale < originX
			or b[4] * scale < originY
			or b[1] * scale > originX + view.X
			or b[2] * scale > originY + view.Y
		then
			continue
		end
		local art = item.art
		local px, py, w, h, r = unturned(item, c)
		local ax, ay = 0, 0
		if item.actorId then
			ax, ay = T.anchor(item.transform, c)
		end
		local left, right = span(px - w / 2, px + w / 2, scale, originX, ax)
		local top, bottom = span(py - h / 2, py + h / 2, scale, originY, ay)
		local label = self:_label(item.id)
		seen[item.id] = true
		set(label, "Position", UDim2.fromOffset(left, top))
		set(label, "Size", UDim2.fromOffset(right - left, bottom - top))
		set(label, "Rotation", item.transform.rotation or 0)
		set(label, "ZIndex", item.z)
		local transparency, background = 1 - item.opacity, 1
		if art.kind == "crop" then
			set(label, "Image", art.image)
			local fx, fy = item.transform.flipX, item.transform.flipY
			set(label, "ImageRectOffset", Vector2.new(r.x + (if fx then r.w else 0), r.y + (if fy then r.h else 0)))
			set(label, "ImageRectSize", Vector2.new(if fx then -r.w else r.w, if fy then -r.h else r.h))
			set(label, "ImageColor3", Color3.new(1, 1, 1))
			-- IsLoaded is also false while Roblox still fetches the image, as for a pooled label given a new
			-- image. Only an image that Roblox did not deliver draws the placeholder.
			if not label.IsLoaded and undelivered[ContentProvider:GetAssetFetchStatus(art.image).Name] then
				background = 0.25
				set(label, "BackgroundColor3", Color3.fromRGB(147, 66, 138))
			end
		else
			set(label, "Image", "")
			background = if art.kind == "marker" then 0 else 0.25
			set(
				label,
				"BackgroundColor3",
				if art.kind == "marker"
					then (if item.localActor then Color3.fromRGB(95, 201, 250) else Color3.fromRGB(249, 198, 82))
					else Color3.fromRGB(147, 66, 138)
			)
		end
		if options.code and not (options.selected and options.selected[item.nodeKey]) then
			transparency = 1 - (item.opacity * 0.5)
			if background < 1 then
				background = 0.6
			end
		end
		if options.ghost and options.ghost[item.id] then
			transparency = 1 - (item.opacity * 0.5)
		end
		set(label, "ImageTransparency", transparency)
		set(label, "BackgroundTransparency", background)
	end
	for id, label in pairs(self.items) do
		if not seen[id] then
			self.items[id] = nil
			label.Visible = false
			label.Parent = nil
			if #self.pool < 256 then
				table.insert(self.pool, label)
			else
				label:Destroy()
			end
		end
	end
	self.list = list
	self.frameCount += 1
	local cue = if doc.map.view == "top" and not options.editor then Draw.occluded(list, library, c) else nil
	self.cue.Visible = cue ~= nil
	if cue then
		local w, h = pixel(c * 0.45, scale), pixel(c * 0.22, scale)
		self.cue.Position =
			UDim2.fromOffset(pixel(cue.x, scale) - ox - math.floor(w / 2), pixel(cue.y, scale) - oy - math.floor(h / 2))
		self.cue.Size = UDim2.fromOffset(w, h)
		self.cue.ZIndex = #list + 1
	end
	return list
end
function Renderer:destroy()
	for _, label in ipairs(self.pool) do
		label:Destroy()
	end
	self.pool = {}
	self.items = {}
	self.root:Destroy()
end
return Renderer
