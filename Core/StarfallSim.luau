-- Core/StarfallSim: pure model behind the Starfall / Comet background. No Roblox APIs (Lua/Luau common subset, tested under Lua 5.3).
-- A fixed pool of stars in three depth layers plus a tiny fixed pool of comets. Nothing is allocated after construction:
-- recycled stars are re-seeded in place, so there is no per-frame instance or table growth.
--   * layers   far / mid / near differ in size, speed, brightness, whiteness and streak (Depth scales how different they are)
--   * motion   a shared fall direction plus per-star angular jitter and slow sideways drift (Variation scales the spread)
--   * aspect   velocities are in "screen heights per second" on BOTH axes, so Direction is the true on-screen angle on any
--              canvas shape. Pass width/height to Step (or SetAspect); X stays normalised 0..1 across the width.
--   * spawn    low-discrepancy x positions (golden-ratio sequence + jitter) so stars never line up in stripes or clump
--   * life     smooth fade in, fade out near the bottom and sides, steady-with-dips twinkle, rare sparkle flares (Twinkle scales both)
--   * comets   occasional bright diagonal streaks; brightness fades with age AND with distance to the screen edge, so a comet
--              never pops out of existence; shed embers are a pure function of the comet's age (no particle state)
-- Positions live in a normalised 0..1 square (y grows downward).
local Sim = {}
Sim.__index = Sim

Sim.MAX_STARS = 40
Sim.MAX_COMETS = 3
Sim.EMBERS = 4 -- embers drawn per comet (stateless, see Sim.Ember)
local MAX_STEP = 0.25 -- a stalled frame must never teleport anything (0.25 keeps the degraded 8 Hz rate at full speed)
local GOLDEN = 0.6180339887498949

local LAYERS = { -- base multipliers, blended toward 1 as Depth approaches 0
	{ Size = 0.55, Speed = 0.50, Alpha = 0.60, Weight = 0.50, White = 0.00, Streak = 0.0 }, -- far: small, slow, dim, no streak
	{ Size = 0.90, Speed = 0.85, Alpha = 0.82, Weight = 0.32, White = 0.12, Streak = 0.5 },
	{ Size = 1.40, Speed = 1.30, Alpha = 1.00, Weight = 0.18, White = 0.35, Streak = 1.0 }, -- near: big, fast, bright, whitest
}
Sim.LAYERS = LAYERS

local function clamp(value, low, high)
	if value < low then return low end
	if value > high then return high end
	return value
end
local function lerp(a, b, t) return a + (b - a) * t end
local function smooth(t) return t * t * (3 - 2 * t) end -- t must already be 0..1

function Sim.Clamp(settings)
	settings = type(settings) == "table" and settings or {}
	return {
		Density = clamp(math.floor(tonumber(settings.Density) or 18), 4, Sim.MAX_STARS),
		SpawnRate = clamp(tonumber(settings.SpawnRate) or 0.7, 0.1, 4),
		Speed = clamp(tonumber(settings.Speed) or 0.24, 0.04, 1.5),
		Direction = clamp(tonumber(settings.Direction) or 8, -45, 45),
		StreakLength = clamp(tonumber(settings.StreakLength) or 0.10, 0.01, 0.4),
		Size = clamp(tonumber(settings.Size) or 2.4, 1, 6),
		Opacity = clamp(tonumber(settings.Opacity) or 0.42, 0.05, 1), -- stored as a transparency base, like every background style
		Glow = clamp(tonumber(settings.Glow) or 0.35, 0, 1),
		Variation = clamp(tonumber(settings.Variation) or 0.6, 0, 1),
		Twinkle = clamp(tonumber(settings.Twinkle) or 0.6, 0, 1),
		CometRate = clamp(tonumber(settings.CometRate) or 0.35, 0, 1),
		Depth = clamp(tonumber(settings.Depth) or 0.7, 0, 1),
	}
end

-- options: Settings (table), Random (function returning [0,1), injectable for tests), Aspect (width / height, default 1)
function Sim.new(options)
	options = options or {}
	local self = setmetatable({
		Stars = {}, Comets = {}, Time = 0, Aspect = clamp(tonumber(options.Aspect) or 1, 0.2, 5),
		_random = options.Random or math.random,
		_spawnSeq = (options.Random or math.random)(), _spawnBudget = 0, _cometClock = 0, _nextComet = 0,
		Alive = true,
	}, Sim)
	self.Settings = Sim.Clamp(options.Settings)
	for index = 1, Sim.MAX_STARS do
		self.Stars[index] = { Active = false, X = 0, Y = 0, Vx = 0, Vy = 0, Layer = 2, Size = 1, Alpha = 0, Phase = 0, TwinkleRate = 1, Mix = 0, Age = 0, Fade = 0 }
	end
	for index = 1, Sim.MAX_COMETS do
		self.Comets[index] = { Active = false, X = 0, Y = 0, Dx = 0, Dy = 1, Speed = 0, Age = 0, Life = 1, Length = 0.1, Size = 2, Seed = 0 }
	end
	self:Reseed()
	return self
