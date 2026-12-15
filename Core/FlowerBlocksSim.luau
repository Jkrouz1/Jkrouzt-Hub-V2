-- Core/FlowerBlocksSim: bounded Discrete Bloom Dynamics (DBD) model.
-- Pure Lua/Luau common subset: no Roblox instances, services, or renderer dependencies.
-- Rendering is deliberately separate; this module only advances normalized block entities.
local Sim = {}
Sim.__index = Sim

Sim.Modes = { "Flower", "Flowing", "Floating" }
Sim.MAX_PARTICLES = 64
Sim.MAX_STEP = 0.1
Sim.DEFAULT_COUNT = 28
local TAU = math.pi * 2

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

local function makeParticle()
    return { X = 0.5, Y = 0.5, VX = 0, VY = 0, Size = 0.02, Alpha = 0, Age = 0, Life = 1, Active = false, Phase = 0, Twinkle = 0 }
end

function Sim.new(mode, options)
    options = options or {}
    local validMode = false
    for _, name in ipairs(Sim.Modes) do if mode == name then validMode = true end end
    if not validMode then mode = "Flower" end
    local random = options.Random or math.random
    local count = math.floor(clamp(tonumber(options.Count) or Sim.DEFAULT_COUNT, 8, Sim.MAX_PARTICLES))
    local self = setmetatable({
        Mode = mode, Particles = {}, CountLimit = count, ActiveCount = 0,
        Clock = 0, PulseClock = 0, Pulse = 0, Cycle = 0, Alive = true,
        Random = random, SpawnCursor = 1, CollisionCount = 0,
        FlowDirection = "Both",
    }, Sim)
    if options.FlowDirection == "LeftToRight" or options.FlowDirection == "RightToLeft" then
        self.FlowDirection = options.FlowDirection
    else
        self.FlowDirection = "Both"
    end
    for i = 1, count do self.Particles[i] = makeParticle() end
    if mode == "Flower" then
        self:_spawnFlowerCore()
    elseif mode == "Flowing" then
        for i = 1, math.min(8, count) do self:_spawnFlow(self:_nextFlowDirection()) end
    else
        for i = 1, math.min(10, count) do self:_spawnFloat(true) end
    end
    return self
end

function Sim:_acquire()
    if not self.Alive then return nil end
    for offset = 0, self.CountLimit - 1 do
        local index = ((self.SpawnCursor + offset - 1) % self.CountLimit) + 1
        local particle = self.Particles[index]
        if not particle.Active then
            self.SpawnCursor = index % self.CountLimit + 1
            particle.Active = true
            self.ActiveCount = self.ActiveCount + 1
            return particle
        end
    end
    return nil
end

function Sim:_spawnFlowerCore()
    local p = self:_acquire()
    if not p then return end
    p.X, p.Y, p.VX, p.VY = 0.5, 0.5, 0, 0
    p.Size, p.Alpha, p.Age, p.Life, p.Phase = 0.045, 0.9, 0, 999, 0
    p.Twinkle = random01(self.Random) * TAU
end

function Sim:_spawnFlower()
    local p = self:_acquire()
    if not p then return end
    local angle = random01(self.Random) * math.pi * 2
    local speed = 0.045 + random01(self.Random) * 0.07
    p.X, p.Y = 0.5, 0.5
    p.VX, p.VY = math.cos(angle) * speed, math.sin(angle) * speed
    p.Size = 0.012 + random01(self.Random) * 0.016
    p.Alpha, p.Age, p.Life, p.Phase = 0.9, 0, 1.2 + random01(self.Random) * 0.7, 1
    p.Twinkle = random01(self.Random) * TAU
end

function Sim:_nextFlowDirection()
    if self.FlowDirection == "LeftToRight" then return -1 end
    if self.FlowDirection == "RightToLeft" then return 1 end
    self.Cycle = self.Cycle + 1
    return self.Cycle % 2 == 0 and -1 or 1
end

