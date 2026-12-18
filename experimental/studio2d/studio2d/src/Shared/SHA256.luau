--!strict
-- SHA-256, used to tell whether a picked file, a saved entry or an installed script changed. It
-- uses Roblox's EncodingService when the engine has it, and otherwise a Luau implementation that
-- gives the same digests, so that build tools and older engines agree with Studio.

-- Not every environment has this service: an older engine does not, and a build tool has no
-- `game` at all. selectBackend uses the service only after it has checked what it found here.
local encodingServiceFound, EncodingService = pcall(function()
	return game:GetService("EncodingService")
end)

local Hash = {}
local K = {
	0x428a2f98,
	0x71374491,
	0xb5c0fbcf,
	0xe9b5dba5,
	0x3956c25b,
	0x59f111f1,
	0x923f82a4,
	0xab1c5ed5,
	0xd807aa98,
	0x12835b01,
	0x243185be,
	0x550c7dc3,
	0x72be5d74,
	0x80deb1fe,
	0x9bdc06a7,
	0xc19bf174,
	0xe49b69c1,
	0xefbe4786,
	0x0fc19dc6,
	0x240ca1cc,
	0x2de92c6f,
	0x4a7484aa,
	0x5cb0a9dc,
	0x76f988da,
	0x983e5152,
	0xa831c66d,
	0xb00327c8,
	0xbf597fc7,
	0xc6e00bf3,
	0xd5a79147,
	0x06ca6351,
	0x14292967,
	0x27b70a85,
	0x2e1b2138,
	0x4d2c6dfc,
	0x53380d13,
	0x650a7354,
	0x766a0abb,
	0x81c2c92e,
	0x92722c85,
	0xa2bfe8a1,
	0xa81a664b,
	0xc24b8b70,
	0xc76c51a3,
	0xd192e819,
	0xd6990624,
	0xf40e3585,
	0x106aa070,
	0x19a4c116,
	0x1e376c08,
	0x2748774c,
	0x34b0bcb5,
	0x391c0cb3,
	0x4ed8aa4a,
	0x5b9cca4f,
	0x682e6ff3,
	0x748f82ee,
	0x78a5636f,
	0x84c87814,
	0x8cc70208,
	0x90befffa,
	0xa4506ceb,
	0xbef9a3f7,
	0xc67178f2,
}
local xor, band, not32, ror, shr = bit32.bxor, bit32.band, bit32.bnot, bit32.rrotate, bit32.rshift
local MOD = 4294967296
-- `step`, when given, is called after each 64 KiB, so a long input yields.
local function portableHex(input, step)
	local n = #input
	local size = math.ceil((n + 9) / 64) * 64
	local bytes = buffer.create(size)
	buffer.writestring(bytes, 0, input)
	buffer.writeu8(bytes, n, 128)
	local bits = n * 8
	for i = 0, 7 do
		buffer.writeu8(bytes, size - 1 - i, bits % 256)
		bits = math.floor(bits / 256)
	end
	local H = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
	local w = {}
	for offset = 0, size - 1, 64 do
		if step and offset > 0 and offset % 65536 == 0 then
			step()
		end
		for i = 1, 16 do
			local p = offset + (i - 1) * 4
			w[i] = buffer.readu8(bytes, p) * 16777216
				+ buffer.readu8(bytes, p + 1) * 65536
				+ buffer.readu8(bytes, p + 2) * 256
				+ buffer.readu8(bytes, p + 3)
		end
		for i = 17, 64 do
			local x, y = w[i - 15], w[i - 2]
			w[i] = (
				w[i - 16]
				+ xor(ror(x, 7), ror(x, 18), shr(x, 3))
				+ w[i - 7]
				+ xor(ror(y, 17), ror(y, 19), shr(y, 10))
			) % MOD
		end
		local a, b, c, d, e, f, g, h = table.unpack(H)
		for i = 1, 64 do
			local t1 = (h + xor(ror(e, 6), ror(e, 11), ror(e, 25)) + xor(band(e, f), band(not32(e), g)) + K[i] + w[i])
				% MOD
			local t2 = (xor(ror(a, 2), ror(a, 13), ror(a, 22)) + xor(band(a, b), band(a, c), band(b, c))) % MOD
			h, g, f, e, d, c, b, a = g, f, e, (d + t1) % MOD, c, b, a, (t1 + t2) % MOD
		end
		for i, v in ipairs({ a, b, c, d, e, f, g, h }) do
			H[i] = (H[i] + v) % MOD
		end
	end
	local result = {}
	for _, v in ipairs(H) do
		table.insert(result, string.format("%08x", v))
	end
	return table.concat(result)
end

local compute
local function selectBackend()
	if compute then
		return
	end
	-- Availability is checked once, not through an exception on each tile or
	-- source part. This service is public (no plugin-specific permission).
	local available, service, method, algorithm = pcall(function()
		assert(encodingServiceFound, "no EncodingService")
		return EncodingService,
			assert(EncodingService.ComputeStringHash, "no ComputeStringHash"),
			assert(Enum.HashAlgorithm.Sha256, "no Sha256")
	end)
	if not available then
		compute = portableHex
		return
	end
	local alphabet = table.create(256)
	for byte = 0, 255 do
		alphabet[byte + 1] = string.format("%02x", byte)
	end
	local function nativeHex(input)
		local digest = method(service, input, algorithm)
		assert(type(digest) == "string" and #digest == 32, "EncodingService returned an invalid SHA-256 digest")
		return (digest:gsub(".", function(byte)
			return alphabet[string.byte(byte) + 1]
		end))
	end
	-- Feature detection is not permission to accept a different hash format.
	-- A present but failing/malformed provider must fail explicitly, not silently
	-- poison the source-addressed store or return unchecked native bytes.
	assert(
		nativeHex("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
			and nativeHex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
		"EncodingService SHA-256 self-check failed"
	)
	compute = nativeHex
end

-- The native hash does not yield and does not need to; only the portable one
-- calls `step`.
function Hash.hex(input, step)
	assert(type(input) == "string" and #input <= 20000000, "Hash input exceeds the atlas file limit")
	selectBackend()
	return compute(input, step)
end

return Hash
