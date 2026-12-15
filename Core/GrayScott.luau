-- Core/GrayScott: bounded 64x64 Gray-Scott reaction-diffusion simulation.
-- Uses the nine-point Karl Sims stencil and normalized diffusion coefficients from the
-- validated standalone Delta experiment. Deterministic seeds keep tests reproducible.
local GrayScott = {}
GrayScott.WIDTH = 64
GrayScott.HEIGHT = 64
GrayScott.MAX_CELLS = 4096
GrayScott.MAX_STEPS_PER_UPDATE = 6
GrayScott.Patterns = { "Fluid", "Coral", "Labyrinth", "Mitosis" }

local PRESETS = {
    Fluid = { Feed = 0.0367, Kill = 0.0649, DiffU = 1.0, DiffV = 0.5, Seed = 11 },
    Coral = { Feed = 0.0545, Kill = 0.0620, DiffU = 1.0, DiffV = 0.5, Seed = 23 },
    Labyrinth = { Feed = 0.0290, Kill = 0.0570, DiffU = 1.0, DiffV = 0.5, Seed = 37 },
    Mitosis = { Feed = 0.0367, Kill = 0.0649, DiffU = 1.0, DiffV = 0.5, Seed = 53 },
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
    width = math.floor(clamp(tonumber(width) or GrayScott.WIDTH, 16, 64))
    height = math.floor(clamp(tonumber(height) or GrayScott.HEIGHT, 12, 64))
    local count = width * height
    local u, v = table.create(count, 1), table.create(count, 0)
    local nextU, nextV = table.create(count, 1), table.create(count, 0)
    local preset = PRESETS[pattern]
    local function index(x, y)
        return (wrap(y, height) - 1) * width + wrap(x, width)
    end

    -- Five separated 7x7 seed patches, matching Claude's tested setup.
    -- Mitosis uses a 3x3 array of smaller patches to encourage repeated splitting.
    local centers
    if pattern == "Mitosis" then
        centers = {
            { 0.25, 0.25, 2 }, { 0.50, 0.25, 2 }, { 0.75, 0.25, 2 },
            { 0.25, 0.50, 2 }, { 0.50, 0.50, 2 }, { 0.75, 0.50, 2 },
            { 0.25, 0.75, 2 }, { 0.50, 0.75, 2 }, { 0.75, 0.75, 2 },
        }
    else
        centers = {
            { 0.20, 0.20, 3 }, { 0.75, 0.25, 3 }, { 0.48, 0.50, 3 },
            { 0.25, 0.78, 3 }, { 0.78, 0.76, 3 },
        }
    end
    for _, center in ipairs(centers) do
        local cx = math.floor(center[1] * width + 0.5)
        local cy = math.floor(center[2] * height + 0.5)
        local radius = center[3]
        for dy = -radius, radius do
            for dx = -radius, radius do
                if dx * dx + dy * dy <= radius * radius then
                    local i = index(cx + dx, cy + dy)
                    u[i], v[i] = 0.5, 1
                end
            end
        end
    end
    -- A small deterministic background perturbation avoids a perfectly uniform field.
    for y = 1, height do
        for x = 1, width do
            local i = index(x, y)
            if v[i] == 0 then u[i] = 0.995 + hash(x, y, preset.Seed) * 0.005 end
        end
    end
    local xm, xp, ym, yp = {}, {}, {}, {}
    for x = 1, width do
        xm[x] = x == 1 and width or x - 1
        xp[x] = x == width and 1 or x + 1
    end
    for y = 1, height do
        ym[y] = y == 1 and height or y - 1
        yp[y] = y == height and 1 or y + 1
    end
    local self = {
        Pattern = pattern, Width = width, Height = height, U = u, V = v,
        NextU = nextU, NextV = nextV, Feed = preset.Feed, Kill = preset.Kill,
        DiffU = preset.DiffU, DiffV = preset.DiffV, StepCount = 0, Alive = true,
        _index = index, _xm = xm, _xp = xp, _ym = ym, _yp = yp,
    }
    return setmetatable(self, { __index = GrayScott })
end

function GrayScott:Step(steps)
    if not self.Alive then return false end
    steps = math.floor(clamp(tonumber(steps) or 1, 1, GrayScott.MAX_STEPS_PER_UPDATE))
    local w, h = self.Width, self.Height
    local u, v, nu, nv = self.U, self.V, self.NextU, self.NextV
    local feed, kill, du, dv = self.Feed, self.Kill, self.DiffU, self.DiffV
    -- Precomputed wrapped neighbours, as in Claude's standalone implementation.
    local xm, xp, ym, yp = self._xm, self._xp, self._ym, self._yp
    for _ = 1, steps do
        for y = 1, h do
            local row = (y - 1) * w
            local rowUp = (ym[y] - 1) * w
            local rowDown = (yp[y] - 1) * w
            for x = 1, w do
                local i = row + x
                local left, right = xm[x], xp[x]
                local uc, vc = u[i], v[i]
                local lapU = -uc
                    + 0.2 * (u[row + left] + u[row + right] + u[rowUp + x] + u[rowDown + x])
                    + 0.05 * (u[rowUp + left] + u[rowUp + right] + u[rowDown + left] + u[rowDown + right])
                local lapV = -vc
                    + 0.2 * (v[row + left] + v[row + right] + v[rowUp + x] + v[rowDown + x])
                    + 0.05 * (v[rowUp + left] + v[rowUp + right] + v[rowDown + left] + v[rowDown + right])
                local uvv = uc * vc * vc
                nu[i] = clamp(uc + du * lapU - uvv + feed * (1 - uc), 0, 1)
                nv[i] = clamp(vc + dv * lapV + uvv - (feed + kill) * vc, 0, 1)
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
    x = math.floor(clamp(tonumber(x) or 1, 1, self.Width))
    y = math.floor(clamp(tonumber(y) or 1, 1, self.Height))
    radius = math.floor(clamp(tonumber(radius) or 3, 1, 6))
    strength = clamp(tonumber(strength) or 1, 0.05, 1)
    for oy = -radius, radius do
        for ox = -radius, radius do
            if ox * ox + oy * oy <= radius * radius then
                local i = self._index(x + ox, y + oy)
                self.V[i] = math.max(self.V[i], strength)
                self.U[i] = math.min(self.U[i], 0.5)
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
