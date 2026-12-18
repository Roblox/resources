local Tests = {}
function Tests.run(package, helpers)
	local S = package.Shared
	local M, U, Draw = require(S.Model), require(S.Util), require(S.DrawList)
	local n = 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	local p = M.project()
	p.library.pages.sheet =
		{ name = "Sheet", width = 16, height = 16, image = "rbxassetid://0", grid = { w = 16, h = 16 } }
	p.library.tiles["sheet.0.0"] = { page = "sheet", col = 0, row = 0 }
	local doc = M.newMap("room", "Room", "top", 64, 64, 16)
	for v = 0, 63 do
		for u = 0, 63 do
			doc.map.layers.ground.tiles[u .. ":" .. v] = { definitionId = "sheet.0.0" }
		end
	end
	local stats = {}
	local small =
		Draw.build(p.library, doc, 0, { camera = { x = 0, y = 0 }, viewport = { x = 64, y = 64 }, stats = stats })
	check(
		stats.unitsVisited and stats.unitsVisited < stats.unitsTotal / 4,
		"Small viewport does not scan the entire map"
	)
	local full = Draw.build(p.library, doc, 0)
	for _, camera in ipairs({ { x = -32, y = -32 }, { x = 256, y = 255 }, { x = 900, y = 1000 } }) do
		local actual = Draw.build(p.library, doc, 0, { camera = camera, viewport = { x = 150, y = 96 } })
		local expected, ids = {}, {}
		for _, item in ipairs(full) do
			local b = item.cullBounds
			if not (b[3] < camera.x or b[4] < camera.y or b[1] > camera.x + 150 or b[2] > camera.y + 96) then
				table.insert(expected, item.id)
			end
		end
		for _, item in ipairs(actual) do
			table.insert(ids, item.id)
		end
		check(U.equal(ids, expected), "Spatial query keeps exact culling and complete draw order")
	end
	local Spatial = require(S.DrawSpatial)
	local a = { bounds = { 0, 0, 16, 16 }, parallax = 0.5 }
	local b = { bounds = { 300, 0, 316, 16 }, parallax = 1 }
	local group = { items = { a, b } }
	local index = Spatial.new({ a, b, group }, 16)
	local found = index:query({ x = 0, y = 0 }, { x = 32, y = 32 })
	check(
		table.find(found, a) and table.find(found, group) and not table.find(found, b),
		"Parallax and mixed-parallax Together units are conservative"
	)
	for i = 1, 500 do
		b.bounds = { i * 256, 0, i * 256 + 16, 16 }
		index:replace(b)
	end
	check(index.memberships == 2 and U.count(index.bands[1]) == 1, "Moving a unit releases old spatial buckets")
	local function fake(class)
		return { ClassName = class, AbsoluteSize = Vector2.new(64, 64), IsLoaded = false, Destroy = function() end }
	end
	-- The fetch status that Roblox reports for every image, and each image the renderer asked about.
	local status, asked = Enum.AssetFetchStatus.Loading, {}
	local provider = {
		GetAssetFetchStatus = function(_, image)
			table.insert(asked, image)
			return status
		end,
	}
	local Renderer = helpers.loadIsolated(package.Runtime.Renderer, {
		Instance = { new = fake },
		game = helpers.game({ ContentProvider = provider }),
	})
	local renderer = Renderer.new(fake("Frame"))
	local camera = { x = 0, y = 0, scale = 1 }
	local function placeholders()
		local count = 0
		for _, label in pairs(renderer.items) do
			if label.BackgroundTransparency < 1 and label.BackgroundColor3 == Color3.fromRGB(147, 66, 138) then
				count += 1
			end
		end
		return count
	end
	renderer:draw(p.library, doc, camera, 0)
	check(renderer.propertyWrites > 0 and #small > 0, "First draw writes sprite properties")
	check(placeholders() == 0, "An image that is still loading draws no placeholder (C9, D230)")
	for _, name in ipairs({ "None", "Success" }) do
		status = Enum.AssetFetchStatus[name]
		renderer:draw(p.library, doc, camera, 0)
		check(
			renderer.propertyWrites == 0 and placeholders() == 0,
			"An unloaded image that Roblox reports as " .. name .. " draws no placeholder"
		)
	end
	status = Enum.AssetFetchStatus.Failure
	renderer:draw(p.library, doc, camera, 0)
	check(
		placeholders() == U.count(renderer.items) and asked[#asked] == "rbxassetid://0",
		"An image that Roblox did not deliver draws C9's placeholder (D230)"
	)
	status = Enum.AssetFetchStatus.TimedOut
	renderer:draw(p.library, doc, camera, 0)
	check(
		renderer.propertyWrites == 0 and placeholders() == U.count(renderer.items),
		"Unchanged sprites, including failed-image placeholders, receive no repeated writes"
	)
	for _, label in pairs(renderer.items) do
		label.IsLoaded = true
	end
	local lookups = #asked
	renderer:draw(p.library, doc, camera, 0)
	check(renderer.propertyWrites > 0 and placeholders() == 0, "Image-load completion removes the placeholder")
	renderer:draw(p.library, doc, camera, 0)
	check(
		renderer.propertyWrites == 0 and #asked == lookups,
		"Loaded idle sprites receive no repeated writes or status lookups"
	)
	renderer:draw(p.library, doc, { x = 16, y = 0, scale = 1 }, 0)
	check(renderer.propertyWrites > 0, "Camera movement still updates sprites")
	renderer:draw(p.library, doc, { x = 3000, y = 3000, scale = 1 }, 0)
	check(U.count(renderer.items) == 0 and #renderer.pool <= 256, "Offscreen sprite pool remains bounded")
	renderer:draw(p.library, doc, camera, 0)
	check(U.count(renderer.items) == #small, "Pooled sprites reappear after returning to the map")
	return n
end
return Tests
