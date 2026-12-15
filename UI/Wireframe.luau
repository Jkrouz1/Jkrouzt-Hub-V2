-- UI/Wireframe: pooled 3D wave visualizer.
--   * five distinct geometries: Silk surface, Helix strands, Bubble sphere, Fluid ribbons, Pulse bars
--   * simulated beat energy, depth fade, glow dots, per-palette backdrop gradient, drag-to-orbit
--   * line / dot frames are pooled (grown on demand, extras hidden); no private render loop
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local Wireframe = {}
Wireframe.ModeNames = { "Silk", "Helix", "Bubble", "Fluid", "Pulse" }
Wireframe.PaletteNames = { "Ocean", "Aurora", "Ember", "Mono" }

local clamp, sin, cos, floor, max, min, sqrt, abs, exp = math.clamp, math.sin, math.cos, math.floor, math.max, math.min, math.sqrt, math.abs, math.exp
local PI = math.pi
local CAM = 22 -- camera distance
local QUALITIES = { 0.5, 0.75, 1 }
local TIERS = { 60, 40, 30, 20, 15 } -- update rates the auto-pacer can use (up to every frame)

-- name, deep, bright, backdrop top, backdrop bottom (original palettes)
local PALETTES = {
    Ocean = { Color3.fromRGB(30, 60, 220), Color3.fromRGB(0, 255, 230), Color3.fromRGB(4, 10, 36), Color3.fromRGB(0, 0, 10) },
    Aurora = { Color3.fromRGB(110, 50, 230), Color3.fromRGB(90, 255, 160), Color3.fromRGB(10, 5, 35), Color3.fromRGB(0, 8, 12) },
    Ember = { Color3.fromRGB(200, 30, 50), Color3.fromRGB(255, 220, 90), Color3.fromRGB(30, 5, 10), Color3.fromRGB(5, 0, 0) },
    Mono = { Color3.fromRGB(90, 90, 90), Color3.fromRGB(255, 255, 255), Color3.fromRGB(18, 18, 22), Color3.fromRGB(0, 0, 0) },
}

local function onScreen(gui)
    local node = gui
    while node do
        if node:IsA("GuiObject") and not node.Visible then return false end
        if node:IsA("LayerCollector") then return node.Enabled and node.Parent ~= nil end
        node = node.Parent
    end
    return false
end
local function validMode(v) return v == "Silk" or v == "Helix" or v == "Bubble" or v == "Fluid" or v == "Pulse" end

