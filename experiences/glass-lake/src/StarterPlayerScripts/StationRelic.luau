--!strict
-- A relic for a station: a stepped stone font at its center whose spire carries a lighthouse lantern, ringed
-- by ruined columns (one pair still bridged by a lintel) and dusted with snow. The main stonework has a twin
-- mirrored beneath the ice for the lake's reflection. The lantern's lamp glows steadily so a station reads as a
-- checkpoint from across the lake.
--
-- Built around the world origin on the ice and laid out from a seed, so each station's ruins differ;
-- StationMarkers moves it to its station. StationServer lands travelers in the clear ring between the font and
-- the columns.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))

local ICE_Y = World.ICE_Y
local RING_RADIUS = 17 -- where the columns stand
local STEP_RADIUS = 5.5 -- the font's lower step
local SHAFT_HEIGHT = 9.5 -- a standing column's shaft
local BROKEN_HEIGHT = NumberRange.new(4.5, 7) -- a broken shaft, so even the shortest stands taller than a skater
local DRUM_HEIGHT = 3.1
local LANTERN_HEIGHT = 21.75 -- center of the lamp above the ice
local LAMP_BRIGHTNESS = 2

type Look = { color: Color3, material: Enum.Material, transparency: number? }
local STONE: Look = { color = Color3.fromRGB(104, 110, 128), material = Enum.Material.Slate }
local STONE_DARK: Look = { color = Color3.fromRGB(76, 82, 98), material = Enum.Material.Slate }
local SNOW: Look = { color = Color3.fromRGB(230, 236, 246), material = Enum.Material.Snow }
local WATER: Look = { color = Color3.fromRGB(160, 225, 255), material = Enum.Material.Neon, transparency = 0.25 }
local LAMP: Look = { color = Color3.fromRGB(255, 214, 150), material = Enum.Material.Neon }
local LANTERN_GLASS: Look =
	{ color = Color3.fromRGB(255, 236, 205), material = Enum.Material.Glass, transparency = 0.55 }

local FLIP = Vector3.new(1, -1, 1)
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- stands a cylinder's axis up

type Builder = { model: Model, random: Random }
export type Relic = { model: Model }

local StationRelic = {}

-- Reflects across the ice plane, as LakeReflection does; exact for parts symmetric in their local X
local function mirrored(cframe: CFrame): CFrame
	local p = cframe.Position
	return CFrame.fromMatrix(
		Vector3.new(p.X, 2 * ICE_Y - p.Y, p.Z),
		-(cframe.XVector * FLIP),
		cframe.YVector * FLIP,
		cframe.ZVector * FLIP
	)
end

-- Solid parts collide; reflected ones get a twin beneath the ice
local function place(
	b: Builder,
	part: BasePart,
	size: Vector3,
	cframe: CFrame,
	look: Look,
	solid: boolean,
	reflected: boolean
): BasePart
	part.Size = size
	part.CFrame = cframe
	part.Color = look.color
	part.Material = look.material
	part.Transparency = look.transparency or 0
	part.Anchored = true
	part.CanCollide = solid
	part.CanQuery = solid
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = b.model
	if reflected then
		local twin = part:Clone()
		twin.CFrame = mirrored(cframe)
		twin.CanCollide = false
		twin.CanQuery = false
		twin.CastShadow = false
		twin.Parent = b.model
	end
	return part
end

local function block(
	b: Builder,
	size: Vector3,
	cframe: CFrame,
	look: Look,
	solid: boolean,
	reflected: boolean
): BasePart
	return place(b, Instance.new("Part"), size, cframe, look, solid, reflected)
end

local function wedge(
	b: Builder,
	size: Vector3,
	cframe: CFrame,
	look: Look,
	solid: boolean,
	reflected: boolean
): BasePart
	return place(b, Instance.new("WedgePart"), size, cframe, look, solid, reflected)
end

-- An upright cylinder whose bottom face is centered on `base`
local function drum(
	b: Builder,
	base: Vector3,
	radius: number,
	height: number,
	look: Look,
	solid: boolean,
	reflected: boolean
): BasePart
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Cylinder
	local cframe = CFrame.new(base + Vector3.new(0, height / 2, 0)) * UPRIGHT
	return place(b, part, Vector3.new(height, radius * 2, radius * 2), cframe, look, solid, reflected)
end

local function at(height: number): Vector3
	return Vector3.new(0, ICE_Y + height, 0)
