-- Collision shapes: a round body against circles and rotated
-- rectangles, the spatial hash, and sliding movement.
local Tests = {}
function Tests.run(package)
	local Shapes = require(package.Shared.Shapes)
	local count = 0
	local function check(value, label)
		count += 1
		assert(value, "[ShapesContracts] " .. label)
	end
	local circle = { shape = "circle", x = 100, y = 100, r = 10 }
	check(
		Shapes.hits(circle, 114, 100, 5) and not Shapes.hits(circle, 115, 100, 5),
		"a body touching a circle's edge does not block; one past it does"
	)
	local box = { shape = "rect", x = 50, y = 50, w = 20, h = 10 }
	check(
		Shapes.contains(box, 59, 54) and not Shapes.contains(box, 61, 50),
		"a point is inside a rectangle only within its half extents"
	)
	check(
		Shapes.hits(box, 63, 50, 4) and not Shapes.hits(box, 64.5, 50, 4),
		"a body reaches a rectangle's face by its radius"
	)
	check(
		Shapes.hits(box, 62, 57, 3) and not Shapes.hits(box, 63, 58, 3),
		"at a corner the body measures to the corner point, not to the box around it"
	)
	local tilted = { shape = "rect", x = 0, y = 0, w = 40, h = 4, rotation = 45 }
	check(
		Shapes.contains(tilted, 10, 10) and not Shapes.contains(tilted, 10, -10),
		"a rotated rectangle holds points along its own axis"
	)
	local left, top, right, bottom = Shapes.bounds(tilted)
	check(
		math.abs(right - (20 * math.cos(math.rad(45)) + 2 * math.sin(math.rad(45)))) < 1e-6
			and math.abs(left + right) < 1e-6
			and math.abs(top + bottom) < 1e-6,
		"a rotated rectangle's bounds hold all four corners"
	)
	-- The spatial hash finds exactly what testing every shape finds.
	local seed = 12345
	local function random()
		seed = (seed * 1103515245 + 12345) % 2147483648
		return seed / 2147483648
	end
	local list = {}
	for i = 1, 60 do
		if i % 3 == 0 then
			table.insert(list, { shape = "circle", x = random() * 480, y = random() * 320, r = 4 + random() * 24 })
		else
			table.insert(list, {
				shape = "rect",
				x = random() * 480,
				y = random() * 320,
				w = 4 + random() * 60,
				h = 4 + random() * 40,
				rotation = if i % 2 == 0 then random() * 180 - 90 else 0,
			})
		end
	end
	local index = Shapes.index(list, 16, 16)
	local agree = true
	for _ = 1, 3000 do
		local px, py, radius = random() * 520 - 20, random() * 360 - 20, random() * 8
		local brute = false
		for _, shape in ipairs(list) do
			brute = brute or Shapes.hits(shape, px, py, radius)
		end
		agree = agree and brute == Shapes.blocked(index, px, py, radius)
	end
	check(agree, "the spatial hash answers exactly as testing every shape does, in 3000 random samples")
	-- Movement slides along what it meets and cannot pass a thin wall.
	local wall = Shapes.index({ { shape = "rect", x = 100, y = 0, w = 1, h = 400 } }, 16, 16)
	local x, y = Shapes.move(wall, 80, 100, 40, 20, 4)
	check(
		x <= 95.5 and x >= 93.5 and math.abs(y - 120) < 1e-6,
		"moving into a wall at an angle stops within one substep of it and slides along it"
	)
	x = Shapes.move(wall, 80, 100, 400, 0, 4)
	check(x < 96, "a long step does not pass through a one-pixel wall")
	local post = Shapes.index({ { shape = "circle", x = 200, y = 200, r = 10 } }, 16, 16)
	x, y = Shapes.move(post, 170, 200, 40, 0, 5)
	check(x <= 185 and x > 183 and y == 200, "a body walking straight into a circle stops at its edge")
	print("[ShapesContracts] PASS " .. count .. " shape assertions")
	return count
end
return Tests