function Wireframe.Mount(parent, jk, theme, scope, options)
    options = options or {}
    local services = jk.Services
    local UserInputService = services and services.UserInputService
    if not UserInputService then
        local ok, service = pcall(function() return game:GetService("UserInputService") end)
        if ok then UserInputService = service end
    end
    local manager = EffectManager.Get(jk)
    local z = options.ZIndex or 1
    local settings = options.Settings or {}

    local styleName = ""
    pcall(function() styleName = jk.UI and jk.UI:GetStyle() or "" end)

    -- ===== settings / state (declared before any function that reads them) =====
    local qualityIdx
    do
        local q = tonumber(settings.Quality)
        if not q and tonumber(settings.Detail) then q = clamp(tonumber(settings.Detail), 0.5, 1) end
        if not q then q = options.Preview and 1 or (styleName == "Mobile" and 0.5 or 0.75) end
        qualityIdx = 3
        for i, v in ipairs(QUALITIES) do if q <= v + 0.001 then qualityIdx = i break end end
    end
    local configuredQuality = qualityIdx
    local quality = QUALITIES[qualityIdx]
    local speed = clamp(tonumber(settings.Speed) or 1, 0.05, 2)
    local amplitude = clamp(tonumber(settings.Amplitude) or 1, 0.1, 1.5)
    local opacity = clamp(tonumber(settings.Opacity) or 1, 0.05, 1)

    local mode = jk.State:Get("settings.ui.effects.wireframeMode")
    if not validMode(mode) then mode = "Silk" end
    local paletteName = jk.State:Get("settings.ui.effects.wireframePalette")
    if not PALETTES[paletteName] then paletteName = "Ocean" end
    local deepC, brightC = PALETTES.Ocean[1], PALETTES.Ocean[2]
    local themeDeep, themeBright = theme and theme.Accent, theme and (theme.AccentSoft or theme.Accent)

    local clock = os.clock() % 1000
    local energy = 0
    local userYaw, userPitch, dragging = 0, 0, false
    local alive = true
    local tier, ema, calm = 3, 0.004, 0
    local effect

    -- ===== canvas (+ optional backdrop gradient) =====
    local canvas = Components.New("Frame", {
        Name = "Wireframe", BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = options.Backdrop and 0 or 1,
        BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Active = options.Interactive == true,
        ClipsDescendants = true, ZIndex = z, Parent = parent })
    local backdrop
    if options.Backdrop then
        backdrop = Instance.new("UIGradient")
        backdrop.Rotation = 90
        backdrop.Parent = canvas
    end
    local function applyPalette(name)
        local p = PALETTES[name]
        if not p then return end
        paletteName = name
        deepC, brightC = p[1], p[2]
        if name == "Ocean" and options.ThemeAccent == true and themeDeep then deepC, brightC = themeDeep, themeBright end
        if backdrop then backdrop.Color = ColorSequence.new(p[3], p[4]) end
    end
    applyPalette(paletteName)

    -- ===== draw pools =====
    local lines, dots = {}, {}
    local usedL, usedD, prevL, prevD = 0, 0, 0, 0

    local function line(x1, y1, x2, y2, c, tr, th)
        usedL = usedL + 1
        local f = lines[usedL]
        if not f then
            f = Components.New("Frame", { Name = "WireSegment", AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0,
                Active = false, ZIndex = z + 1, Parent = canvas })
            lines[usedL] = f
        end
        local dx, dy = x2 - x1, y2 - y1
        f.Visible = true
        f.Position = UDim2.fromOffset((x1 + x2) / 2, (y1 + y2) / 2)
        f.Size = UDim2.fromOffset(sqrt(dx * dx + dy * dy) + 1, th)
        f.Rotation = math.deg(math.atan2(dy, dx))
        f.BackgroundColor3 = c
        f.BackgroundTransparency = 1 - (1 - tr) * opacity
    end

    local function dot(x, y, s, c, tr)
        usedD = usedD + 1
        local f = dots[usedD]
        if not f then
            f = Components.New("Frame", { Name = "WireGlow", AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0,
                Active = false, ZIndex = z + 2, Parent = canvas })
            Instance.new("UICorner", f).CornerRadius = UDim.new(1, 0)
            dots[usedD] = f
        end
        f.Visible = true
        f.Position = UDim2.fromOffset(x, y)
        f.Size = UDim2.fromOffset(s, s)
        f.BackgroundColor3 = c
        f.BackgroundTransparency = 1 - (1 - tr) * opacity
    end

    -- ===== 3D projection =====
    local cx, cy, SC = 0, 0, 1
    local cyw, syw, cpt, spt = 1, 0, 1, 0
    local function project(x, y, zz)
        local x1 = x * cyw - zz * syw
        local z1 = x * syw + zz * cyw
        local y2 = y * cpt - z1 * spt
        local z2 = max(y * spt + z1 * cpt + CAM, 1)
        local k = SC / z2
        return cx + x1 * k, cy - y2 * k, CAM / z2
    end
    local function col(m) return deepC:Lerp(brightC, clamp(m, 0, 1)) end
    local function fade(tr, rel) return clamp(tr + (1 - rel) * 0.6, 0, 0.98) end
    local WHITE = Color3.new(1, 1, 1)

    -- ===== MODE: SILK =====
    local ax, ay, am, ar = {}, {}, {}, {}
    local function silk(t, e)
        local L = max(10, floor(24 * quality))
        local P = max(24, floor(54 * quality))
        local amp = 0.7 + e * 1.2
        for i = 1, L do
            local v = (i / L) * 2 - 1
            for j = 1, P do
                local u = (j / P) * 2 - 1
                local h = (sin(u * 3 + t * 0.8 + v * 1.5) * 0.5
                    + sin(u * 5 - t * 1.2 + v * 3) * 0.2
                    + cos(v * 2.5 + t * 0.6) * 0.3) * amp
                local x = u * 11
                local y = h * 3.5
                local zz = v * 6 + sin(u * 2 + t) * 1.5 + sin(v * 3 + t * 0.7) * h
                local sx, sy, rel = project(x, y, zz)
                ax[j], ay[j], ar[j] = sx, sy, rel
                am[j] = clamp((h / amp + 0.8) / 1.6, 0, 1)
            end
            for j = 1, P - 1 do
                local m = am[j]
                line(ax[j], ay[j], ax[j + 1], ay[j + 1], col(m), fade(0.7 - m * 0.5, ar[j]), 1.3 + m * 1.2)
                if j % 7 == 0 and m > 0.78 then
                    dot(ax[j], ay[j], 9 * ar[j], brightC, 0.8)
                    dot(ax[j], ay[j], 3.5 * ar[j] + 1, WHITE, 0.2)
                end
            end
        end
    end

    -- ===== MODE: HELIX =====
    local S0x, S0y, S1x, S1y = {}, {}, {}, {}
    local function helix(t, e)
        local N = max(40, floor(100 * quality))
        local rad = 3 + e * 1.6
        for s = 0, 3 do
            local outer = s >= 2
            local ph = (s % 2) * PI
            local r0 = outer and rad * 1.7 or rad
            local px, py
            for j = 0, N do
                local u = j / N
                local a = u * 3 * 2 * PI + t * 1.6 + ph + (outer and 0.8 or 0)
                local r = r0 + sin(u * 9 - t * 2.2) * 0.5 * (0.5 + e)
                local x = (u - 0.5) * 22
                local sx, sy, rel = project(x, cos(a) * r, sin(a) * r)
                local m = (sin(a) + 1) / 2
                if px then
                    line(px, py, sx, sy, col(m), fade(outer and 0.7 or 0.15, rel), outer and 1.2 or 3)
                end
                if not outer and j % 3 == 0 then
                    dot(sx, sy, (5 + 4 * m) * rel, brightC, fade(0.1, rel))
                    dot(sx, sy, (14 + 6 * m) * rel, brightC, 0.88)
                end
                px, py = sx, sy
                if s == 0 then S0x[j], S0y[j] = sx, sy
                elseif s == 1 then S1x[j], S1y[j] = sx, sy end
            end
        end
        for j = 0, N, 2 do
            line(S0x[j], S0y[j], S1x[j], S1y[j], col(0.5), 0.78, 1)
        end
    end

    -- ===== MODE: BUBBLE =====
    local gx, gy, gm, gr = {}, {}, {}, {}
    local function bubble(t, e)
        local R = max(8, floor(16 * quality))
        local S = max(16, floor(40 * quality))
        local r0 = 4.2 + e * 1.4
        local W = S + 1
        for i = 0, R do
            local phi = i / R * PI
            for j = 0, S do
                local th = j / S * 2 * PI
                local d = sin(th * 3 + t * 2) * cos(phi * 3 - t * 1.5) * 0.6
                    + sin(phi * 6 + t * 1.2) * 0.5 * e
                local r = r0 + d
                local sp = sin(phi)
                local sx, sy, rel = project(r * sp * cos(th), r * cos(phi), r * sp * sin(th))
                local k = i * W + j + 1
                gx[k], gy[k], gr[k] = sx, sy, rel
                gm[k] = clamp((d / 0.9 + 1) / 2, 0, 1)
            end
        end
        for i = 0, R do
            for j = 0, S - 1 do
                local k = i * W + j + 1
                line(gx[k], gy[k], gx[k + 1], gy[k + 1], col(gm[k]), fade(0.6 - gm[k] * 0.3, gr[k]), 1.2)
            end
        end
        for i = 0, R - 1 do
            for j = 0, S - 1, 2 do
                local k = i * W + j + 1
                line(gx[k], gy[k], gx[k + W], gy[k + W], col(gm[k]), fade(0.75, gr[k]), 1)
            end
        end
        for b = 1, 10 do
            local a = t * 0.5 + b * 0.63
            local dist = 7.5 + sin(b * 1.7 + t) * 1.5
            local sx, sy, rel = project(cos(a) * dist, sin(b * 2.1 + t * 0.8) * 3.5, sin(a) * dist)
            dot(sx, sy, (12 + (b % 4) * 6) * rel, brightC, fade(0.78, rel))
            dot(sx, sy, 3 * rel + 1, WHITE, 0.2)
        end
    end

    -- ===== MODE: FLUID (ribbons + particles) =====
    local function fluid(t, e)
        local N = max(30, floor(80 * quality))
        local amp = 1.2 + e * 2
        for l = 1, 6 do
            local zl = (l - 3.5) * 1.5
            local px, py
            for j = 0, N do
                local u = j / N * 2 - 1
                local x = u * 12
                local y = sin(u * 2.6 + t * 0.9 + l * 0.6) * amp
                    + sin(u * 6 - t * 1.4 + l) * 0.25 * amp
                local zz = zl + cos(u * 2.2 + t * 0.6 + l * 0.9) * 1.6
                local sx, sy, rel = project(x, y, zz)
                local m = (sin(u * 3 + t + l) + 1) / 2
                if px then
                    line(px, py, sx, sy, col(m), fade(0.55, rel), 1)
                end
                if j % 2 == 0 then
                    dot(sx, sy, (1.5 + 3 * m) * rel + 1, col(0.5 + m * 0.5), fade(0.15 + (1 - m) * 0.4, rel))
                end
                if j % 11 == 0 then
                    dot(sx, sy, 16 * rel, col(m), fade(0.86, rel))
                end
                px, py = sx, sy
            end
        end
        for i = 1, floor(40 * quality) do
            local x = ((i * 7.3 + t * 0.5) % 24) - 12
            local y = sin(i * 3.1 + t * 0.7) * 4
            local zz = cos(i * 5.3) * 4
            local sx, sy, rel = project(x, y, zz)
            dot(sx, sy, (1 + (i % 3)) * rel + 1, brightC, fade(0.3, rel))
        end
    end

    -- ===== MODE: PULSE (soundwave bars) =====
    local function pulse(t, e)
        local B = max(24, floor(72 * quality))
        local ox, oy = project(0, 0, 0)
        dot(ox, oy, 80 + e * 220, brightC, 0.9)
        dot(ox, oy, 30 + e * 90, brightC, 0.8)
        for i = 0, B do
            local u = i / B * 2 - 1
            local env = exp(-u * u * 2.5)
            local n = 0.35 + 0.65 * abs(sin(i * 1.7 + t * 7) * cos(i * 0.9 - t * 3.1))
            local h = (0.25 + e * 5) * env * n + 0.08
            local x = u * 11
            local x1, y1, rel = project(x, h, 0)
            local x2, y2 = project(x, -h, 0)
            local m = clamp(h / 4, 0, 1)
            line(x1, y1, x2, y2, col(0.4 + m * 0.6), fade(0.88, rel), 9 * rel)
            line(x1, y1, x2, y2, col(0.4 + m * 0.6), fade(0.1, rel), 3 * rel)
            dot(x1, y1, 5 * rel, WHITE, 0.2)
            dot(x2, y2, 5 * rel, WHITE, 0.2)
        end
        local N = max(30, floor(70 * quality))
        for w = 1, 3 do
            local px, py
            for j = 0, N do
                local u = j / N * 2 - 1
                local env = exp(-u * u * 0.8)
                local y = sin(u * 5 + t * 2 + w * 2) * (0.8 + e * 1.5) * env
                local sx, sy, rel = project(u * 11, y, (w - 2) * 1.5)
                if px then
                    line(px, py, sx, sy, col(0.6 + w * 0.13), fade(w == 2 and 0.05 or 0.5, rel), w == 2 and 2 or 1)
                end
                if w ~= 2 and j % 3 == 0 then
                    dot(sx, sy, 3 * rel + 1, brightC, fade(0.3, rel))
                end
                px, py = sx, sy
            end
        end
    end

    local drawers = { Silk = silk, Helix = helix, Bubble = bubble, Fluid = fluid, Pulse = pulse }

    local function notify()
        if type(options.OnInfo) == "function" then
            pcall(options.OnInfo, { Mode = mode, Palette = paletteName, Quality = quality, Rate = TIERS[tier], Frames = usedL + usedD })
        end
    end

    -- ===== one frame =====
    local function paint()
        if not alive then return 0 end
        local size = canvas.AbsoluteSize
        if size.X < 8 or size.Y < 8 then return 0 end
        local t0 = os.clock()
        cx, cy = size.X / 2, size.Y * 0.45
        SC = min(size.X, size.Y * 1.5) * 0.95
        local yaw = userYaw + sin(clock * 0.2) * 0.35
        local pit = 0.45 + userPitch
        cyw, syw = cos(yaw), sin(yaw)
        cpt, spt = cos(pit), sin(pit)

        usedL, usedD = 0, 0
        drawers[mode](clock, clamp(energy * amplitude, 0, 1.6))
        for i = usedL + 1, prevL do lines[i].Visible = false end
        for i = usedD + 1, prevD do dots[i].Visible = false end
        prevL, prevD = usedL, usedD
        return os.clock() - t0
    end

    effect = { Name = "Background:Wireframe", Rate = TIERS[tier], Paused = true, StaticDrawn = false }
    effect.IsVisible = function() return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X > 8 end
    effect.Step = function(dt)
        dt = clamp(dt or 0, 0, 0.1)
        clock = clock + dt * speed
        -- simulated beat (no audio asset needed), smoothed independently of the frame rate
        local target = 0.35 + 0.25 * sin(clock * 2.1) + 0.2 * max(0, sin(clock * 5.3)) * abs(sin(clock * 0.7))
        energy = energy + (target - energy) * (1 - 0.85 ^ (dt * 60))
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
        if qualityIdx > 1 then qualityIdx = qualityIdx - 1; quality = QUALITIES[qualityIdx] end
    end
    effect.ResetQuality = function()
        qualityIdx = configuredQuality; quality = QUALITIES[qualityIdx]
        tier = 3; ema = 0.004; calm = 0; effect.Rate = TIERS[tier]
        paint()
    end

    local handle = manager:Register(effect, scope)
    effect.Refresh = function(policy)
        local visibilityMode = Policy.BackgroundMode(policy, "Wireframe", options.Preview == true)
        canvas.Visible = visibilityMode ~= "off"
        effect.StaticDrawn = visibilityMode == "static"
        if visibilityMode == "static" then paint() end
        handle.SetPaused(visibilityMode ~= "animated")
    end

    local function setMode(value)
        if validMode(value) and value ~= mode then mode = value; notify(); paint() end
    end
    local function setPalette(value)
        if PALETTES[value] then applyPalette(value); notify(); paint() end
    end
    scope:Subscribe(jk.State, "settings.ui.effects.wireframeMode", setMode)
    scope:Subscribe(jk.State, "settings.ui.effects.wireframePalette", setPalette)

    local function setQuality(idx)
        qualityIdx = clamp(idx, 1, #QUALITIES)
        configuredQuality = qualityIdx
        quality = QUALITIES[qualityIdx]
        notify()
        paint()
    end

    local function update(nextSettings, colors)
        if type(nextSettings) == "table" then
            amplitude = clamp(tonumber(nextSettings.Amplitude) or amplitude, 0.1, 1.5)
            speed = clamp(tonumber(nextSettings.Speed) or speed, 0.05, 2)
            opacity = clamp(tonumber(nextSettings.Opacity) or opacity, 0.05, 1)
            local q = tonumber(nextSettings.Quality) or (tonumber(nextSettings.Detail) and clamp(tonumber(nextSettings.Detail), 0.5, 1))
            if q then
                local idx = 3
                for i, v in ipairs(QUALITIES) do if q <= v + 0.001 then idx = i break end end
                qualityIdx = idx; configuredQuality = idx; quality = QUALITIES[idx]
            end
        end
        if colors and colors.Accent then
            themeDeep, themeBright = colors.Accent, colors.AccentSoft or colors.Accent
            applyPalette(paletteName)
        end
        notify()
        paint()
    end

    -- ===== drag to orbit (interactive mounts only; global listeners are tied to the scope) =====
    if options.Interactive then
        local function isPointer(t) return t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch end
        scope:Connect(canvas.InputBegan, function(input)
            if isPointer(input.UserInputType) then dragging = true end
        end)
        scope:Connect(UserInputService.InputEnded, function(input)
            if isPointer(input.UserInputType) then dragging = false end
        end)
        scope:Connect(UserInputService.InputChanged, function(input)
            if not dragging then return end
            local t = input.UserInputType
            if t ~= Enum.UserInputType.MouseMovement and t ~= Enum.UserInputType.Touch then return end
            userYaw = userYaw + input.Delta.X * 0.008
            userPitch = clamp(userPitch + input.Delta.Y * 0.006, -0.5, 0.7)
            if effect.StaticDrawn then paint() end
        end)
    end

    scope:Connect(canvas:GetPropertyChangedSignal("AbsoluteSize"), function()
        if effect.StaticDrawn then paint() end
    end)
    scope:OnCleanup(function()
        alive = false
        pcall(function() canvas:Destroy() end)
    end)

    effect.Refresh(manager:Policy())
    paint()
    task.defer(function() if alive and effect.StaticDrawn then paint() end end) -- first layout may not be ready yet
    return {
        Canvas = canvas, Handle = handle, Update = update,
        CycleQuality = function() setQuality(qualityIdx % #QUALITIES + 1) end,
        ResetOrbit = function() userYaw, userPitch = 0, 0; paint() end,
    }
end
return Wireframe
