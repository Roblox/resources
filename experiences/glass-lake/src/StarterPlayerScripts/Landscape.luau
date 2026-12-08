--!strict
-- Wraps the mountain panorama around the camera on curved beams so it reads as infinitely distant,
-- mirrors it under the ice, dims it away from the sun, and lights its snow with whatever aurora is overhead.
-- The mountains fill the sun's half of the horizon and a forest of dark spruces on low hills fills the moon's, with
-- open lake between them, and a faint glow along the horizon behind the forest picks out its trees against the dark
-- sky. The lights of two towns, one either side of the sun, shine through the shadows at the foot of the mountains
-- and up their slopes, and a few of them pulse now and then.
-- The sky's sun disk is turned off (Sky.SunAngularSize is 0) because it draws over beams. The generator draws the
-- sun instead, four and a half times real size and setting into a gap right of the tallest massif, with the
-- mountains already cut out of it. The sky's moon is off too (Sky.MoonAngularSize is 0): it sat partly below the
-- horizon, showed through the ice and had no reflection, so the moon is drawn here, above the forest and reflected

local Landscape = {}
local started = false

function Landscape.start()
	if started then
		return
	end
	started = true

	local Lighting = game:GetService("Lighting")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))

	local ICE_Y = World.ICE_Y
	-- From tools/make_mountains.py; strip k covers azimuths 15(k - 1) to 15k degrees, measured like Aurora.client.
	-- Roblox draws transparent things in order of how deep their middles are along the camera's view, and the film
	-- camera's wide lens shows about 65 degrees either side, so a much wider strip could have its middle behind the
	-- camera while its end still showed, and the horizon glow behind it was drawn over it. Everything on the ring is cut
	-- the same way, so wherever two layers overlap, the farther one is the deeper.
	-- A strip with nothing on it has no texture
	local STRIP_COUNT = 24
	local STRIPS: { [number]: string } = {
		[1] = "rbxassetid://103371965710381",
		[2] = "rbxassetid://95527754334559",
		[3] = "rbxassetid://78323642341269",
		[4] = "rbxassetid://78534099382562",
		[5] = "rbxassetid://94424563310470",
		[6] = "rbxassetid://92927970387238",
		[7] = "rbxassetid://98245639311350",
		[8] = "rbxassetid://81735253715498",
		[9] = "rbxassetid://128220704337727",
		[10] = "rbxassetid://111179143422956",
		[11] = "rbxassetid://78920511694132",
		[12] = "rbxassetid://111009033669458",
		[13] = "rbxassetid://90253305866286",
		[14] = "rbxassetid://135649139514350",
		[15] = "rbxassetid://74112117631942",
		[16] = "rbxassetid://86273489394783",
		[17] = "rbxassetid://92916712899727",
		[18] = "rbxassetid://122239083146003",
		[19] = "rbxassetid://138318266113768",
		[20] = "rbxassetid://91444940050319",
		[21] = "rbxassetid://119079797640569",
		[22] = "rbxassetid://78250788256269",
		[23] = "rbxassetid://107768914583757",
		[24] = "rbxassetid://126766009607631",
	}
	local RADIUS = 700 -- inside the aurora, so peaks pass in front of its lower edge; must match the generator
	local HEIGHT = 183.3 -- studs spanned by a strip's rows at RADIUS
	-- The generator leaves 16 clear pixels (EDGE_MARGIN) below and above every strip, the sun's and the lights' too, so
	-- a strip's base doesn't wrap round into its top edge as a thin line; their beams are this many studs wider at
	-- either side, so what's on them stays where it was
	local EDGE_MARGIN = 16 * HEIGHT / 256
	local ARC = math.rad(360 / STRIP_COUNT)
	local SEGMENTS = 6
	-- Beams wrap their texture along their length too, so the generator ends each strip's image with the next strip's
	-- first 8 columns and the previous strip's last 8 (SEAM_PAD), and only this share of it, the strip's own columns, is
	-- stretched over the beam: where the texture wraps at a beam's ends it then meets what's beside it on the ring
	local STRIP_SPAN = 256 / 272
	-- Raises the ring this share of the way from the ice toward the camera. The transparent ice in front of the camera
	-- (LakeReflection's middle slab, about 1,100 studs out ahead) draws over everything below eye level, so with the ring
	-- on the ice it tints a band across the foot of the mountains and forest; halfway up, the sight lines to their foot
	-- meet the ice beyond that slab, so the band falls only on their reflection
	local HORIZON_LIFT = 0.5

	-- The sun, on the strips it overlaps and laid out like them; it's additive, so the cut-out parts add nothing
	local SUN: { [number]: string } = {
		[14] = "rbxassetid://124066424157914",
		[15] = "rbxassetid://101614101226052",
		[16] = "rbxassetid://89029981205705",
		[17] = "rbxassetid://102052516664690",
	}
	-- Just above the bloom threshold: the arc is large, so it glows without flooding the bloom
	local SUN_BRIGHTNESS = 1.2
	local SUN_REFLECTION_BRIGHTNESS = 0.6

	-- Village lights, laid out like the strips but only LIGHTS_HEIGHT studs tall; bright enough to bloom a little, and
	-- reflected in the ice like the rest of the horizon. The reflection stays under Bloom's Threshold (1.1, in
	-- default.project.json): a light about that bright tips in and out of the bloom as the camera's sway moves it
	-- between screen pixels
	local LIGHTS: { [number]: string } = {
		[14] = "rbxassetid://116067153379214",
		[15] = "rbxassetid://129784269147155",
		[16] = "rbxassetid://82681620948228",
		[17] = "rbxassetid://82290697479798",
	}
	local LIGHTS_HEIGHT = 68.7
	local LIGHTS_BRIGHTNESS = 2
	local LIGHTS_REFLECTION_BRIGHTNESS = 0.9

	-- A few of the lights pulse now and then, from tools/make_mountains.py: each has a glow on a strip of its own, laid
	-- out like LIGHTS, in the light's color. Every PULSE_REST_MIN to PULSE_REST_MAX seconds it swells to
	-- PULSE_BRIGHTNESS over PULSE_RISE seconds and fades over PULSE_FALL
	local PULSES: { { strip: number, texture: string, color: Color3 } } = {
		{ strip = 14, texture = "rbxassetid://76284215257898", color = Color3.fromRGB(255, 196, 120) },
		{ strip = 14, texture = "rbxassetid://113201767419926", color = Color3.fromRGB(255, 196, 120) },
		{ strip = 14, texture = "rbxassetid://72299157778996", color = Color3.fromRGB(255, 176, 96) },
		{ strip = 17, texture = "rbxassetid://101929383250689", color = Color3.fromRGB(255, 196, 120) },
		{ strip = 17, texture = "rbxassetid://79934821494638", color = Color3.fromRGB(255, 176, 96) },
	}
	local PULSE_BRIGHTNESS = 2.5
	local PULSE_RISE, PULSE_FALL = 0.6, 1.8
	local PULSE_REST_MIN, PULSE_REST_MAX = 8, 24

	-- The moon: an opaque disk with an additive glow around it, above the forest's clearing and far beyond the aurora's
	-- curtains so they pass in front of it. From tools/make_moon.py: the disk's diameter as a share of its image, and
	-- how many disk diameters the glow's image spans
	local MOON_DISK = "rbxassetid://106561808350507"
	local MOON_GLOW = "rbxassetid://98189851958704"
	local MOON_DISK_FILL = 200 / 256
	local MOON_GLOW_SCALE = 3
	local MOON_AZIMUTH = math.rad(336.5) -- the clearing in make_mountains.py; must match Stars.client
	local MOON_ELEVATION = math.rad(8) -- of its middle; must match Stars.client
	local MOON_SIZE = math.rad(6.5) -- the disk's diameter
	local MOON_DISTANCE = 3000
	local MOON_BRIGHTNESS = 1.3
	local MOON_GLOW_BRIGHTNESS = 0.45
	local MOON_GLOW_COLOR = Color3.fromRGB(190, 205, 255)
	-- The glow sits this much farther out than the disk, at the same size in the sky: Roblox draws the farther of two
	-- beams first, and at the same distance their order flips as the camera moves, so the moon flickers
	local MOON_GLOW_BEHIND = 1.05
	local MOON_REFLECTION = 0.6

	-- A glow low along the horizon behind the forest. At dusk Roblox dims the skybox, so the sky over the forest is
	-- nearly as dark as its trees; against the glow they stand out as silhouettes. It's additive and farther out than
	-- the strips so they draw over it, and it eases out over HORIZON_GLOW_FADE centered on either end of the forest.
	-- From tools/make_horizon_glow.py
	local HORIZON_GLOW = "rbxassetid://81029287329181"
	local HORIZON_GLOW_RADIUS = 1000
	local HORIZON_GLOW_HEIGHT = 290 -- studs the glow spans at HORIZON_GLOW_RADIUS, about 16 degrees
	-- The image's clear margin at either edge (64 of its 1024 pixels), in studs
	local HORIZON_GLOW_MARGIN = HORIZON_GLOW_HEIGHT * 64 / (1024 - 2 * 64)
	local HORIZON_GLOW_FADE = math.rad(40)
	local HORIZON_GLOW_COLOR = Color3.fromRGB(150, 155, 230)
	local HORIZON_GLOW_BRIGHTNESS = 0.25
	local HORIZON_GLOW_REFLECTION = 0.5
	-- The forest's ends in make_mountains.py; it runs from FOREST_FROM round through 0 to FOREST_TO
	local FOREST_FROM = math.rad(292)
	local FOREST_TO = math.rad(115)

	-- Spacing of the color keypoints along each strip
	local SAMPLE_STEP = math.rad(5)

	-- Brightness directly opposite the sun; mountains ease toward it the further around the horizon they are
	local FAR_FROM_SUN = 0.6

	-- Aurora light on the snow: each curtain lights the horizon within about GLOW_SPREAD of itself. Kept faint, since
	-- the mountains are backlit by the setting sun and their faces are in shadow
	local GLOW_SPREAD = math.rad(14)
	local GLOW_SCALE = 0.3
	local GLOW_BRIGHTNESS = 0.4
	local GLOW_INTERVAL = 0.1

	local function angleBetween(a: number, b: number): number
		return (a - b + math.pi) % (2 * math.pi) - math.pi
	end

	local function sunAngle(): number
		local direction = Lighting:GetSunDirection()
		return math.atan2(direction.Z, direction.X)
	end

	local function sunlight(angle: number, sun: number): number
		local t = math.abs(angleBetween(angle, sun)) / math.pi
		return 1 + (FAR_FROM_SUN - 1) * t * t * (3 - 2 * t)
	end

	-- A color sequence along one strip, sampled every SAMPLE_STEP
	local function alongStrip(from: number, color: (angle: number) -> Color3): ColorSequence
		local steps = math.round(ARC / SAMPLE_STEP)
		local keypoints = table.create(steps + 1)
		for i = 0, steps do
			keypoints[i + 1] = ColorSequenceKeypoint.new(i / steps, color(from + i * SAMPLE_STEP))
		end
		return ColorSequence.new(keypoints)
	end

	local anchor = Instance.new("Part")
	anchor.Name = "Landscape"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.CFrame = CFrame.new(0, ICE_Y, 0)

	local function tangent(angle: number): Vector3
		return Vector3.new(-math.sin(angle), 0, math.cos(angle))
	end

	local function attachmentAt(angle: number, sign: number, height: number, radius: number): Attachment
		local attachment = Instance.new("Attachment")
		local position = Vector3.new(math.cos(angle) * radius, sign * height / 2, math.sin(angle) * radius)
		-- The beam leaves along the attachment's X axis and its width spans the Y axis, with the image's first
		-- column (the mountain base) on the +Y side, so +Y points down for the upright strip and up for its reflection
		attachment.CFrame = CFrame.fromMatrix(position, tangent(angle), -Vector3.yAxis * sign)
		attachment.Parent = anchor
		return attachment
	end

	-- A beam along the ring, or a wider one radius studs out, from one angle to another, spanning height studs from the
	-- ice, with margin studs more of its texture past either edge
	local function makeBeam(
		texture: string,
		from: number,
		to: number,
		sign: number,
		height: number,
		margin: number,
		radius: number?
	): Beam
		local r = radius or RADIUS
		local beam = Instance.new("Beam")
		beam.Attachment0 = attachmentAt(from, sign, height, r)
		beam.Attachment1 = attachmentAt(to, sign, height, r)
		-- Bezier handle length that makes the beam follow its arc of the circle
		local handle = r * 4 / 3 * math.tan((to - from) / 4)
		beam.CurveSize0 = handle
		beam.CurveSize1 = handle
		beam.Width0 = height + 2 * margin
		beam.Width1 = height + 2 * margin
		beam.FaceCamera = false
		beam.Segments = SEGMENTS
		beam.Texture = texture
		beam.TextureMode = Enum.TextureMode.Stretch
		beam.TextureLength = STRIP_SPAN
		beam.TextureSpeed = 0
		beam.LightInfluence = 0
		beam.Parent = anchor
		return beam
	end

	type Strip = {
		from: number,
		beams: { Beam },
		glows: { Beam },
	}

	local strips: { Strip } = {}

	for k = 1, STRIP_COUNT do
		local texture = STRIPS[k]
		if not texture then
			continue
		end
		local strip: Strip = { from = (k - 1) * ARC, beams = {}, glows = {} }
		for _, sign in { 1, -1 } do
			table.insert(strip.beams, makeBeam(texture, strip.from, strip.from + ARC, sign, HEIGHT, EDGE_MARGIN))

			-- Additive copy on top: the pale snow picks up the aurora's color, the dark rock barely does
			local glow = makeBeam(texture, strip.from, strip.from + ARC, sign, HEIGHT, EDGE_MARGIN)
			glow.LightEmission = 1
			glow.Brightness = GLOW_BRIGHTNESS
			glow.Color = ColorSequence.new(Color3.new(0, 0, 0))
			glow.ZOffset = 0.5
			table.insert(strip.glows, glow)
		end
		table.insert(strips, strip)
	end

	for k, texture in SUN do
		for _, sign in { 1, -1 } do
			local sun = makeBeam(texture, (k - 1) * ARC, k * ARC, sign, HEIGHT, EDGE_MARGIN)
			sun.LightEmission = 1
			sun.Brightness = if sign > 0 then SUN_BRIGHTNESS else SUN_REFLECTION_BRIGHTNESS
		end
	end

	for k, texture in LIGHTS do
		for _, sign in { 1, -1 } do
			local lights = makeBeam(texture, (k - 1) * ARC, k * ARC, sign, LIGHTS_HEIGHT, EDGE_MARGIN)
			lights.LightEmission = 1
			lights.Brightness = if sign > 0 then LIGHTS_BRIGHTNESS else LIGHTS_REFLECTION_BRIGHTNESS
			lights.ZOffset = 1
		end
	end

	type Pulse = {
		beams: { Beam },
		start: number,
	}

	local pulses: { Pulse } = {}
	local random = Random.new()

	for _, light in PULSES do
		local pulse: Pulse = { beams = {}, start = os.clock() + random:NextNumber(0, PULSE_REST_MAX) }
		for _, sign in { 1, -1 } do
			local glow =
				makeBeam(light.texture, (light.strip - 1) * ARC, light.strip * ARC, sign, LIGHTS_HEIGHT, EDGE_MARGIN)
			glow.LightEmission = 1
			glow.Brightness = 0
			glow.Color = ColorSequence.new(light.color)
			glow.ZOffset = 1.5
			glow.Enabled = false
			table.insert(pulse.beams, glow)
		end
		table.insert(pulses, pulse)
	end

	-- Eases each pulsing light's glow up and back down, and picks when it next pulses once it's done
	local function updatePulses(now: number)
		for _, pulse in pulses do
			local t = now - pulse.start
			if t < 0 then
				continue
			end
			local level = 0
			if t < PULSE_RISE + PULSE_FALL then
				local f = if t < PULSE_RISE then t / PULSE_RISE else 1 - (t - PULSE_RISE) / PULSE_FALL
				level = f * f * (3 - 2 * f)
			else
				pulse.start = now + random:NextNumber(PULSE_REST_MIN, PULSE_REST_MAX)
			end
			local upright, reflection = pulse.beams[1], pulse.beams[2]
			upright.Enabled = level > 0
			reflection.Enabled = level > 0
			upright.Brightness = PULSE_BRIGHTNESS * level
			reflection.Brightness = PULSE_BRIGHTNESS * level * LIGHTS_REFLECTION_BRIGHTNESS / LIGHTS_BRIGHTNESS
		end
	end

	-- A flat beam facing the player, size studs square and distance studs out, on the moon or its reflection
	local function makeMoonBeam(texture: string, size: number, distance: number, sign: number): Beam
		local out = Vector3.new(math.cos(MOON_AZIMUTH), 0, math.sin(MOON_AZIMUTH))
		local center = out * distance + Vector3.new(0, sign * distance * math.tan(MOON_ELEVATION), 0)
		local across = tangent(MOON_AZIMUTH)
		local ends = {}
		for _, offset in { -size / 2, size / 2 } do
			local attachment = Instance.new("Attachment")
			attachment.CFrame = CFrame.fromMatrix(center + across * offset, across, -Vector3.yAxis * sign)
			attachment.Parent = anchor
			table.insert(ends, attachment)
		end
		local beam = Instance.new("Beam")
		beam.Attachment0 = ends[1]
		beam.Attachment1 = ends[2]
		beam.Width0 = size
		beam.Width1 = size
		beam.FaceCamera = false
		beam.Segments = 1
		beam.Texture = texture
		beam.TextureMode = Enum.TextureMode.Stretch
		beam.TextureLength = 1
		beam.TextureSpeed = 0
		beam.LightInfluence = 0
		beam.Parent = anchor
		return beam
	end

	local moonDiameter = 2 * MOON_DISTANCE * math.tan(MOON_SIZE / 2)
	for _, sign in { 1, -1 } do
		local dim = if sign > 0 then 1 else MOON_REFLECTION
		local disk = makeMoonBeam(MOON_DISK, moonDiameter / MOON_DISK_FILL, MOON_DISTANCE, sign)
		disk.Brightness = MOON_BRIGHTNESS * dim
		local behind = MOON_GLOW_BEHIND
		local glow = makeMoonBeam(MOON_GLOW, moonDiameter * MOON_GLOW_SCALE * behind, MOON_DISTANCE * behind, sign)
		glow.LightEmission = 1
		glow.Brightness = MOON_GLOW_BRIGHTNESS * dim
		glow.Color = ColorSequence.new(MOON_GLOW_COLOR)
	end

	local forestSpan = (FOREST_TO - FOREST_FROM) % (2 * math.pi)
	local forestMiddle = FOREST_FROM + forestSpan / 2

	-- How much of the horizon glow shows at an angle: all of it over the forest, easing out across its ends
	local function horizonGlowAt(angle: number): number
		local t =
			math.clamp((forestSpan / 2 - math.abs(angleBetween(angle, forestMiddle))) / HORIZON_GLOW_FADE + 0.5, 0, 1)
		return t * t * (3 - 2 * t)
	end

	for k = 1, STRIP_COUNT do
		local from = (k - 1) * ARC
		local steps = math.round(ARC / SAMPLE_STEP)
		local keypoints = table.create(steps + 1)
		local shown = false
		for i = 0, steps do
			local v = horizonGlowAt(from + i * SAMPLE_STEP)
			shown = shown or v > 0
			keypoints[i + 1] = NumberSequenceKeypoint.new(i / steps, 1 - v)
		end
		if not shown then
			continue
		end
		for _, sign in { 1, -1 } do
			local glow = makeBeam(
				HORIZON_GLOW,
				from,
				from + ARC,
				sign,
				HORIZON_GLOW_HEIGHT,
				HORIZON_GLOW_MARGIN,
				HORIZON_GLOW_RADIUS
			)
			glow.LightEmission = 1
			glow.Brightness = HORIZON_GLOW_BRIGHTNESS * (if sign > 0 then 1 else HORIZON_GLOW_REFLECTION)
			glow.Color = ColorSequence.new(HORIZON_GLOW_COLOR)
			glow.Transparency = NumberSequence.new(keypoints)
			glow.TextureLength = 1
		end
	end

	anchor.Parent = workspace

	type Light = {
		beam: Beam,
		angle: number,
		color: Color3,
		opacity: number,
	}

	local lights: { Light } = {}

	-- Finds the aurora's curtains above the ice, once Aurora.client has built them
	local function findLights(): boolean
		local aurora = workspace:FindFirstChild("Aurora")
		if not aurora then
			return false
		end
		for _, beam in aurora:GetChildren() do
			if beam:IsA("Beam") and beam.Attachment0 and beam.Attachment0.Position.Y > 0 then
				local position = beam.Attachment0.Position
				local colors = beam.Color.Keypoints
				local body = colors[math.min(2, #colors)].Value:Lerp(colors[math.min(3, #colors)].Value, 0.5)
				table.insert(lights, {
					beam = beam,
					angle = math.atan2(position.Z, position.X),
					color = body,
					opacity = 1 - beam.Transparency.Keypoints[math.min(2, #beam.Transparency.Keypoints)].Value,
				})
			end
		end
		return #lights > 0
	end

	local function glowAt(angle: number, sun: number): Color3
		local r, g, b = 0, 0, 0
		for _, light in lights do
			local d = angleBetween(angle, light.angle) / GLOW_SPREAD
			local w = math.exp(-d * d) * light.beam.Brightness * light.opacity * GLOW_SCALE
			r += light.color.R * w
			g += light.color.G * w
			b += light.color.B * w
		end
		local dim = sunlight(angle, sun)
		return Color3.new(math.min(r, 1) * dim, math.min(g, 1) * dim, math.min(b, 1) * dim)
	end

	local appliedSun: number? = nil

	local function update()
		local sun = sunAngle()
		if not appliedSun or math.abs(angleBetween(sun, appliedSun)) > 0.01 then
			appliedSun = sun
			for _, strip in strips do
				local shade = alongStrip(strip.from, function(angle)
					local v = sunlight(angle, sun)
					return Color3.new(v, v, v)
				end)
				for _, beam in strip.beams do
					beam.Color = shade
				end
			end
		end

		if #lights > 0 or findLights() then
			for _, strip in strips do
				local glow = alongStrip(strip.from, function(angle)
					return glowAt(angle, sun)
				end)
				for _, beam in strip.glows do
					beam.Color = glow
				end
			end
		end
	end

	local lastUpdate = -math.huge

	-- The ring stays around the camera, which can be far from the character in the overhead view or a filming setup
	RunService.RenderStepped:Connect(function()
		local eye = workspace.CurrentCamera.CFrame.Position
		anchor.CFrame = CFrame.new(eye.X, ICE_Y + math.max(eye.Y - ICE_Y, 0) * HORIZON_LIFT, eye.Z)

		local now = os.clock()
		updatePulses(now)
		if now - lastUpdate >= GLOW_INTERVAL then
			lastUpdate = now
			update()
		end
	end)
end

return Landscape
