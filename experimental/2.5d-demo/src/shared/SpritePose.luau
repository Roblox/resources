-- Where and how a sprite character shows, for the game's SpriteView: which facing its look gives, which lit quad
-- shows a frame, where that quad stands, and the glow the lights around it give.
--
-- A lit quad is lit only by lights on its camera side, and Roblox's lower quality levels light it from
-- every side, so a quad also glows by the light that reaches it from every side: each light by
-- its colour and brightness, falling off to nothing at its range, summed at the chest and capped (GLOW_CAP).
local CameraFrame = require(script.Parent.CameraFrame)
local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)
local Sprites = require(script.Parent.Sprites) :: Types.Sprites
local View = require(script.Parent.ViewConfig) :: Types.ViewConfig
local CanopyShade = require(script.Parent.CanopyShade)

local SpritePose = {}

-- The facings, as Sprites.json names a sheet's rows: toward the camera, away from it, and to the screen's left and
-- right.
SpritePose.FACINGS = {
	FRONT = "FR",
	BACK = "BK",
	LEFT = "LS",
	RIGHT = "RS",
}
-- The shadow blob under every sprite, in Sprites.json `images`.
SpritePose.BLOB_IMAGE = "blob"

-- How much of the light from every side becomes glow; lamps in front still light the quad on top.
SpritePose.FILL = 0.35
-- The most glow any channel takes. Uncapped, a figure beside a door's lantern summed past 1 and drew as a white blob
-- that bloomed (seen in a StarterTown capture); a glow over the cap is scaled down whole, so it keeps its light's hue,
-- and the lamp in front still lights the quad on top.
SpritePose.GLOW_CAP = 0.3
-- Town lamps already light the quad directly. Keep their added fill below the field's cap so faces retain detail.
SpritePose.TOWN_GLOW_CAP = 0.18
-- Town lamps also light the albedo directly, outside GLOW_CAP. The bakery capture still clipped the baker's apron
-- and nearby faces after lamp/glow caps; give lit sprites headroom under that mood's exposure without dimming the
-- street.
SpritePose.TOWN_ALBEDO = 0.72
-- Studs above the feet where the glow is measured.
SpritePose.CHEST = 2
-- The most of a low front sun a lit quad takes: the cosine between its face and the sun. Green Hills' sun (the fields
-- mood: low in front, to the left, GetSunDirection (-0.82, 0.47, 0.31)) met a camera-facing quad at 0.31, and with the
-- ground's pools at 0.6 to 0.8 luma the hero's face, whose skin is painted four to five times as light as the path,
-- drew white and bloomed (a tenth of the head over 230 at -150 to -30 and 50). Where the sun would give a quad more,
-- the quad turns about its upright, away from the sun's side, just far enough (at most SUN_TURN, about 11 degrees
-- there: its width shrinks by 2 percent), so the sun still shapes it through its normal map and the ground keeps its
-- light. A sun behind the quads (the towns' and the Arena's moods) turns nothing.
SpritePose.SUN_CAP = 0.15
SpritePose.SUN_TURN = math.rad(20)

local FACINGS = SpritePose.FACINGS
-- The moods of Look.json whose lamps light the quads already.
local TOWN_MOOD = "town"
local ARENA_MOOD = "arena"
local QUAD_KEY_FORMAT = "%s_%s_%d"

local YAW = CFrame.Angles(0, math.rad(View.yaw), 0)
local RIGHT, AHEAD = CameraFrame.axes(View)
local Lighting = game:GetService("Lighting")

-- SurfaceAppearance.Color is runtime-writable; its texture maps remain in the prebuilt sprite prefabs.
function SpritePose.tint(position: Vector3?): Color3
	local k = if Lighting:GetAttribute(Constants.MOOD_ATTRIBUTE) == TOWN_MOOD then SpritePose.TOWN_ALBEDO else 1
	if position then
		k *= CanopyShade.factor(position)
	end
	return Color3.new(k, k, k)
end

