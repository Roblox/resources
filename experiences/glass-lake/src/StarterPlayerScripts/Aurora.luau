--!strict
-- Builds the aurora on this client: a few long curtains of light, high and far off so perspective sweeps them down
-- toward the horizon at their ends, and two clusters of tall ones passing low overhead, in front of them. Each
-- curtain is a ribbon of curved beams along a folding path, with rays that drift slowly along it while its folds
-- sway. They gather over the forest toward the moon, so the sunset and the aurora light opposite halves of the sky.
-- The curtains are centered on the camera so they read as infinitely distant, and each has a mirrored twin under
-- the ice for the reflection

local Aurora = {}
local started = false

function Aurora.start()
	if started then
		return
	end
	started = true

	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))

	local ICE_Y = World.ICE_Y
	-- From tools/make_aurora_texture.py: columns run up a curtain from its lower edge, near column 0, and rows repeat
	-- along it. A curtain's main band rises sharply from its lower edge; a fringe above it fades in softly, so it
	-- doesn't draw a second edge. Curtains overhead have a main band with a few broad waves in its lower edge, since the
	-- far curtains' ripples would stand up like peaks at that size
	local RIBBON_TEXTURE = "rbxassetid://81982826397668"
	local FRINGE_TEXTURE = "rbxassetid://103875961976048"
	local OVERHEAD_TEXTURE = "rbxassetid://96768125734288"
	-- The fraction of each texture's width left clear either side of the curtain, so each beam is drawn that much wider
	-- than the layer it shows
	local TEXTURE_MARGIN = 32 / 256
	-- The reflection is dimmer than the sky it mirrors
	local REFLECTION = 0.6
	-- Studs between the points a curtain's path bends through, and studs of curtain per repeat of the texture. Each
	-- repeat should run about as far along a curtain as the curtain is tall, or the rays and the waves in its lower edge
	-- stretch into tall spikes
	local SPACING = 600
	local RAY_REPEAT = 700
	-- Pieces each beam's curve is drawn in
	local SEGMENTS = 12
	-- Texture repeats per second that the rays drift along each curtain
	local RAY_DRIFT = 0.015
	-- How much of each end of a curtain fades out
	local END_FADE = 0.15
	local UPDATE_INTERVAL = 1 / 15

	local function rgb(r: number, g: number, b: number): Color3
		return Color3.fromRGB(r, g, b)
	end

	-- A band of a curtain: its lower edge `lift` studs above the curtain's, `height` studs tall, colored along the
	-- curtain from one end to the other
	type Layer = {
		lift: number,
		height: number,
		texture: string,
		palette: { Color3 },
		opacity: number,
	}

	-- A curtain's path runs `half` studs either side of the point `near` studs out toward `heading` (degrees of
	-- azimuth, measured like the landscape: x = cos, z = sin), across that heading. Each fold, (amplitude, wavelength,
	-- phase) in studs and radians, bends it toward and away from the player, and drifts along it at `drift` radians a
	-- second. A curtain can fade more of each end than END_FADE
	type Curtain = {
		heading: number,
		near: number,
		half: number,
		folds: { { number } },
		drift: number,
		bottom: number,
		brightness: number,
		layers: { Layer },
		fade: number?,
	}

	local MAIN = {
		rgb(100, 140, 255),
		rgb(50, 220, 240),
		rgb(60, 255, 150),
		rgb(110, 255, 120),
		rgb(50, 235, 200),
		rgb(150, 100, 255),
		rgb(235, 80, 200),
	}
	local FRINGE = { rgb(150, 90, 255), rgb(230, 80, 220), rgb(255, 90, 170), rgb(190, 80, 230), rgb(120, 110, 255) }
	local VIOLET = { rgb(120, 130, 255), rgb(170, 90, 255), rgb(230, 80, 220), rgb(255, 90, 150) }
	local CYAN = { rgb(60, 230, 255), rgb(70, 200, 255), rgb(110, 150, 255), rgb(60, 230, 220) }
	local TEAL = { rgb(50, 220, 200), rgb(60, 255, 150), rgb(80, 180, 255) }
	local ROSE = { rgb(255, 90, 160), rgb(230, 70, 210), rgb(170, 80, 255), rgb(255, 70, 120) }
	local GOLD = { rgb(120, 255, 120), rgb(190, 255, 110), rgb(255, 200, 90), rgb(255, 110, 90) }
	local RUBY = { rgb(255, 70, 110), rgb(230, 50, 140), rgb(170, 50, 200) }
	local INDIGO = { rgb(110, 120, 255), rgb(80, 160, 255), rgb(140, 100, 255) }

	local CURTAINS: { Curtain } = {
		-- The main arc across the moon's side, blue and cyan into green and on into violet and pink, with a faint
		-- violet and pink fringe above it
		{
			heading = 335,
			near = 2500,
			half = 4200,
			folds = { { 220, 3400, 0.4 }, { 90, 1300, 1.9 } },
			drift = 0.04,
			bottom = 380,
			brightness = 1,
			layers = {
				{ lift = 0, height = 560, texture = RIBBON_TEXTURE, palette = MAIN, opacity = 0.7 },
				{ lift = 430, height = 520, texture = FRINGE_TEXTURE, palette = FRINGE, opacity = 0.3 },
			},
		},
		-- Fainter bands either side of it, further off
		{
			heading = 275,
			near = 2200,
			half = 2800,
			folds = { { 150, 2000, 1.1 } },
			drift = -0.03,
			bottom = 380,
			brightness = 0.9,
			layers = {
				{ lift = 0, height = 520, texture = RIBBON_TEXTURE, palette = INDIGO, opacity = 0.35 },
			},
		},
		{
			heading = 30,
			near = 2600,
			half = 2600,
			folds = { { 180, 2200, 2.3 } },
			drift = 0.035,
			bottom = 400,
			brightness = 0.9,
			layers = {
				{ lift = 0, height = 560, texture = RIBBON_TEXTURE, palette = CYAN, opacity = 0.45 },
			},
		},
		-- A faint, distant glow low on the sunset's side, so a trace of the aurora reaches round the sky
		{
			heading = 145,
			near = 3600,
			half = 3000,
			folds = { { 120, 2600, 0.7 } },
			drift = 0.025,
			bottom = 450,
			brightness = 0.6,
			layers = {
				{ lift = 0, height = 450, texture = RIBBON_TEXTURE, palette = TEAL, opacity = 0.18 },
			},
		},
		-- Two clusters overhead, each a pair of tall curtains that pass low over the player and sweep down to the
		-- horizon at either end, in front of the far arcs. Where the nearer of each pair is inside the landscape, its
		-- lower edge stays above the landscape's top: Roblox sorts a curtain this high as farther off than the landscape,
		-- so the landscape would be drawn over it wherever they overlap. Rose under a violet and pink fringe, with cyan
		-- beyond it, toward the moon
		{
			heading = 345,
			near = 520,
			half = 1800,
			folds = { { 110, 1700, 0.3 }, { 45, 1300, 2.1 } },
			drift = 0.05,
			bottom = 240,
			brightness = 1,
			fade = 0.3,
			layers = {
				{ lift = 0, height = 700, texture = OVERHEAD_TEXTURE, palette = ROSE, opacity = 0.45 },
				{ lift = 560, height = 560, texture = FRINGE_TEXTURE, palette = FRINGE, opacity = 0.25 },
			},
		},
		{
			heading = 355,
			near = 800,
			half = 1500,
			folds = { { 90, 1500, 1.7 } },
			drift = -0.04,
			bottom = 180,
			brightness = 0.9,
			fade = 0.3,
			layers = {
				{ lift = 0, height = 600, texture = OVERHEAD_TEXTURE, palette = CYAN, opacity = 0.35 },
			},
		},
		-- Green into gold and red under a ruby fringe, with violet beyond it, over the forest past the moon
		{
			heading = 65,
			near = 560,
			half = 1500,
			folds = { { 120, 1800, 2.6 }, { 40, 1300, 0.8 } },
			drift = -0.05,
			bottom = 250,
			brightness = 1,
			fade = 0.3,
			layers = {
				{ lift = 0, height = 700, texture = OVERHEAD_TEXTURE, palette = GOLD, opacity = 0.45 },
				{ lift = 560, height = 520, texture = FRINGE_TEXTURE, palette = RUBY, opacity = 0.28 },
			},
		},
		{
			heading = 75,
			near = 850,
			half = 1200,
			folds = { { 80, 1400, 0.2 } },
			drift = 0.045,
			bottom = 190,
			brightness = 0.9,
			fade = 0.3,
			layers = {
				{ lift = 0, height = 600, texture = OVERHEAD_TEXTURE, palette = VIOLET, opacity = 0.35 },
			},
		},
	}

	-- One layer of a curtain as built: its attachments at each of the path's points, upright and mirrored, and the
	-- beams between them
	type Built = {
		curtain: Curtain,
		layer: Layer,
		along: { number },
		attachments: { { Attachment } },
		beams: { { Beam } },
	}

	local anchor = Instance.new("Part")
	anchor.Name = "Aurora"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.CFrame = CFrame.new(0, ICE_Y, 0)

	local function paletteAt(palette: { Color3 }, t: number): Color3
		local x = math.clamp(t, 0, 1) * (#palette - 1)
		local i = math.min(math.floor(x) + 1, #palette - 1)
		return palette[i]:Lerp(palette[i + 1], x - (i - 1))
	end

	local function endFade(t: number, fade: number): number
		local f = math.clamp(math.min(t, 1 - t) / fade, 0, 1)
		return f * f * (3 - 2 * f)
	end

	-- Where the path is `s` studs along it at time `now`, flat on the ice
	local function pathAt(curtain: Curtain, s: number, now: number): Vector3
		local heading = math.rad(curtain.heading)
		local out = Vector3.new(math.cos(heading), 0, math.sin(heading))
		local across = Vector3.new(-out.Z, 0, out.X)
		local reach = curtain.near
		for _, fold in curtain.folds do
			local amplitude, wavelength, phase = fold[1], fold[2], fold[3]
			reach += amplitude * math.sin(2 * math.pi * s / wavelength + phase + curtain.drift * now)
		end
		return out * reach + across * s
	end

	-- How tall a layer stands at `s`, so its top edge rises and falls along the curtain
	local function heightAt(layer: Layer, s: number, now: number): number
		return layer.height * (0.85 + 0.15 * math.sin(s / 700 + now * 0.05) + 0.1 * math.sin(s / 260 + 1.7))
	end

	local builds: { Built } = {}

	for _, curtain in CURTAINS do
		local count = math.max(2, math.ceil(2 * curtain.half / SPACING) + 1)
		local fade = curtain.fade or END_FADE
		local along = table.create(count)
		for i = 1, count do
			along[i] = -curtain.half + 2 * curtain.half * (i - 1) / (count - 1)
		end
		local spacing = 2 * curtain.half / (count - 1)
		for _, layer in curtain.layers do
			local build: Built = { curtain = curtain, layer = layer, along = along, attachments = {}, beams = {} }
			for i = 1, count do
				local pair = {}
				for _ = 1, 2 do
					local attachment = Instance.new("Attachment")
					attachment.Parent = anchor
					table.insert(pair, attachment)
				end
				build.attachments[i] = pair
			end
			for i = 1, count - 1 do
				local t0, t1 = (i - 1) / (count - 1), i / (count - 1)
				local color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, paletteAt(layer.palette, t0)),
					ColorSequenceKeypoint.new(0.5, paletteAt(layer.palette, (t0 + t1) / 2)),
					ColorSequenceKeypoint.new(1, paletteAt(layer.palette, t1)),
				})
				local transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1 - layer.opacity * endFade(t0, fade)),
					NumberSequenceKeypoint.new(1, 1 - layer.opacity * endFade(t1, fade)),
				})
				local pair = {}
				for side = 1, 2 do
					local beam = Instance.new("Beam")
					beam.Attachment0 = build.attachments[i][side]
					beam.Attachment1 = build.attachments[i + 1][side]
					beam.FaceCamera = false
					beam.Segments = SEGMENTS
					beam.Texture = layer.texture
					beam.TextureMode = Enum.TextureMode.Stretch
					-- Whole repeats per beam, so the rays run on unbroken from one beam into the next
					beam.TextureLength = math.max(1, math.round(spacing / RAY_REPEAT))
					beam.TextureSpeed = RAY_DRIFT
					beam.LightEmission = 1
					beam.LightInfluence = 0
					beam.Brightness = curtain.brightness * (if side == 2 then REFLECTION else 1)
					beam.Color = color
					beam.Transparency = transparency
					beam.Parent = anchor
					table.insert(pair, beam)
				end
				build.beams[i] = pair
			end
			table.insert(builds, build)
		end
	end

	-- Lays each layer along its path: attachments at its points, facing along the path, with beam handles that make
	-- the curve through them smooth
	local function update(now: number)
		for _, build in builds do
			local curtain, layer, along = build.curtain, build.layer, build.along
			local count = #along
			local points = table.create(count)
			for i = 1, count do
				points[i] = pathAt(curtain, along[i], now)
			end
			local tangents = table.create(count)
			for i = 1, count do
				local before = points[math.max(1, i - 1)]
				local after = points[math.min(count, i + 1)]
				tangents[i] = (after - before) / (if i == 1 or i == count then 1 else 2)
			end
			for i = 1, count do
				local lower = curtain.bottom + layer.lift + 20 * math.sin(along[i] / 900 + now * 0.07)
				local height = heightAt(layer, along[i], now)
				local width = height / (1 - 2 * TEXTURE_MARGIN)
				local center = Vector3.new(0, lower + height / 2, 0)
				local direction = tangents[i].Unit
				-- A beam's width spans its attachments' Y axes, and the texture's first column (below the lower edge) is
				-- on the +Y side, so +Y points down for the curtain and up for its reflection
				build.attachments[i][1].CFrame = CFrame.fromMatrix(points[i] + center, direction, -Vector3.yAxis)
				build.attachments[i][2].CFrame = CFrame.fromMatrix(points[i] - center, direction, Vector3.yAxis)
				for _, beam in (build.beams[i] or {}) do
					beam.Width0 = width
					beam.CurveSize0 = tangents[i].Magnitude / 3
				end
				for _, beam in (build.beams[i - 1] or {}) do
					beam.Width1 = width
					beam.CurveSize1 = tangents[i].Magnitude / 3
				end
			end
		end
	end

	update(os.clock())
	anchor.Parent = workspace

	local lastUpdate = -math.huge

	-- The aurora stays around the camera, which can be far from the character in the overhead view or a filming setup
	RunService.RenderStepped:Connect(function()
		local eye = workspace.CurrentCamera.CFrame.Position
		anchor.CFrame = CFrame.new(eye.X, ICE_Y, eye.Z)

		local now = os.clock()
		if now - lastUpdate >= UPDATE_INTERVAL then
			lastUpdate = now
			update(now)
			for _, build in builds do
				local pulse = build.curtain.brightness * (0.85 + 0.15 * math.sin(now * 0.3 + build.curtain.heading))
				for _, pair in build.beams do
					pair[1].Brightness = pulse
					pair[2].Brightness = pulse * REFLECTION
				end
			end
		end
	end)
end

return Aurora
