-- UI/GraphicalWaves: bounded Gray-Scott organic fluid background.
-- A fixed 32x20 pooled cell surface; input is observed only when the canvas itself is topmost.
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local GrayScott = ctx.Require("Core/LegacyGrayScott")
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
    local width, height = 32, 20
    local settings = options.Settings or {}
    local pattern = jk.State:Get("settings.ui.effects.wavePattern")
    if type(pattern) ~= "string" or not GrayScott.Presets[pattern] then pattern = "Fluid" end
    local speed = clamp(tonumber(settings.Speed) or 1, 0.25, 1.5)
    local intensity = clamp(tonumber(settings.Intensity) or 0.72, 0.15, 1)
    local interactionEnabled = jk.State:Get("settings.ui.effects.waveInteraction") ~= false
    local canvas = Components.New("Frame", {
        Name = "GraphicalWaves", BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1), ZIndex = options.ZIndex or 1,
        Active = false, Selectable = false, ClipsDescendants = true, Parent = parent,
    })
    local cells = {}
    local dark = theme.Background or theme.Surface
    local accent = theme.Accent or Color3.fromRGB(75, 150, 190)
    local soft = theme.AccentSoft or accent:Lerp(dark, 0.45)
    for y = 1, height do
        for x = 1, width do
            local cell = Components.New("Frame", {
                Name = "FluidCell", BorderSizePixel = 0, Active = false, Selectable = false,
                BackgroundColor3 = dark, BackgroundTransparency = 0.35,
                Position = UDim2.fromScale((x - 1) / width, (y - 1) / height),
                Size = UDim2.fromScale(1 / width + 0.002, 1 / height + 0.002),
                ZIndex = (options.ZIndex or 1) + 1, Parent = canvas,
            })
            cells[(y - 1) * width + x] = cell
        end
    end

    local simulation = GrayScott.new(pattern, width, height)
    local clock, paintClock, degraded = 0, 0, false
    local disturbances, maxDisturbances = 0, 4
    local function recolor()
        local field = simulation:GetField()
        for i = 1, #cells do
            local v = clamp(field[i] * intensity, 0, 1)
            local blend = clamp((v - 0.025) / 0.34, 0, 1)
            local color = dark:Lerp(soft, blend * 0.48):Lerp(accent, blend * 0.72)
            local cell = cells[i]
            cell.BackgroundColor3 = color
            cell.BackgroundTransparency = clamp(0.38 + (1 - blend) * 0.28, 0.22, 0.88)
        end
    end
    local function setPattern(nextPattern)
        if not GrayScott.Presets[nextPattern] then return false end
        if simulation then simulation:Destroy() end
        pattern = nextPattern
        simulation = GrayScott.new(pattern, width, height)
        disturbances = 0
        recolor()
        return true
    end

    local uis = jk.Services and jk.Services.UserInputService
    local guiService = jk.Services and jk.Services.GuiService
    local function canvasPoint(position)
        if not interactionEnabled or not canvas.Parent or not onScreen(canvas) then return nil end
        if uis and uis:GetFocusedTextBox() then return nil end
        local x0, y0 = canvas.AbsolutePosition.X, canvas.AbsolutePosition.Y
        local w, h = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
        if w < 8 or h < 8 or position.X < x0 or position.Y < y0 or position.X > x0 + w or position.Y > y0 + h then return nil end
        -- Do not steal input from a button, textbox, scrolling surface, or another UI control.
        if guiService then
            local ok, objects = pcall(guiService.GetGuiObjectsAtPosition, guiService, position.X, position.Y)
            if ok and objects and objects[1] then
                local top = objects[1]
                if top ~= canvas and not top:IsDescendantOf(canvas) then return nil end
            end
        end
        local gx = clamp(math.floor((position.X - x0) / w * width) + 1, 1, width)
        local gy = clamp(math.floor((position.Y - y0) / h * height) + 1, 1, height)
        return gx, gy
    end
    local lastTouch = 0
    local function disturb(position, strength)
        if disturbances >= maxDisturbances then return end
        local x, y = canvasPoint(position)
        if not x then return end
        disturbances = disturbances + 1
        simulation:Disturb(x, y, 2, strength or 0.62)
    end
    if uis then
        scope:Connect(uis.InputBegan, function(input, processed)
            if processed then return end
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                disturb(input.Position, 0.68)
            end
        end)
        scope:Connect(uis.InputChanged, function(input)
            if input.UserInputType == Enum.UserInputType.MouseMovement then
                local x, y = canvasPoint(input.Position)
                if x and clock - lastTouch > 0.16 then
                    lastTouch = clock
                    disturb(input.Position, 0.30)
                end
            elseif input.UserInputType == Enum.UserInputType.Touch then
                local x, y = canvasPoint(input.Position)
                if x and clock - lastTouch > 0.20 then
                    lastTouch = clock
                    disturb(input.Position, 0.42)
                end
            end
        end)
    end

    local effect = {
        Name = "Background:GraphicalWaves", Rate = degraded and 6 or 10, Paused = true, StaticDrawn = false,
        IsVisible = function() return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X > 8 end,
    }
    effect.Step = function(dt)
        clock = clock + dt
        paintClock = paintClock + dt
        local interval = degraded and 0.20 or 0.10
        if paintClock < interval then return end
        paintClock = 0
        local steps = degraded and 1 or (speed > 1.1 and 2 or 1)
        simulation:Step(steps)
        recolor()
        -- Disturbances are transient; this counter is a hard cap on simultaneous user input bursts.
        disturbances = math.max(0, disturbances - 1)
    end
    effect.Degrade = function()
        degraded = true
        effect.Rate = 6
        speed = math.min(speed, 0.65)
    end
    local manager = EffectManager.Get(jk)
    local handle = manager:Register(effect, scope)
    local function apply(policy)
        local mode = Policy.ConstellationMode(policy)
        canvas.Visible = mode ~= "off"
        effect.StaticDrawn = mode == "static"
        if mode == "static" then
            recolor()
        end
        handle.SetPaused(mode ~= "animated")
    end
    effect.Refresh = apply
    scope:Subscribe(jk.State, "settings.ui.effects.wavePattern", function(value)
        if type(value) == "string" and value ~= pattern then setPattern(value) end
    end)
    scope:Subscribe(jk.State, "settings.ui.effects.waveInteraction", function(value)
        interactionEnabled = value ~= false
    end)
    scope:Connect(canvas:GetPropertyChangedSignal("AbsoluteSize"), recolor)
    scope:OnCleanup(function()
        if simulation then simulation:Destroy() end
        pcall(function() canvas:Destroy() end)
    end)
    apply(manager:Policy())
    recolor()
    return { Canvas = canvas, Handle = handle, Update = function(nextSettings)
        if type(nextSettings) == "table" then
            speed = clamp(tonumber(nextSettings.Speed) or speed, 0.25, 1.5)
            intensity = clamp(tonumber(nextSettings.Intensity) or intensity, 0.15, 1)
            if nextSettings.Pattern then setPattern(nextSettings.Pattern) end
            recolor()
        end
    end, Mode = "GrayScott", Simulation = simulation }
end

return Waves