-- The facing whose screen direction lies nearest a look: FR (toward the camera), BK, LS (screen left) or RS. A look
-- near the boundary keeps the previous facing (SIDE_KEEP and SIDE_TAKE either side of the 0.9 boundary, TURN_DEAD
-- across a reversal): a follower's look wobbles at a trail's corner, and without the margin it flips between side and
-- front every few frames.
local SIDE_KEEP = 0.7
local SIDE_TAKE = 1.15
local TURN_DEAD = 0.2
function SpritePose.facing(look: Vector3, previous: string?): string
	local x = look:Dot(RIGHT)
	local y = -look:Dot(AHEAD)
	local size = math.sqrt(x * x + y * y)
	if size < 1e-3 then
		return previous or FACINGS.FRONT
	end
	local side = previous == FACINGS.LEFT or previous == FACINGS.RIGHT
	local ratio = if side then SIDE_KEEP elseif previous then SIDE_TAKE else 0.9
	if math.abs(x) >= math.abs(y) * ratio then
		if side and math.abs(x) < TURN_DEAD * size then
			return previous :: string
		end
		return if x < 0 then FACINGS.LEFT else FACINGS.RIGHT
	end
	if (previous == FACINGS.FRONT or previous == FACINGS.BACK) and math.abs(y) < TURN_DEAD * size then
		return previous :: string
	end
	return if y > 0 then FACINGS.FRONT else FACINGS.BACK
end

-- The name of the lit quad that shows a frame, in a character's SpriteQuads prefab.
function SpritePose.key(clip: string, facing: string, frame: number): string
	return string.format(QUAD_KEY_FORMAT, clip, facing, frame)
end

-- How far the middle of a frame stands above the feet, in studs.
function SpritePose.lift(sprite: Types.SpriteCharacter): number
	return (sprite.foot[2] - sprite.cell[2] / 2) * sprite.studsPerPixel
end

-- How far the feet lie below a character's root part.
function SpritePose.feetBelow(root: BasePart, humanoid: Humanoid?): number
	return if humanoid then root.Size.Y / 2 + humanoid.HipHeight else root.Size.Y / 2
end

-- The turn about the upright that keeps a camera-facing quad's share of the sun `sun` (toward the sun) at SUN_CAP:
-- 0 while it takes no more, else the least turn away from the sun's side that brings it there, at most SUN_TURN.
function SpritePose.sunTurn(sun: Vector3): number
	if sun.Y <= 0 then
		return 0
	end
	-- The quad's face looks back along the camera's line (+Z at yaw 0); a turn of `t` about +Y gives the face
	-- a cos t + b sin t of the sun.
	local face = YAW:VectorToWorldSpace(Vector3.zAxis)
	local side = YAW:VectorToWorldSpace(Vector3.xAxis)
	local a = sun:Dot(face)
	local b = sun:Dot(side)
	local reach = math.sqrt(a * a + b * b)
	if a <= SpritePose.SUN_CAP or reach <= SpritePose.SUN_CAP then
		return 0
	end
	local toward = math.atan2(b, a)
	local turn = toward - math.sign(toward) * math.acos(SpritePose.SUN_CAP / reach)
	return math.clamp(turn, -SpritePose.SUN_TURN, SpritePose.SUN_TURN)
end

-- Where a lit quad stands: upright at the feet, turned to the camera, and from the sun as far as SpritePose.sunTurn
-- says.
function SpritePose.quadCFrame(rootPosition: Vector3, lift: number, feet: number): CFrame
	local turn = SpritePose.sunTurn(Lighting:GetSunDirection())
	return CFrame.new(rootPosition + Vector3.new(0, lift - feet, 0)) * YAW * CFrame.Angles(0, turn, 0)
end

-- A sheet's image, or "" while it is not uploaded.
function SpritePose.image(sheet: string): string
	local entry = Sprites.images[sheet]
	return if entry and entry.id ~= 0 then Constants.ASSET_URI_PREFIX .. tostring(entry.id) else ""
end

