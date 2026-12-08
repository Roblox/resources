--!strict
-- Draws the shooting stars the server announces (ShootingStars), which everyone on the server sees and hears at the
-- same moment: a thin, mostly white streak with a long tail that leans toward the hue the server picked, sweeping
-- across the sky on a sphere around the camera, just inside the stars' (Stars.client) so it passes in front of
-- them, and mirrored under the ice like them. It's brightest the moment it appears and fades from then on, to nothing
-- as it ends, while one of the ice singing sounds plays softly

local ShootingStar = {}
local started = false

function ShootingStar.start()
	if started then
		return
	end
	started = true

	local Debris = game:GetService("Debris")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local SoundService = game:GetService("SoundService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
	local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))
	local shootingStar = ReplicatedStorage:WaitForChild("ShootingStar") :: RemoteEvent

	local ICE_Y = World.ICE_Y
	local RADIUS = 1400
	-- The tail trails the head by this fraction of the streak, tapering away from it
	local TAIL = 0.8
	-- Beams along the streak, so a long one follows its sweep around the sky instead of cutting straight between its ends
	local SEGMENTS = 16
	-- Studs across the head at RADIUS, about a fifth of a degree
	local WIDTH = 5
	-- Dimmer than the brightest stars (Stars.client draws them at 5)
	local BRIGHTNESS = 3
	-- Mostly white: the head takes HEAD_TINT of the streak's hue and the tail more, up to TAIL_TINT at its far end. A
	-- streak sent without a hue is a cool white
	local HEAD_TINT = 0.08
	local TAIL_TINT = 0.4
	local COLOR = Color3.fromRGB(225, 238, 255)
	-- The reflection is dimmer than the sky it mirrors, as the stars' is
	local REFLECTION = 0.6
	local SING_VOLUME = 0.15
	local SING_LIMIT = 15 -- seconds before the sing is cleaned up even if it never ends; it's 7.5 long

	local function direction(azimuth: number, elevation: number): Vector3
		return Vector3.new(
			math.cos(elevation) * math.cos(azimuth),
			math.sin(elevation),
			math.cos(elevation) * math.sin(azimuth)
		)
	end

	-- Streaks stay around the camera with the rest of the sky
	local function follow(anchor: BasePart)
		local eye = workspace.CurrentCamera.CFrame.Position
		anchor.CFrame = CFrame.new(eye.X, ICE_Y, eye.Z)
	end

	local function playSing(index: any, delay: number)
		local soundId = if typeof(index) == "number" then SkatingStyles.sounds.iceSing[index] else nil
		if not soundId then
			return
		end
		task.delay(delay, function()
			local sound = Instance.new("Sound")
			sound.Name = "ShootingStarSing"
			sound.SoundId = soundId
			sound.Volume = SING_VOLUME
			sound.Parent = SoundService
			sound.Ended:Once(function()
				sound:Destroy()
			end)
			-- A sound that fails to load never ends
			Debris:AddItem(sound, SING_LIMIT)
			sound:Play()
		end)
	end

	-- The streak's color `f` of the way from the tail's far end to the head
	local function tint(hue: any, f: number): Color3
		if typeof(hue) ~= "number" then
			return COLOR
		end
		return Color3.fromHSV(hue, TAIL_TINT + (HEAD_TINT - TAIL_TINT) * f, 1)
	end

	type Copy = { points: { Attachment }, beams: { Beam }, mirror: Vector3 }

	local function streak(
		start: number,
		duration: number,
		fromAzimuth: number,
		fromElevation: number,
		toAzimuth: number,
		toElevation: number,
		singIndex: any,
		hue: any
	)
		local now = workspace:GetServerTimeNow()
		if now > start + duration then
			return
		end
		playSing(singIndex, math.max(0, start - now))
		-- Where the path is `t` of the way along: azimuth and elevation change evenly, so it sweeps around the sky
		local function along(t: number): Vector3
			return direction(
				fromAzimuth + (toAzimuth - fromAzimuth) * t,
				fromElevation + (toElevation - fromElevation) * t
			)
		end

		local anchor = Instance.new("Part")
		anchor.Name = "ShootingStar"
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CanTouch = false
		anchor.CastShadow = false
		anchor.Transparency = 1
		anchor.Size = Vector3.one
		follow(anchor)
		local copies: { Copy } = {}
		for _, sign in { 1, -1 } do
			local copy: Copy = { points = {}, beams = {}, mirror = Vector3.new(1, sign, 1) }
			for i = 0, SEGMENTS do
				local point = Instance.new("Attachment")
				point.Parent = anchor
				copy.points[i] = point
			end
			for i = 1, SEGMENTS do
				local beam = Instance.new("Beam")
				beam.Attachment0 = copy.points[i - 1]
				beam.Attachment1 = copy.points[i]
				beam.Width0 = WIDTH * (i - 1) / SEGMENTS
				beam.Width1 = WIDTH * i / SEGMENTS
				beam.FaceCamera = true
				beam.Segments = 1
				beam.Color = ColorSequence.new(tint(hue, (i - 1) / SEGMENTS), tint(hue, i / SEGMENTS))
				beam.Transparency = NumberSequence.new(1)
				beam.LightEmission = 1
				beam.LightInfluence = 0
				beam.Brightness = BRIGHTNESS * (if sign > 0 then 1 else REFLECTION)
				beam.Parent = anchor
				copy.beams[i] = beam
			end
			table.insert(copies, copy)
		end
		anchor.Parent = workspace

		local connection: RBXScriptConnection
		connection = RunService.RenderStepped:Connect(function()
			local t = workspace:GetServerTimeNow() - start
			if t > duration then
				connection:Disconnect()
				anchor:Destroy()
				return
			end
			follow(anchor)
			local head = math.clamp(t / duration, 0, 1)
			local tail = math.max(0, head - TAIL)
			local glow = if t < 0 then 0 else 1 - head
			for _, copy in copies do
				for i = 0, SEGMENTS do
					copy.points[i].Position = along(tail + (head - tail) * i / SEGMENTS) * RADIUS * copy.mirror
				end
				for i = 1, SEGMENTS do
					copy.beams[i].Transparency =
						NumberSequence.new(1 - glow * (i - 1) / SEGMENTS, 1 - glow * i / SEGMENTS)
				end
			end
		end)
	end

	shootingStar.OnClientEvent:Connect(streak)
end

return ShootingStar
