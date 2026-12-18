-- The clocks of clips that play when a player is near (the near and hold playback modes). The
-- server runs them while the game runs. Nothing here is saved.
local U = require(script.Parent.Util)
local Playback = {}
function Playback.position(state, time)
	return math.clamp(state.position + (time - state.at) * state.rate, 0, state.duration)
end
function Playback.update(previous, mode, duration, near, time)
	assert(
		(mode == "near" or mode == "hold")
			and U.finite(duration)
			and duration > 0
			and type(near) == "boolean"
			and U.finite(time),
		"Invalid proximity clock"
	)
	if previous and previous.mode == mode and previous.duration == duration and previous.near == near then
		return previous, false
	end
	local position = if previous and previous.mode == mode then Playback.position(previous, time) else 0
	local rate = 0
	if mode == "near" then
		if near then
			position = 0
			rate = 1
		elseif previous then
			rate = previous.rate
		end
	else
		rate = if near then 1 else -1
	end
	return { mode = mode, position = position, at = time, rate = rate, duration = duration, near = near }, true
end
function Playback.validate(state)
	U.fields(state, U.set("mode position at rate duration near"), "Playback clock")
	assert(
		(state.mode == "near" or state.mode == "hold")
			and U.finite(state.at)
			and U.finite(state.duration)
			and state.duration > 0
			and state.duration <= 7680
			and U.finite(state.position)
			and state.position >= 0
			and state.position <= state.duration,
		"Invalid playback clock"
	)
	assert(
		(state.rate == -1 or state.rate == 0 or state.rate == 1) and type(state.near) == "boolean",
		"Invalid playback direction"
	)
end
return Playback