end

function Sim:SetAspect(aspect)
	self.Aspect = clamp(tonumber(aspect) or self.Aspect, 0.2, 5)
end

local function pickLayer(self)
	local roll, total = self._random(), 0
	for index, layer in ipairs(LAYERS) do
		total = total + layer.Weight
		if roll <= total then return index end
	end
	return #LAYERS
end

local function seedStar(self, star, scatter)
	local s = self.Settings
	local random = self._random
	self._spawnSeq = (self._spawnSeq + GOLDEN + (random() - 0.5) * 0.12) % 1
	star.Layer = pickLayer(self)
	local layer = LAYERS[star.Layer]
	local sizeScale = lerp(1, layer.Size, s.Depth)
	local speedScale = lerp(1, layer.Speed, s.Depth)
	star.Alpha = lerp(1, layer.Alpha, s.Depth)
	star.X = self._spawnSeq
	star.Y = scatter and random() or -0.03 - random() * 0.05
	local angle = math.rad(s.Direction + (random() - 0.5) * 24 * s.Variation)
	local speed = s.Speed * speedScale * (1 + (random() - 0.5) * 0.8 * s.Variation)
	star.Vx = math.sin(angle) * speed + (random() - 0.5) * 0.02 * s.Variation -- screen heights / second
	star.Vy = math.cos(angle) * speed
	star.Size = s.Size * sizeScale * (1 + (random() - 0.5) * 0.7 * s.Variation)
	star.Phase = random() * math.pi * 2
	star.TwinkleRate = 1.5 + random() * 3.5
	star.Mix = random()
	star.Age = scatter and random() * 2 or 0
	star.Active = true
end

-- Re-seed everything (used at construction and when settings change a lot). Stars start scattered across the whole sky.
function Sim:Reseed()
	if not self.Alive then return end
	for index, star in ipairs(self.Stars) do
		if index <= self.Settings.Density then seedStar(self, star, true) else star.Active = false end
	end
	for _, comet in ipairs(self.Comets) do comet.Active = false end
	self._spawnBudget, self._cometClock = 0, 0
	self._nextComet = self:_cometInterval()
end

-- New settings take effect without a visible reset: stars keep their positions, only the active count and future spawns change.
function Sim:Configure(settings)
	if not self.Alive then return end
	local previous = self.Settings.Density
	local previousCometRate = self.Settings.CometRate
	self.Settings = Sim.Clamp(settings)
	for index, star in ipairs(self.Stars) do
		if index > self.Settings.Density then
			star.Active = false
		elseif index > previous and not star.Active then
			seedStar(self, star, true)
		end
	end
	if self.Settings.CometRate <= 0 then
		for _, comet in ipairs(self.Comets) do comet.Active = false end
		self._cometClock, self._nextComet = 0, math.huge
	elseif previousCometRate <= 0 then
		-- A disabled comet system has no pending timer. Schedule a fresh interval when it is re-enabled.
		self._cometClock, self._nextComet = 0, self:_cometInterval()
	end
end

function Sim:_cometInterval()
	local rate = self.Settings.CometRate
	if rate <= 0 then return math.huge end
	return lerp(24, 6, rate) * (0.7 + self._random() * 0.7)
end

local function spawnComet(self)
	for _, comet in ipairs(self.Comets) do
		if not comet.Active then
			local random, s = self._random, self.Settings
			-- Comets lean toward the stars' drift direction, and always cross at a clear diagonal (never near-horizontal).
			local side = random() < clamp(0.5 + s.Direction / 120, 0.2, 0.8) and 1 or -1
			local angle = math.rad(clamp(math.abs(s.Direction) * 0.5 + 22 + random() * 28, 15, 70))
			comet.Dx, comet.Dy = math.sin(angle) * side, math.cos(angle) -- unit vector in on-screen (pixel) space
			comet.X = side > 0 and (-0.05 + random() * 0.45) or (0.6 + random() * 0.45)
			comet.Y = -0.06 - random() * 0.1
			comet.Speed = 0.7 + random() * 0.5 -- screen heights / second
			comet.Length = s.StreakLength * (0.9 + random() * 0.6)
			comet.Size = s.Size * (1.1 + random() * 0.5)
			comet.Seed = random()
			comet.Age, comet.Life = 0, 2.4 / comet.Speed
			comet.Active = true
			return true
		end
	end
	return false
end

