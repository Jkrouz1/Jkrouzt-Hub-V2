-- UI/Topography: spectral terrain field.
--   * palette lookup table per style (anti-aliased contour lines + glow, no per-pixel Color3 objects)
--   * Random.new(seed) wave synthesis, time-sliced so a rebuild never freezes a frame
--   * atomic swap of terrain + EditableImage, adaptive frame pacing, drag-to-pan
--   * bounded FrameGrid fallback when EditableImage is unavailable
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local Topography = {}
local sin, cos, sqrt, abs, floor, exp, pi, min, max =
    math.sin, math.cos, math.sqrt, math.abs, math.floor, math.exp, math.pi, math.min, math.max

local function clamp(v, a, b)
    if v < a then return a end
    if v > b then return b end
    return v
end

local function onScreen(gui)
    local node = gui
    while node do
        if node:IsA("GuiObject") and not node.Visible then return false end
        if node:IsA("LayerCollector") then return node.Enabled and node.Parent ~= nil end
        node = node.Parent
    end
    return false
end

local NL, NB, DS = 96, 16, 8 -- palette: distance steps, tint buckets, distance steps per pixel
local WAVES = 22
local TIERS = { 60, 40, 30, 20, 15 }
local DENS = { 0.7, 1.0, 1.4 }

-- w = line half-width (px), glow/decay = soft halo, minor/major = brightness
local STYLES = {
    Lines = { lv = 1.1, bg = {5, 8, 12}, w = 0.55, glow = 0.12, decay = 0.45, minor = 1, major = 1, every = 5,
        col = function(t) return 40, 165, 235 end },
    Aurora = { lv = 1.8, bg = {18, 8, 48}, w = 0.5, glow = 0.25, decay = 0.5, minor = 0.55, major = 1, every = 5,
        col = function(t)
            if t < 0.5 then
                local k = t * 2
                return 90 + 70 * k, 130 - 55 * k, 255 - 20 * k
            end
            local k = (t - 0.5) * 2
            return 160 + 95 * k, 75 - 5 * k, 235 - 95 * k
        end },
    Neon = { lv = 0.9, bg = {4, 24, 128}, w = 1.3, glow = 0.35, decay = 0.3, minor = 0.85, major = 1, every = 4,
        col = function(t) return 100 + 20 * t, 235, 255 end },
    Caustic = { lv = 0.7, bg = {2, 9, 14}, w = 0.4, glow = 0.45, decay = 0.35, minor = 0.45, major = 1, every = 3,
        col = function(t) return 40 + 20 * t, 230, 210 - 20 * t end },
}
Topography.StyleNames = { "Lines", "Aurora", "Neon", "Caustic" }

-- pal[major][tint][distance], built once per style and shared by every mount
local function buildPalette(st)
    local pal = table.create(NB * NL * 2, 0)
    local o = 0
    for major = 0, 1 do
        local bri = (major == 1) and st.major or st.minor
        for b = 0, NB - 1 do
            local cr, cg, cb = st.col(b / (NB - 1))
            for k = 0, NL - 1 do
                local d = (k + 0.5) / DS
                local a = clamp(st.w + 0.5 - d, 0, 1)
                local gl = exp(-d * st.decay) * st.glow
                local I = clamp((a + gl * (1 - a)) * bri, 0, 1)
                local r = floor(clamp(st.bg[1] + (cr - st.bg[1]) * I, 0, 255) + 0.5)
                local g = floor(clamp(st.bg[2] + (cg - st.bg[2]) * I, 0, 255) + 0.5)
                local bl = floor(clamp(st.bg[3] + (cb - st.bg[3]) * I, 0, 255) + 0.5)
                o = o + 1
                pal[o] = r + g * 256 + bl * 65536 + 4278190080
            end
        end
    end
    return pal
end
for _, st in pairs(STYLES) do st.pal = buildPalette(st) end

local function snapResolution(value, maxResolution)
    local n = clamp(floor(tonumber(value) or 128), 64, maxResolution)
    if n % 32 ~= 0 then n = max(64, min(maxResolution, floor(n / 32 + 0.5) * 32)) end
    return n
end

