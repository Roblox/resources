--!strict
-- Look and geometry of carve marks. The server and the carving client both build marks through this
-- module, so a client's instant local copy lands exactly where the server's copy will

local CarveStyle = {}

CarveStyle.WIDTH = 0.234
-- Kept nearly flat: where segments meet, their end faces would otherwise show as bright specks
CarveStyle.THICKNESS = 0.01
-- Height of a mark's center above the ice
CarveStyle.LIFT = 0.02
-- Extra length added at each joint. Any overlap doubles up the translucent glow into evenly spaced dots,
-- and smoothed strokes turn so gently between segments that abutting ends leave no visible gap
CarveStyle.OVERLAP = 0
-- Neon makes the marks faintly luminous against the ice; transparency keeps the glow subtle
CarveStyle.MATERIAL = Enum.Material.Neon
-- Colors a skater can carve in; records store the index, so new colors go on the end
CarveStyle.PALETTE = table.freeze({
	table.freeze({ name = "Frost", color = Color3.fromRGB(170, 210, 255) }),
	table.freeze({ name = "Aurora", color = Color3.fromRGB(110, 255, 180) }),
	table.freeze({ name = "Glacier", color = Color3.fromRGB(100, 235, 255) }),
	table.freeze({ name = "Violet", color = Color3.fromRGB(185, 150, 255) }),
	table.freeze({ name = "Rose", color = Color3.fromRGB(255, 140, 200) }),
	table.freeze({ name = "Ember", color = Color3.fromRGB(255, 150, 110) }),
	table.freeze({ name = "Gold", color = Color3.fromRGB(255, 215, 120) }),
	table.freeze({ name = "Snow", color = Color3.fromRGB(240, 244, 255) }),
})
CarveStyle.DEFAULT_COLOR = 1
CarveStyle.COLOR = CarveStyle.PALETTE[CarveStyle.DEFAULT_COLOR].color
CarveStyle.TRANSPARENCY = 0.5
-- Strokes narrow and fade over this many studs at each end
CarveStyle.TAPER_LENGTH = 2.5
-- Narrowest a tapered end gets, as a fraction of WIDTH
CarveStyle.MIN_TAPER = 0.15
-- Marks age. Over the GLOW_LIFE seconds after they're carved their color drains to SCRATCH_COLOR, too dim for
-- the Neon to glow, leaving a plain scratch; over the last FADE_TIME of their LIFETIME they fade out, and then
-- they're removed
CarveStyle.LIFETIME = 30 * 60
CarveStyle.GLOW_LIFE = 5 * 60
CarveStyle.FADE_TIME = 5 * 60
CarveStyle.SCRATCH_COLOR = Color3.fromRGB(110, 118, 136)

-- Palette color at `index`, falling back to the default for anything out of range
function CarveStyle.colorOf(index: any): Color3
	local entry = if typeof(index) == "number" then CarveStyle.PALETTE[index] else nil
	return if entry then entry.color else CarveStyle.COLOR
end

-- How a mark `age` seconds old has aged: the glow it has left, from 1 when fresh to 0 GLOW_LIFE on, and how
-- much of it is left at all, falling from 1 to 0 over its last FADE_TIME
function CarveStyle.decay(age: number): (number, number)
	local glow = 1 - math.clamp(age / CarveStyle.GLOW_LIFE, 0, 1)
	local presence = math.clamp((CarveStyle.LIFETIME - age) / CarveStyle.FADE_TIME, 0, 1)
	return glow, presence
end

-- Palette color `index` with `glow` of it left, draining toward SCRATCH_COLOR
function CarveStyle.agedColor(index: any, glow: number): Color3
	local t = 1 - glow
	return CarveStyle.colorOf(index):Lerp(CarveStyle.SCRATCH_COLOR, t * t * (3 - 2 * t))
end

-- Midpoint, heading, and length of the segment between two points on the ice
function CarveStyle.segment(from: Vector3, to: Vector3): (Vector3, number, number)
	local delta = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	return (from + to) / 2, math.atan2(delta.X, delta.Z), delta.Magnitude
end

-- Width of a mark whose midpoint is `distance` studs from the nearer end of its stroke
function CarveStyle.taperedWidth(distance: number): number
	local t = math.clamp(distance / CarveStyle.TAPER_LENGTH, 0, 1)
	t = t * t * (3 - 2 * t)
	return CarveStyle.WIDTH * (CarveStyle.MIN_TAPER + (1 - CarveStyle.MIN_TAPER) * t)
end

-- Narrower marks also fade, in proportion to how much of the full width they keep
function CarveStyle.place(part: BasePart, mid: Vector3, angle: number, length: number, width: number)
	part.Size = Vector3.new(width, CarveStyle.THICKNESS, length)
	part.CFrame = CFrame.new(mid + Vector3.new(0, CarveStyle.LIFT, 0)) * CFrame.Angles(0, angle, 0)
	part.Transparency = 1 - (1 - CarveStyle.TRANSPARENCY) * (width / CarveStyle.WIDTH)
end

-- `length` includes the overlap
function CarveStyle.makePart(mid: Vector3, angle: number, length: number, width: number): Part
	local part = Instance.new("Part")
	part.Name = "Carve"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = CarveStyle.MATERIAL
	part.Color = CarveStyle.COLOR
	CarveStyle.place(part, mid, angle, length, width)
	return part
end

return table.freeze(CarveStyle)
