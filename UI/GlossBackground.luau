-- UI/GlossBackground: layered glass-light background (bokeh orbs, glass bubbles, hexagons, dot-matrix tiles,
-- rain beads and light dust) over a soft ambient haze.
--   Shape: Mixed | Orb | Ring | Hexagon | Rounded | Droplet | Speck   (stored as a 1-7 index)
--   Mood:  Theme | Ocean | Neon | Nebula | Mint | Night | Rain         (stored as a 1-7 index)
--   Haze:  strength of the ambient glow behind the shapes (0 = none)
--   Dust:  number of tiny drifting light specks (0-40)
-- Textures are white-on-transparent PNGs tinted at runtime. When a texture cannot be resolved the shape falls back to a
-- native Frame (rounded body + rim), so the background never depends on executor asset support.
-- Animated lights drift gently; static lights are not rewritten on animation ticks. All updates are scheduled by
-- UI/EffectManager, so hidden windows and reduced-motion mode do not run a private loop.
local ctx = ...
local Components = ctx.Require("UI/Components")
local AssetResolver = ctx.Require("UI/AssetResolver")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")

local Gloss = {}
local MAX_ORBS, MAX_DUST, MAX_HAZE = 32, 40, 6
local DEFAULTS = { Density = 28, AnimatedCount = 18, Speed = 0.085, Opacity = 0.78, Glow = 0.92, Shape = 1, Mood = 1, Haze = 0.55, Dust = 22 }
local SHAPES = { "Mixed", "Orb", "Ring", "Hexagon", "Rounded", "Droplet", "Speck" }
local MOODS = { "Theme", "Ocean", "Neon", "Nebula", "Mint", "Night", "Rain" }
-- Mixed draws from the glass shapes only (weighted); Speck is its own explicit choice because the Dust layer already covers it.
local MIXED_KINDS = { "Orb", "Orb", "Orb", "Ring", "Ring", "Ring", "Hexagon", "Hexagon", "Rounded", "Rounded", "Droplet", "Droplet", "Droplet" }
local TEXTURES = {
    Orb = "UI/Effects/bokeh-orb.png", Ring = "UI/Effects/bokeh-ring.png", Hexagon = "UI/Effects/bokeh-hex.png",
    Rounded = "UI/Effects/bokeh-tile.png", Droplet = "UI/Effects/bokeh-drop.png", Speck = "UI/Effects/bokeh-orb.png",
}
local HAZE_TEXTURE = "UI/Effects/bokeh-haze.png"

local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end
local WHITE = Color3.new(1, 1, 1)
local MOOD_COLORS = {
    Ocean = { rgb(36, 110, 230), rgb(70, 150, 255), rgb(120, 185, 255), rgb(30, 80, 190), rgb(170, 210, 255) },
    Neon = { rgb(0, 190, 255), rgb(20, 230, 255), rgb(0, 160, 235), rgb(90, 245, 255), rgb(40, 205, 245) },
    Nebula = { rgb(60, 90, 230), rgb(130, 70, 230), rgb(220, 90, 235), rgb(70, 150, 255), rgb(255, 170, 120) },
    Mint = { rgb(110, 235, 200), rgb(80, 215, 190), rgb(60, 190, 200), rgb(150, 245, 225), rgb(100, 225, 215) },
    Night = { rgb(255, 225, 190), rgb(255, 240, 215), rgb(60, 150, 255), rgb(30, 100, 220), rgb(255, 205, 160) },
    Rain = { rgb(235, 240, 250), rgb(200, 210, 225), rgb(150, 165, 190), rgb(245, 247, 252), rgb(120, 135, 165) },
}

local function clamp(value, low, high)
    value = tonumber(value) or low
    if value ~= value or value == math.huge or value == -math.huge then value = low end
    return math.max(low, math.min(high, value))
end

