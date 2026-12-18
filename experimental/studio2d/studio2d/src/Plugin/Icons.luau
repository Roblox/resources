-- The editor's small marks, such as the eye, the padlock and the chevron, drawn in code. The plugin
-- needs no uploaded image and no outside UI library for them.
local Icons = {}
local paths = {
	place = {
		{ 3, 5, 14, 5 },
		{ 14, 5, 14, 16 },
		{ 14, 16, 3, 16 },
		{ 3, 16, 3, 5 },
		{ 18, 12, 18, 22 },
		{ 13, 17, 23, 17 },
	},
	move = {
		{ 12, 3, 12, 21 },
		{ 3, 12, 21, 12 },
		{ 12, 3, 8, 7 },
		{ 12, 3, 16, 7 },
		{ 12, 21, 8, 17 },
		{ 12, 21, 16, 17 },
		{ 3, 12, 7, 8 },
		{ 3, 12, 7, 16 },
		{ 21, 12, 17, 8 },
		{ 21, 12, 17, 16 },
	},
	select = {
		{ 4, 4, 8, 4 },
		{ 11, 4, 14, 4 },
		{ 17, 4, 20, 4 },
		{ 20, 4, 20, 8 },
		{ 20, 11, 20, 14 },
		{ 20, 17, 20, 20 },
		{ 20, 20, 16, 20 },
		{ 13, 20, 10, 20 },
		{ 7, 20, 4, 20 },
		{ 4, 20, 4, 16 },
		{ 4, 13, 4, 10 },
		{ 4, 7, 4, 4 },
	},
	paint = {
		{ 8, 15, 18, 3 },
		{ 18, 3, 21, 6 },
		{ 21, 6, 11, 18 },
		{ 8, 15, 11, 18 },
		{ 7, 16, 4, 17 },
		{ 4, 17, 3, 22 },
		{
			3,
			22,
			8,
			21,
		},
		{
			8,
			21,
			10,
			18,
		},
	},
	erase = {
		{ 4, 15, 14, 4 },
		{ 14, 4, 21, 10 },
		{ 21, 10, 11, 21 },
		{ 11, 21, 7, 21 },
		{ 7, 21, 4, 18 },
		{
			4,
			18,
			4,
			15,
		},
		{
			8,
			11,
			15,
			17,
		},
	},
	fill = {
		{ 3, 12, 12, 3 },
		{ 12, 3, 21, 12 },
		{ 21, 12, 12, 21 },
		{ 12, 21, 3, 12 },
		{ 4, 12, 20, 12 },
		{
			10,
			2,
			15,
			7,
		},
	},
	sample = {
		{ 6, 15, 16, 5 },
		{ 16, 5, 20, 9 },
		{ 20, 9, 10, 19 },
		{ 6, 15, 10, 19 },
		{ 6, 15, 4, 21 },
		{
			4,
			21,
			10,
			19,
		},
		{
			14,
			3,
			22,
			11,
		},
	},
	collision = {
		{ 4, 20, 4, 6 },
		{ 4, 6, 9, 6 },
		{ 9, 6, 9, 20 },
		{ 15, 20, 15, 6 },
		{ 15, 6, 20, 6 },
		{ 20, 6, 20, 20 },
		{
			4,
			3,
			20,
			3,
		},
	},
	hand = {
		{ 5, 12, 5, 6 },
		{ 5, 6, 8, 6 },
		{ 8, 6, 8, 13 },
		{ 8, 10, 8, 3 },
		{ 8, 3, 11, 3 },
		{ 11, 3, 11, 12 },
		{ 11, 8, 11, 2 },
		{ 11, 2, 14, 2 },
		{ 14, 2, 14, 12 },
		{ 14, 6, 17, 6 },
		{ 17, 6, 17, 14 },
		{ 17, 14, 20, 11 },
		{ 20, 11, 22, 13 },
		{ 22, 13, 17, 21 },
		{ 17, 21, 9, 21 },
		{ 9, 21, 3, 15 },
		{ 3, 15, 5, 12 },
	},
	folder = {
		{ 3, 7, 3, 20 },
		{ 3, 20, 21, 20 },
		{ 21, 20, 21, 7 },
		{ 21, 7, 12, 7 },
		{ 12, 7, 10, 4 },
		{ 10, 4, 3, 4 },
		{
			3,
			4,
			3,
			7,
		},
	},
	layer = {
		{ 3, 8, 12, 3 },
		{ 12, 3, 21, 8 },
		{ 21, 8, 12, 13 },
		{ 12, 13, 3, 8 },
		{ 3, 13, 12, 18 },
		{ 12, 18, 21, 13 },
		{
			3,
			18,
			12,
			23,
		},
		{
			12,
			23,
			21,
			18,
		},
	},
	collider = { { 4, 4, 20, 4 }, { 20, 4, 20, 20 }, { 20, 20, 4, 20 }, { 4, 20, 4, 4 }, { 4, 4, 20, 20 } },
	reference = {
		{ 3, 3, 21, 3 },
		{ 21, 3, 21, 21 },
		{ 21, 21, 3, 21 },
		{ 3, 21, 3, 3 },
		{ 4, 19, 10, 12 },
		{ 10, 12, 14, 16 },
		{ 14, 16, 18, 11 },
		{ 18, 11, 21, 15 },
	},
	zoom = { { 15, 15, 22, 22 }, { 7, 9, 13, 9 }, { 10, 6, 10, 12 } },
	down = { { 7, 10, 12, 15 }, { 12, 15, 17, 10 } },
	right = { { 10, 7, 15, 12 }, { 15, 12, 10, 17 } },
	menu = { { 5, 7, 19, 7 }, { 5, 12, 19, 12 }, { 5, 17, 19, 17 } },
	eye = {
		{ 2, 12, 6, 8.5 },
		{ 6, 8.5, 12, 7 },
		{ 12, 7, 18, 8.5 },
		{ 18, 8.5, 22, 12 },
		{ 2, 12, 6, 15.5 },
		{ 6, 15.5, 12, 17 },
		{ 12, 17, 18, 15.5 },
		{ 18, 15.5, 22, 12 },
	},
	lock = {
		{ 6, 11, 18, 11 },
		{ 18, 11, 18, 20 },
		{ 18, 20, 6, 20 },
		{ 6, 20, 6, 11 },
		{ 8, 11, 8, 7 },
		{ 8, 7, 10, 5 },
		{ 10, 5, 14, 5 },
		{ 14, 5, 16, 7 },
		{ 16, 7, 16, 11 },
	},
	unlock = {
		{ 6, 11, 18, 11 },
		{ 18, 11, 18, 20 },
		{ 18, 20, 6, 20 },
		{ 6, 20, 6, 11 },
		{ 16, 11, 16, 7 },
		{ 16, 7, 14, 5 },
		{ 14, 5, 10, 5 },
		{ 10, 5, 8, 7 },
		{ 8, 7, 8, 8 },
	},
}
paths.hidden = table.clone(paths.eye)
table.insert(paths.hidden, { 4, 20, 20, 4 })
-- Each ring is { centre x, centre y, radius } on the same 24-unit grid.
local rings = {
	zoom = { { 9.5, 9.5, 6.5 } },
	eye = { { 12, 12, 3 } },
	hidden = { { 12, 12, 3 } },
}
-- Source Sans Pro, the editor's font, has no glyph for a chevron, eye, padlock or menu bar, and
-- Studio draws a box for a missing glyph, so those marks are drawn here. UI text uses ASCII and
-- only these characters, each one checked in SourceSansPro-Regular.ttf and -Semibold.ttf.
Icons.glyphs = "°·×–’“”…‹›→☐☑◊"
function Icons.draw(parent, name, tint, size)
	local root = Instance.new("Frame")
	root.Name = "Icon"
	root.Size = UDim2.fromOffset(size, size)
	root.BackgroundTransparency = 1
	root.Parent = parent
	local function line(x1, y1, x2, y2)
		local dx, dy = x2 - x1, y2 - y1
		local segment = Instance.new("Frame")
		segment.AnchorPoint = Vector2.new(0.5, 0.5)
		segment.Position = UDim2.fromOffset((x1 + x2) * size / 48, (y1 + y2) * size / 48)
		segment.Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy) * size / 24, math.max(1, 1.6 * size / 24))
		segment.Rotation = math.deg(math.atan2(dy, dx))
		segment.BackgroundColor3 = tint
		segment.BorderSizePixel = 0
		segment.Parent = root
	end
	for _, r in ipairs(rings[name] or {}) do
		local ring = Instance.new("Frame")
		ring.Position = UDim2.fromOffset(size * (r[1] - r[3]) / 24, size * (r[2] - r[3]) / 24)
		ring.Size = UDim2.fromOffset(size * r[3] * 2 / 24, size * r[3] * 2 / 24)
		ring.BackgroundTransparency = 1
		ring.Parent = root
		local radius = Instance.new("UICorner")
		radius.CornerRadius = UDim.new(1, 0)
		radius.Parent = ring
		local outline = Instance.new("UIStroke")
		outline.Color = tint
		outline.Thickness = 1.6
		outline.Parent = ring
	end
	for _, p in ipairs(paths[name] or paths.layer) do
		line(p[1], p[2], p[3], p[4])
	end
	return root
end
return Icons
