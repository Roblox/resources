--!strict
-- How a rain streak falls. A ParticleEmitter with WindAffectsDrag pulls a particle's speed toward the wind sideways
-- and toward gravity / drag downward, so the rain leans with workspace.GlobalWind and settles at that fall speed.
-- `drop` is WeatherConfig.drop: { speed (down, at the start), gravity, drag }. Pure. Ported from Roblox's
-- weather-island (github.com/Roblox/resources, experiences/weather-island, RainBallistics and RoofShelter's lean),
-- Copyright (c) 2021 Roblox Corporation, under the MIT License.
local Types = require(script.Parent.Types)

local RainBallistics = {}

export type Drop = Types.RainDrop

-- A drag of 0 would divide by zero; this one is small enough to keep the closed form exact.
local MINIMUM_DRAG = 1e-5

-- How far a drop falls in `seconds`.
function RainBallistics.fall(drop: Drop, seconds: number): number
	local drag = math.max(drop.drag, MINIMUM_DRAG)
	local terminal = drop.gravity / drag
	return terminal * seconds + (drop.speed - terminal) * (1 - math.exp(-drag * seconds)) / drag
end

-- How long a drop takes to fall `distance`, at most `ceiling` seconds. The fall only rises with time, so each pass
-- of the search keeps the half that holds the answer; it errs toward a drop that reaches the distance.
function RainBallistics.seconds(drop: Drop, distance: number, ceiling: number): number
	if RainBallistics.fall(drop, ceiling) < distance then
		return ceiling
	end
	local low = 0
	local high = ceiling
	for _ = 1, 16 do
		local middle = (low + high) / 2
		if RainBallistics.fall(drop, middle) < distance then
			low = middle
		else
			high = middle
		end
	end
	return high
end

-- How far downwind (studs along X and Z) a drop moves while it falls `distance` in a steady wind: once at speed it
-- falls at gravity / drag and moves with the wind.
function RainBallistics.drift(drop: Drop, distance: number, windX: number, windZ: number): (number, number)
	if drop.gravity <= 0 or drop.drag <= 0 then
		return 0, 0
	end
	local k = distance * drop.drag / drop.gravity
	return windX * k, windZ * k
end

return RainBallistics