-- Accepts a 1-based index (what ThemeStore persists) or a choice name; anything else falls back to the default index.
local function normalizeChoice(value, list, default)
    if type(value) == "string" then
        for index, name in ipairs(list) do
            if name == value then return index end
        end
        return default
    end
    local number = tonumber(value)
    if not number or number ~= number then return default end
    return math.floor(clamp(number, 1, #list) + 0.5)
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

local function hash(index, salt)
    local value = math.sin(index * 127.1 + salt * 311.7) * 43758.5453
    return value - math.floor(value)
end

local function buildPalette(moodIndex, accent)
    local mood = MOODS[moodIndex]
    if MOOD_COLORS[mood] then return MOOD_COLORS[mood] end
    return {
        accent:Lerp(WHITE, 0.24), rgb(42, 151, 255), rgb(40, 218, 238), rgb(67, 205, 190), rgb(255, 202, 164), WHITE,
    }
end

function Gloss.Mount(parent, jk, theme, scope, options)
    options = options or {}
    local z = options.ZIndex or 1
    local preview = options.Preview == true
    local source = type(options.Settings) == "table" and options.Settings or {}
    local function pick(key, low, high)
        if source[key] == nil then return DEFAULTS[key] end
        return clamp(source[key], low, high)
    end
    local settings = {
        Density = math.floor(pick("Density", 8, MAX_ORBS)),
        AnimatedCount = math.floor(pick("AnimatedCount", 0, MAX_ORBS)),
        Speed = pick("Speed", 0.02, 0.35),
        Opacity = pick("Opacity", 0.15, 0.95),
        Glow = pick("Glow", 0.25, 1),
        Shape = normalizeChoice(source.Shape, SHAPES, DEFAULTS.Shape),
        Mood = normalizeChoice(source.Mood, MOODS, DEFAULTS.Mood),
        Haze = pick("Haze", 0, 1),
        Dust = math.floor(pick("Dust", 0, MAX_DUST) + 0.5),
    }
    if preview then
        settings.Density = math.min(settings.Density, 24)
        settings.AnimatedCount = math.min(settings.AnimatedCount, 12)
        settings.Dust = math.min(settings.Dust, 20)
    end

    local manager = EffectManager.Get(jk)
    local canvas = Components.New("Frame", {
        Name = "GlossBackground", BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0, 0),
        ZIndex = z, Active = false, Selectable = false, ClipsDescendants = true, Parent = parent,
    })
    local accent = theme.Accent or rgb(116, 159, 255)
    local palette = buildPalette(settings.Mood, accent)
    local textureOk = {}
    for _, path in pairs(TEXTURES) do
        if textureOk[path] == nil then textureOk[path] = AssetResolver.Resolve(path) ~= nil end
    end
    local hazeOk = AssetResolver.Resolve(HAZE_TEXTURE) ~= nil
    local qualityScale, qualityAnimatedLimit, qualityDustLimit, clock = 1, nil, nil, 0

    local function inert(props)
        props.BorderSizePixel = 0; props.Active = false; props.Selectable = false
        return props
    end

    -- ---------------------------------------------------------------- ambient haze (behind everything)
    local hazes = {}
    if hazeOk then
        for index = 1, MAX_HAZE do
            local image = Components.New("ImageLabel", inert({
                Name = "GlossHaze", BackgroundTransparency = 1, Image = "", ImageTransparency = 1,
                ScaleType = Enum.ScaleType.Stretch, AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(120, 120),
                Visible = false, ZIndex = z + 1, Parent = canvas,
            }))
            AssetResolver.Apply(image, HAZE_TEXTURE, 1)
            hazes[index] = {
                Image = image,
                X = 0.1 + hash(index, 21) * 0.8, Y = 0.08 + hash(index, 22) * 0.84,
                Size = 0.7 + hash(index, 23) * 0.8, Phase = hash(index, 24) * math.pi * 2,
                Rate = 0.12 + hash(index, 25) * 0.2, Tint = math.floor(hash(index, 26) * 5) + 1,
                Alpha = 0.55 + hash(index, 27) * 0.45,
            }
        end
    end

    -- ---------------------------------------------------------------- shapes
    local orbs = {}
    for index = 1, MAX_ORBS do
        local image = Components.New("ImageLabel", inert({
            Name = "GlossOrb", BackgroundTransparency = 1, Image = "", ImageTransparency = 1,
            ScaleType = Enum.ScaleType.Stretch, AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(48, 48),
            Visible = false, ZIndex = z + 2, Parent = canvas,
        }))
        -- Native fallback body (used only when the kind's texture is unavailable): rounded fill, rim and glint.
        local corner = Components.Corner(999)
        local stroke = Components.Stroke(WHITE, 1, 1)
        local glint = Components.New("Frame", inert({
            Name = "GlossGlint", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0.14),
            Size = UDim2.fromScale(0.42, 0.22), BackgroundColor3 = WHITE, BackgroundTransparency = 1,
            Visible = false, ZIndex = z + 4,
        }), { Components.Corner(999) })
        local shape = Components.New("Frame", inert({
            Name = "GlossShape", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.fromOffset(48, 48), BackgroundColor3 = WHITE, BackgroundTransparency = 1,
            Visible = false, ZIndex = z + 2, Parent = canvas,
        }), { corner, stroke, glint })

        orbs[index] = {
            Image = image, Shape = shape, Corner = corner, Stroke = stroke, Glint = glint,
            Animated = index <= settings.AnimatedCount,
            Variant = math.floor(hash(index, 11) * #MIXED_KINDS) + 1,
            Kind = nil, TexturePath = nil,
            X = 0.08 + hash(index, 1) * 0.84,
            Y = 0.06 + hash(index, 2) * 0.88,
            Radius = 0.02 + (hash(index, 3) ^ 1.6) * 0.2,
            Phase = hash(index, 4) * math.pi * 2,
            DriftX = 0.010 + hash(index, 5) * 0.018,
            DriftY = 0.008 + hash(index, 6) * 0.015,
            Rate = 0.22 + hash(index, 7) * 0.34,
            Alpha = 0.5 + hash(index, 8) * 0.5,
            Tint = math.floor(hash(index, 9) * 5) + 1,
            Depth = 0.45 + hash(index, 10) * 0.55,
            Rot = hash(index, 12) * 360,
        }
    end

    -- ---------------------------------------------------------------- dust (tiny light specks)
    local dusts = {}
    for index = 1, MAX_DUST do
        local node
        if textureOk[TEXTURES.Speck] then
            node = Components.New("ImageLabel", inert({
                Name = "GlossDust", BackgroundTransparency = 1, Image = "", ImageTransparency = 1,
                ScaleType = Enum.ScaleType.Stretch, AnchorPoint = Vector2.new(0.5, 0.5),
                Size = UDim2.fromOffset(6, 6), Visible = false, ZIndex = z + 5, Parent = canvas,
            }))
            AssetResolver.Apply(node, TEXTURES.Speck, 1)
        else
            node = Components.New("Frame", inert({
                Name = "GlossDust", AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = WHITE,
                BackgroundTransparency = 1, Size = UDim2.fromOffset(4, 4), Visible = false, ZIndex = z + 5, Parent = canvas,
            }), { Components.Corner(999) })
        end
        dusts[index] = {
            Node = node, IsImage = node:IsA("ImageLabel"),
            X = hash(index, 31), Y = hash(index, 32), Size = 3 + (hash(index, 33) ^ 2) * 7,
            Phase = hash(index, 34) * math.pi * 2, Rate = 0.4 + hash(index, 35) * 0.9,
            Rise = 0.05 + hash(index, 36) * 0.12, Sway = 0.004 + hash(index, 37) * 0.01,
            Alpha = 0.4 + hash(index, 38) * 0.55, Tint = math.floor(hash(index, 39) * 5) + 1,
        }
    end

    -- ---------------------------------------------------------------- painting
    local function hideOrb(orb)
        orb.Image.Visible = false
        orb.Shape.Visible = false
    end

    -- Native fallback look for one kind.
    local function paintFallback(orb, kind, x, y, w, h, color, alpha)
        local radius, fill, edge, strokeOn, glintOn = 0.5, 1 - alpha * 0.3, 1 - alpha * 0.6, true, true
        if kind == "Orb" then
            fill, strokeOn = 1 - alpha * 0.34, false
        elseif kind == "Ring" then
            fill, edge = 1 - alpha * 0.12, 1 - alpha * 0.75
        elseif kind == "Hexagon" then
            radius, fill, edge = 0.3, 1 - alpha * 0.26, 1 - alpha * 0.6
        elseif kind == "Rounded" then
            radius, fill, edge = 0.22, 1 - alpha * 0.26, 1 - alpha * 0.5
        elseif kind == "Droplet" then
            fill, edge = 1 - alpha * 0.2, 1 - alpha * 0.55
        else -- Speck
            fill, strokeOn, glintOn = 1 - alpha, false, false
        end
        orb.Corner.CornerRadius = UDim.new(radius, 0)
        orb.Shape.Position = UDim2.fromScale(x, y)
        orb.Shape.Size = UDim2.fromOffset(w, h)
        orb.Shape.Rotation = kind == "Hexagon" and orb.Rot or 0
        orb.Shape.BackgroundColor3 = color
        orb.Shape.BackgroundTransparency = fill
        orb.Shape.Visible = true
        orb.Stroke.Enabled = strokeOn
        orb.Stroke.Color = color:Lerp(WHITE, 0.35)
        orb.Stroke.Transparency = edge
        orb.Glint.Visible = glintOn
        orb.Glint.BackgroundTransparency = 1 - alpha * 0.45
    end

    local function paintOrbs(forceStatic, minDim)
        local visibleCount = math.min(settings.Density, MAX_ORBS)
        local animatedCount = math.min(settings.AnimatedCount, visibleCount, qualityAnimatedLimit or MAX_ORBS)
        for index, orb in ipairs(orbs) do
            if index > visibleCount then
                if orb.WasVisible then hideOrb(orb) end
                orb.WasVisible, orb.Drawn, orb.WasAnimated = false, false, false
                continue
            end
            local kind = SHAPES[settings.Shape]
            if kind == "Mixed" then kind = MIXED_KINDS[orb.Variant] end
            orb.Animated = index <= animatedCount
            local needsDraw = forceStatic or not orb.Drawn or not orb.WasVisible
                or orb.Kind ~= kind or (orb.WasAnimated and not orb.Animated)
            orb.WasVisible = true
            if not orb.Animated and not needsDraw then
                continue -- static lights are genuinely untouched during animation ticks
            end
            orb.Kind = kind
            local phase = clock * orb.Rate + orb.Phase
            local x, y = orb.X, orb.Y
            if orb.Animated then
                x += math.sin(phase * 0.73) * orb.DriftX
                y += math.cos(phase * 0.61) * orb.DriftY
            end
            orb.WasAnimated = orb.Animated
            orb.Drawn = true

            local size = clamp(minDim * orb.Radius * (0.72 + orb.Depth * 0.52), 10, 260)
            local w, h = size, size
            local rotation = 0
            if kind == "Ring" then
                -- keep as-is: glass bubble
            elseif kind == "Hexagon" then
                w, h, rotation = size * 1.05, size * 1.05, orb.Rot
            elseif kind == "Rounded" then
                w, h = size * 0.92, size * 0.92
            elseif kind == "Droplet" then
                local bead = clamp(size * 0.42, 8, 44)
                w, h, rotation = bead, bead * 1.08, (orb.Rot % 40) - 20
            elseif kind == "Speck" then
                w = clamp(minDim * orb.Radius * 0.3, 3, 9)
                h = w
            end
            local pulse = orb.Animated and (0.93 + 0.07 * math.sin(phase * 0.8)) or 1
            local alpha = clamp(settings.Opacity * settings.Glow * orb.Alpha * pulse * qualityScale, 0.04, 0.94)
            local color = palette[((orb.Tint - 1) % #palette) + 1] or accent

            local path = TEXTURES[kind]
            if textureOk[path] then
                orb.Shape.Visible = false
                local image = orb.Image
                if orb.TexturePath ~= path then
                    AssetResolver.Apply(image, path, 1)
                    orb.TexturePath = path
                end
                image.Visible = true
                image.Position = UDim2.fromScale(x, y)
                image.Size = UDim2.fromOffset(w, h)
                image.Rotation = rotation
                image.ImageColor3 = color
                image.ImageTransparency = 1 - alpha
            else
                orb.Image.Visible = false
                paintFallback(orb, kind, x, y, w, h, color, alpha)
            end
        end
    end

    local function paintDust(forceStatic)
        local visibleCount = math.min(settings.Dust, MAX_DUST)
        local animatedCount = math.min(math.floor(visibleCount * 0.6), qualityDustLimit or MAX_DUST)
        for index, dust in ipairs(dusts) do
            if index > visibleCount then
                if dust.WasVisible then dust.Node.Visible = false end
                dust.WasVisible, dust.Drawn, dust.WasAnimated = false, false, false
                continue
            end
            local animated = index <= animatedCount
            local needsDraw = forceStatic or not dust.Drawn or not dust.WasVisible or (dust.WasAnimated and not animated)
            dust.WasVisible = true
            if not animated and not needsDraw then continue end
            dust.WasAnimated, dust.Drawn = animated, true
            local phase = clock * dust.Rate + dust.Phase
            local x, y = dust.X, dust.Y
            local twinkle = 1
            if animated then
                y = (dust.Y - clock * dust.Rise) % 1
                x += math.sin(phase * 0.9) * dust.Sway
                twinkle = 0.65 + 0.35 * math.sin(phase * 3)
            end
            local alpha = clamp(settings.Opacity * dust.Alpha * twinkle * qualityScale + 0.08, 0.05, 0.98)
            local color = (palette[((dust.Tint - 1) % #palette) + 1] or accent):Lerp(WHITE, 0.45)
            local node = dust.Node
            local size = dust.Size * (preview and 0.75 or 1)
            node.Position = UDim2.fromScale(x, y)
            node.Size = UDim2.fromOffset(size, size)
            if dust.IsImage then
                node.ImageColor3 = color
                node.ImageTransparency = 1 - alpha
            else
                node.BackgroundColor3 = color
                node.BackgroundTransparency = 1 - alpha * 0.9
            end
            node.Visible = true
        end
    end

    local function paintHaze(forceStatic, minDim, animated)
        if not hazeOk then return end
        local on = settings.Haze > 0.01
        for index, haze in ipairs(hazes) do
            if not on or index > (preview and 4 or MAX_HAZE) then
                haze.Image.Visible = false
                haze.Drawn = false
                continue
            end
            if haze.Drawn and not forceStatic and not animated then continue end
            haze.Drawn = true
            local phase = clock * haze.Rate + haze.Phase
            local x = haze.X + (animated and math.sin(phase * 0.6) * 0.035 or 0)
            local y = haze.Y + (animated and math.cos(phase * 0.5) * 0.03 or 0)
            local size = clamp(minDim * haze.Size * 1.1, 120, 900)
            local color = (palette[((haze.Tint - 1) % #palette) + 1] or accent)
            haze.Image.Position = UDim2.fromScale(x, y)
            haze.Image.Size = UDim2.fromOffset(size, size)
            haze.Image.ImageColor3 = color
            haze.Image.ImageTransparency = 1 - clamp(settings.Haze * haze.Alpha * 0.8 * qualityScale, 0, 0.9)
            haze.Image.Visible = true
        end
    end

    local mode = "static"
    local function paint(forceStatic)
        forceStatic = forceStatic == true
        local width, height = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
        if width < 8 or height < 8 then return end
        local minDim = math.min(width, height)
        paintHaze(forceStatic, minDim, mode == "animated" and not forceStatic)
        paintOrbs(forceStatic, minDim)
        paintDust(forceStatic)
    end

    local effect = {
        Name = "Background:Gloss", Rate = preview and 9 or 12,
        Paused = true, StaticDrawn = false,
        IsVisible = function()
            return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X > 8
        end,
    }
    effect.Step = function(dt)
        clock += math.min(tonumber(dt) or 0, 0.25) * settings.Speed
        paint(false)
    end
    effect.Degrade = function()
        qualityScale = 0.72
        qualityAnimatedLimit = math.floor(settings.Density * 0.55)
        qualityDustLimit = math.floor(settings.Dust * 0.4)
        effect.Rate = 8
        paint(true)
    end
    effect.ResetQuality = function()
        qualityScale, qualityAnimatedLimit, qualityDustLimit = 1, nil, nil
        effect.Rate = preview and 9 or 12
        paint(true)
    end
    local handle
    local function apply(policy)
        mode = Policy.BackgroundMode(policy, "Gloss", preview)
        canvas.Visible = mode ~= "off"
        effect.StaticDrawn = mode == "static"
        if mode == "static" then
            clock = 0
            paint(true)
        end
        handle.SetPaused(mode ~= "animated")
    end
    effect.Refresh = apply
    handle = manager:Register(effect, scope)
    scope:Connect(canvas:GetPropertyChangedSignal("AbsoluteSize"), function() paint(true) end)
    scope:OnCleanup(function() pcall(function() canvas:Destroy() end) end)

    local NUMERIC_LIMITS = {
        Density = { 8, MAX_ORBS }, AnimatedCount = { 0, MAX_ORBS }, Speed = { 0.02, 0.35 },
        Opacity = { 0.15, 0.95 }, Glow = { 0.25, 1 }, Haze = { 0, 1 }, Dust = { 0, MAX_DUST },
    }
    local function update(nextSettings, colors)
        if type(nextSettings) == "table" then
            for key, limits in pairs(NUMERIC_LIMITS) do
                if nextSettings[key] ~= nil then settings[key] = clamp(nextSettings[key], limits[1], limits[2]) end
            end
            settings.Density = math.floor(settings.Density)
            settings.AnimatedCount = math.floor(settings.AnimatedCount)
            settings.Dust = math.floor(settings.Dust + 0.5)
            if nextSettings.Shape ~= nil then settings.Shape = normalizeChoice(nextSettings.Shape, SHAPES, DEFAULTS.Shape) end
            if nextSettings.Mood ~= nil then settings.Mood = normalizeChoice(nextSettings.Mood, MOODS, DEFAULTS.Mood) end
            if preview then
                settings.Density = math.min(settings.Density, 24)
                settings.AnimatedCount = math.min(settings.AnimatedCount, 12)
                settings.Dust = math.min(settings.Dust, 20)
            end
        end
        if type(colors) == "table" and colors.Accent then accent = colors.Accent end
        palette = buildPalette(settings.Mood, accent)
        paint(true)
    end

    apply(manager:Policy())
    paint(true)
    return { Canvas = canvas, Handle = handle, Update = update, Orbs = orbs, Dusts = dusts, Hazes = hazes }
end

Gloss.SHAPES = SHAPES
Gloss.MOODS = MOODS
Gloss.DEFAULT_SHAPE = SHAPES[DEFAULTS.Shape]

return Gloss
