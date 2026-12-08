--!strict
-- Draws the stars on bands of beams wrapped around the camera at several heights, bright enough that the
-- brightest bloom, and mirrors them under the ice so they're reflected like the aurora and the mountains. Each band's
-- strongest stars and the rest are separate sets that flicker apart, so neighbouring stars twinkle subtly, more near
-- the horizon. They're thickest and brightest in the dark sky between the sunset and the aurora, and wash out toward
-- both, where only the strongest still show clearly, and around the moon. Behind the thick of the aurora, either side
-- of the moon, only a trace of the strongest shows. The skybox keeps only a faint field of stars behind these

local Stars = {}
local started = false

function Stars.start()
	if started then
		return
	end
	started = true

	local Lighting = game:GetService("Lighting")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))

	local ICE_Y = World.ICE_Y
	-- Beyond the mountain ring and the forest, which hide the stars where they rise
	local RADIUS = 1500
	-- From tools/make_stars.py: each band's elevations in degrees, and its textures by slot (alternating around the
	-- band every ARC degrees) and set (the strongest stars, then the rest)
	local ARC = 90
	type Band = { from: number, to: number, twinkle: number, textures: { { string } } }
	local BANDS: { Band } = {
		{
			from = 3,
			to = 14,
			twinkle = 0.3,
			textures = {
				{ "rbxassetid://109391949894568", "rbxassetid://84391515016646" },
				{ "rbxassetid://136001533172219", "rbxassetid://112825008849362" },
			},
		},
		{
			from = 14,
			to = 27,
			twinkle = 0.22,
			textures = {
				{ "rbxassetid://133799667960917", "rbxassetid://82593001851064" },
				{ "rbxassetid://132179187828197", "rbxassetid://83424496596803" },
			},
		},
		{
			from = 27,
			to = 42,
			twinkle = 0.16,
			textures = {
				{ "rbxassetid://98043562877867", "rbxassetid://116277202009220" },
				{ "rbxassetid://135113761893976", "rbxassetid://81281434746003" },
			},
		},
		{
			from = 42,
			to = 60,
			twinkle = 0.12,
			textures = {
				{ "rbxassetid://104786203094832", "rbxassetid://97985128361493" },
				{ "rbxassetid://99689478720307", "rbxassetid://91601612812349" },
			},
		},
	}
	local SEGMENTS = 16
	local BRIGHTNESS = 5
	-- The reflection is dimmer than the sky it mirrors
	local REFLECTION = 0.6
	-- Each set dims by up to its band's `twinkle` in stretches between KEYPOINTS along each beam, each on its own quick,
	-- uneven rhythm with periods between TWINKLE_PERIOD_MIN and TWINKLE_PERIOD_MAX seconds
	local KEYPOINTS = 20
	local TWINKLE_PERIOD_MIN, TWINKLE_PERIOD_MAX = 1, 2.6
	local TWINKLE_INTERVAL = 1 / 12
	-- How much each set dims where the sky is fully lit: the strongest stars keep showing while the rest fade to a
	-- trace, so the most stars, and the brightest, are in the dark sky between the sunset and the aurora
	local WASH = { 0.5, 0.92 }
	-- The sunset lights the sky most beside the sun, easing off around it to nothing opposite, and less higher up: by
	-- half at SUN_HEIGHT degrees
	local SUN_HEIGHT = 60
	-- The aurora lights the sky the same way around AURORA_AZIMUTH degrees, over the forest toward the moon, at up to
	-- AURORA_LIGHT
	local AURORA_AZIMUTH = 10
	local AURORA_LIGHT = 0.85
	-- Behind the thick of the aurora, from AURORA_FROM degrees of azimuth on the moon's left round to AURORA_TO on its
	-- right, under the curtains passing overhead, each set dims by AURORA_HIDE more, easing in over AURORA_EDGE degrees
	-- either side: only a trace of the strongest stars shows through the curtains. On the left the curtains sink toward
	-- the horizon as they recede, so each band's stretch starts nearer the moon than the band below it
	local AURORA_FROM = { 265, 275, 295, 305 } -- by band
	local AURORA_TO, AURORA_EDGE = 90, 25
	local AURORA_HIDE = { 0.8, 1 }
	-- The moon hides the stars behind it and washes out those within about MOON_GLARE degrees of it; must match the
	-- moon in Landscape.client
	local MOON_AZIMUTH, MOON_ELEVATION = 336.5, 8
	local MOON_GLARE = 6

	type Twinkle = {
		beams: { Beam },
		visibility: { number },
		depth: number,
		rates: { number },
		phases: { number },
	}

	local anchor = Instance.new("Part")
	anchor.Name = "Stars"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.CFrame = CFrame.new(0, ICE_Y, 0)

	local direction = Lighting:GetSunDirection()
	local sun = math.atan2(direction.Z, direction.X)
	local aurora = math.rad(AURORA_AZIMUTH)
	local moonAzimuth, moonElevation, moonGlare = math.rad(MOON_AZIMUTH), math.rad(MOON_ELEVATION), math.rad(MOON_GLARE)
	local random = Random.new()
	local twinkles: { Twinkle } = {}

	-- How strongly a light around `center` lights the sky at `azimuth`: most beside it, easing off to nothing opposite
	local function lobe(azimuth: number, center: number): number
		return ((1 + math.cos(azimuth - center)) / 2) ^ 3
	end

	-- How far `azimuth` is behind the thick of the aurora: 1 from `from` to AURORA_TO, easing to nothing over
	-- AURORA_EDGE degrees past either end
	local function behindAurora(azimuth: number, from: number): number
		local span = (AURORA_TO - from) % 360
		local into = (math.deg(azimuth) - from) % 360
		local past = if into <= span then 0 else math.min(into - span, 360 - into)
		local f = math.clamp(1 - past / AURORA_EDGE, 0, 1)
		return f * f * (3 - 2 * f)
	end

	-- The angle between two directions, each an azimuth and elevation
	local function angleBetween(azimuth0: number, elevation0: number, azimuth1: number, elevation1: number): number
		local cosine = math.sin(elevation0) * math.sin(elevation1)
			+ math.cos(elevation0) * math.cos(elevation1) * math.cos(azimuth0 - azimuth1)
		return math.acos(math.clamp(cosine, -1, 1))
	end

	for b, band in BANDS do
		local low, high = math.rad(band.from), math.rad(band.to)
		local middle = (low + high) / 2
		-- Each beam's width is the chord across the band, so the band's middle sits just inside the sphere
		local inset = math.cos((high - low) / 2)
		local width = 2 * RADIUS * math.sin((high - low) / 2)
		local ring = RADIUS * inset * math.cos(middle)
		local lift = RADIUS * inset * math.sin(middle)
		local arc = math.rad(ARC)
		local handle = ring * 4 / 3 * math.tan(arc / 4)
		local sunHeight = 1 - 0.5 * math.clamp(math.deg(middle) / SUN_HEIGHT, 0, 1)

		for k = 1, math.round(360 / ARC) do
			local from = (k - 1) * arc
			for set, texture in band.textures[(k - 1) % #band.textures + 1] do
				local visibility = table.create(KEYPOINTS)
				for i = 1, KEYPOINTS do
					local azimuth = from + arc * (i - 1) / (KEYPOINTS - 1)
					local lit = 1 - (1 - sunHeight * lobe(azimuth, sun)) * (1 - AURORA_LIGHT * lobe(azimuth, aurora))
					local glare =
						math.exp(-((angleBetween(azimuth, middle, moonAzimuth, moonElevation) / moonGlare) ^ 2))
					local hidden = AURORA_HIDE[set] * behindAurora(azimuth, AURORA_FROM[b])
					visibility[i] = (1 - WASH[set] * lit) * (1 - glare) * (1 - hidden)
				end
				local twinkle: Twinkle =
					{ beams = {}, visibility = visibility, depth = band.twinkle, rates = {}, phases = {} }
				for i = 1, KEYPOINTS do
					twinkle.rates[i] = 2 * math.pi / random:NextNumber(TWINKLE_PERIOD_MIN, TWINKLE_PERIOD_MAX)
					twinkle.phases[i] = random:NextNumber(0, 2 * math.pi)
				end
				for _, sign in { 1, -1 } do
					local ends = {}
					for _, azimuth in { from, from + arc } do
						local attachment = Instance.new("Attachment")
						local tangent = Vector3.new(-math.sin(azimuth), 0, math.cos(azimuth))
						-- The beam's width spans the Y axis, with the texture's first column (the band's lower edge) on
						-- the +Y side, so +Y points down the sky for the stars and up it for their reflection
						local down = Vector3.new(
							math.sin(middle) * math.cos(azimuth),
							-sign * math.cos(middle),
							math.sin(middle) * math.sin(azimuth)
						)
						local position = Vector3.new(math.cos(azimuth) * ring, sign * lift, math.sin(azimuth) * ring)
						attachment.CFrame = CFrame.fromMatrix(position, tangent, down)
						attachment.Parent = anchor
						table.insert(ends, attachment)
					end
					local beam = Instance.new("Beam")
					beam.Attachment0 = ends[1]
					beam.Attachment1 = ends[2]
					beam.CurveSize0 = handle
					beam.CurveSize1 = handle
					beam.Width0 = width
					beam.Width1 = width
					beam.FaceCamera = false
					beam.Segments = SEGMENTS
					beam.Texture = texture
					beam.TextureMode = Enum.TextureMode.Stretch
					beam.TextureLength = 1
					beam.TextureSpeed = 0
					beam.LightEmission = 1
					beam.LightInfluence = 0
					beam.Brightness = BRIGHTNESS * (if sign > 0 then 1 else REFLECTION)
					beam.Parent = anchor
					table.insert(twinkle.beams, beam)
				end
				table.insert(twinkles, twinkle)
			end
		end
	end

	-- Two waves out of step per keypoint, so each stretch of stars brightens and dims unevenly
	local function twinkleStars(now: number)
		for _, twinkle in twinkles do
			local keypoints = table.create(KEYPOINTS)
			for i = 1, KEYPOINTS do
				local a = twinkle.rates[i] * now + twinkle.phases[i]
				local wave = 0.5 + 0.3 * math.sin(a) + 0.2 * math.sin(2.3 * a + twinkle.phases[i])
				local shown = twinkle.visibility[i] * (1 - twinkle.depth * wave)
				keypoints[i] = NumberSequenceKeypoint.new((i - 1) / (KEYPOINTS - 1), 1 - shown)
			end
			local transparency = NumberSequence.new(keypoints)
			for _, beam in twinkle.beams do
				beam.Transparency = transparency
			end
		end
	end

	twinkleStars(os.clock())
	anchor.Parent = workspace

	local lastTwinkle = -math.huge

	-- The sky stays around the camera, which can be far from the character in the overhead view or a filming setup
	RunService.RenderStepped:Connect(function()
		local eye = workspace.CurrentCamera.CFrame.Position
		anchor.CFrame = CFrame.new(eye.X, ICE_Y, eye.Z)

		local now = os.clock()
		if now - lastTwinkle >= TWINKLE_INTERVAL then
			lastTwinkle = now
			twinkleStars(now)
		end
	end)
end

return Stars