-- Advance by dt seconds (clamped). aspect = canvas width / height (optional). Returns nothing; read Stars / Comets afterwards.
function Sim:Step(dt, aspect)
	if not self.Alive then return end
	dt = clamp(tonumber(dt) or 0, 0, MAX_STEP)
	if aspect then self:SetAspect(aspect) end
	local invAspect = 1 / self.Aspect -- X is a fraction of the WIDTH, velocities are in heights/s
	local s = self.Settings
	self.Time = self.Time + dt
	-- Recycle throughput that keeps the sky at Density when SpawnRate is its default (0.7): lower values leave it sparser, higher refill faster.
	self._spawnBudget = self._spawnBudget + dt * s.Density * s.Speed * 1.1 * (s.SpawnRate / 0.7)
	for index, star in ipairs(self.Stars) do
		if index <= s.Density then
			if star.Active then
				star.Age = star.Age + dt
				star.X = star.X + star.Vx * invAspect * dt
				star.Y = star.Y + star.Vy * dt
				if star.Y > 1.06 or star.X < -0.06 or star.X > 1.06 then star.Active = false end
			elseif self._spawnBudget >= 1 then
				self._spawnBudget = self._spawnBudget - 1
				seedStar(self, star, false)
			end
		end
	end
	if self._spawnBudget > 4 then self._spawnBudget = 4 end -- never bank a burst
	if s.CometRate > 0 then
		self._cometClock = self._cometClock + dt
		if self._cometClock >= self._nextComet then
			self._cometClock = 0
			spawnComet(self)
			self._nextComet = self:_cometInterval()
		end
	end
	for _, comet in ipairs(self.Comets) do
		if comet.Active then
			comet.Age = comet.Age + dt
			comet.X = comet.X + comet.Dx * comet.Speed * invAspect * dt
			comet.Y = comet.Y + comet.Dy * comet.Speed * dt
			if comet.Age >= comet.Life or comet.Y > 1.2 or comet.X < -0.25 or comet.X > 1.25 then comet.Active = false end
		end
	end
end

-- 0..1 visibility envelope: eases in after spawn, eases out over the last stretch of the fall and at the side edges.
function Sim.Envelope(star)
	local fadeIn = smooth(clamp(star.Age / 0.8, 0, 1))
	local fadeOut = smooth(clamp((1.02 - star.Y) / 0.16, 0, 1))
	local side = smooth(clamp((star.X + 0.06) / 0.08, 0, 1)) * smooth(clamp((1.06 - star.X) / 0.08, 0, 1))
	return fadeIn * fadeOut * side
end

-- Twinkle multiplier in (1 - 0.6 * amount)..1 (amount = Twinkle setting). Mostly steady, with slow deep dips and a faint fast shimmer.
function Sim.Twinkle(star, time, amount)
	local slow = 0.5 + 0.5 * math.sin(time * star.TwinkleRate + star.Phase)
	local fast = 0.5 + 0.5 * math.sin(time * star.TwinkleRate * 2.7 + star.Phase * 1.7)
	local dip = 0.75 * (1 - slow) ^ 3 + 0.25 * (1 - fast)
	return 1 - amount * 0.6 * dip
end

-- Sparkle flare 0..1: a brief, rare swell on mid/near stars (about 9% of the time each). 0 for far stars or when amount is 0.
function Sim.Sparkle(star, time, amount)
	if star.Layer < 2 or amount <= 0 then return 0 end
	local wave = math.sin(time * 0.225 * star.TwinkleRate + star.Phase * 2.3)
	local peak = (wave - 0.96) / 0.04
	if peak <= 0 then return 0 end
	return smooth(clamp(peak, 0, 1))
end

-- Comet brightness 0..1: quick rise, long fade, and eased to zero before the head reaches any screen edge.
function Sim.CometAlpha(comet)
	local t = clamp(comet.Age / comet.Life, 0, 1)
	local rise = smooth(clamp(comet.Age / 0.12, 0, 1))
	local fall = smooth(clamp((1 - t) / 0.3, 0, 1))
	local edgeY = smooth(clamp((1.1 - comet.Y) / 0.2, 0, 1))
	local edgeX = smooth(clamp((comet.X + 0.15) / 0.2, 0, 1)) * smooth(clamp((1.15 - comet.X) / 0.2, 0, 1))
	return rise * fall * edgeY * edgeX
end

-- Stateless ember shed by a comet. Ember `index` of `count` loops forever: it is born at the head and drifts back along the trail.
-- Returns along (0 head .. 1 end of trail), side (-1..1 sideways scatter, widening with distance) and alpha (0..1, before comet alpha).
function Sim.Ember(comet, index, count)
	local phase = comet.Age * 2.2 + index / count
	local cycle = math.floor(phase)
	local along = phase - cycle
	local hash = math.sin(cycle * 12.9898 + index * 78.233 + comet.Seed * 43.7585) * 43758.5453
	local jitter = (hash - math.floor(hash)) * 2 - 1
	return along, jitter * along, (1 - along) ^ 1.5 * clamp(along / 0.1, 0, 1)
end

function Sim:ActiveStarCount()
	local n = 0
	for _, star in ipairs(self.Stars) do if star.Active then n = n + 1 end end
	return n
end

function Sim:Destroy()
	if not self.Alive then return end
	self.Alive = false
	for _, star in ipairs(self.Stars) do star.Active = false end
	for _, comet in ipairs(self.Comets) do comet.Active = false end
	self._nextComet, self._spawnBudget = math.huge, 0
end

return Sim
