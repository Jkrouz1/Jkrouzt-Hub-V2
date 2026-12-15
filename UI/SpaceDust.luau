-- UI/SpaceDust: renderer for the renderer-independent space dust simulation.
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local Sim = ctx.Require("Core/SpaceDustSim")
local Dust = {}
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function onScreen(gui)
    local node = gui
    while node do
        if node:IsA("GuiObject") and not node.Visible then return false end
        if node:IsA("LayerCollector") then return node.Enabled and node.Parent ~= nil end
        node = node.Parent
    end
    return false
end

-- Per-kind flicker: Amp = how deep the dim goes, Speed = how fast it twinkles.
local FLICKER = {
    Speck = { Amp = 0.35, Speed = 1.6 },
    Star  = { Amp = 0.45, Speed = 3.2 },
    Bokeh = { Amp = 0.12, Speed = 0.7 },
}

function Dust.Mount(parent, jk, theme, scope, options)
    options = options or {}
    local STATE = "settings.ui.effects."
    -- New keys first, then the old flower keys so saved settings keep working.
    local function readMode()
        local value = jk.State:Get(STATE .. "dustMode")
        if value == nil then value = jk.State:Get(STATE .. "flowerMode") end
        return Sim.MigrateMode(value) or "Dust"
    end
    local function readDirection()
        local value = jk.State:Get(STATE .. "dustFlowDirection")
        if value == nil then value = jk.State:Get(STATE .. "flowerFlowDirection") end
        if value ~= "LeftToRight" and value ~= "RightToLeft" then return "Both" end
        return value
    end

    local mode, direction = readMode(), readDirection()
    local baseSettings = options.Settings or {}
    local count = math.floor(clamp(tonumber(baseSettings.Density) or (options.Preview and 48 or 72), 8, Sim.MAX_PARTICLES))
    local speedScale = clamp(tonumber(baseSettings.Speed) or 1, 0.25, 2)
    local opacity = clamp(tonumber(baseSettings.Opacity) or 0.78, 0.05, 1)
    local sim = Sim.new(mode, { Count = count, FlowDirection = direction })
    local canvas = Components.New("Frame", { Name = "SpaceDust", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1,1), ZIndex = options.ZIndex or 1, Active = false, Selectable = false, ClipsDescendants = true, Parent = parent })
    local halos, cores = {}, {}
    local base = theme.Accent or Color3.fromRGB(95, 160, 220)
    local soft = theme.AccentSoft or base:Lerp(theme.Background or theme.Surface, 0.45)
    local white = Color3.new(1, 1, 1)
    -- Index = Tint + 1: cool white-blue, theme accent, warm gold.
    local palette = {
        soft:Lerp(white, 0.65),
        base:Lerp(white, 0.3),
        Color3.fromRGB(255, 198, 150),
    }
    for i = 1, count do
        halos[i] = Components.New("Frame", {
            Name = "DustGlow", AnchorPoint = Vector2.new(0.5,0.5),
            Position = UDim2.fromScale(0.5,0.5), Size = UDim2.fromOffset(8,8),
            BackgroundColor3 = soft, BackgroundTransparency = 1, BorderSizePixel = 0,
            Visible = false, Active = false, Selectable = false, ZIndex = (options.ZIndex or 1) + 1, Parent = canvas,
        }, { Components.Corner(999) })
        cores[i] = Components.New("Frame", {
            Name = "DustCore", AnchorPoint = Vector2.new(0.5,0.5),
            Position = UDim2.fromScale(0.5,0.5), Size = UDim2.fromOffset(2,2),
            BackgroundColor3 = base, BackgroundTransparency = 1, BorderSizePixel = 0,
            Visible = false, Active = false, Selectable = false, ZIndex = (options.ZIndex or 1) + 2, Parent = canvas,
        }, { Components.Corner(999) })
    end
    local function paint()
        local width, height = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
        if width < 4 or height < 4 then return end
        local minDim = math.min(width, height)
        for i = 1, #halos do
            local p = sim.Particles[i]
            local halo, core = halos[i], cores[i]
            if not p then halo.Visible, core.Visible = false, false end
            if not halo then break end
            if p and p.Active and p.Alpha > 0.01 then
                local kind = FLICKER[p.Kind] and p.Kind or "Speck"
                local fl = FLICKER[kind]
                local flicker = 1 - fl.Amp * (0.5 + 0.5 * math.sin(sim.Clock * fl.Speed * (0.8 + p.Twinkle * 0.06) + p.Twinkle))
                local alpha = clamp(p.Alpha * flicker * opacity, 0, 0.95)
                local px = clamp(p.Size * minDim, 1, 44)
                local color = palette[p.Tint + 1] or palette[1]
                local position = UDim2.fromScale(p.X, p.Y)
                core.Visible = true
                core.Position = position
                core.BackgroundColor3 = color
                if kind == "Speck" then
                    -- Tiny mote: core only, no glow (cheapest path for most particles).
                    halo.Visible = false
                    core.Size = UDim2.fromOffset(px, px)
                    core.BackgroundTransparency = 1 - alpha
                elseif kind == "Star" then
                    -- Bright star: small hot core with a soft glow behind it.
                    local glow = px * 3.2 * (1 + (1 - flicker) * 0.3)
                    halo.Visible = true
                    halo.Position = position
                    halo.Size = UDim2.fromOffset(glow, glow)
                    halo.BackgroundColor3 = color:Lerp(soft, 0.35)
                    halo.BackgroundTransparency = 1 - alpha * 0.28
                    local coreSize = math.max(1.5, px)
                    core.Size = UDim2.fromOffset(coreSize, coreSize)
                    core.BackgroundTransparency = 1 - alpha
                else
                    -- Bokeh: large faint disc with a slightly brighter inner disc (lens look).
                    halo.Visible = true
                    halo.Position = position
                    halo.Size = UDim2.fromOffset(px, px)
                    halo.BackgroundColor3 = color
                    halo.BackgroundTransparency = 1 - alpha * 0.5
                    core.Size = UDim2.fromOffset(px * 0.72, px * 0.72)
                    core.BackgroundTransparency = 1 - alpha * 0.35
                end
            else
                halo.Visible, core.Visible = false, false
            end
        end
    end
    local effect = { Name = "Background:Space Dust", Rate = options.Preview and 12 or 20, Paused = true, StaticDrawn = false, IsVisible = function() return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X > 8 end }
    effect.Step = function(dt) sim:Step(dt * speedScale); paint() end
    effect.Degrade = function() sim:Degrade(); effect.Rate = 10 end
    local manager = EffectManager.Get(jk)
    local handle = manager:Register(effect, scope)
    local function apply(policy)
        local modeState = Policy.BackgroundMode(policy, "Space Dust", options.Preview == true)
        canvas.Visible = modeState ~= "off"
        effect.StaticDrawn = modeState == "static"
        if modeState == "static" then paint() end
        handle.SetPaused(modeState ~= "animated")
    end
    effect.Refresh = apply
    local function rebuild(nextMode, nextDirection)
        nextMode = Sim.MigrateMode(nextMode) or mode
        if nextDirection ~= "Both" and nextDirection ~= "LeftToRight" and nextDirection ~= "RightToLeft" then nextDirection = "Both" end
        mode, direction = nextMode, nextDirection
        sim:Destroy()
        sim = Sim.new(mode, { Count = count, FlowDirection = direction })
        paint()
    end
    local function onMode(value) rebuild(value, direction) end
    local function onDirection(value) rebuild(mode, value) end
    effect.ResetQuality = function() rebuild(mode, direction); effect.Rate = options.Preview and 12 or 20 end
    scope:Subscribe(jk.State, STATE .. "dustMode", onMode)
    scope:Subscribe(jk.State, STATE .. "dustFlowDirection", onDirection)
    -- Legacy keys, so an unchanged settings screen still drives the effect.
    scope:Subscribe(jk.State, STATE .. "flowerMode", onMode)
    scope:Subscribe(jk.State, STATE .. "flowerFlowDirection", onDirection)
    scope:Connect(canvas:GetPropertyChangedSignal("AbsoluteSize"), paint)
    scope:OnCleanup(function()
        sim:Destroy()
        for _, item in ipairs(halos) do pcall(function() item:Destroy() end) end
        for _, item in ipairs(cores) do pcall(function() item:Destroy() end) end
        pcall(function() canvas:Destroy() end)
    end)
    local function update(nextSettings, colors)
        if type(nextSettings) == "table" then
            if nextSettings.Mode then onMode(nextSettings.Mode) end
            if nextSettings.FlowDirection then onDirection(nextSettings.FlowDirection) end
            local requestedCount = math.floor(clamp(tonumber(nextSettings.Density) or count, 8, Sim.MAX_PARTICLES))
            speedScale = clamp(tonumber(nextSettings.Speed) or speedScale, 0.25, 2)
            opacity = clamp(tonumber(nextSettings.Opacity) or opacity, 0.05, 1)
            if requestedCount ~= count then
                count = requestedCount
                rebuild(mode, direction)
            end
        end
        if colors and colors.Accent then
            for _, item in ipairs(halos) do item.BackgroundColor3 = colors.Accent end
            for _, item in ipairs(cores) do item.BackgroundColor3 = colors.Accent end
        end
        paint()
    end
    apply(manager:Policy()); paint()
    return { Canvas = canvas, Handle = handle, Simulation = sim, Mode = mode, Update = update }
end
return Dust
