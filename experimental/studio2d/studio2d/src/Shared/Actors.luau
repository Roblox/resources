-- How a client shows the other players: a short, limited record of each one's reported positions,
-- played back smoothly. This is display only. Collision and movement prediction never read it.
local U = require(script.Parent.Util)
local Actors = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Actors.__index = Actors

-- Called only after server movement validation. Untrusted time never buys motion.
function Actors.record(samples, body, sampleTime, receivedAt, sequence)
	local last = samples[#samples]
	local time = if U.finite(sampleTime)
			and sampleTime >= receivedAt - 1
			and sampleTime <= receivedAt
			and (not last or sampleTime > last.time)
		then sampleTime
		else receivedAt
	if last then
		time = math.max(time, last.time)
	end
	local pose = {
		sequence = sequence,
		time = time,
		x = body.x,
		y = body.y,
		facing = body.facing,
		motion = body.motion,
		activatedAt = body.activatedAt,
	}
	if last and time == last.time then
		samples[#samples] = pose
	else
		table.insert(samples, pose)
	end
	while #samples > 16 do
		table.remove(samples, 1)
	end
end

function Actors.new()
	return setmetatable({ tracks = {} }, Actors)
end

function Actors:push(actors, time, receivedAt)
	assert(U.finite(time) and U.finite(receivedAt), "Invalid actor time")
	U.list(actors, 0, 512, "Actors")
	if self.time and time <= self.time then
		return false
	end
	-- Validate the whole announcement before changing any receiver track.
	local records = {}
	for _, actor in ipairs(actors) do
		assert(
			type(actor.id) == "string"
				and not records[actor.id]
				and U.integer(actor.epoch, 1, 2 ^ 31 - 1)
				and U.finite(actor.x)
				and U.finite(actor.y),
			"Invalid actor snapshot"
		)
		U.list(actor.samples, 1, 16, "Actor poses")
		local last
		for _, pose in ipairs(actor.samples) do
			assert(
				U.integer(pose.sequence, 0, 2 ^ 31 - 1)
					and U.finite(pose.time)
					and pose.time <= time + 1e-6
					and U.finite(pose.x)
					and U.finite(pose.y)
					and (not last or pose.sequence > last.sequence and pose.time > last.time),
				"Invalid actor pose"
			)
			last = pose
		end
		records[actor.id] = actor
	end
	self.time = time
	for id in pairs(self.tracks) do
		if not records[id] then
			self.tracks[id] = nil
		end
	end
	for id, actor in pairs(records) do
		local track = self.tracks[id]
		if track and actor.epoch < track.epoch then
			continue
		end
		if not track or actor.epoch ~= track.epoch then
			track = { epoch = actor.epoch, samples = {}, interval = 0.05, delay = 0.1 }
			self.tracks[id] = track
		end
		track.actor = { id = id, userId = actor.userId, epoch = actor.epoch }
		local firstNew
		for _, pose in ipairs(actor.samples) do
			local last = track.samples[#track.samples]
			if last and pose.sequence <= last.sequence then
				continue
			end
			if last and pose.time < last.time then
				continue
			end
			firstNew = firstNew or pose.time
			if last and pose.time - last.time > 1 then
				track.samples, track.playTime = {}, nil
			elseif last and pose.time > last.time then
				local interval = math.clamp((pose.time - last.time) / (pose.sequence - last.sequence), 0.01, 0.25)
				track.interval += (interval - track.interval) * 0.1
			end
			if last and pose.time == last.time then
				track.samples[#track.samples] = U.copy(pose)
			else
				table.insert(track.samples, U.copy(pose))
			end
			while #track.samples > 32 do
				table.remove(track.samples, 1)
			end
		end
		if firstNew then
			local age = math.max(0, receivedAt - firstNew)
			local elapsed = if track.arrival then math.max(0, receivedAt - track.arrival) else 0
			track.delay = math.clamp(math.max(age + 2 * track.interval, track.delay - elapsed * 0.02), 0.1, 0.75)
			track.arrival = receivedAt
		end
	end
	return true
end

function Actors:sample(time)
	assert(U.finite(time), "Invalid playback time")
	local result = {}
	for id, track in pairs(self.tracks) do
		local samples = track.samples
		local first, latest = samples[1], samples[#samples]
		if not latest then
			continue
		end
		local desired = time - track.delay
		local dt = if track.renderedAt then math.max(0, time - track.renderedAt) else 0
		if not track.playTime or dt > 1 or track.playTime < first.time then
			track.playTime = math.clamp(desired, first.time, latest.time)
		else
			local rate = math.clamp(1 + (desired - track.playTime) * 2, 0.9, 1.1)
			track.playTime = math.min(latest.time, track.playTime + dt * rate)
		end
		track.renderedAt = time
		local a, b = first, nil
		for i = 2, #samples do
			if samples[i].time > track.playTime then
				b = samples[i]
				break
			end
			a = samples[i]
		end
		local actor = U.copy(track.actor)
		actor.x, actor.y = a.x, a.y
		actor.facing, actor.motion, actor.activatedAt = a.facing, a.motion, a.activatedAt
		if b and track.playTime > a.time then
			local alpha = math.clamp((track.playTime - a.time) / (b.time - a.time), 0, 1)
			actor.x += (b.x - a.x) * alpha
			actor.y += (b.y - a.y) * alpha
		end
		result[id] = actor
	end
	return result
end
return Actors
