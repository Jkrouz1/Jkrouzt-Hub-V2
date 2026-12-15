-- Core/ConstellationSim: pure 3D drifting-point model behind the constellation background effect.
-- No Roblox APIs. Written in the Lua/Luau common subset so offline development tests can run it under plain Lua 5.3.
--
-- WHAT'S NEW (vs the 2D version)
--   * Real 3D: every point lives at (WX, WY, WZ) in "height units" inside a view frustum. A slow camera sway plus a
--     perspective projection produce X/Y (0..1 canvas coordinates), Scale (perspective size) and Depth (0 = near, 1 = far).
--   * Links are decided in 3D, so a point can connect to one *behind* another point; the renderer fades links/dots by Depth.
--   * Molecules are the "words": every so often a chemical (water, caffeine, dopamine...) is assembled out of the drifting
--     points. Atoms become points, bonds become links (double bonds = two parallel lines), the molecule tumbles in 3D, a
--     formula label (Sim.Label) fades in, and the points are released back into the drift.
--   * Everything is still bounded: fixed point pool, hard cap on links, clamped time steps, no allocations after warm-up.
--
-- Point fields : X, Y (projected 0..1), Depth (0..1), Scale, Size (relative dot size), Lock (0..1 molecule blend),
--                Kind (element letter while part of a molecule, else nil), Phase (twinkle offset), WX/WY/WZ (world).
-- Link fields  : A, B, Strength (0..1), Depth (0..1), Bond (true for a chemical bond), Offset (-0.5/0/0.5 for double bonds).
local Sim = {}
Sim.__index = Sim

local MIN_POINTS, MAX_POINTS = 2, 40
local MAX_STEP = 0.1 -- seconds; a stalled frame must never teleport points
local FOCAL = 1.8 -- perspective strength (smaller = stronger depth effect)
local DEPTH = 0.4 -- half thickness of the free-drift volume
local BOND_LINES = 24 -- link slots reserved for chemical bonds (caffeine needs 19)
local GATHER_TIME, RELEASE_TIME = 2.8, 2.0
local LOCK_STIFFNESS, LOCK_DAMPING = 16, 7 -- spring that pulls an atom's point onto its molecule slot
local MAX_SPEED = 2
local SWAY_YAW, SWAY_PITCH = 0.16, 0.07 -- radians; slow camera sway that makes the whole field parallax

local ELEMENT_SIZE = { H = 0.62, C = 1.0, N = 1.2, O = 1.25 }

local function clamp(value, low, high)
	if value < low then
		return low
	end
	if value > high then
		return high
	end
	return value
end

local function smooth(t)
	t = clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- Reflect a position/velocity pair off [low, high]. Third result tells the caller a bounce happened.
local function reflect(position, velocity, low, high)
	local bounced = false
	if position < low then
		position = 2 * low - position
		velocity = -velocity
		bounced = true
	elseif position > high then
		position = 2 * high - position
		velocity = -velocity
		bounced = true
	end
	return clamp(position, low, high), velocity, bounced
end

---------------------------------------------------------------------------------------------------
-- Molecule library. Atom = { element, x, y, z } in any units (y up, like a textbook drawing);
-- define() centres and normalises each one to a unit sphere. Bond = { atomA, atomB, order }.
-- Hydrogens are drawn on the small molecules; larger ones use the skeletal (heavy-atom) form.
---------------------------------------------------------------------------------------------------
local MOLECULES = {}

