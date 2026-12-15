-- UI/Mosaic: pooled geometric wallpaper renderer.
--   * Hex (3 rotated rects per cell), Crystal (45 degree diamonds), Bright / Dark (true squares)
--   * math.noise shading, per-mode background and transparency, Dark-mode twinkle
--   * tiles cover the WHOLE canvas while exact grid sizing enforces a hard logical-tile cap
--   * frames are pooled and reused across mode / size changes; resize is debounced
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local Mosaic = {}
Mosaic.ModeNames = { "Hex", "Crystal", "Bright", "Dark" }

local sqrt, floor, abs, sin, cos, max, min = math.sqrt, math.floor, math.abs, math.sin, math.cos, math.max, math.min
local SQRT3 = sqrt(3)
local rgb = Color3.fromRGB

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
local function grad(stops, v)
    v = clamp(v, 0, 1)
    for i = 2, #stops do
        if v <= stops[i][1] then
            local a, b = stops[i - 1], stops[i]
            return a[2]:Lerp(b[2], (v - a[1]) / (b[1] - a[1]))
        end
    end
    return stops[#stops][2]
end

local TILE_MAX = { Hex = 650, Crystal = 700, Bright = 1000, Dark = 1000 }
local BG = {
    Hex = rgb(235, 248, 255), Crystal = rgb(250, 253, 255),
    Bright = rgb(5, 20, 70), Dark = rgb(0, 0, 0),
}
local BASE_STOPS = {
    Hex = { {0, rgb(245, 251, 255)}, {0.35, rgb(160, 218, 242)}, {0.65, rgb(40, 180, 235)}, {1, rgb(25, 70, 170)} },
    Crystal = { {0, rgb(255, 255, 255)}, {0.40, rgb(190, 225, 255)}, {0.75, rgb(90, 160, 255)}, {1, rgb(25, 80, 245)} },
    Bright = { {0, rgb(2, 10, 60)}, {0.35, rgb(20, 90, 220)}, {0.65, rgb(50, 190, 255)}, {1, rgb(210, 245, 255)} },
    Dark = { {0, rgb(0, 0, 8)}, {0.40, rgb(0, 45, 130)}, {0.75, rgb(0, 110, 220)}, {1, rgb(20, 150, 255)} },
}
local TIERS = { 24, 16, 12, 8 } -- update rates the auto-pacer can use (top tier 24)

local function validMode(v) return v == "Hex" or v == "Crystal" or v == "Bright" or v == "Dark" end

-- returns color, transparency
local function shade(mode, stops, nx, ny, seed, t)
    local n = math.noise(nx * 5 + t * 0.35, ny * 5, t * 0.15)
    if mode == "Hex" then
        local v = ny * 1.15 + n * 0.9 + (seed - 0.5) * 0.35 - 0.05
        return grad(stops, v), 0
    elseif mode == "Crystal" then
        local v = ny * 1.25 - 0.15 + n * 0.5 + sin(t * 0.8 + nx * 6) * 0.05
        return grad(stops, v), 0.2 + seed * 0.35
    elseif mode == "Bright" then
        local cx = 0.45 + 0.25 * sin(t * 0.6)
        local cy = 0.45 + 0.2 * cos(t * 0.5)
        local d = sqrt((nx - cx) ^ 2 + ((ny - cy) * 0.7) ^ 2)
        local v = 1 - d * 1.7 + n * 0.5 + (seed - 0.5) * 0.12
        return grad(stops, v), 0
    end
    local base = (ny - 0.3) * 1.5
    local twinkle = sin(t * 2 + seed * 40) * 0.15
    local v = base * (0.35 + 0.65 * seed) + twinkle * clamp(base, 0, 1)
    return grad(stops, v), 0
end

function Mosaic.Mount(parent, jk, theme, scope, options)
    options = options or {}
    local manager = EffectManager.Get(jk)
    local z = options.ZIndex or 1
    local settings = options.Settings or {}

    local MODE = jk.State:Get("settings.ui.effects.mosaicMode")
    if not validMode(MODE) then MODE = "Hex" end
    if validMode(settings.Mode) then MODE = settings.Mode end

    local styleName = ""
    pcall(function() styleName = jk.UI and jk.UI:GetStyle() or "" end)
    local hubCap = (styleName == "Mobile") and 110 or 200 -- Hub mounts stay light; Preview uses the full budgets
    local tileLimit = tonumber(settings.TileLimit)
    local function modeLimit(mode)
        local cap = options.Preview and TILE_MAX[mode] or min(TILE_MAX[mode], hubCap)
        if tileLimit then cap = clamp(floor(tileLimit), 48, cap) end
        return cap
    end

    -- palettes (copied so a themed accent never mutates the shared base)
    local palettes = {}
    for name, stops in pairs(BASE_STOPS) do
        palettes[name] = {}
        for i, stop in ipairs(stops) do palettes[name][i] = { stop[1], stop[2] } end
    end
    local function applyThemeColors(colors)
        local accent = colors and colors.Accent
        if not accent or options.ThemeAccent ~= true then return end -- opt-in: the default keeps the built-in colors
        palettes.Hex[3][2] = accent
        palettes.Crystal[3][2] = accent
        palettes.Bright[2][2] = accent
        palettes.Dark[3][2] = accent
    end
    applyThemeColors(theme)

    local cellSize = clamp(tonumber(settings.CellSize) or 22 * clamp(tonumber(settings.CellScale) or 1, 0.7, 1.5), 10, 80)
    local speed = clamp(tonumber(settings.Speed) or 1, 0, 4)
    local opacity = clamp(tonumber(settings.Opacity) or 1, 0.05, 1)

    local canvas = Components.New("Frame", {
        Name = "Mosaic", BackgroundColor3 = BG[MODE], BackgroundTransparency = 1 - opacity, BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1), Active = false, ClipsDescendants = true, ZIndex = z, Parent = parent })

    -- frame pool: grows on demand, extra frames are hidden, nothing is destroyed on rebuild
    local parts, used = {}, 0
    local function place(w, h, x, y, rot)
        used = used + 1
        local f = parts[used]
        if not f then
            f = Components.New("Frame", {
                Name = "MosaicFacet", AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0,
                Active = false, Visible = false, ZIndex = z + 1, Parent = canvas })
            parts[used] = f
        end
        f.Size = UDim2.fromOffset(w, h)
        f.Position = UDim2.fromOffset(x, y)
        f.Rotation = rot or 0
        f.Visible = true
        return f
    end

    local tiles = {}
    local alive, dirty = true, true
    local clock = 0
    local tier, ema, calm = 1, 0.004, 0
    local effect

    local function notify()
        if type(options.OnInfo) == "function" then
            pcall(options.OnInfo, { Mode = MODE, Tiles = #tiles, Cell = cellSize, Rate = TIERS[tier], Speed = speed })
        end
    end

    local function build()
        local W, H = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
        if W < 10 or H < 10 then return false end
        tiles, used = {}, 0
        canvas.BackgroundColor3 = BG[MODE]

        local rng = Random.new(7)
        local hardLimit = modeLimit(MODE)
        local cell = max(cellSize, sqrt(W * H / hardLimit))

        -- Increase spacing until the exact grid dimensions fit the requested logical-tile cap.
        -- This preserves full-canvas coverage instead of truncating the final rows/columns.
        local function estimateTiles(candidate)
            if MODE == "Hex" then
                local s = candidate * 0.6
                local cols = math.ceil(W / (1.5 * s)) + 1
                local rows = math.ceil(H / (SQRT3 * s)) + 1
                return cols * rows
            elseif MODE == "Crystal" then
                local cols = math.ceil(W / candidate) + 1
                local rows = math.ceil(H / candidate) + 1
                return (cols + 1) * (rows + 1)
            end
            return math.ceil(W / candidate) * math.ceil(H / candidate)
        end
        local attempts = 0
        while estimateTiles(cell) > hardLimit and attempts < 128 do
            cell = cell * 1.04 + 0.01
            attempts = attempts + 1
        end
        -- Defensive final bound for extreme viewport dimensions.
        if estimateTiles(cell) > hardLimit then
            cell = max(cell, max(W, H) * 2)
        end

        if MODE == "Hex" then
            local s = cell * 0.6
            local ds = s * 0.94
            local colStep, rowStep = 1.5 * s, SQRT3 * s
            local cols = math.ceil(W / colStep) + 1
            local rows = math.ceil(H / rowStep) + 1
            for c = 0, cols - 1 do
                if #tiles >= hardLimit then break end
                for r = 0, rows - 1 do
                    if #tiles >= hardLimit then break end
                    local cx = c * colStep
                    local cy = r * rowStep + (c % 2) * rowStep / 2
                    tiles[#tiles + 1] = {
                        nx = cx / W, ny = cy / H, seed = rng:NextNumber(),
                        parts = {
                            place(ds, SQRT3 * ds, cx, cy, 0),
                            place(ds, SQRT3 * ds, cx, cy, 60),
                            place(ds, SQRT3 * ds, cx, cy, 120),
                        },
                    }
                end
            end
        elseif MODE == "Crystal" then
            local cols = math.ceil(W / cell) + 1
            local rows = math.ceil(H / cell) + 1
            for c = 0, cols do
                if #tiles >= hardLimit then break end
                for r = 0, rows do
                    if #tiles >= hardLimit then break end
                    local seed = rng:NextNumber()
                    local cx = c * cell + ((r % 2) * cell / 2)
                    local cy = r * cell * 0.6
                    local d = cell * (0.9 + seed * 0.9)
                    tiles[#tiles + 1] = { nx = cx / W, ny = cy / H, seed = seed, parts = { place(d, d, cx, cy, 45) } }
                end
            end
        else -- Bright / Dark: real squares
            local cols = math.ceil(W / cell)
            local rows = math.ceil(H / cell)
            for c = 0, cols - 1 do
                if #tiles >= hardLimit then break end
                for r = 0, rows - 1 do
                    if #tiles >= hardLimit then break end
                    local cx = c * cell + cell / 2
                    local cy = r * cell + cell / 2
                    tiles[#tiles + 1] = {
                        nx = cx / W, ny = cy / H, seed = rng:NextNumber(),
                        parts = { place(cell - 2, cell - 2, cx, cy, 0) },
                    }
                end
            end
        end
        for i = used + 1, #parts do parts[i].Visible = false end
        dirty = false
        notify()
        return true
    end

    -- returns the time spent shading (used by the pacer); building is not counted
    local function paint()
        if not alive then return 0 end
        if dirty or #tiles == 0 then
            if not build() then return 0 end
        end
        local t0 = os.clock()
        local stops = palettes[MODE]
        for _, tile in ipairs(tiles) do
            local col, tr = shade(MODE, stops, tile.nx, tile.ny, tile.seed, clock)
            tr = 1 - (1 - tr) * opacity
            for _, p in ipairs(tile.parts) do
                p.BackgroundColor3 = col
                p.BackgroundTransparency = tr
            end
        end
        return os.clock() - t0
    end

    effect = { Name = "Background:Mosaic", Rate = TIERS[tier], Paused = true, StaticDrawn = false }
    effect.IsVisible = function() return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X > 8 end
    effect.Step = function(dt)
        clock = clock + clamp(dt or 0, 0, 0.1) * speed
        local cost = paint()
        if cost <= 0 then return end
        -- pacing: slow the update rate when shading is expensive, speed back up when comfortably cheap
        local interval = 1 / TIERS[tier]
        ema = ema * 0.9 + cost * 0.1
        if ema > interval * 0.5 and tier < #TIERS then
            tier = tier + 1; calm = 0
            effect.Rate = TIERS[tier]; notify()
        elseif tier > 1 and ema < (1 / TIERS[tier - 1]) * 0.35 then
            calm = calm + 1
            if calm > 120 then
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
    effect.ResetQuality = function() tier = 1; ema = 0.004; calm = 0; effect.Rate = TIERS[tier]; paint() end

    local handle = manager:Register(effect, scope)
    effect.Refresh = function(policy)
        local mode = Policy.BackgroundMode(policy, "Mosaic", options.Preview == true)
        canvas.Visible = mode ~= "off"
        effect.StaticDrawn = mode == "static"
        if mode == "static" then paint() end
        handle.SetPaused(mode ~= "animated")
    end

    local function setMode(value)
        if not validMode(value) or MODE == value then return end
        MODE = value
        dirty = true
        paint()
    end
    scope:Subscribe(jk.State, "settings.ui.effects.mosaicMode", setMode)

    local function update(nextSettings, colors)
        if type(nextSettings) == "table" then
            if validMode(nextSettings.Mode) and nextSettings.Mode ~= MODE then MODE = nextSettings.Mode; dirty = true end
            local newCell = tonumber(nextSettings.CellSize)
            if not newCell and nextSettings.CellScale then newCell = 22 * clamp(tonumber(nextSettings.CellScale) or 1, 0.7, 1.5) end
            if newCell then
                newCell = clamp(newCell, 10, 80)
                if newCell ~= cellSize then cellSize = newCell; dirty = true end
            end
            speed = clamp(tonumber(nextSettings.Speed) or speed, 0, 4)
            opacity = clamp(tonumber(nextSettings.Opacity) or opacity, 0.05, 1)
            canvas.BackgroundTransparency = 1 - opacity
            if nextSettings.TileLimit ~= nil then tileLimit = tonumber(nextSettings.TileLimit); dirty = true end
        end
        applyThemeColors(colors)
        notify()
        paint()
    end

    -- resize is debounced so dragging a window edge does not rebuild every frame
    local resizeToken = 0
    scope:Connect(canvas:GetPropertyChangedSignal("AbsoluteSize"), function()
        resizeToken = resizeToken + 1
        local my = resizeToken
        task.delay(0.1, function()
            if my == resizeToken and alive then dirty = true; paint() end
        end)
    end)

    scope:OnCleanup(function()
        alive = false
        resizeToken = resizeToken + 1
        pcall(function() canvas:Destroy() end)
    end)

    effect.Refresh(manager:Policy())
    paint()
    task.defer(function() if alive and #tiles == 0 then dirty = true; paint() end end) -- first layout may not be ready yet
    return {
        Canvas = canvas, Handle = handle, Update = update,
        AdjustSize = function(delta) update({ CellSize = cellSize + delta }) end,
        AdjustSpeed = function(delta) update({ Speed = clamp(speed + delta, 0.25, 4) }) end,
        Reset = function() update({ Mode = "Hex", CellSize = 22, Speed = 1, Opacity = 1 }); jk.State:Set("settings.ui.effects.mosaicMode", "Hex") end,
    }
end
return Mosaic
