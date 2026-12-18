-- Top-down collision: Block, Open and solid shapes combine before the area grows by the body's
-- radius; contact along a whole move; a body that only touches a wall; sliding; an escape from
-- inside a solid that never goes deeper; and limits on the size of a query.
local Tests = {}

function Tests.run(package)
	local Field = require(package.Shared.CollisionField)
	local Shapes = require(package.Shared.Shapes)
	local count = 0
	local function check(value, label)
		count += 1
		assert(value, "[CollisionFieldContracts] " .. label)
	end
	local function near(a, b)
		return math.abs(a - b) <= Field.epsilon * 2
	end
	local function rect(kind, x, y, w, h, rotation)
		return { shape = "rect", kind = kind, x = x, y = y, w = w, h = h, rotation = rotation }
	end
	local function circle(kind, x, y, r)
		return { shape = "circle", kind = kind, x = x, y = y, r = r }
	end
	local function field(shapes, limits)
		return Field.new(shapes, 512, 512, 16, limits)
	end
	local empty = field({})
	check(empty:canMove(32, 32, 400, 400, 4), "C3d empty interior permits a long diagonal")
	check(empty:clear(4, 256, 4) and not empty:clear(3, 256, 4), "C3d map boundary admits tangency only")
	check(
		not field({ rect("open", 256, 256, 1024, 1024) }):canMove(8, 40, -20, 0, 4),
		"C3d an Open cannot open the map boundary"
	)
	local wall = field({ rect("solid", 100, 256, 1, 512) })
	local x, y = wall:move(80, 100, 400, 20, 4)
	check(near(x, 95.5) and near(y, 120), "C3c long movement meets a one-pixel wall and slides")
	check(not wall:canMove(80, 100, 40, 0, 0), "C3c a point also cannot tunnel through a one-pixel wall")
	x, y = wall:move(95.5, 100, 0, 40, 4)
	check(near(x, 95.5) and near(y, 140), "C3d flat-wall tangency does not stall a slide")
	local opening = { rect("solid", 100, 256, 16, 512), rect("open", 100, 100, 32, 10) }
	local door = field(opening)
	check(door:canMove(80, 100, 40, 0, 4), "C3c doorway wider than the body passes")
	check(not door:canMove(80, 100, 40, 0, 6), "C3c centre in Open is insufficient for an oversized body")
	check(door:canMove(80, 100, 40, 0, 5), "C3d doorway at exactly the body diameter admits tangency")
	table.insert(opening, rect("block", 100, 100, 1, 2))
	check(not field(opening):canMove(80, 100, 40, 0, 4), "C2 Block wins even inside an Open")
	local overlap =
		field({ rect("solid", 100, 256, 16, 512), rect("open", 100, 97, 32, 8), rect("open", 100, 103, 32, 8) })
	check(overlap:canMove(80, 100, 40, 0, 6), "C3d overlapping Opens form one opening before body expansion")
	local hole = field({ rect("solid", 128, 128, 128, 128), circle("open", 128, 128, 20) })
	check(
		hole:clear(128, 128, 19) and not hole:clear(128, 128, 21),
		"C3d wholly enclosed circular hole has its true boundary"
	)
	x, y = hole:move(128, 128, 40, 0, 4)
	check(near(x, 144) and near(y, 128), "C3d a disk inside a circular hole meets its concave boundary")
	x, y = hole:move(144, 128, 0, 10, 4)
	check(y > 132 and hole:clear(x, y, 4), "C3d tangential movement on a concave arc uses a safe interior chord")
	local tangent = field({ circle("solid", 100, 100, 10) })
	check(tangent:canMove(80, 85, 40, 0, 5), "C3d a tangent circle contact permits the whole segment")
	check(not tangent:canMove(80, 85.1, 40, 0, 5), "C3d a near-tangent segment that enters a circle blocks")
	local joined = field({ rect("solid", 100, 100, 20, 20), rect("solid", 120, 100, 20, 20) })
	check(near(joined:clearance(110, 100, 0), -10), "C3d coincident internal edges are not escape boundaries")
	local removed = field({ rect("solid", 100, 100, 20, 20), rect("open", 100, 100, 20, 20) })
	check(removed:canMove(80, 100, 40, 0, 4), "C3d coincident Open cancels a solid exactly")
	local post = field({ circle("solid", 128, 128, 20) })
	x, y = post:move(145, 128, 10, 0, 4)
	check(near(x, 148) and near(y, 128), "C3 escape from inside moves toward the nearest exposed boundary")
	check(not post:canMove(145, 128, -2, 0, 4), "C3 server rejects movement deeper into a blocker")
	check(post:canMove(145, 128, 2, 0, 4), "C3 server accepts decreasing penetration")
	x, y = post:move(150, 128, 5, 0, 4)
	check(near(x, 155) and near(y, 128), "C3 partially overlapped body can finish walking free")
	local enclosed = field({ rect("solid", 256, 256, 300, 300) })
	check(near(enclosed:clearance(200, 256, 0), -94), "C3 escape search expands past the initial query box")
	for _, name in ipairs({ "primitives", "pairs", "pieces" }) do
		local limits = table.clone(Field.limits)
		limits[name] = 0
		local bounded = field({ rect("solid", 100, 100, 20, 20), rect("solid", 105, 105, 20, 20) }, limits)
		x, y = bounded:move(80, 100, 40, 0, 4)
		check(
			x == 80 and y == 100 and type(bounded.lastError) == "string",
			"C3d " .. name .. " overflow stops and diagnoses"
		)
		check(not bounded:canMove(80, 100, 40, 0, 4), "C3d server refuses " .. name .. " overflow")
	end
	-- Independent single-primitive geometry oracle. The field must agree with
	-- direct disk/primitive overlap away from the documented tolerance band.
	local seed = 48107
	local function random()
		seed = (seed * 48271) % 2147483647
		return seed / 2147483647
	end
	for _, shape in ipairs({ rect("solid", 256, 256, 80, 24, 37), circle("solid", 256, 256, 31) }) do
		local subject = field({ shape })
		for index = 1, 400 do
			local px, py, radius = 176 + random() * 160, 176 + random() * 160, random() * 8
			local expected = not Shapes.hits(shape, px, py, math.max(0, radius - Field.epsilon))
			check(subject:clear(px, py, radius) == expected, "C3 disk oracle " .. shape.shape .. " sample " .. index)
			if expected then
				local dx, dy = random() * 64 - 32, random() * 64 - 32
				local t = subject:trace(px, py, dx, dy, radius)
				-- Samples validate the returned safe prefix; they do not implement
				-- the collision query or substitute for the exact thin-wall case.
				local safe = true
				for step = 0, 16 do
					safe = safe
						and not Shapes.hits(
							shape,
							px + dx * t * step / 16,
							py + dy * t * step / 16,
							math.max(0, radius - Field.epsilon * 2)
						)
				end
				check(safe, "C3 continuous safe prefix " .. shape.shape .. " sample " .. index)
				if t < 1 then
					check(
						Shapes.hits(shape, px + dx * t, py + dy * t, radius + Field.epsilon * 2),
						"C3 contact lies on primitive " .. index
					)
				end
			end
		end
	end
	print("[CollisionFieldContracts] PASS " .. count .. " continuous collision assertions")
	return count
end

return Tests
