-- Pause animation clocks only for time inside a freeze. A whole render dt also includes the time
-- before a mid-frame freeze, which would rewind a newly started pose into its previous frame.
local HitstopClock = {}

export type Clock = {
	clockAt: number,
	frozenAt: number,
	frozenUntil: number,
	poseStart: number,
	moveStart: number,
}

function HitstopClock.step(clock: Clock, now: number)
	local paused = math.max(0, math.min(now, clock.frozenUntil) - math.max(clock.clockAt, clock.frozenAt))
	clock.poseStart += paused
	clock.moveStart += paused
	clock.clockAt = now
end

function HitstopClock.freeze(clock: Clock, now: number, seconds: number)
	HitstopClock.step(clock, now)
	if now >= clock.frozenUntil then
		clock.frozenAt = now
	end
	clock.frozenUntil = math.max(clock.frozenUntil, now + seconds)
end

return HitstopClock
