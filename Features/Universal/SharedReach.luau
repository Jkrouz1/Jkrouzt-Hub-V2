-- Features/Universal/SharedReach: Combat-page controls backed by Core/SharedReach.
-- This controls local Tool Handle appearance only; server-authoritative hit range is unchanged.
local ctx = ...
local SharedReach = ctx.Require("Core/SharedReach")
local runtime

local function notify(title, message, level)
    if runtime and runtime.UI then runtime.UI:Notify(title, message, level or "Info", 5) end
end

local function localPlayer()
    return runtime and runtime.Services and runtime.Services.Players and runtime.Services.Players.LocalPlayer
end

local function apply()
    if not runtime then return end
    local scale = runtime.State:Get("settings.sharedReach.visualScale") or 2
    local ok, message = SharedReach.Apply(localPlayer(), scale)
    notify("Tool Reach · Visual", message, ok and "Success" or "Warning")
end

local function reset()
    if not runtime then return end
    local ok, message = SharedReach.Reset(localPlayer())
    notify("Tool Reach · Visual", message, ok and "Success" or "Warning")
end

return {
    {
        Name = "SharedReachVisual",
        Description = "Shared Admin/Combat Tool Handle visual scaler. Local appearance/testing only; it does not increase server hit range or bypass combat validation.",
        Category = "Combat",
        Type = "Feature",
        DefaultState = false,
        UI = {
            Control = "Group",
            Name = "Shared Reach · Visual only",
            Gap = 7,
            Width = 210,
            Controls = {
                { Caption = "Handle visual scale", Control = "Slider", StatePath = "settings.sharedReach.visualScale", Value = 2, Minimum = 1, Maximum = 5, Step = 0.25, Decimals = 2, Suffix = "x", Width = 190 },
                { Caption = "Apply to equipped Tool", Control = "Button", Label = "APPLY VISUAL SCALE", Width = 180, OnClick = apply },
                { Caption = "Restore equipped Tool", Control = "Button", Label = "RESET VISUAL SCALE", Width = 180, OnClick = reset },
            },
        },
        Init = function(env) runtime = env.Jkrouzt end,
    },
}
