-- UI/GrayScottBackground: Phase 3 adapter mounted as an independent selectable background.
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local GrayScott = ctx.Require("Core/GrayScott")
local GrayScottEffect = ctx.Require("UI/GrayScottEffect")
local Background = {}
local function onScreen(gui)
    local node = gui
    while node do
        if node:IsA("GuiObject") and not node.Visible then return false end
        if node:IsA("LayerCollector") then return node.Enabled and node.Parent ~= nil end
        node = node.Parent
    end
    return false
end
function Background.Mount(parent, jk, theme, scope, options)
    options = options or {}
    local pattern = jk.State:Get("settings.ui.effects.grayScottPattern")
    if not GrayScott.Presets[pattern] then pattern = "Fluid" end
    local canvas = Components.New("Frame", { Name = "GrayScottBackground", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1,1), ZIndex = options.ZIndex or 1, Active = false, Selectable = false, ClipsDescendants = true, Parent = parent })
    local image = Components.New("ImageLabel", { Name = "GrayScottImage", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1,1), Image = "", ScaleType = Enum.ScaleType.Stretch, ZIndex = (options.ZIndex or 1) + 1, Parent = canvas })
    local controller = GrayScottEffect.Create(image, { Pattern = pattern, Width = 64, Height = 64, FallbackWidth = options.Preview and 20 or 24, FallbackHeight = options.Preview and 12 or 16 })
    local interactionEnabled = jk.State:Get("settings.ui.effects.grayScottInteraction") ~= false
    local uis = jk.Services and jk.Services.UserInputService
    local guiService = jk.Services and jk.Services.GuiService
    local function seedAt(position)
        if not interactionEnabled or not canvas.Parent or not onScreen(canvas) or (uis and uis:GetFocusedTextBox()) then return end
        local x0, y0 = canvas.AbsolutePosition.X, canvas.AbsolutePosition.Y
        local w, h = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
        if w < 8 or h < 8 or position.X < x0 or position.Y < y0 or position.X > x0 + w or position.Y > y0 + h then return end
        if guiService then
            local ok, objects = pcall(guiService.GetGuiObjectsAtPosition, guiService, position.X, position.Y)
            if ok and objects and objects[1] and objects[1] ~= canvas and not objects[1]:IsDescendantOf(canvas) then return end
        end
        controller.DisturbFromScale((position.X - x0) / w, (position.Y - y0) / h, 2, 0.68)
    end
    if uis then
        scope:Connect(uis.InputBegan, function(input, processed)
            if processed then return end
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then seedAt(input.Position) end
        end)
    end
    scope:Subscribe(jk.State, "settings.ui.effects.grayScottInteraction", function(value) interactionEnabled = value ~= false end)
    local effect = { Name = "Background:GrayScott", Rate = options.Preview and 8 or 24, Paused = true, StaticDrawn = false, IsVisible = function() return canvas.Parent ~= nil and onScreen(canvas) and canvas.AbsoluteSize.X > 8 end }
    effect.Step = controller.Step
    effect.Degrade = controller.Degrade
    local manager = EffectManager.Get(jk)
    local handle = manager:Register(effect, scope)
    local function apply(policy)
        local mode = Policy.ConstellationMode(policy)
        canvas.Visible = mode ~= "off"
        effect.StaticDrawn = mode == "static"
        if mode == "static" then controller.Refresh() end
        handle.SetPaused(mode ~= "animated")
    end
    effect.Refresh = apply
    scope:Subscribe(jk.State, "settings.ui.effects.grayScottPattern", function(value)
        if GrayScott.Presets[value] and controller.SetPattern(value) then controller.Refresh() end
    end)
    scope:OnCleanup(function() controller.Destroy(); pcall(function() canvas:Destroy() end) end)
    apply(manager:Policy()); controller.Refresh()
    return { Canvas = canvas, Handle = handle, Controller = controller, Backend = controller.Backend }
end
return Background
