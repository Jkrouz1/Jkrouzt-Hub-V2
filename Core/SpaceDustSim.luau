-- Core/SpaceDustSim: bounded space-dust model (replaces FlowerBlocksSim).
-- Pure Lua/Luau common subset: no Roblox instances, services, or renderer dependencies.
-- Modes: Dust (sparse motes + bokeh), Stream (glitter ribbon), Nebula (twinkling starfield).
local Sim = {}
Sim.__index = Sim

Sim.Modes = { "Dust", "Stream", "Nebula" }
Sim.MAX_PARTICLES = 120
Sim.MAX_STEP = 0.1
Sim.DEFAULT_COUNT = 72
local TAU = math.pi * 2
local LEGACY_MODES = { Flower = "Dust", Flowing = "Stream", Floating = "Nebula" }

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function finite(v)
    return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local function random01(random)
    local value = random()
    if not finite(value) then return 0.5 end
    return clamp(value, 0, 0.999999)
end

function Sim.IsMode(mode)
    for _, name in ipairs(Sim.Modes) do
        if mode == name then return true end
    end
    return false
end

-- Accepts new names or the old Flower/Flowing/Floating names; returns nil if unknown.
function Sim.MigrateMode(mode)
    if Sim.IsMode(mode) then return mode end
    return LEGACY_MODES[mode]
end

local function makeParticle()
    return {
        X = 0.5, Y = 0.5, VX = 0, VY = 0,
        Size = 0.004, Alpha = 0, Base = 0.5,
        Age = 0, Life = 1, Active = false,
        Phase = 1,          -- heading: 1 = moving right, -1 = moving left
        Twinkle = 0,        -- flicker phase (0..TAU)
        Kind = "Speck",     -- "Speck" | "Star" | "Bokeh"
        Tint = 0,           -- 0 = cool, 1 = theme, 2 = warm
        Depth = 0.5,        -- 0.2 (far) .. 1 (near)
        LaneY = 0.5, Offset = 0,
    }
end

function Sim.new(mode, options)
    options = options or {}
    mode = Sim.MigrateMode(mode) or "Dust"
    local random = options.Random or math.random
    local count = math.floor(clamp(tonumber(options.Count) or Sim.DEFAULT_COUNT, 8, Sim.MAX_PARTICLES))
    local self = setmetatable({
        Mode = mode, Particles = {}, CountLimit = count, ActiveCount = 0,
        Clock = 0, Pulse = 0, Cycle = 0, Alive = true,
        Random = random, SpawnCursor = 1,
        FlowDirection = "Both",
    }, Sim)
    if options.FlowDirection == "LeftToRight" or options.FlowDirection == "RightToLeft" then
        self.FlowDirection = options.FlowDirection
    end
    for i = 1, count do self.Particles[i] = makeParticle() end
    for _ = 1, self:_target() do self:_spawn(true) end
    return self
end

function Sim:_target()
    local ratio = self.Mode == "Stream" and 0.92 or 0.88
    return math.floor(self.CountLimit * ratio)
end

function Sim:_acquire()
    if not self.Alive then return nil end
    for offset = 0, self.CountLimit - 1 do
        local index = ((self.SpawnCursor + offset - 1) % self.CountLimit) + 1
        local particle = self.Particles[index]
        if particle and not particle.Active then
            self.SpawnCursor = index % self.CountLimit + 1
            particle.Active = true
            self.ActiveCount = self.ActiveCount + 1
            return particle
        end
    end
    return nil
end

function Sim:_release(p)
    if p.Active then
        p.Active = false
        p.Alpha = 0
        self.ActiveCount = math.max(0, self.ActiveCount - 1)
    end
end

-- +1 = moving right (LeftToRight), -1 = moving left (RightToLeft); Both alternates.
function Sim:_heading()
    if self.FlowDirection == "LeftToRight" then return 1 end
    if self.FlowDirection == "RightToLeft" then return -1 end
    self.Cycle = self.Cycle + 1
    return self.Cycle % 2 == 0 and 1 or -1
end

-- Biased toward far (dim, slow) particles so near ones stay rare.
function Sim:_depth()
    local r = random01(self.Random)
    return 0.2 + 0.8 * r * r
end

function Sim:_pickTint(warm, theme)
    local r = random01(self.Random)
    if r < warm then return 2 end
    if r < warm + theme then return 1 end
    return 0
end

function Sim:_spawn(initial)
    if self.Mode == "Stream" then return self:_spawnStream(initial) end
    if self.Mode == "Nebula" then return self:_spawnNebula(initial) end
    return self:_spawnDust(initial)
end

-- Dust: slow motes drifting along the chosen direction, with a few large faint bokeh discs.
function Sim:_spawnDust(initial)
    local p = self:_acquire()
    if not p then return end
    local rnd = self.Random
    local heading = self:_heading()
    local bokeh = random01(rnd) < 0.1
    local z = bokeh and (0.5 + 0.5 * random01(rnd)) or self:_depth()
    p.Kind, p.Depth, p.Phase = bokeh and "Bokeh" or "Speck", z, heading
    p.X, p.Y = random01(rnd), random01(rnd)
    p.VX = heading * (0.004 + 0.024 * z)
    p.VY = (random01(rnd) - 0.5) * 0.01
    if bokeh then
        p.Size, p.Base = 0.022 + 0.04 * z, 0.16 + 0.22 * z
    else
        p.Size, p.Base = 0.0028 + 0.0045 * z, 0.3 + 0.6 * z
    end
    p.Life = 20 + 25 * random01(rnd)
    p.Age = initial and random01(rnd) * p.Life * 0.9 or 0
    p.Alpha = 0
    p.Twinkle = random01(rnd) * TAU
    p.Tint = self:_pickTint(0.25, 0.25)