local function define(name, formula, atoms, bonds)
	local n = #atoms
	local cx, cy, cz = 0, 0, 0
	for _, a in ipairs(atoms) do
		cx, cy, cz = cx + a[2], cy + a[3], cz + a[4]
	end
	cx, cy, cz = cx / n, cy / n, cz / n
	local radius = 0
	for _, a in ipairs(atoms) do
		local dx, dy, dz = a[2] - cx, a[3] - cy, a[4] - cz
		radius = math.max(radius, math.sqrt(dx * dx + dy * dy + dz * dz))
	end
	if radius <= 0 then
		radius = 1
	end
	local molecule = { Name = name, Formula = formula, Atoms = {}, Bonds = {} }
	for index, a in ipairs(atoms) do
		molecule.Atoms[index] = {
			Element = a[1],
			X = (a[2] - cx) / radius,
			Y = -(a[3] - cy) / radius, -- screen Y points down
			Z = (a[4] - cz) / radius,
		}
	end
	for index, b in ipairs(bonds) do
		molecule.Bonds[index] = { A = b[1], B = b[2], Order = b[3] or 1 }
	end
	MOLECULES[#MOLECULES + 1] = molecule
end

define("Water", "H2O",
	{ { "O", 0, 0, 0 }, { "H", 0.76, -0.59, 0.1 }, { "H", -0.76, -0.59, -0.1 } },
	{ { 1, 2 }, { 1, 3 } })

define("Carbon dioxide", "CO2",
	{ { "C", 0, 0, 0 }, { "O", -1.16, 0, 0 }, { "O", 1.16, 0, 0 } },
	{ { 1, 2, 2 }, { 1, 3, 2 } })

define("Ammonia", "NH3",
	{ { "N", 0, 0.38, 0 }, { "H", 0.94, -0.13, 0 }, { "H", -0.47, -0.13, 0.82 }, { "H", -0.47, -0.13, -0.82 } },
	{ { 1, 2 }, { 1, 3 }, { 1, 4 } })

define("Methane", "CH4",
	{ { "C", 0, 0, 0 }, { "H", 0.63, 0.63, 0.63 }, { "H", -0.63, -0.63, 0.63 }, { "H", -0.63, 0.63, -0.63 }, { "H", 0.63, -0.63, -0.63 } },
	{ { 1, 2 }, { 1, 3 }, { 1, 4 }, { 1, 5 } })

define("Ethanol", "C2H5OH", {
	{ "C", 0, 0, 0 }, { "C", 1.52, 0, 0 }, { "O", 2.07, 1.32, 0 }, { "H", 2.98, 1.4, 0.25 },
	{ "H", -0.36, 1.03, 0 }, { "H", -0.36, -0.51, 0.89 }, { "H", -0.36, -0.51, -0.89 },
	{ "H", 1.88, -0.51, 0.89 }, { "H", 1.88, -0.51, -0.89 },
}, { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 1, 5 }, { 1, 6 }, { 1, 7 }, { 2, 8 }, { 2, 9 } })

