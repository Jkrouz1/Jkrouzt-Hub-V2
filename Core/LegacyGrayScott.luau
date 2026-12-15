-- Core/LegacyGrayScott: bounded 2D Gray-Scott reaction-diffusion simulation.
-- Fixed-size buffers, deterministic seeded initialization, no Instances or frame allocations.
local GrayScott = {}
GrayScott.WIDTH = 48
GrayScott.HEIGHT = 32
GrayScott.MAX_CELLS = 1536
GrayScott.MAX_STEPS_PER_UPDATE = 6
GrayScott.Patterns = { "Fluid", "Coral", "Labyrinth", "Mitosis" }

local PRESETS = {
    Fluid = { Feed = 0.0367, Kill = 0.0649, DiffU = 0.16, DiffV = 0.08, Seed = 11 },
    Coral = { Feed = 0.0545, Kill = 0.0620, DiffU = 0.16, DiffV = 0.08, Seed = 23 },
    Labyrinth = { Feed = 0.0290, Kill = 0.0570, DiffU = 0.16, DiffV = 0.08, Seed = 37 },
    Mitosis = { Feed = 0.0360, Kill = 0.0600, DiffU = 0.16, DiffV = 0.08, Seed = 53 },
}
GrayScott.Presets = PRESETS

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function wrap(v, limit) return (v - 1) % limit + 1 end
local function hash(x, y, seed)
    local n = math.sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
    return n - math.floor(n)
end

function GrayScott.new(pattern, width, height)
    pattern = PRESETS[pattern] and pattern or "Fluid"
    width = math.floor(clamp(tonumber(width) or GrayScott.WIDTH, 16, 48))
    height = math.floor(clamp(tonumber(height) or GrayScott.HEIGHT, 12, 32))
    local count = width * height
    local u, v, nextU, nextV = table.create(count, 1), table.create(count, 0), table.create(count, 1), table.create(count, 0)
    local preset = PRESETS[pattern]
    local seed = preset.Seed
    local function index(x, y) return (wrap(y, height) - 1) * width + wrap(x, width) end
    -- Seed small perturbations, not a single centered blob, to avoid an artificial focal point.
    for y = 1, height do
        for x = 1, width do
            local i = index(x, y)
            local n = hash(x, y, seed)
            local seedCell = n > (pattern == "Mitosis" and 0.955 or 0.975)
            if seedCell then
                u[i], v[i] = 0.50, 0.25 + hash(y, x, seed + 9) * 0.12
            elseif pattern == "Mitosis" and n > 0.91 then
                u[i], v[i] = 0.78, 0.08
            end
        end
    end
    local self = {
        Pattern = pattern, Width = width, Height = height, U = u, V = v,
        NextU = nextU, NextV = nextV, Feed = preset.Feed, Kill = preset.Kill,
        DiffU = preset.DiffU, DiffV = preset.DiffV, StepCount = 0, Alive = true,
        _index = index,
    }
    return setmetatable(self, { __index = GrayScott })
end

function GrayScott:Step(steps)
    if not self.Alive then return false end
    steps = math.floor(clamp(tonumber(steps) or 1, 1, GrayScott.MAX_STEPS_PER_UPDATE))
    local w, h, idx = self.Width, self.Height, self._index
    local u, v, nu, nv = self.U, self.V, self.NextU, self.NextV
    local feed, kill, du, dv = self.Feed, self.Kill, self.DiffU, self.DiffV
    for _ = 1, steps do
        for y = 1, h do
            for x = 1, w do
                local i = idx(x, y)
                local uc, vc = u[i], v[i]
                local lapU = -uc + 0.2 * (u[idx(x-1,y)] + u[idx(x+1,y)] + u[idx(x,y-1)] + u[idx(x,y+1)])
                    + 0.05 * (u[idx(x-1,y-1)] + u[idx(x+1,y-1)] + u[idx(x-1,y+1)] + u[idx(x+1,y+1)])
                local lapV = -vc + 0.2 * (v[idx(x-1,y)] + v[idx(x+1,y)] + v[idx(x,y-1)] + v[idx(x,y+1)])
                    + 0.05 * (v[idx(x-1,y-1)] + v[idx(x+1,y-1)] + v[idx(x-1,y+1)] + v[idx(x+1,y+1)])
                local reaction = uc * vc * vc
                nu[i] = clamp(uc + du * lapU - reaction + feed * (1 - uc), 0, 1)
                nv[i] = clamp(vc + dv * lapV + reaction - (kill + feed) * vc, 0, 1)
            end
        end
        u, nu = nu, u
        v, nv = nv, v
        self.U, self.NextU, self.V, self.NextV = u, nu, v, nv
        self.StepCount = self.StepCount + 1
    end
    return true
end

function GrayScott:Disturb(x, y, radius, strength)
    if not self.Alive then return false end
    x = math.floor(clamp(tonumber(x) or 0, 1, self.Width))
    y = math.floor(clamp(tonumber(y) or 0, 1, self.Height))
    radius = math.floor(clamp(tonumber(radius) or 2, 1, 5))
    strength = clamp(tonumber(strength) or 0.65, 0.05, 0.9)
    for oy = -radius, radius do
        for ox = -radius, radius do
            if ox * ox + oy * oy <= radius * radius then
                local i = self._index(x + ox, y + oy)
                self.V[i] = math.max(self.V[i], strength)
                self.U[i] = math.min(self.U[i], 1 - strength * 0.45)
            end
        end
    end
    return true
end

function GrayScott:GetField()
    return self.V
end

function GrayScott:Destroy()
    self.Alive = false
    self.U, self.V, self.NextU, self.NextV = {}, {}, {}, {}
end

return GrayScott
