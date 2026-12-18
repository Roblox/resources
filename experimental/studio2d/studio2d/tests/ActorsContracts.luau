-- Remote display tests, independent of collision/prediction authority.
local Tests = {}
function Tests.run(package)
	local Actors = require(package.Shared.Actors)
	local U = require(package.Shared.Util)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function pose(i, t, x, motion)
		return { sequence = i, time = t, x = x, y = 8, motion = motion or "walk", facing = "right", activatedAt = 0 }
	end
	local function packet(samples, epoch)
		local last = samples[#samples]
		return {
			id = "2",
			userId = 2,
			epoch = epoch or 1,
			x = last.x,
			y = last.y,
			motion = last.motion,
			facing = last.facing,
			activatedAt = 0,
			samples = U.copy(samples),
		}
	end
	local function deliveryCase(name, upDelay, downDelay, fps)
		local stream, outbound, pending = Actors.new(), {}, {}
		local uploadIndex, nextReport, nextBroadcast, lastUp, lastDown = 1, 0, 0, 0, 0
		local incoming, nextIncoming = {}, 1
		local accepted = pose(0, 0, 0)
		local previous, held, backwards, largest, measured = nil, 0, 0, 0, 0
		local dt = 1 / (fps or 60)
		for frame = 0, 12 / dt do
			local time = frame * dt
			while nextReport <= time + 1e-9 do
				local seq = math.floor(nextReport / 0.05 + 0.5) + 1
				lastUp = math.max(lastUp, nextReport + upDelay(seq))
				table.insert(outbound, { at = lastUp, pose = pose(seq, nextReport, nextReport * 4) })
				nextReport += 0.05
			end
			while outbound[uploadIndex] and outbound[uploadIndex].at <= time + 1e-9 do
				accepted = outbound[uploadIndex].pose
				table.insert(pending, accepted)
				uploadIndex += 1
			end
			if nextBroadcast <= time + 1e-9 then
				local seq = math.floor(time / 0.05 + 0.5) + 1
				lastDown = math.max(lastDown, time + downDelay(seq))
				table.insert(
					incoming,
					{ at = lastDown, time = time, actor = packet(if #pending > 0 then pending else { accepted }) }
				)
				pending = {}
				nextBroadcast = time + 0.05
			end
			while incoming[nextIncoming] and incoming[nextIncoming].at <= time + 1e-9 do
				local item = incoming[nextIncoming]
				stream:push({ item.actor }, item.time, time)
				nextIncoming += 1
			end
			local actor = stream:sample(time)["2"]
			if actor then
				if time >= 5 and previous then
					local dx = actor.x - previous
					measured += 1
					if math.abs(dx) < 1e-8 then
						held += 1
					end
					if dx < -1e-8 then
						backwards += 1
					end
					largest = math.max(largest, dx)
				end
				previous = actor.x
			end
		end
		check(measured > 100, name .. ": rendered observer frames")
		check(held == 0, name .. ": warmed remote movement never freezes")
		check(backwards == 0, name .. ": adaptive playback never rewinds")
		check(largest <= 4 * dt * 1.101, name .. ": catch-up remains within 1.1x speed")
		print("Remote playback: " .. name .. "; held=" .. held .. "; largest=" .. largest)
	end
	local function fixed(value)
		return function()
			return value
		end
	end
	deliveryCase("150 ms each way", fixed(0.15), fixed(0.15))
	deliveryCase("50 ms each way", fixed(0.05), fixed(0.05))
	deliveryCase("uplink bursts", function(i)
		return if i % 10 == 0 then 0.2 else 0.05
	end, fixed(0.05))
	deliveryCase("downlink bursts", fixed(0.05), function(i)
		return if i % 10 == 0 then 0.2 else 0.05
	end)
	deliveryCase("30 FPS", fixed(0.1), fixed(0.15), 30)
	deliveryCase("120 FPS", fixed(0.1), fixed(0.15), 120)
	local samples = {}
	local body = { x = 1, y = 2, motion = "idle", facing = "down", activatedAt = 10 }
	local original = U.copy(body)
	Actors.record(samples, body, 9.9, 10, 0)
	check(samples[1].time == 9.9, "Server preserves bounded sample time")
	for i, invalid in ipairs({ 0 / 0, math.huge, -math.huge, 1000, -1000, 9.8 }) do
		Actors.record(samples, body, invalid, 10 + i, i)
		check(samples[#samples].time == 10 + i, "Invalid, future, expired or regressing time falls back to receipt")
	end
	Actors.record(samples, body, nil, 17, 7)
	check(
		samples[#samples].time == 17 and U.equal(body, original),
		"Missing display time never changes the authoritative body"
	)
	for i = 8, 60 do
		Actors.record(samples, body, 10 + i / 10, 20 + i / 10, i)
	end
	check(#samples == 16 and samples[16].sequence == 60, "Pending server poses keep only the newest 16")
	Actors.record(samples, body, nil, samples[16].time, 61)
	check(
		#samples == 16 and samples[16].sequence == 61,
		"Equal receipt times replace a pose instead of dividing by zero"
	)
	local stream = Actors.new()
	local batch = { pose(1, 10, 0), pose(2, 10.05, 0.2), pose(3, 10.1, 0.4, "idle") }
	local message = packet(batch)
	stream:push({ message }, 10.1, 10.2)
	message.samples[1].x = 999
	check(stream.tracks["2"].samples[1].x == 0, "Receiver owns copies of incoming poses")
	stream.tracks["2"].playTime, stream.tracks["2"].renderedAt = 10.025, 10.2
	local drawn = stream:sample(10.2)["2"]
	check(
		math.abs(drawn.x - 0.1) < 1e-8 and drawn.motion == "walk",
		"Positions interpolate and discrete motion uses the earlier pose"
	)
	drawn.x = 999
	check(stream:sample(10.2)["2"].x < 1, "Returned display records cannot mutate history")
	local lastTime = stream.tracks["2"].samples[3].time
	stream:push({ packet({ batch[3] }) }, 10.3, 10.4)
	check(
		#stream.tracks["2"].samples == 3 and stream.tracks["2"].samples[3].time == lastTime,
		"Repeated announcements do not give a stale body a new timestamp"
	)
	for i = 1, 60 do
		drawn = stream:sample(10.4 + i / 60)["2"]
	end
	check(drawn.x == 0.4 and drawn.motion == "idle", "Real stops settle exactly without extrapolation")
	local snapshot = U.copy(stream.tracks)
	local invalid = packet({ pose(4, 10.4, 5) })
	invalid.samples[1].x = math.huge
	check(not pcall(function()
		stream:push({ invalid }, 10.5, 10.6)
	end) and U.equal(stream.tracks, snapshot), "Malformed announcement changes no track")
	check(
		not stream:push({}, 10.1, 10.7) and U.equal(stream.tracks, snapshot),
		"Out-of-order announcement cannot remove actors"
	)
	stream:push({ packet({ pose(0, 12, 30) }, 2) }, 12, 12.1)
	check(
		stream:sample(12.1)["2"].x == 30 and #stream.tracks["2"].samples == 1,
		"Other player's travel resets its old route"
	)
	stream:push({ packet({ pose(9, 12.1, -30) }, 1) }, 12.1, 12.2)
	check(stream:sample(12.2)["2"].x == 30, "Stale actor epoch cannot move a returned player")
	for i = 1, 100 do
		local t = 12 + i * 0.05
		stream:push({ packet({ pose(i, t, 30 + i / 5) }, 2) }, t, t + 0.1)
	end
	check(#stream.tracks["2"].samples == 32, "Observer history stays bounded without render calls")
	check(stream:sample(17.2)["2"].x > 40, "Discarded history recovers without replaying an unbounded backlog")
	stream:push({ packet({ pose(101, 20, 80) }, 2) }, 20, 20.1)
	check(stream:sample(20.1)["2"].x == 80, "Long discontinuity resets instead of interpolating an invented route")
	stream:push({}, 20.1, 20.2)
	check(not next(stream.tracks) and not next(stream:sample(20.2)), "Departure releases all actor state")
	return n
end
return Tests