do -- benzene with hydrogens (Kekule structure: alternating double bonds)
	local atoms, bonds = {}, {}
	for k = 0, 5 do
		local angle = math.rad(90 + 60 * k)
		atoms[#atoms + 1] = { "C", 1.4 * math.cos(angle), 1.4 * math.sin(angle), 0 }
	end
	for k = 0, 5 do
		local angle = math.rad(90 + 60 * k)
		atoms[#atoms + 1] = { "H", 2.48 * math.cos(angle), 2.48 * math.sin(angle), 0 }
	end
	for i = 1, 6 do
		bonds[#bonds + 1] = { i, i % 6 + 1, (i % 2 == 1) and 2 or 1 }
		bonds[#bonds + 1] = { i, 6 + i, 1 }
	end
	define("Benzene", "C6H6", atoms, bonds)
end

define("Dopamine", "C8H11NO2", {
	{ "C", 0, 1, 0 }, { "C", 0.866, 0.5, 0 }, { "C", 0.866, -0.5, 0 }, { "C", 0, -1, 0 }, { "C", -0.866, -0.5, 0 }, { "C", -0.866, 0.5, 0 },
	{ "O", 0, 2, 0 }, { "O", -1.732, 1, 0 },
	{ "C", 0, -2, 0.3 }, { "C", 0.866, -2.5, -0.4 }, { "N", 0.866, -3.5, 0.2 },
}, {
	{ 1, 2, 1 }, { 2, 3, 2 }, { 3, 4, 1 }, { 4, 5, 2 }, { 5, 6, 1 }, { 6, 1, 2 },
	{ 1, 7 }, { 6, 8 }, { 4, 9 }, { 9, 10 }, { 10, 11 },
})

define("Caffeine", "C8H10N4O2", {
	{ "N", -0.866, 0.5, 0 }, { "C", -0.866, -0.5, 0 }, { "N", 0, -1, 0 }, { "C", 0.866, -0.5, 0 }, { "C", 0.866, 0.5, 0 }, { "C", 0, 1, 0 },
	{ "N", 1.817, 0.809, 0 }, { "C", 2.405, 0, 0 }, { "N", 1.817, -0.809, 0 },
	{ "O", 0, 2, 0 }, { "O", -1.732, -1, 0 },
	{ "C", -1.732, 1, 0.4 }, { "C", 0, -2, -0.4 }, { "C", 2.126, 1.76, 0.4 },
}, {
	{ 1, 2, 1 }, { 2, 3, 1 }, { 3, 4, 1 }, { 4, 5, 2 }, { 5, 6, 1 }, { 6, 1, 1 },
	{ 5, 7, 1 }, { 7, 8, 1 }, { 8, 9, 2 }, { 9, 4, 1 },
	{ 6, 10, 2 }, { 2, 11, 2 },
	{ 1, 12 }, { 3, 13 }, { 7, 14 },
})

Sim.Molecules = MOLECULES
Sim.BondLines = BOND_LINES

---------------------------------------------------------------------------------------------------

-- options: Count (default 10), Speed (world units/second, default 0.02), LinkDistance (3D height units, default 0.3),
--          MaxLinks (proximity links, default 14), Aspect (canvas width/height, default 1.6),
--          Molecules (false disables the chemistry), Random (function returning [0,1); injectable for tests).
function Sim.new(options)
	options = options or {}
	local random = options.Random or math.random
	local count = clamp(math.floor(tonumber(options.Count) or 10), MIN_POINTS, MAX_POINTS)
	local speed = clamp(tonumber(options.Speed) or 0.02, 0, 0.5)
	local aspect = clamp(tonumber(options.Aspect) or 1.6, 0.2, 5)
	local maxLinks = clamp(math.floor(tonumber(options.MaxLinks) or 14), 0, 200)
	local self = setmetatable({
		Points = {},
		Links = {},
		Aspect = aspect,
		Time = 0,
		LinkDistance = clamp(tonumber(options.LinkDistance) or 0.3, 0.05, 2),
		MaxLinks = maxLinks,
		Capacity = maxLinks + BOND_LINES, -- how many link slots a renderer must provide
		Detail = true, -- false = double bonds drawn as single lines (set by Degrade)
		MoleculesEnabled = options.Molecules ~= false,
		Label = { Text = "", Name = "", X = 0.5, Y = 0.5, Alpha = 0 },
		_candidates = {},
		_random = random,
		_phase = "drift",
		_timer = 0,
		_duration = 2 + random() * 3, -- first molecule shows up quickly
		_atomPoint = {},
		_center = { X = 0, Y = 0, Z = 0 },
		_radius = 0.2,
		_spin = 0,
		_spinRate = 0.4,
		_tilt = 0.3,
		_rot = { 1, 0, 1, 0 },
	}, Sim)
	for index = 1, count do
		local angle = random() * math.pi * 2
		local magnitude = speed * (0.5 + random()) -- every point drifts at a slightly different pace
		local vz = (random() * 2 - 1) * magnitude * 0.7
		local z = (random() * 2 - 1) * DEPTH
		local limit = (FOCAL + z) / FOCAL
		self.Points[index] = {
			WX = (random() * 2 - 1) * 0.5 * aspect * limit,
			WY = (random() * 2 - 1) * 0.5 * limit,
			WZ = z,
			VX = math.cos(angle) * magnitude, VY = math.sin(angle) * magnitude, VZ = vz,
			BVX = math.cos(angle) * magnitude, BVY = math.sin(angle) * magnitude, BVZ = vz, -- cruising velocity
			X = 0.5, Y = 0.5, Scale = 1, Depth = 0.5,
			Base = 0.8 + random() * 0.4,
			Size = 1,
			Lock = 0,
			Phase = random() * math.pi * 2,
		}
		self.Points[index].Size = self.Points[index].Base
	end
	self:Project()
	return self
end

function Sim:Count()
	return #self.Points
end

-- Number of link slots the renderer should pool (proximity links + bond lines).
function Sim:LineCapacity()
	return self.Capacity
end

---------------------------------------------------------------------------------------------------
-- Molecule choreography
---------------------------------------------------------------------------------------------------
function Sim:_updateRot()
	local tilt = self._tilt + 0.22 * math.sin(self.Time * 0.5) -- slow precession so it is never edge-on for long
	local rot = self._rot
	rot[1], rot[2], rot[3], rot[4] = math.cos(tilt), math.sin(tilt), math.cos(self._spin), math.sin(self._spin)
end

-- World position of an atom of the active molecule right now.
function Sim:_target(atom)
	local rot = self._rot
	local ct, st, cs, ss = rot[1], rot[2], rot[3], rot[4]
	local y1 = atom.Y * ct - atom.Z * st
	local z1 = atom.Y * st + atom.Z * ct
	local x2 = atom.X * cs + z1 * ss
	local z2 = -atom.X * ss + z1 * cs
	local radius, center = self._radius, self._center
	return center.X + x2 * radius, center.Y + y1 * radius, center.Z + z2 * radius
end

function Sim:_pickMolecule()
	if not self.MoleculesEnabled then
		return nil
	end
	local fits, fresh = {}, {}
	for _, molecule in ipairs(MOLECULES) do
		if #molecule.Atoms <= #self.Points - 2 then -- always leave a couple of free points around it
			fits[#fits + 1] = molecule
			if molecule ~= self._last then
				fresh[#fresh + 1] = molecule
			end
		end
	end
	local pool = #fresh > 0 and fresh or fits
	if #pool == 0 then
		return nil
	end
	return pool[math.floor(self._random() * #pool) + 1]
end

-- Choose where/how big the molecule is, then hand each atom to the nearest still-free point.
function Sim:_begin(molecule)
	local random, aspect = self._random, self.Aspect
	local n = #molecule.Atoms
	local radius = (0.14 + 0.01 * n) * (0.92 + 0.16 * random())
	radius = math.min(radius, 0.42 * aspect, 0.3)
	local lowX = -aspect / 2 + radius + 0.05
	local cx = 0
	if lowX <= 0 then
		cx = lowX + random() * (-2 * lowX)
	end
	local lowY, highY = -0.5 + radius + 0.06, 0.5 - radius * 1.15 - 0.12
	local cy = lowY <= highY and (lowY + random() * (highY - lowY)) or (lowY + highY) / 2
	self._mol, self._last = molecule, molecule
	self._center.X, self._center.Y, self._center.Z = cx, cy, (random() * 2 - 1) * 0.08
	self._radius = radius
	self._tilt = (0.3 + 0.3 * random()) * (random() < 0.5 and -1 or 1)
	self._spin = random() * math.pi * 2
	self._spinRate = (0.32 + 0.2 * random()) * (random() < 0.5 and -1 or 1)
	self:_updateRot()

	local used = {}
	self._atomPoint = {}
	for index, atom in ipairs(molecule.Atoms) do
		local tx, ty, tz = self:_target(atom)
		local best, bestDistance
		for j, point in ipairs(self.Points) do
			if not used[j] then
				local dx, dy, dz = point.WX - tx, point.WY - ty, point.WZ - tz
				local d = dx * dx + dy * dy + dz * dz
				if not bestDistance or d < bestDistance then
					best, bestDistance = j, d
				end
			end
		end
		used[best] = true
		self._atomPoint[index] = best
		local point = self.Points[best]
		point.Atom, point.Kind, point.Lock = index, atom.Element, 0
	end
	self.Label.Text, self.Label.Name, self.Label.Alpha = molecule.Formula, string.upper(molecule.Name), 0
end

function Sim:_finishMolecule()
	for _, index in ipairs(self._atomPoint) do
		local point = self.Points[index]
		point.Atom, point.Kind, point.Lock = nil, nil, 0
	end
	self._mol, self._atomPoint = nil, {}
	self.Label.Alpha = 0
	self._phase, self._timer = "drift", 0
	self._duration = 7 + self._random() * 5
end

function Sim:_advance(dt)
	local phase = self._phase
	self._timer = self._timer + dt
	if phase == "drift" then
		if self._timer >= self._duration then
			local molecule = self:_pickMolecule()
			if molecule then
				self:_begin(molecule)
				self._phase, self._timer, self._duration = "gather", 0, GATHER_TIME
			else
				self._timer, self._duration = 0, 4
			end
		end
		return
	end

	self._spin = self._spin + dt * self._spinRate
	self:_updateRot()
	local points, atomPoint = self.Points, self._atomPoint
	local t = clamp(self._timer / self._duration, 0, 1)
	if phase == "gather" then
		local total = math.max(#atomPoint, 1)
		for order, index in ipairs(atomPoint) do
			-- atoms lock in one after another so the structure visibly assembles
			points[index].Lock = smooth((t - 0.35 * (order - 1) / total) / 0.65)
		end
		self.Label.Alpha = smooth((t - 0.45) / 0.55)
		if t >= 1 then
			self._phase, self._timer, self._duration = "hold", 0, 6 + self._random() * 3
		end
	elseif phase == "hold" then
		for _, index in ipairs(atomPoint) do
			points[index].Lock = 1
		end
		self.Label.Alpha = 1
		if self._timer >= self._duration then
			local center = self._center
			for _, index in ipairs(atomPoint) do
				local point = points[index]
				local dx, dy, dz = point.WX - center.X, point.WY - center.Y, point.WZ - center.Z
				local length = math.sqrt(dx * dx + dy * dy + dz * dz)
				if length < 1e-6 then
					length = 1
				end
				local kick = 0.05 -- gentle outward push so the molecule dissolves instead of freezing
				point.VX, point.VY, point.VZ = point.BVX + dx / length * kick, point.BVY + dy / length * kick, point.BVZ + dz / length * kick
			end
			self._phase, self._timer, self._duration = "release", 0, RELEASE_TIME
		end
	elseif phase == "release" then
		for _, index in ipairs(atomPoint) do
			points[index].Lock = 1 - smooth(t)
		end
		self.Label.Alpha = 1 - smooth(t * 1.8)
		if t >= 1 then
			self:_finishMolecule()
		end
	end
end

-- Snap into a finished, calm molecule (used for the "static" reduced-motion frame). Returns true if one was posed.
function Sim:Pose(aspect)
	if self._frozen then
		self:Project(aspect)
		return true
	end
	aspect = tonumber(aspect)
	if aspect and aspect == aspect then
		self.Aspect = clamp(aspect, 0.2, 5)
	end
	local molecule = self:_pickMolecule()
	if not molecule then
		self:Project()
		return false
	end
	self:_begin(molecule)
	for index, pointIndex in ipairs(self._atomPoint) do
		local point = self.Points[pointIndex]
		point.Lock = 1
		point.WX, point.WY, point.WZ = self:_target(molecule.Atoms[index])
		point.VX, point.VY, point.VZ = 0, 0, 0
	end
	self._phase, self._timer, self._duration, self._frozen = "hold", 0, math.huge, true
	self.Label.Alpha = 1
	self:Project()
	return true
end

---------------------------------------------------------------------------------------------------
-- Motion
---------------------------------------------------------------------------------------------------
-- Advance by dt seconds (clamped). aspect (canvas width/height) is optional but should be passed every frame.
function Sim:Step(dt, aspect)
	dt = tonumber(dt) or 0
	if dt ~= dt then -- NaN compares unequal to itself; never let it reach a position
		return
	end
	aspect = tonumber(aspect)
	if aspect and aspect == aspect then
		self.Aspect = clamp(aspect, 0.2, 5)
	end
	dt = clamp(dt, 0, MAX_STEP)
	if dt == 0 then
		return
	end
	self.Time = self.Time + dt
	self:_advance(dt)

	local half = 0.5 * self.Aspect
	local molecule = self._mol
	for _, point in ipairs(self.Points) do
		local lock = point.Lock
		if lock > 0 and point.Atom and molecule then
			local tx, ty, tz = self:_target(molecule.Atoms[point.Atom])
			local k, c = LOCK_STIFFNESS * lock, LOCK_DAMPING * lock
			point.VX = clamp(point.VX + (k * (tx - point.WX) - c * point.VX) * dt, -MAX_SPEED, MAX_SPEED)
			point.VY = clamp(point.VY + (k * (ty - point.WY) - c * point.VY) * dt, -MAX_SPEED, MAX_SPEED)
			point.VZ = clamp(point.VZ + (k * (tz - point.WZ) - c * point.VZ) * dt, -MAX_SPEED, MAX_SPEED)
		else
			-- ease any leftover kick back to the point's own cruising velocity
			local relax = math.min(1, dt * 0.8)
			point.VX = point.VX + (point.BVX - point.VX) * relax
			point.VY = point.VY + (point.BVY - point.VY) * relax
			point.VZ = point.VZ + (point.BVZ - point.VZ) * relax
		end
		point.WX = point.WX + point.VX * dt
		point.WY = point.WY + point.VY * dt
		point.WZ = point.WZ + point.VZ * dt

		if lock < 0.15 then
			local bounced
			point.WZ, point.VZ, bounced = reflect(point.WZ, point.VZ, -DEPTH, DEPTH)
			if bounced then
				point.BVZ = -point.BVZ
			end
			-- the free volume is a frustum: nearer points may spread wider because they are drawn larger
			local fit = (FOCAL + point.WZ) / FOCAL
			point.WX, point.VX, bounced = reflect(point.WX, point.VX, -half * fit, half * fit)
			if bounced then
				point.BVX = -point.BVX
			end
			point.WY, point.VY, bounced = reflect(point.WY, point.VY, -0.5 * fit, 0.5 * fit)
			if bounced then
				point.BVY = -point.BVY
			end
		else
			point.WX = clamp(point.WX, -3, 3)
			point.WY = clamp(point.WY, -3, 3)
			point.WZ = clamp(point.WZ, -3, 3)
		end
	end
	self:Project()
end

---------------------------------------------------------------------------------------------------
-- Projection
---------------------------------------------------------------------------------------------------
local function projectPoint(aspect, cosYaw, sinYaw, cosPitch, sinPitch, x, y, z)
	local x1 = x * cosYaw + z * sinYaw
	local z1 = -x * sinYaw + z * cosYaw
	local y2 = y * cosPitch - z1 * sinPitch
	local z2 = clamp(y * sinPitch + z1 * cosPitch, -1, 1)
	local scale = FOCAL / (FOCAL + z2)
	return clamp(0.5 + x1 * scale / aspect, 0, 1), clamp(0.5 + y2 * scale, 0, 1), scale, z2
end

-- Recomputes X, Y, Scale, Depth, Size for every point (and the label position). Cheap and idempotent.
function Sim:Project(aspect)
	aspect = tonumber(aspect)
	if aspect and aspect == aspect then
		self.Aspect = clamp(aspect, 0.2, 5)
	end
	local asp = self.Aspect
	local yaw = SWAY_YAW * math.sin(self.Time * 0.11)
	local pitch = SWAY_PITCH * math.sin(self.Time * 0.083 + 1.3)
	local cosYaw, sinYaw, cosPitch, sinPitch = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch)
	for _, point in ipairs(self.Points) do
		local x, y, scale, z = projectPoint(asp, cosYaw, sinYaw, cosPitch, sinPitch, point.WX, point.WY, point.WZ)
		point.X, point.Y, point.Scale = x, y, scale
		point.Depth = clamp((z + DEPTH) / (2 * DEPTH), 0, 1)
		local size = point.Base
		if point.Kind and point.Lock > 0 then
			size = size + (ELEMENT_SIZE[point.Kind] - size) * point.Lock
		end
		point.Size = size
	end
	if self._mol then
		local center = self._center
		local lx, ly = projectPoint(asp, cosYaw, sinYaw, cosPitch, sinPitch, center.X, center.Y + self._radius * 1.12 + 0.05, center.Z)
		self.Label.X, self.Label.Y = lx, ly
	end
end

---------------------------------------------------------------------------------------------------
-- Links
---------------------------------------------------------------------------------------------------
local function setLink(links, index, a, b, strength, depth, bond, offset)
	local link = links[index]
	if not link then
		link = {}
		links[index] = link
	end
	link.A, link.B, link.Strength, link.Depth, link.Bond, link.Offset = a, b, strength, depth, bond, offset
end

-- Fills self.Links and returns how many are valid. Bonds come first, then the closest proximity pairs (3D distance, so
-- a point can link to one behind it). Entries are reused between calls.
function Sim:ComputeLinks(aspect)
	aspect = clamp(tonumber(aspect) or self.Aspect, 0.2, 5)
	local points, limit, links = self.Points, self.LinkDistance, self.Links
	local count = 0

	local molecule = self._mol
	if molecule then
		local bondLines = 0
		for _, bond in ipairs(molecule.Bonds) do
			local ia, ib = self._atomPoint[bond.A], self._atomPoint[bond.B]
			local pa, pb = points[ia], points[ib]
			if pa and pb then
				local fade = math.min(pa.Lock, pb.Lock)
				if fade > 0.02 then
					local depth = (pa.Depth + pb.Depth) / 2
					if bond.Order >= 2 and self.Detail and bondLines + 2 <= BOND_LINES then
						count, bondLines = count + 2, bondLines + 2
						setLink(links, count - 1, ia, ib, fade, depth, true, -0.5)
						setLink(links, count, ia, ib, fade, depth, true, 0.5)
					elseif bondLines + 1 <= BOND_LINES then
						count, bondLines = count + 1, bondLines + 1
						setLink(links, count, ia, ib, fade, depth, true, 0)
					end
				end
			end
		end
	end

	local limitSquared = limit * limit
	local candidates, found = self._candidates, 0
	for i = 1, #points - 1 do
		local a = points[i]
		local ax, ay, az = a.WX or (a.X * aspect), a.WY or a.Y, a.WZ or 0
		for j = i + 1, #points do
			local b = points[j]
			-- atoms of the same molecule connect only through their real bonds
			if not (a.Lock >= 0.5 and b.Lock >= 0.5 and a.Atom and b.Atom) then
				local dx = ax - (b.WX or (b.X * aspect))
				local dy = ay - (b.WY or b.Y)
				local dz = az - (b.WZ or 0)
				local d2 = dx * dx + dy * dy + dz * dz
				if d2 < limitSquared then
					found = found + 1
					local entry = candidates[found]
					if not entry then
						entry = {}
						candidates[found] = entry
					end
					entry.A, entry.B, entry.D2 = i, j, d2
				end
			end
		end
	end
	-- Keep only the closest pairs. Sort the reusable candidate pool in place: the previous
	-- implementation copied the active prefix into a fresh `used` table on every paint.
	-- Clearing the stale tail makes the array length exactly `found`, so table.sort stays bounded
	-- to the current frame's candidates without a per-frame scratch allocation.
	for index = #candidates, found + 1, -1 do candidates[index] = nil end
	if found > 1 then
		table.sort(candidates, function(x, y)
			if x.D2 ~= y.D2 then return x.D2 < y.D2 end
			if x.A ~= y.A then return x.A < y.A end
			return x.B < y.B
		end)
	end
	local proximity = math.min(found, self.MaxLinks)
	for index = 1, proximity do
		local source = candidates[index]
		local pa, pb = points[source.A], points[source.B]
		count = count + 1
		setLink(links, count, source.A, source.B, 1 - math.sqrt(source.D2) / limit, ((pa.Depth or 0.5) + (pb.Depth or 0.5)) / 2, false, 0)
	end
	return count
end

-- Cheaper configuration used by the performance governor: fewer proximity links, plain single-line bonds.
function Sim:Degrade()
	self.MaxLinks = math.max(0, math.floor(self.MaxLinks / 2))
	self.Detail = false
end

return Sim
