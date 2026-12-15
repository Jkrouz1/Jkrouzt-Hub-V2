-- Features/Universal/Comfort: local-only comfort modules (session timer, FPS/ping readout, camera FOV).
-- No remotes, no movement, no role inference, no interaction with other players or game state.
-- Everything created or changed is removed or restored on Stop.
local ctx = ...

local function formatTime(seconds)
    seconds = math.max(0, math.floor(seconds))
    return string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- Builds a small draggable-free text label under the hub's GUI parent. Returns label, and registers cleanup.
-- Layout: readouts sit just below Roblox's top bar (IgnoreGuiInset = false keeps them out of the top-bar
-- band, so they never cover the Settings/menu/chat buttons) and inside the device safe area. Both anchor to
-- the top centre, FPS to the left of the centreline and the timer to the right, so they never collide with
-- each other, the top-left chat window, or the top-right player list.
local function makeLabel(jk, scope, name, position, anchor)
    local ok, container = jk.Capabilities:Get("Rendering"):Invoke("GetGuiParent")
    if not ok or not container then
        error("no container available for the readout", 0)
    end
    local gui = scope:Instance(Instance.new("ScreenGui"))
    gui.Name = name
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = false
    pcall(function() gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
    gui.DisplayOrder = 50 -- below the hub UI (100) so panels and toasts are never covered
    gui.Parent = container

    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromOffset(140, 24)
    label.AnchorPoint = anchor or Vector2.new(0, 0)
    label.Position = position
    label.Active = false -- display only; never intercepts touches meant for the game
    label.BackgroundColor3 = Color3.fromRGB(24, 24, 24)
    label.BackgroundTransparency = 0.25
    label.BorderSizePixel = 0
    label.TextColor3 = Color3.fromRGB(235, 235, 235)
    label.Font = Enum.Font.GothamMedium
    label.TextSize = 13
    label.Text = ""
    label.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 6)
    corner.Parent = label
    return label
end

return {
    {
        Name = "SessionTimer",
        Description = "Shows a local stopwatch since you enabled it; reads no game state",
        Category = "Utility",
        Type = "Feature",
        DefaultState = false,
        RequiredCapabilities = { "Rendering" },
        UI = { Control = "Toggle" },
        Start = function(env)
            local jk, scope = env.Jkrouzt, env.Scope
            local label = makeLabel(jk, scope, "JkrouztSessionTimer", UDim2.new(0.5, 4, 0, 6), Vector2.new(0, 0))
            local startedAt = os.clock()
            scope:Spawn(function()
                while true do
                    label.Text = "Session " .. formatTime(os.clock() - startedAt)
                    task.wait(0.5)
                end
            end)
        end,
    },
    {
        Name = "PerfReadout",
        Description = "Shows your own FPS and ping on screen",
        Category = "Utility",
        Type = "Feature",
        DefaultState = false,
        RequiredCapabilities = { "Rendering" },
        UI = { Control = "Toggle" },
        Start = function(env)
            local jk, scope = env.Jkrouzt, env.Scope
            local label = makeLabel(jk, scope, "JkrouztPerfReadout", UDim2.new(0.5, -4, 0, 6), Vector2.new(1, 0))
            local stats = jk.Services:Get("Stats")
            local frames = {}
            scope:Connect(jk.Services.RunService.Heartbeat, function(dt)
                frames[#frames + 1] = dt
                if #frames > 30 then table.remove(frames, 1) end
            end)
            scope:Spawn(function()
                while true do
                    local total = 0
                    for _, dt in ipairs(frames) do total += dt end
                    local fps = total > 0 and (#frames / total) or 0
                    local ok, ping = pcall(function()
                        return stats.Network.ServerStatsItem["Data Ping"]:GetValue()
                    end)
                    label.Text = string.format("%d FPS | %s ms", math.floor(fps), ok and tostring(math.floor(ping)) or "--")
                    task.wait(0.5)
                end
            end)
        end,
    },
    {
        Name = "FieldOfView",
        Description = "Sets your own camera field of view; restores the original on disable",
        Category = "Visual",
        Type = "Feature",
        DefaultState = false,
        UI = { Control = "Toggle" },
        Start = function(env)
            local jk, scope = env.Jkrouzt, env.Scope
            local camera = jk.Services.Workspace.CurrentCamera
            if not camera then error("no camera available", 0) end
            local original = camera.FieldOfView
            local function targetValue()
                local value = tonumber(jk.State:Get("settings.visual.fieldOfView")) or 90
                return math.clamp(value, 40, 120)
            end
            local target = targetValue()
            local applying = false
            local function apply()
                target = targetValue()
                if camera and camera.Parent and camera.FieldOfView ~= target then
                    applying = true
                    camera.FieldOfView = target
                    applying = false
                end
            end
            scope:OnCleanup(function()
                pcall(function() camera.FieldOfView = original end)
            end)
            apply()
            scope:Subscribe(jk.State, "settings.visual.fieldOfView", apply)
            -- Re-assert the shared setting only while enabled.
            scope:Connect(camera:GetPropertyChangedSignal("FieldOfView"), function()
                if not applying and camera.FieldOfView ~= target then apply() end
            end)
        end,
    },
}