function Sim:_spawnFlow(direction)
    local p = self:_acquire()
    if not p then return end
    local fromLeft = direction < 0
    p.X = fromLeft and -0.02 or 1.02
    p.Y = 0.28 + random01(self.Random) * 0.44
    p.VX = (fromLeft and 1 or -1) * (0.13 + random01(self.Random) * 0.08)
    p.VY = (random01(self.Random) - 0.5) * 0.035
    p.Size = 0.012 + random01(self.Random) * 0.014
    p.Alpha, p.Age, p.Life, p.Phase = 0.85, 0, 4.8, direction
    p.Twinkle = random01(self.Random) * TAU
end

function Sim:_spawnFloat(initial)
    local p = self:_acquire()
    if not p then return end
    p.X = 0.08 + random01(self.Random) * 0.84
    p.Y = initial and random01(self.Random) or 1.04
    p.VX = (random01(self.Random) - 0.5) * 0.035
    p.VY = -(0.045 + random01(self.Random) * 0.045)
    p.Size = 0.01 + random01(self.Random) * 0.018
    p.Alpha, p.Age, p.Life, p.Phase = 0.75, 0, 8 + random01(self.Random) * 3, 0
    p.Twinkle = random01(self.Random) * TAU
end

function Sim:_release(p)
    if p.Active then
        p.Active = false
        p.Alpha = 0
        self.ActiveCount = math.max(0, self.ActiveCount - 1)
    end
end

function Sim:Step(dt)
    if not self.Alive then return false end
    dt = finite(dt) and clamp(dt, 0, Sim.MAX_STEP) or 0
    if dt == 0 then return true end
    self.Clock = self.Clock + dt
    if self.Mode == "Flower" then
        self.PulseClock = self.PulseClock + dt
        self.Pulse = 0.5 + 0.5 * math.sin(self.Clock * 2.2)
        if self.PulseClock >= 0.48 then
            self.PulseClock = self.PulseClock - 0.48
            self.Cycle = self.Cycle + 1
            for _ = 1, 4 do self:_spawnFlower() end
        end
    elseif self.Mode == "Flowing" then
        self.Pulse = 0.5 + 0.5 * math.sin(self.Clock * 1.4)
    else
        self.Pulse = 0.5 + 0.5 * math.sin(self.Clock * 0.8)
    end

    local active = self.ActiveCount
    for i = 1, self.CountLimit do
        local p = self.Particles[i]
        if p.Active and p.Life < 100 then
            p.Age = p.Age + dt
            local progress = p.Age / p.Life
            if progress >= 1 then
                self:_release(p)
            else
                if self.Mode == "Flower" then
                    p.X, p.Y = p.X + p.VX * dt, p.Y + p.VY * dt
                    p.Size = p.Size * (1 + dt * 0.45)
                    p.Alpha = 0.9 * (1 - progress) * (0.75 + 0.25 * self.Pulse)
                elseif self.Mode == "Flowing" then
                    p.X, p.Y = p.X + p.VX * dt, p.Y + p.VY * dt
                    -- Deflect at the central collision band; direction changes are bounded and deterministic.
                    if math.abs(p.X - 0.5) < 0.035 and p.Phase ~= 0 then
                        p.VY = p.VY + (p.Y < 0.5 and -0.055 or 0.055)
                        p.Phase = 0
                        self.CollisionCount = self.CollisionCount + 1
                    end
                    p.Alpha = 0.85 * math.min(1, progress * 5) * math.min(1, (1 - progress) * 5)
                else
                    p.X, p.Y = p.X + p.VX * dt, p.Y + p.VY * dt
                    p.VY = p.VY * (1 + dt * 0.035)
                    p.Alpha = 0.75 * math.min(1, progress * 4) * math.min(1, (1 - progress) * 3)
                    if progress > 0.55 and p.Size < 0.035 and random01(self.Random) < dt * 0.7 then
                        p.Size = p.Size * 0.82
                    end
                end
                p.X, p.Y = clamp(p.X, -0.12, 1.12), clamp(p.Y, -0.12, 1.12)
            end
        end
    end

    if self.Mode == "Flowing" and self.ActiveCount < math.floor(self.CountLimit * 0.7) then
        self:_spawnFlow(self:_nextFlowDirection())
    elseif self.Mode == "Floating" and self.ActiveCount < math.floor(self.CountLimit * 0.65) then
        self:_spawnFloat(false)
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
