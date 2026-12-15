-- UI/FlowerBlocks: renderer for the renderer-independent DBD simulation.
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local Sim = ctx.Require("Core/FlowerBlocksSim")
local Flower = {}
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
function Flower.Mount(parent, jk, theme, scope, options)
    options = options or {}
    local mode = jk.State:Get("settings.ui.effects.flowerMode")
    if mode ~= "Flower" and mode ~= "Flowing" and mode ~= "Floating" then mode = "Flower" end
    local count = options.Preview and 36 or 28
    local direction = jk.State:Get("settings.ui.effects.flowerFlowDirection")
    if direction ~= "LeftToRight" and direction ~= "RightToLeft" then direction = "Both" end
    local sim = Sim.new(mode, { Count = count, FlowDirection = direction })
    local canvas = Components.New("Frame", { Name = "Fireflies", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1,1), ZIndex = options.ZIndex or 1, Active = false, Selectable = false, ClipsDescendants = true, Parent = parent })
    local halos, cores = {}, {}
    local base = theme.Accent or Color3.fromRGB(95, 160, 220)
    local soft = theme.AccentSoft or base:Lerp(theme.Background or theme.Surface, 0.45)
    for i = 1, count do
        halos[i] = Components.New("Frame", {
            Name = "FireflyGlow", AnchorPoint = Vector2.new(0.5,0.5),
            Position = UDim2.fromScale(0.5,0.5), Size = UDim2.fromOffset(8,8),
            BackgroundColor3 = soft, BackgroundTransparency = 1, BorderSizePixel = 0,
            Active = false, Selectable = false, ZIndex = (options.ZIndex or 1) + 1, Parent = canvas,
        }, { Components.Corner(999) })
        cores[i] = Components.New("Frame", {
            Name = "FireflyCore", AnchorPoint = Vector2.new(0.5,0.5),
            Position = UDim2.fromScale(0.5,0.5), Size = UDim2.fromOffset(3,3),
            BackgroundColor3 = base, BackgroundTransparency = 1, BorderSizePixel = 0,
            Active = false, Selectable = false, ZIndex = (options.ZIndex or 1) + 2, Parent = canvas,
        }, { Components.Corner(999) })
    end
    local function paint()
        local width, height = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
        if width < 4 or height < 4 then return end
        for i, p in ipairs(sim.Particles) do
            local halo, core = halos[i], cores[i]
            if p.Active then
                local size = clamp(p.Size * math.min(width,height), 2, 16)
                local flicker = 0.82 + 0.18 * math.sin(sim.Clock * (3.8 + p.Twinkle * 0.12) + p.Twinkle)
                local alpha = clamp(p.Alpha * flicker, 0, 0.92)
                local glowScale = 1 + (1 - flicker) * 0.32
                local position = UDim2.fromScale(clamp(p.X,0,1), clamp(p.Y,0,1))
                halo.Visible, core.Visible = true, true
                halo.Position, core.Position = position, position
                halo.Size = UDim2.fromOffset(size * 2.35 * glowScale, size * 2.35 * glowScale)
                core.Size = UDim2.fromOffset(math.max(2, size * 0.62), math.max(2, size * 0.62))
                halo.BackgroundColor3 = soft:Lerp(base, alpha * 0.55)
                halo.BackgroundTransparency = 1 - alpha * 0.34
                core.BackgroundColor3 = soft:Lerp(base, 0.35 + alpha * 0.65)
                core.BackgroundTransparency = 1 - alpha * 0.94
            else
                halo.Visible, core.Visible = false, false
            end
        end
    end
    local effect = { Name = "Background:Fireflies", Rate = options.Preview and 8 or 12, Paused = true, StaticDrawn = false, IsVisible = function() return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X > 8 end }
    effect.Step = function(dt) sim:Step(dt); paint() end
    effect.Degrade = function() sim:Degrade(); effect.Rate = 7 end
    local manager = EffectManager.Get(jk)
    local handle = manager:Register(effect, scope)
    local function apply(policy)
        local modeState = Policy.ConstellationMode(policy)
        canvas.Visible = modeState ~= "off"
        effect.StaticDrawn = modeState == "static"
        if modeState == "static" then paint() end
        handle.SetPaused(modeState ~= "animated")
    end
    effect.Refresh = apply
    local function rebuild(nextMode, nextDirection)
        if nextMode ~= "Flower" and nextMode ~= "Flowing" and nextMode ~= "Floating" then nextMode = mode end
        if nextDirection ~= "Both" and nextDirection ~= "LeftToRight" and nextDirection ~= "RightToLeft" then nextDirection = "Both" end
        mode, direction = nextMode, nextDirection
        sim:Destroy()
        sim = Sim.new(mode, { Count = count, FlowDirection = direction })
        paint()
    end
    scope:Subscribe(jk.State, "settings.ui.effects.flowerMode", function(value) rebuild(value, direction) end)
    scope:Subscribe(jk.State, "settings.ui.effects.flowerFlowDirection", function(value) rebuild(mode, value) end)
    scope:Connect(canvas:GetPropertyChangedSignal("AbsoluteSize"), paint)
    scope:OnCleanup(function()
        sim:Destroy()
        for _, item in ipairs(halos) do pcall(function() item:Destroy() end) end
        for _, item in ipairs(cores) do pcall(function() item:Destroy() end) end
        pcall(function() canvas:Destroy() end)
    end)
    apply(manager:Policy()); paint()
    return { Canvas = canvas, Handle = handle, Simulation = sim, Mode = mode }
end
return Flower