end

local function outwardAt(angle: number): Vector3
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

-- Two stone steps with an octagonal basin of glowing water on top
local function buildFont(b: Builder)
	drum(b, at(0), STEP_RADIUS, 0.5, STONE_DARK, true, true)
	drum(b, at(0.5), STEP_RADIUS - 0.15, 0.06, SNOW, false, true)
	drum(b, at(0.5), 4.3, 0.5, STONE, true, true)
	drum(b, at(1), 4.15, 0.06, SNOW, false, true)
	local wallLength = 2 * 3.3 * math.tan(math.pi / 8)
	for i = 0, 7 do
		local outward = outwardAt(i * math.pi / 4)
		local center = outward * 3 + at(1.8)
		local frame = CFrame.lookAt(center, center + outward)
		block(b, Vector3.new(wallLength, 1.6, 0.6), frame, STONE, true, true)
		if b.random:NextNumber() < 0.6 then
			block(b, Vector3.new(wallLength - 0.1, 0.12, 0.7), frame * CFrame.new(0, 0.86, 0), SNOW, false, true)
		end
	end
	drum(b, at(1), 2.8, 0.4, STONE_DARK, true, true)
	local water = drum(b, at(2.15), 2.75, 0.08, WATER, false, true)
	local glow = Instance.new("PointLight")
	glow.Color = WATER.color
	glow.Range = 12
	glow.Brightness = 1
	glow.Shadows = false
	glow.Parent = water
end

-- The spire rising from the basin, its gallery, and the lantern with its lamp lit
local function buildSpire(b: Builder)
	drum(b, at(1.4), 1.45, 2, STONE_DARK, true, true)
	drum(b, at(3.4), 1.25, 6, STONE, true, true)
	drum(b, at(9.4), 1.4, 0.3, STONE_DARK, true, true)
	drum(b, at(9.7), 1.1, 5.7, STONE, true, true)
	drum(b, at(15.4), 1.25, 0.3, STONE_DARK, true, true)
	drum(b, at(15.7), 0.95, 4.6, STONE, true, true)

	drum(b, at(20.3), 2.1, 0.35, STONE_DARK, true, true)
	drum(b, at(20.65), 2, 0.06, SNOW, false, true)
	for i = 0, 7 do
		local angle = i * math.pi / 4
		block(
			b,
			Vector3.new(0.14, 0.9, 0.14),
			CFrame.new(outwardAt(angle) * 1.95 + at(21.15)),
			STONE_DARK,
			false,
			false
		)
		local outward = outwardAt(angle + math.pi / 8)
		local railCenter = outward * 1.95 * math.cos(math.pi / 8) + at(21.6)
		local rail = Vector3.new(2 * 1.95 * math.sin(math.pi / 8), 0.1, 0.1)
		block(b, rail, CFrame.lookAt(railCenter, railCenter + outward), STONE_DARK, false, false)
	end

	drum(b, at(20.71), 1, 2.1, LANTERN_GLASS, false, true)
	local lamp = drum(b, at(LANTERN_HEIGHT - 0.75), 0.55, 1.5, LAMP, false, true)
	for i = 0, 3 do
		local mullion = outwardAt((i + 0.5) * math.pi / 2) + at(21.76)
		block(b, Vector3.new(0.12, 2.1, 0.12), CFrame.new(mullion), STONE_DARK, false, false)
	end

	-- A stepped roof with a spike on top
	drum(b, at(22.81), 1.3, 0.3, STONE_DARK, true, true)
	drum(b, at(23.11), 1.25, 0.05, SNOW, false, true)
	drum(b, at(23.11), 0.95, 0.4, STONE_DARK, false, true)
	drum(b, at(23.51), 0.65, 0.35, STONE_DARK, false, true)
	drum(b, at(23.86), 0.35, 0.3, STONE_DARK, false, true)
	drum(b, at(24.16), 0.08, 1, STONE_DARK, false, false)

	local light = Instance.new("PointLight")
	light.Color = LAMP.color
	light.Range = 28
	light.Brightness = LAMP_BRIGHTNESS
	light.Shadows = false
	light.Parent = lamp
end

