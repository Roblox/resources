-- The battle's seeded random numbers. A counter is hashed with the seed through murmur3's 32-bit finalizer,
-- so one seed gives the same numbers on every machine, and no Roblox or Lune API is needed. A stream is a
-- plain table that lives inside the battle state. Rng.hash is the same function without a stream: the turn
-- order uses it, so a look at future rounds never moves the stream.
local Types = require(script.Parent.Types)

local Rng = {}

export type Stream = Types.Stream

local TWO32 = 4294967296

-- The first hash key of the stream's numbers; other users of Rng.hash pick other first keys.
Rng.STREAM_KEY = 1

-- a * b modulo 2^32, exact in doubles: the high half of a reaches only the low 16 bits of b.
local function mul32(a: number, b: number): number
	local aLo = a % 65536
	local aHi = (a - aLo) / 65536
	return (aLo * b + ((aHi * (b % 65536)) % 65536) * 65536) % TWO32
end

local function mix(h: number): number
	h = bit32.bxor(h, bit32.rshift(h, 16))
	h = mul32(h, 0x85EBCA6B)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = mul32(h, 0xC2B2AE35)
	return bit32.bxor(h, bit32.rshift(h, 16))
end

-- A number from 0 up to (not including) 1, fixed by the seed and the whole-number keys.
function Rng.hash(seed: number, ...: number): number
	local h = mix(bit32.bxor(math.floor(seed) % TWO32, 0x9E3779B9))
	for i = 1, select("#", ...) do
		h = mix(bit32.bxor(h, math.floor((select(i, ...))) % TWO32))
	end
	return h / TWO32
end

function Rng.new(seed: number): Stream
	return { seed = math.floor(seed) % TWO32, count = 0 }
end

-- The stream's next number, from 0 up to (not including) 1.
function Rng.next(stream: Stream): number
	stream.count += 1
	return Rng.hash(stream.seed, Rng.STREAM_KEY, stream.count)
end

-- A whole number from lo to hi, both included.
function Rng.int(stream: Stream, lo: number, hi: number): number
	return lo + math.floor(Rng.next(stream) * (hi - lo + 1))
end

return Rng