-- A billboard that adorns the feet: its size, and its offsets so that the foot pixel stands on them.
function SpritePose.billboard(sprite: Types.SpriteCharacter): (UDim2, Vector3, Vector3)
	local cell = sprite.cell
	local studs = sprite.studsPerPixel
	return UDim2.fromScale(cell[1] * studs, cell[2] * studs),
		Vector3.new(0, SpritePose.lift(sprite), 0),
		Vector3.new((cell[1] / 2 - sprite.foot[1]) * studs, 0, 0)
end

-- The part of a clip's sheet that shows a frame for a facing: its sheet, offset and size. RS is LS mirrored,
-- and a negative width flips an image.
function SpritePose.rect(
	sprite: Types.SpriteCharacter,
	clip: Types.SpriteClip,
	facing: string,
	frame: number
): (string, Vector2, Vector2)
	local row = table.find(sprite.facings, if facing == FACINGS.RIGHT then FACINGS.LEFT else facing) or 1
	local cell = Vector2.new(sprite.cell[1], sprite.cell[2]) * sprite.scale
	if facing == FACINGS.RIGHT then
		return clip.sheet, Vector2.new((frame + 1) * cell.X, (row - 1) * cell.Y), Vector2.new(-cell.X, cell.Y)
	end
	return clip.sheet, Vector2.new(frame * cell.X, (row - 1) * cell.Y), cell
end

local FACE = {
	Front = Vector3.new(0, 0, -1),
	Back = Vector3.new(0, 0, 1),
	Right = Vector3.new(1, 0, 0),
	Left = Vector3.new(-1, 0, 0),
	Top = Vector3.new(0, 1, 0),
	Bottom = Vector3.new(0, -1, 0),
}

-- A spot contributes fill only inside its cone. Fade its outer fifth to avoid a hard rim as a sprite moves.
local function cone(light: Light, holder: BasePart, delta: Vector3): number
	if not light:IsA("SpotLight") or delta.Magnitude < 1e-4 then
		return 1
	end
	local spot = light :: SpotLight
	local direction = holder.CFrame:VectorToWorldSpace(FACE[spot.Face.Name])
	local half = math.rad(spot.Angle / 2)
	local outer = math.cos(half)
	local inner = math.cos(half * 0.8)
	local dot = direction:Dot(delta.Unit)
	if dot <= outer then
		return 0
	end
	local k = math.clamp((dot - outer) / math.max(inner - outer, 1e-6), 0, 1)
	return k * k * (3 - 2 * k)
end

-- The glow at a character's chest from a set of lights.
function SpritePose.glow(lights: { [Light]: boolean }, rootPosition: Vector3, feet: number): Color3
	local point = rootPosition + Vector3.new(0, SpritePose.CHEST - feet, 0)
	local r = 0
	local g = 0
	local b = 0
	for light in lights do
		local holder = light.Parent
		if light.Enabled and holder and holder:IsA("BasePart") then
			-- Each class of light declares its own Range and Light declares none, and the solver takes no cast from
			-- Light to a union of its classes, so the read goes through `any`.
			local range = (light :: any).Range
			local delta = point - holder.CFrame.Position
			local d = delta.Magnitude
			if range > 0 and d < range then
				local w = (1 - d / range) ^ 2 * light.Brightness * cone(light, holder, delta)
				r += light.Color.R * w
				g += light.Color.G * w
				b += light.Color.B * w
			end
		end
	end
	local fill = SpritePose.FILL
	r *= fill
	g *= fill
	b *= fill
	local peak = math.max(r, g, b)
	local mood = Lighting:GetAttribute(Constants.MOOD_ATTRIBUTE)
	local cap = if mood == TOWN_MOOD or mood == ARENA_MOOD then SpritePose.TOWN_GLOW_CAP else SpritePose.GLOW_CAP
	if peak > cap then
		local k = cap / peak
		r *= k
		g *= k
		b *= k
	end
	return Color3.new(r, g, b)
end

return SpritePose