function Topography.Mount(parent, jk, theme, scope, options)
    options = options or {}
    local services = jk.Services
    local AssetService = services and services.AssetService
    local UserInputService = services and services.UserInputService
    if not AssetService then
        local ok, service = pcall(function() return game:GetService("AssetService") end)
        if ok then AssetService = service end
    end
    if not UserInputService then
        local ok, service = pcall(function() return game:GetService("UserInputService") end)
        if ok then UserInputService = service end
    end
    local manager = EffectManager.Get(jk)
    local z = options.ZIndex or 1
    local settings = options.Settings or {}

    local styleName = ""
    pcall(function() styleName = jk.UI and jk.UI:GetStyle() or "" end)
    local maxResolution = options.Preview and 160 or (styleName == "Mobile" and 96 or 192)
    local N = snapResolution(settings.Resolution, maxResolution)

    local canvas = Components.New("Frame", {
        Name = "Topography", BackgroundColor3 = Color3.fromRGB(5, 8, 12), BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1), Active = false, ClipsDescendants = true, ZIndex = z, Parent = parent })
    local imageLabel = Components.New("ImageLabel", {
        Name = "SpectralTerrain", BackgroundTransparency = 1, BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1),
        ScaleType = Enum.ScaleType.Crop, -- keeps the square field undistorted on any aspect ratio
        Image = "", Active = options.Interactive == true, ZIndex = z + 1, Parent = canvas })
    local statusLabel = Components.New("TextLabel", {
        Name = "Status", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = "", TextSize = 14,
        Font = Enum.Font.Gotham, TextColor3 = Color3.new(1, 1, 1), Visible = false, ZIndex = z + 3, Parent = canvas })

    -- bounded fallback: a coarse grid of frames, used only when EditableImage cannot be used
    local grid, GRID, gridReady = {}, 18, false
    local function ensureGrid()
        if gridReady then return end
        for y = 1, GRID do
            grid[y] = {}
            for x = 1, GRID do
                grid[y][x] = Components.New("Frame", {
                    Name = "TerrainCell", BorderSizePixel = 0, BackgroundColor3 = Color3.fromRGB(5, 20, 35),
                    Size = UDim2.new(1 / GRID, 1, 1 / GRID, 1), Position = UDim2.fromScale((x - 1) / GRID, (y - 1) / GRID),
                    Active = false, ZIndex = z + 1, Parent = canvas })
            end
        end
        gridReady = true
    end
    local function setGridVisible(value)
        if not gridReady then return end
        for y = 1, GRID do for x = 1, GRID do grid[y][x].Visible = value end end
    end

    -- state
    local alive, ready = true, false
    local generation = 0
    local seed = tonumber(settings.Seed) or 11
    local image, pxBuffer, SZV
    local HA, HB, GAx, GAy, GBx, GBy, BK, XI
    local ox, oy = 0, 0
    local fails = 0
    local theta = (tonumber(settings.StartTheta) or math.random() * 6.28)
    local speedScale = clamp(tonumber(settings.Speed) or 0.2, 0, 1)
    local amplitude = clamp(tonumber(settings.Amplitude) or 1, 0.6, 1.8)
    local densIdx = clamp(floor(tonumber(settings.DensityIndex) or 2), 1, #DENS)
    local everyOverride = tonumber(settings.ContourDensity)
    if everyOverride then everyOverride = clamp(floor(everyOverride), 3, 9) end
    local styleKey = jk.State:Get("settings.ui.effects.topographyStyle")
    if not STYLES[styleKey] then styleKey = "Lines" end
    local style = STYLES[styleKey]
    local PAL = style.pal
    local tier, ema, calm = 3, 0.01, 0

    local effect
    local function notify()
        if type(options.OnInfo) == "function" then
            pcall(options.OnInfo, { Resolution = N, Rate = TIERS[tier], Density = DENS[densIdx], Seed = seed,
                Mode = image and "image" or "grid" })
        end
    end

    -- ===== terrain build: chunked, cancellable, swaps atomically =====
    local function build(n)
        generation = generation + 1
        local my = generation
        ready = false
        statusLabel.Text = "Generating..."
        statusLabel.Visible = true
        task.spawn(function()
            local last = os.clock()
            local function stop()
                if os.clock() - last > 0.010 then
                    task.wait()
                    last = os.clock()
                end
                return generation ~= my or not alive
            end
            local nn = n * n
            local TAU = 2 * pi / n
            local KMAX = max(5, floor(n / 14))
            local rng = Random.new(seed)
            local sx, cx = table.create(n, 0), table.create(n, 0)
            local sy, cy = table.create(n, 0), table.create(n, 0)

            local function field(out)
                local count = 0
                while count < WAVES do
                    local kx = rng:NextInteger(-KMAX, KMAX)
                    local ky = rng:NextInteger(0, KMAX)
                    local km = sqrt(kx * kx + ky * ky)
                    if km >= 2 and km <= KMAX then
                        count = count + 1
                        local amp = km ^ -1.15
                        local ph = rng:NextNumber() * 2 * pi
                        for x = 1, n do
                            local a = kx * (x - 1) * TAU + ph
                            sx[x] = sin(a); cx[x] = cos(a)
                        end
                        for y = 1, n do
                            local a = ky * (y - 1) * TAU
                            sy[y] = sin(a) * amp; cy[y] = cos(a) * amp
                        end
                        for y = 1, n do
                            local row = (y - 1) * n
                            local cyy, syy = cy[y], sy[y]
                            for x = 1, n do
                                out[row + x] = out[row + x] + sx[x] * cyy + cx[x] * syy
                            end
                            if y % 32 == 0 and stop() then return false end
                        end
                    end
                end
                local sum = 0
                for i = 1, nn do sum = sum + out[i] end
                local mean = sum / nn
                local var = 0
                for i = 1, nn do
                    local d = out[i] - mean
                    var = var + d * d
                end
                local inv = 1 / max(0.0001, sqrt(var / nn))
                for i = 1, nn do out[i] = (out[i] - mean) * inv end
                return true
            end

            local function grad(H, gx, gy)
                for y = 0, n - 1 do
                    local yo = y * n
                    local ym = ((y - 1) % n) * n
                    local yp = ((y + 1) % n) * n
                    for x = 0, n - 1 do
                        local xm = (x - 1) % n
                        local xp = (x + 1) % n
                        gx[yo + x + 1] = (H[yo + xp + 1] - H[yo + xm + 1]) * 0.5
                        gy[yo + x + 1] = (H[yp + x + 1] - H[ym + x + 1]) * 0.5
                    end
                    if y % 32 == 0 and stop() then return false end
                end
                return true
            end

            local A, B = table.create(nn, 0), table.create(nn, 0)
            if not field(A) then return end
            if not field(B) then return end
            local aX, aY = table.create(nn, 0), table.create(nn, 0)
            local bX, bY = table.create(nn, 0), table.create(nn, 0)
            if not grad(A, aX, aY) then return end
            if not grad(B, bX, bY) then return end

            -- screen-space tint bucket per pixel (index into palette)
            local bk = table.create(nn, 1)
            local invn = 1 / n
            for y = 0, n - 1 do
                for x = 0, n - 1 do
                    local t = clamp((x + y) * invn * 0.5, 0, 1)
                    bk[y * n + x + 1] = floor(t * (NB - 1) + 0.5) * NL + 1
                end
            end
            if stop() then return end

            -- try the EditableImage path; on failure keep running through the grid fallback
            local ni
            local okImg, created = pcall(function()
                return AssetService:CreateEditableImage({ Size = Vector2.new(n, n) })
            end)
            if okImg and created then
                -- A superseded generation must never attach an image to the live UI.
                if generation ~= my or not alive then
                    pcall(function() created:Destroy() end)
                    return
                end
                local attached = pcall(function() imageLabel.ImageContent = Content.fromObject(created) end)
                if attached then ni = created else pcall(function() created:Destroy() end) end
            end
            if generation ~= my or not alive then
                if ni then pcall(function() ni:Destroy() end) end
                return
            end

            -- swap everything in one go (no yields below)
            local old = image
            image = ni
            if old then pcall(function() old:Destroy() end) end
            N = n
            HA, HB = A, B
            GAx, GAy, GBx, GBy = aX, aY, bX, bY
            BK = bk
            XI = table.create(n, 0)
            ox, oy = 0, 0
            fails = 0
            if ni then
                pxBuffer = buffer.create(nn * 4)
                SZV = Vector2.new(n, n)
                imageLabel.Visible = true
                setGridVisible(false)
                statusLabel.Visible = false
            else
                pxBuffer, SZV = nil, nil
                imageLabel.Visible = false
                ensureGrid()
                setGridVisible(true)
                statusLabel.Text = "EditableImage unavailable (grid fallback)"
                statusLabel.Visible = true
            end
            ready = true
            notify()
            if effect and effect.StaticDrawn then effect.Paint() end
        end)
    end

    -- ===== render one frame into the pixel buffer =====
    local function renderPixels(t)
        local n = N
        local c, s = cos(t), sin(t)
        local lvk = style.lv * DENS[densIdx] * amplitude
        local every = everyOverride or style.every
        local pal, bk, xi, b = PAL, BK, XI, pxBuffer
        local fA, fB, gAx, gAy, gBx, gBy = HA, HB, GAx, GAy, GBx, GBy
        local MJ = NB * NL
        for x = 1, n do xi[x] = (x - 1 + ox) % n end
        local i, o = 0, 0
        for y = 0, n - 1 do
            local row = ((y + oy) % n) * n + 1
            for x = 1, n do
                local j = row + xi[x]
                local h = (fA[j] * c + fB[j] * s) * lvk
                local gx = gAx[j] * c + gBx[j] * s
                local gy = gAy[j] * c + gBy[j] * s
                local g = sqrt(gx * gx + gy * gy) * lvk + 0.003
                local nl = floor(h + 0.5)
                local k = floor(abs(h - nl) / g * 8)
                if k > NL - 1 then k = NL - 1 end
                i = i + 1
                local base = bk[i]
                if nl % every == 0 then base = base + MJ end
                buffer.writeu32(b, o, pal[base + k])
                o = o + 4
            end
        end
    end

    local function paintGrid(t)
        local n = N
        local c, s = cos(t), sin(t)
        local lvk = style.lv * DENS[densIdx] * amplitude
        local every = everyOverride or style.every
        local MJ = NB * NL
        for gy = 1, GRID do
            for gx = 1, GRID do
                local x = floor((gx - 0.5) / GRID * n)
                local y = floor((gy - 0.5) / GRID * n)
                local j = ((y + oy) % n) * n + ((x + ox) % n) + 1
                local h = (HA[j] * c + HB[j] * s) * lvk
                local dx = GAx[j] * c + GBx[j] * s
                local dy = GAy[j] * c + GBy[j] * s
                local g = sqrt(dx * dx + dy * dy) * lvk + 0.003
                local nl = floor(h + 0.5)
                local k = min(NL - 1, floor(abs(h - nl) / g * 8))
                local base = BK[y * n + x + 1]
                if nl % every == 0 then base = base + MJ end
                local v = PAL[base + k] % 16777216
                grid[gy][gx].BackgroundColor3 = Color3.fromRGB(v % 256, floor(v / 256) % 256, floor(v / 65536))
            end
        end
    end

    local function paint()
        if not ready then return 0 end
        local t0 = os.clock()
        if image and pxBuffer then
            renderPixels(theta)
            local ok = pcall(image.WritePixelsBuffer, image, Vector2.zero, SZV, pxBuffer)
            if not ok then
                fails = fails + 1
                if fails >= 3 then
                    -- the image path keeps failing: drop to the grid instead of freezing
                    pcall(function() image:Destroy() end)
                    image, pxBuffer = nil, nil
                    imageLabel.Visible = false
                    ensureGrid(); setGridVisible(true)
                    statusLabel.Text = "Image write failed (grid fallback)"
                    statusLabel.Visible = true
                    notify()
                end
                return 0
            end
            fails = 0
        elseif gridReady then
            paintGrid(theta)
        end
        return os.clock() - t0
    end

    effect = { Name = "Background:Topography", Rate = TIERS[tier], Paused = true, StaticDrawn = false }
    effect.Paint = paint
    effect.IsVisible = function() return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X > 8 end
    effect.Step = function(dt)
        theta = theta + clamp(dt or 0, 0, 0.1) * speedScale
        local cost = paint()
        if cost <= 0 then return end
        -- pacing: step down fast when slow, step up slowly when comfortably fast
        local interval = 1 / TIERS[tier]
        ema = ema * 0.9 + cost * 0.1
        if ema > interval * 0.55 and tier < #TIERS then
            tier = tier + 1; calm = 0
            effect.Rate = TIERS[tier]; notify()
        elseif tier > 1 and ema < (1 / TIERS[tier - 1]) * 0.4 then
            calm = calm + 1
            if calm > 180 then
                tier = tier - 1; calm = 0
                effect.Rate = TIERS[tier]; notify()
            end
        else
            calm = 0
        end
    end
    effect.Degrade = function()
        if tier < #TIERS then tier = tier + 1 end
        effect.Rate = TIERS[tier]
    end
    effect.ResetQuality = function() tier = 3; ema = 0.01; calm = 0; effect.Rate = TIERS[tier]; paint() end

    local handle = manager:Register(effect, scope)
    effect.Refresh = function(policy)
        local mode = Policy.BackgroundMode(policy, "Topography", options.Preview == true)
        canvas.Visible = mode ~= "off"
        effect.StaticDrawn = mode == "static"
        if mode == "static" then paint() end
        handle.SetPaused(mode ~= "animated")
    end

    scope:Subscribe(jk.State, "settings.ui.effects.topographyStyle", function(value)
        if STYLES[value] then
            styleKey, style, PAL = value, STYLES[value], STYLES[value].pal
            paint()
        end
    end)
    scope:Connect(canvas:GetPropertyChangedSignal("AbsoluteSize"), function() paint() end)

    -- ===== optional drag-to-pan (preview / interactive mounts only) =====
    if options.Interactive then
        local dragging, accX, accY = false, 0, 0
        local function isPointer(t) return t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch end
        scope:Connect(imageLabel.InputBegan, function(input)
            if isPointer(input.UserInputType) then dragging = true end
        end)
        scope:Connect(imageLabel.InputEnded, function(input)
            if isPointer(input.UserInputType) then dragging = false end
        end)
        scope:Connect(imageLabel.InputChanged, function(input)
            if not (dragging and ready) then return end
            local t = input.UserInputType
            if t ~= Enum.UserInputType.MouseMovement and t ~= Enum.UserInputType.Touch then return end
            local size = imageLabel.AbsoluteSize
            local scale = max(size.X, size.Y) / N
            if scale <= 0 then return end
            accX = accX + input.Delta.X / scale
            accY = accY + input.Delta.Y / scale
            local wx = accX >= 0 and floor(accX) or -floor(-accX)
            local wy = accY >= 0 and floor(accY) or -floor(-accY)
            accX, accY = accX - wx, accY - wy
            ox = (ox - wx) % N
            oy = (oy - wy) % N
            if effect.StaticDrawn then paint() end
        end)
    end

    local function update(nextSettings, colors)
        local rebuild = false
        if type(nextSettings) == "table" then
            local nextN = snapResolution(nextSettings.Resolution or N, maxResolution)
            if nextN ~= N then rebuild = true end
            speedScale = clamp(tonumber(nextSettings.Speed) or speedScale, 0, 1)
            amplitude = clamp(tonumber(nextSettings.Amplitude) or amplitude, 0.6, 1.8)
            if nextSettings.ContourDensity ~= nil then
                local v = tonumber(nextSettings.ContourDensity)
                everyOverride = v and clamp(floor(v), 3, 9) or nil
            end
            if nextSettings.DensityIndex then densIdx = clamp(floor(tonumber(nextSettings.DensityIndex) or densIdx), 1, #DENS) end
            if nextSettings.Seed and tonumber(nextSettings.Seed) ~= seed then seed = tonumber(nextSettings.Seed); rebuild = true end
            if rebuild then build(nextN) return end
        end
        notify()
        paint()
    end

    local function cycleDensity() densIdx = densIdx % #DENS + 1; notify(); paint() end
    local function newSeed() seed = seed + 1; build(N) end
    local function cycleResolution()
        local list = { 96, 128, 160 }
        local nextN = list[1]
        for idx, v in ipairs(list) do if v == N then nextN = list[idx % #list + 1] end end
        build(snapResolution(nextN, maxResolution))
    end

    scope:OnCleanup(function()
        alive = false
        generation = generation + 1
        if image then pcall(function() image:Destroy() end) end
        pcall(function() canvas:Destroy() end)
    end)

    build(N)
    effect.Refresh(manager:Policy())
    return { Canvas = canvas, Handle = handle, Update = update, CycleDensity = cycleDensity,
        NewSeed = newSeed, CycleResolution = cycleResolution }
end
return Topography