-- A column's shaft of stacked drums, each a little off true, `height` tall from `base`
local function shaft(b: Builder, base: Vector3, height: number)
	local r = b.random
	local bottom = 0
	while bottom < height - 0.05 do
		local h = math.min(DRUM_HEIGHT, height - bottom)
		local jitter = Vector3.new(r:NextNumber(-0.06, 0.06), bottom, r:NextNumber(-0.06, 0.06))
		local look = if r:NextNumber() < 0.3 then STONE_DARK else STONE
		drum(b, base + jitter, r:NextNumber(1.04, 1.12), h, look, true, true)
		bottom += h
	end
end

-- One column of the ring at `angle`: "gate" and "standing" are whole, "broken" snapped off partway up.
-- Returns the top of a whole column's capital
local function column(b: Builder, angle: number, kind: string): Vector3?
	local r = b.random
	local outward = outwardAt(angle)
	local foot = outward * RING_RADIUS + at(0)
	local facing = CFrame.lookAt(foot, foot + outward)
	block(b, Vector3.new(3.2, 0.8, 3.2), facing * CFrame.new(0, 0.4, 0), STONE_DARK, true, true)
	block(b, Vector3.new(3.1, 0.1, 3.1), facing * CFrame.new(0, 0.85, 0), SNOW, false, true)
	local base = foot + Vector3.new(0, 0.8, 0)
	local top: Vector3? = nil

	if kind == "gate" or kind == "standing" then
		local height = if kind == "gate" then SHAFT_HEIGHT else SHAFT_HEIGHT + r:NextNumber(-0.4, 0.3)
		shaft(b, base, height)
		block(b, Vector3.new(2.7, 0.7, 2.7), facing * CFrame.new(0, 0.8 + height + 0.35, 0), STONE, true, true)
		block(b, Vector3.new(3.1, 0.35, 3.1), facing * CFrame.new(0, 0.8 + height + 0.875, 0), STONE_DARK, true, true)
		if kind == "standing" then
			block(b, Vector3.new(3, 0.14, 3), facing * CFrame.new(0, 0.8 + height + 1.12, 0), SNOW, false, true)
		end
		top = base + Vector3.new(0, height + 1.05, 0)
	elseif kind == "broken" then
		local height = r:NextNumber(BROKEN_HEIGHT.Min, BROKEN_HEIGHT.Max)
		shaft(b, base, height)
		local size = Vector3.new(2.2, r:NextNumber(0.8, 1.6), 2.2)
		local breakFrame = CFrame.new(base + Vector3.new(0, height + size.Y / 2, 0))
			* CFrame.Angles(0, r:NextNumber(0, 2 * math.pi), 0)
		wedge(b, size, breakFrame, STONE, true, true)
	end
	return top
end

-- The beam across a gateway's capitals
local function lintel(b: Builder, from: Vector3, to: Vector3)
	local center = (from + to) / 2 + Vector3.new(0, 0.7, 0)
	local length = (to - from).Magnitude + 3.4
	local frame = CFrame.lookAt(center, center + (to - from))
	block(b, Vector3.new(2.6, 1.4, length), frame, STONE, true, true)
	block(b, Vector3.new(2.5, 0.14, length - 0.3), frame * CFrame.new(0, 0.77, 0), SNOW, false, true)
end

local function buildColonnade(b: Builder)
	local r = b.random
	local rotation = r:NextNumber(0, 2 * math.pi)
	local gateSlot = r:NextInteger(0, 7)
	-- Empty slots are gaps in the ring
	local others = { "standing", "broken", "broken", "empty", "empty", "empty" }
	for i = #others, 2, -1 do
		local j = r:NextInteger(1, i)
		others[i], others[j] = others[j], others[i]
	end
	local gateTops: { Vector3 } = {}
	local nextOther = 1
	for slot = 0, 7 do
		local kind
		if slot == gateSlot or slot == (gateSlot + 1) % 8 then
			kind = "gate"
		else
			kind = others[nextOther]
			nextOther += 1
		end
		if kind ~= "empty" then
			local top = column(b, rotation + slot * math.pi / 4, kind)
			if kind == "gate" and top then
				table.insert(gateTops, top)
			end
		end
	end
	lintel(b, gateTops[1], gateTops[2])
end

function StationRelic.build(seed: number): Relic
	local model = Instance.new("Model")
	model.Name = "Relic"
	local b: Builder = { model = model, random = Random.new(seed) }
	buildFont(b)
	buildSpire(b)
	buildColonnade(b)
	model.WorldPivot = CFrame.new(at(0))
	return { model = model }
end

return table.freeze(StationRelic)
