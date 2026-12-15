-- UI/WavesBackground: selectable Helix, Orbit, Fan Flow and Drift ribbon systems.
-- Uses a bounded pool of thin GUI segments; no audio APIs or per-frame Instance allocation.
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local WavesMath = ctx.Require("Core/WavesMath")
local Waves = {}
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

function Waves.Mount(parent, jk, theme, scope, options)
    options = options or {}
    local layers = options.Preview and 4 or 5
    local samples = options.Preview and 18 or 24
    local mode = jk.State:Get("settings.ui.effects.wavesMode")
    if not WavesMath.IsMode(mode) then mode = "Helix" end
    local segments = {}
    local canvas = Components.New("Frame", {
        Name = "WavesBackground", BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.fromScale(1,1), ZIndex = options.ZIndex or 1,
        Active = false, Selectable = false, ClipsDescendants = true, Parent = parent,
    })
    local accent = theme.Accent or Color3.fromRGB(70,150,235)
    local soft = theme.AccentSoft or accent:Lerp(theme.Background or theme.Surface, 0.35)
    for layer = 1, layers do
        segments[layer] = {}
        for i = 1, samples - 1 do
            segments[layer][i] = Components.New("Frame", {
                Name = "WaveRibbonSegment", AnchorPoint = Vector2.new(0.5,0.5),
                BorderSizePixel = 0, BackgroundColor3 = accent, BackgroundTransparency = 0.28,
                Size = UDim2.fromOffset(4,2), Active = false, Selectable = false,
                ZIndex = (options.ZIndex or 1) + layer, Parent = canvas,
            }, { Components.Corner(2) })
        end
    end

    local clock, speed = 0, options.Preview and 0.18 or 0.24
    local function paint()
        local w,h = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
        if w < 8 or h < 8 then return end
        for layer = 1, layers do
            local prevX, prevY
            local depth = (layer - 1) / math.max(1,layers - 1)
            for i = 1, samples do
                local u = (i - 1) / (samples - 1)
                local x, y, envelope = WavesMath.Sample(mode, layer, layers, u, clock)
                if prevX then
                    local dx,dy = (x-prevX)*w,(y-prevY)*h
                    local seg = segments[layer][i-1]
                    seg.Position = UDim2.fromOffset((x*w + prevX*w)/2, (y*h + prevY*h)/2)
                    seg.Size = UDim2.fromOffset(math.sqrt(dx*dx+dy*dy)+2, math.max(1.5, 3.2-depth*1.2))
                    seg.Rotation = math.deg(math.atan2(dy,dx))
                    local colorMix = mode == "Orbit" and (0.2 + depth*0.72) or (0.35 + depth*0.55)
                    seg.BackgroundColor3 = soft:Lerp(accent, colorMix)
                    seg.BackgroundTransparency = clamp(0.16 + (1-envelope)*0.62 + (1-depth)*0.18,0.12,0.94)
                end
                prevX,prevY=x,y
            end
        end
    end

    local effect = {
        Name = "Background:Waves", Rate = options.Preview and 10 or 14,
        Paused = true, StaticDrawn = false,
        IsVisible = function() return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X > 8 end,
    }
    effect.Step = function(dt)
        clock = clock + clamp(tonumber(dt) or 0,0,0.1)*speed*8
        paint()
    end
    effect.Degrade = function()
        effect.Rate = 8
        speed = math.min(speed, 0.18)
    end
    local manager = EffectManager.Get(jk)
    local handle = manager:Register(effect, scope)
    local function apply(policy)
        local visibility = Policy.ConstellationMode(policy)
        canvas.Visible = visibility ~= "off"
        effect.StaticDrawn = visibility == "static"
        if visibility == "static" then paint() end
        handle.SetPaused(visibility ~= "animated")
    end
    effect.Refresh = apply
    scope:Subscribe(jk.State, "settings.ui.effects.wavesMode", function(value)
        if WavesMath.IsMode(value) and value ~= mode then mode = value; paint() end
    end)
    scope:Connect(canvas:GetPropertyChangedSignal("AbsoluteSize"), paint)
    scope:OnCleanup(function() pcall(function() canvas:Destroy() end) end)
    apply(manager:Policy())
    paint()
    return { Canvas = canvas, Handle = handle, Mode = mode }
end
return Waves