end

-- Stream: glittering ribbon crossing the screen; Both runs two opposing lanes.
function Sim:_spawnStream(initial)
    local p = self:_acquire()
    if not p then return end
    local rnd = self.Random
    local heading = self:_heading()
    local z = self:_depth()
    local roll = random01(rnd)
    local kind = roll < 0.04 and "Bokeh" or (roll < 0.12 and "Star" or "Speck")
    local speed = 0.05 + 0.07 * z
    p.Kind, p.Depth, p.Phase = kind, z, heading
    p.LaneY = self.FlowDirection == "Both" and (heading > 0 and 0.4 or 0.6) or 0.5
    p.Offset = (random01(rnd) + random01(rnd) - 1) * 0.2
    p.Life = 1.12 / speed
    p.Age = initial and random01(rnd) * p.Life * 0.95 or 0
    p.X = (heading > 0 and -0.06 or 1.06) + heading * speed * p.Age
    p.Y = p.LaneY + p.Offset
    p.VX, p.VY = heading * speed, 0
    if kind == "Bokeh" then
        p.Size, p.Base = 0.018 + 0.03 * z, 0.14 + 0.2 * z
    elseif kind == "Star" then
        p.Size, p.Base = 0.007 + 0.009 * z, 0.7 + 0.3 * z
    else
        p.Size, p.Base = 0.0025 + 0.004 * z, 0.3 + 0.6 * z
    end
    p.Alpha = 0
    p.Twinkle = random01(rnd) * TAU
    p.Tint = self:_pickTint(0.08, 0.3)
end

-- Nebula: near-still starfield; stars fade in, twinkle, fade out elsewhere. Some warm, some cool.
function Sim:_spawnNebula(initial)
    local p = self:_acquire()
    if not p then return end
    local rnd = self.Random
    local heading = self:_heading()
    local star = random01(rnd) < 0.14
    local z = star and (0.6 + 0.4 * random01(rnd)) or self:_depth()
    p.Kind, p.Depth, p.Phase = star and "Star" or "Speck", z, heading
    p.X, p.Y = random01(rnd), random01(rnd)
    p.VX = heading * (0.0015 + 0.006 * z)
    p.VY = (random01(rnd) - 0.5) * 0.002
    if star then
        p.Size, p.Base = 0.007 + 0.01 * z, 0.65 + 0.3 * z
    else
        p.Size, p.Base = 0.0028 + 0.004 * z, 0.25 + 0.55 * z
    end
    p.Life = 10 + 14 * random01(rnd)
    p.Age = initial and random01(rnd) * p.Life * 0.9 or 0
    p.Alpha = 0
    p.Twinkle = random01(rnd) * TAU
    p.Tint = self:_pickTint(0.25, 0.3)
end

function Sim:Step(dt)
    if not self.Alive then return false end
    dt = finite(dt) and clamp(dt, 0, Sim.MAX_STEP) or 0
    if dt == 0 then return true end
    self.Clock = self.Clock + dt
    self.Pulse = 0.5 + 0.5 * math.sin(self.Clock * 0.6)

    local mode = self.Mode
    for i = 1, self.CountLimit do
        local p = self.Particles[i]
        if p and p.Active then
            p.Age = p.Age + dt
            if p.Age >= p.Life then
                self:_release(p)
            else
                p.X, p.Y = p.X + p.VX * dt, p.Y + p.VY * dt
                if mode == "Stream" then
                    -- Ribbon: lane + offset narrowing/widening with X, plus a travelling wave.
                    local envelope = 0.75 + 0.5 * math.sin(p.X * 3.3 + 1.2)
                    p.Y = p.LaneY + p.Offset * envelope
                        + 0.06 * math.sin(p.X * 6.8 + self.Clock * 0.55 + p.Phase * 1.7)
                else
                    -- Dust/Nebula wrap around the edges so density stays even.
                    if p.X > 1.06 then p.X = -0.06 elseif p.X < -0.06 then p.X = 1.06 end
                    if p.Y > 1.06 then p.Y = -0.06 elseif p.Y < -0.06 then p.Y = 1.06 end
                end
                p.X, p.Y = clamp(p.X, -0.12, 1.12), clamp(p.Y, -0.12, 1.12)
                local edge = math.min(2.5, p.Life * 0.3)
                local fadeIn = math.min(1, p.Age / edge)
                local fadeOut = math.min(1, (p.Life - p.Age) / edge)
                p.Alpha = clamp(p.Base * fadeIn * fadeOut, 0, 1)
            end
        end
    end

    local target, spawns = self:_target(), 0
    while self.ActiveCount < target and spawns < 3 do
        self:_spawn(false)
        spawns = spawns + 1
    end
    return true
end

function Sim:Degrade()
    self.CountLimit = math.max(8, math.floor(self.CountLimit * 0.65))
    for i = #self.Particles, self.CountLimit + 1, -1 do
        if self.Particles[i].Active then self:_release(self.Particles[i]) end
        self.Particles[i] = nil
    end
end

function Sim:Destroy()
    if not self.Alive then return end
    self.Alive = false
    for i = 1, #self.Particles do self:_release(self.Particles[i]) end
    self.Particles = {}
    self.ActiveCount = 0
end

return Sim
