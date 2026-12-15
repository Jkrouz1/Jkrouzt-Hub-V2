-- Core/Security/Hash: SHA-256 in pure Lua/Luau, so the gateway can fingerprint the exact source bytes it reviewed without
-- depending on any executor crypto API. Not a password hash and not a signature: it only identifies content.
-- Uses bit32 on Luau/Roblox; on plain Lua 5.3 (the test harness) it builds equivalent helpers from the native operators.
local Hash = {}

local band, bxor, bnot_, rrotate, rshift
if bit32 then
	band, bxor, rrotate, rshift = bit32.band, bit32.bxor, bit32.rrotate, bit32.rshift
	bnot_ = bit32.bnot
else
	local ops = assert(load([[
		local M = 0xFFFFFFFF
		return function(a, b) return a & b & M end,
		       function(a, b) return (a ~ b) & M end,
		       function(a) return (~a) & M end,
		       function(a, n) a = a & M; n = n & 31; return ((a >> n) | (a << (32 - n))) & M end,
		       function(a, n) return (a & M) >> n end
	]]))
	band, bxor, bnot_, rrotate, rshift = ops()
end

local K = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}
local MOD = 4294967296

-- Returns the 64-character lower-case hex digest of a string. Errors only for non-string input.
function Hash.Sha256(data)
	if type(data) ~= "string" then
		error("Hash.Sha256 expects a string", 2)
	end
	local length = #data
	local bits = length * 8
	local padding = (55 - length) % 64
	local message = data .. "\128" .. string.rep("\0", padding)
		.. string.char(math.floor(bits / 2 ^ 56) % 256, math.floor(bits / 2 ^ 48) % 256, math.floor(bits / 2 ^ 40) % 256, math.floor(bits / 2 ^ 32) % 256,
			math.floor(bits / 2 ^ 24) % 256, math.floor(bits / 2 ^ 16) % 256, math.floor(bits / 256) % 256, bits % 256)
	local h0, h1, h2, h3, h4, h5, h6, h7 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
	local w = {}
	for block = 1, #message, 64 do
		for i = 0, 15 do
			local b1, b2, b3, b4 = message:byte(block + i * 4, block + i * 4 + 3)
			w[i] = ((b1 * 256 + b2) * 256 + b3) * 256 + b4
		end
		for i = 16, 63 do
			local x, y = w[i - 15], w[i - 2]
			local s0 = bxor(bxor(rrotate(x, 7), rrotate(x, 18)), rshift(x, 3))
			local s1 = bxor(bxor(rrotate(y, 17), rrotate(y, 19)), rshift(y, 10))
			w[i] = (w[i - 16] + s0 + w[i - 7] + s1) % MOD
		end
		local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
		for i = 0, 63 do
			local S1 = bxor(bxor(rrotate(e, 6), rrotate(e, 11)), rrotate(e, 25))
			local ch = bxor(band(e, f), band(bnot_(e), g))
			local t1 = (h + S1 + ch + K[i + 1] + w[i]) % MOD
			local S0 = bxor(bxor(rrotate(a, 2), rrotate(a, 13)), rrotate(a, 22))
			local maj = bxor(bxor(band(a, b), band(a, c)), band(b, c))
			local t2 = (S0 + maj) % MOD
			h, g, f, e, d, c, b, a = g, f, e, (d + t1) % MOD, c, b, a, (t1 + t2) % MOD
		end
		h0, h1, h2, h3 = (h0 + a) % MOD, (h1 + b) % MOD, (h2 + c) % MOD, (h3 + d) % MOD
		h4, h5, h6, h7 = (h4 + e) % MOD, (h5 + f) % MOD, (h6 + g) % MOD, (h7 + h) % MOD
	end
	return string.format("%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
end

function Hash.IsHex64(value)
	return type(value) == "string" and value:match("^%x+$") ~= nil and #value == 64
end

return Hash
