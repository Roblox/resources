--!strict
-- Senses when each foot is on the ice and sends the path it traces to the server as carve segments;
-- a foot's stroke ends whenever it lifts, so each foot leaves its own broken line. Strokes taper at both
-- ends, and straight or gently curving stretches are merged into single marks. The local player's marks
-- are drawn instantly and retired as the server confirms each one. While the CarvePaused player attribute
-- is set (AutoPath, on the hops between an ice emote's strokes), both feet count as lifted

local SkateCarve = {}
local started = false

function SkateCarve.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
	local CarveStyle = require(ReplicatedStorage:WaitForChild("CarveStyle"))
	local CarveData = require(ReplicatedStorage:WaitForChild("CarveData"))
	local CarveRenderer = require(script.Parent:WaitForChild("CarveRenderer"))
	local carveStrokes = ReplicatedStorage:WaitForChild("CarveStrokes") :: RemoteEvent

	-- Sole height above the ice, in studs. A planted foot sits within about 0.1 of the surface; the gap
	-- between the two thresholds keeps a stroke from flickering while a blade skims the ice
	local LAND_HEIGHT = 0.15
	local LIFT_HEIGHT = 0.3
	-- Distance the smoothed blade point travels before a segment is emitted
	local SEGMENT_LENGTH = 1
	-- A lift closes the stroke with a final shorter segment if the foot moved at least this far
	local MIN_CLOSING_SEGMENT = 0.4
	-- Longer jumps between frames (teleports) break the stroke instead of drawing across; a wrap carries it over
	local MAX_STEP = 6
	local SEND_INTERVAL = 0.2
	-- The server accepts at most this many segments per message
	local MAX_PER_MESSAGE = 256
	-- A local mark the server hasn't confirmed by then was rejected, so it's removed to match everyone else
	local PREDICTION_TIMEOUT = 5

	-- Consecutive full-width segments merge into one mark while every joint stays within MERGE_TOLERANCE studs
	-- of a straight line, up to MAX_RUN studs long; a run that stops growing is sent after RUN_HOLD seconds.
	-- The tolerance is about a third of the mark's width, so gentle curves merge too and the blade's path still
	-- runs inside the mark
	local MERGE_TOLERANCE = 0.08
	local MAX_RUN = 6
	local RUN_HOLD = 0.5

	-- One-euro filter on each blade point: heavy smoothing while a foot moves slowly (animation wobble),
	-- lighter as it speeds up so the line doesn't lag far behind. Cutoffs are in Hz; SPEED_RESPONSE is
	-- extra Hz per stud/sec of foot speed
	local MIN_CUTOFF = 1.2
	local SPEED_RESPONSE = 0.08
	local SPEED_CUTOFF = 1

	local FOOT_NAMES = { "LeftFoot", "RightFoot", "Left Leg", "Right Leg" }

	-- A segment near the blade, still inside the stroke's end taper; it narrows toward the tip until the
	-- blade moves far enough on (or lifts), and only then gets its final width
	type Segment = {
		from: Vector3,
		to: Vector3,
		-- Distance along the stroke from its start to this segment's midpoint
		startDistance: number,
		part: BasePart,
	}

	-- Finalized segments being merged into one straight mark
	type Run = {
		from: Vector3,
		to: Vector3,
		width: number,
		part: BasePart,
		-- Every joint in the run, checked against the straight line whenever it grows
		points: { Vector3 },
		updatedAt: number,
	}

	type Foot = {
		part: BasePart,
		-- Stretches from the last emitted segment to the blade every frame, so the line reaches the foot
		tail: BasePart,
		touching: boolean,
		raw: Vector3?,
		smoothed: Vector3?,
		speed: number,
		last: Vector3?,
		-- Stroke length from its start up to `last`
		strokeLength: number,
		buffer: { Segment },
		run: Run?,
	}

	type Prediction = { part: BasePart, at: number }

	local player = Players.LocalPlayer
	local feet: { Foot } = {}
	local trackedCharacter: Model? = nil
	-- Where the character's root was last frame, to spot a wrap
	local lastRoot: Vector3? = nil
	local pending: { CarveData.WorldSegment } = {}
	local lastSend = 0
	local lastExpiry = 0

	local localCarves = Instance.new("Folder")
	localCarves.Name = "LocalCarves"
	localCarves.Parent = workspace

	-- Sent local marks waiting for the server's confirmation, keyed by record ID
	local predicted: { [string]: Prediction } = {}

	CarveRenderer.onConfirmed = function(id: string)
		local entry = predicted[id]
		if entry then
			entry.part:Destroy()
			predicted[id] = nil
		end
	end

	-- The server stamps each record with this attribute, so instant copies use it too
	local function carveColor(): number
		return (player:GetAttribute("CarveColor") :: number?) or CarveStyle.DEFAULT_COLOR
	end

	local function hideTail(foot: Foot)
		foot.tail.LocalTransparencyModifier = 1
	end

	local function resolveFeet(character: Model)
		for _, foot in feet do
			foot.tail:Destroy()
			for _, segment in foot.buffer do
				segment.part:Destroy()
			end
			if foot.run then
				foot.run.part:Destroy()
			end
		end
		table.clear(feet)
		trackedCharacter = character
		lastRoot = nil
		for _, name in FOOT_NAMES do
			local part = character:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				local tail = CarveStyle.makePart(Vector3.zero, 0, CarveStyle.OVERLAP, CarveStyle.WIDTH)
				tail.Name = "CarveTail"
				tail.LocalTransparencyModifier = 1
				tail.Parent = localCarves
				table.insert(
					feet,
					{ part = part, tail = tail, touching = false, speed = 0, strokeLength = 0, buffer = {} }
				)
			end
		end
	end

	-- Height of the foot box's lowest corner above the ice
	local function soleHeight(part: BasePart): number
		local cf = part.CFrame
		local half = part.Size / 2
		local lowest = math.huge
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local corner = cf:PointToWorldSpace(Vector3.new(sx * half.X, sy * half.Y, sz * half.Z))
					lowest = math.min(lowest, corner.Y)
				end
			end
		end
		return lowest - World.ICE_Y
	end

	local function smoothingFactor(cutoff: number, dt: number): number
		local tau = 1 / (2 * math.pi * cutoff)
		return 1 / (1 + tau / dt)
	end

	local function widthAt(startDistance: number, tipDistance: number): number
		return CarveStyle.taperedWidth(math.min(startDistance, tipDistance))
	end

	-- Queues the run for the server and keeps its part as the instant copy, redrawn exactly as the confirmed
	-- record will be
	local function flushRun(foot: Foot)
		local run = foot.run
		if not run then
			return
		end
		foot.run = nil
		local x1, z1 = CarveData.toF32(run.from.X), CarveData.toF32(run.from.Z)
		local x2, z2 = CarveData.toF32(run.to.X), CarveData.toF32(run.to.Z)
		local widthByte = CarveData.widthByte(run.width)
		local record, cx, cz = CarveData.fromWorld(x1, z1, x2, z2, widthByte, carveColor(), player.UserId)
		if not record then
			run.part:Destroy()
			return
		end
		local from, to = CarveData.endpoints(record, cx * World.CHUNK_SIZE, cz * World.CHUNK_SIZE)
		local mid, angle, length = CarveStyle.segment(from, to)
		CarveStyle.place(run.part, mid, angle, length + CarveStyle.OVERLAP, CarveData.width(widthByte))
		table.insert(pending, { x1 = x1, z1 = z1, x2 = x2, z2 = z2, widthByte = widthByte })
		local existing = predicted[record.id]
		if existing then
			existing.part:Destroy()
		end
		predicted[record.id] = { part = run.part, at = os.clock() }
	end

	local function canExtend(run: Run, segment: Segment, width: number): boolean
		if math.abs(run.width - width) > 1e-3 or (segment.from - run.to).Magnitude > 1e-3 then
			return false
		end
		local span = segment.to - run.from
		local length = span.Magnitude
		if length > MAX_RUN or length < 1e-3 then
			return false
		end
		local direction = span / length
		for _, point in run.points do
			local offset = point - run.from
			local along = offset:Dot(direction)
			if along < -1e-3 or (offset - direction * along).Magnitude > MERGE_TOLERANCE then
				return false
			end
		end
		return true
	end

	-- A segment has its final width: extend the current straight run with it, or start a new run
	local function finalize(foot: Foot, segment: Segment, width: number)
		local run = foot.run
		if run and canExtend(run, segment, width) then
			table.insert(run.points, segment.to)
			run.to = segment.to
			run.updatedAt = os.clock()
			segment.part:Destroy()
			local mid, angle, length = CarveStyle.segment(run.from, run.to)
			CarveStyle.place(run.part, mid, angle, length + CarveStyle.OVERLAP, width)
			return
		end
		flushRun(foot)
		foot.run = {
			from = segment.from,
			to = segment.to,
			width = width,
			part = segment.part,
			points = { segment.from, segment.to },
			updatedAt = os.clock(),
		}
	end

	-- Re-tapers buffered segments toward the blade at `tipLength` along the stroke, and finalizes the ones the
	-- blade has moved past the taper (or all of them when the stroke is finishing)
	local function updateBuffer(foot: Foot, tipLength: number, finishing: boolean)
		local kept = {}
		for _, segment in foot.buffer do
			local tipDistance = tipLength - segment.startDistance
			local width = widthAt(segment.startDistance, tipDistance)
			local mid, angle, length = CarveStyle.segment(segment.from, segment.to)
			CarveStyle.place(segment.part, mid, angle, length + CarveStyle.OVERLAP, width)
			if finishing or tipDistance >= CarveStyle.TAPER_LENGTH then
				finalize(foot, segment, width)
			else
				table.insert(kept, segment)
			end
		end
		foot.buffer = kept
	end

	local function emit(foot: Foot, from: Vector3, to: Vector3)
		local mid, angle, length = CarveStyle.segment(from, to)
		local startDistance = foot.strokeLength + length / 2
		local part = CarveStyle.makePart(mid, angle, length + CarveStyle.OVERLAP, widthAt(startDistance, length / 2))
		part.Color = CarveStyle.colorOf(carveColor())
		part.Parent = localCarves
		table.insert(foot.buffer, { from = from, to = to, startDistance = startDistance, part = part })
		foot.strokeLength += length
	end

	local function startStroke(foot: Foot, point: Vector3)
		foot.raw = point
		foot.smoothed = point
		foot.speed = 0
		foot.last = point
		foot.strokeLength = 0
		hideTail(foot)
	end

	-- Moves the foot's unfinished stroke across the seam with the character. Queued segments keep their old
	-- coordinates: the server files them in the same square either way
	local function wrapStroke(foot: Foot, shift: Vector3)
		foot.raw = (foot.raw :: Vector3) + shift
		foot.smoothed = (foot.smoothed :: Vector3) + shift
		foot.last = (foot.last :: Vector3) + shift
		for _, segment in foot.buffer do
			segment.from += shift
			segment.to += shift
			segment.part.CFrame += shift
		end
		local run = foot.run
		if run then
			run.from += shift
			run.to += shift
			for i, point in run.points do
				run.points[i] = point + shift
			end
			run.part.CFrame += shift
		end
	end

	local function finishStroke(foot: Foot)
		updateBuffer(foot, foot.strokeLength, true)
		flushRun(foot)
	end

	local function endStroke(foot: Foot)
		local last, smoothed = foot.last, foot.smoothed
		if last and smoothed and (smoothed - last).Magnitude >= MIN_CLOSING_SEGMENT then
			emit(foot, last, smoothed)
		end
		finishStroke(foot)
		foot.raw = nil
		foot.smoothed = nil
		foot.last = nil
		foot.strokeLength = 0
		hideTail(foot)
	end

	local function send()
		for start = 1, #pending, MAX_PER_MESSAGE do
			local batch = table.move(pending, start, math.min(start + MAX_PER_MESSAGE - 1, #pending), 1, {})
			carveStrokes:FireServer(CarveData.encodeWorld(batch))
		end
		table.clear(pending)
	end

	RunService.PostSimulation:Connect(function(dt: number)
		local character = player.Character
		if not character or dt <= 0 then
			return
		end
		if character ~= trackedCharacter or (feet[1] and not feet[1].part.Parent) or #feet == 0 then
			resolveFeet(character)
		end
		local now = os.clock()
		local paused = player:GetAttribute("CarvePaused") == true

		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			local step = if lastRoot then root.Position - lastRoot else Vector3.zero
			local shift = -World.seamShift(step)
			if shift ~= Vector3.zero and (step - shift).Magnitude <= MAX_STEP then
				for _, foot in feet do
					if foot.raw then
						wrapStroke(foot, shift)
					end
				end
				-- Unconfirmed marks come along too; until the server confirms them, they're the only copy drawn
				for _, entry in predicted do
					entry.part.CFrame += shift
				end
			end
			lastRoot = root.Position
		end

		for _, foot in feet do
			local height = if paused then math.huge else soleHeight(foot.part)
			local position = foot.part.Position
			local point = Vector3.new(position.X, World.ICE_Y, position.Z)

			local run = foot.run
			if run and now - run.updatedAt > RUN_HOLD then
				flushRun(foot)
			end

			if foot.touching and height > LIFT_HEIGHT then
				foot.touching = false
				endStroke(foot)
				continue
			elseif not foot.touching then
				if height < LAND_HEIGHT then
					foot.touching = true
					startStroke(foot, point)
				end
				continue
			end

			local raw, smoothed = foot.raw :: Vector3, foot.smoothed :: Vector3
			if (point - raw).Magnitude > MAX_STEP then
				finishStroke(foot)
				startStroke(foot, point)
				continue
			end

			local rawSpeed = (point - raw).Magnitude / dt
			foot.speed += (rawSpeed - foot.speed) * smoothingFactor(SPEED_CUTOFF, dt)
			local cutoff = MIN_CUTOFF + SPEED_RESPONSE * foot.speed
			smoothed = smoothed:Lerp(point, smoothingFactor(cutoff, dt))
			foot.raw = point
			foot.smoothed = smoothed

			local last = foot.last :: Vector3
			if (smoothed - last).Magnitude >= SEGMENT_LENGTH then
				emit(foot, last, smoothed)
				foot.last = smoothed
				last = smoothed
			end

			local mid, angle, tailLength = CarveStyle.segment(last, smoothed)
			updateBuffer(foot, foot.strokeLength + tailLength, false)
			if tailLength > 0.05 then
				local tailWidth = widthAt(foot.strokeLength + tailLength / 2, tailLength / 2)
				CarveStyle.place(foot.tail, mid, angle, tailLength + CarveStyle.OVERLAP, tailWidth)
				foot.tail.Color = CarveStyle.colorOf(carveColor())
				foot.tail.LocalTransparencyModifier = 0
			else
				hideTail(foot)
			end
		end

		if #pending > 0 and now - lastSend >= SEND_INTERVAL then
			lastSend = now
			send()
		end
		if now - lastExpiry >= 1 then
			lastExpiry = now
			for id, entry in predicted do
				if now - entry.at > PREDICTION_TIMEOUT then
					entry.part:Destroy()
					predicted[id] = nil
				end
			end
		end
	end)
end

return SkateCarve
