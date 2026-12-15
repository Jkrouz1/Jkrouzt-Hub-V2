-- Brookhaven landmark presets recovered from FeatureLab.executor.lua.
-- Local character PivotTo only; the server may correct the movement.
local ctx = ...
local destinations = {
    {"Hotel", Vector3.new(192, 4, 272)}, {"Urban Center", Vector3.new(136, 4, 117)},
    {"Criminal Area", Vector3.new(-119, -28, 235)}, {"Abandoned House", Vector3.new(986, 4, 63)},
    {"Agency Portal", Vector3.new(672, 4, -296)}, {"Hideout", Vector3.new(505, -75, 143)},
    {"School", Vector3.new(-312, 4, 211)}, {"Burger Barn", Vector3.new(161, 8, 52)},
    {"Starting Point", Vector3.new(-26, 4, -23)}, {"Main Arch", Vector3.new(-589, 141, -59)},
    {"Hospital", Vector3.new(-309, 4, 71)}, {"Agency Base", Vector3.new(179, 4, -464)},
    {"Hidden Workshop Place", Vector3.new(0, 4, -495)}, {"Secret Place", Vector3.new(-343, 4, -613)},
    {"Isolated Island", Vector3.new(-1925, 23, 127)}, {"Hotel Square", Vector3.new(182, 4, 150)},
    {"Climb Mountain", Vector3.new(-670, 251, 765)}, {"Main Bank", Vector3.new(2.28, 4.65, 254.58)},
    {"Clothing Store", Vector3.new(-46.15, 4.65, 253.2)}, {"Veterinary", Vector3.new(-88.48, 22.05, 262.34)},
    {"Dental Clinic", Vector3.new(-53.58, 22.15, 265.61)}, {"Coffee", Vector3.new(-97.12, 4.65, 254.99)},
}
local runtime
local controls = {}
for _, entry in ipairs(destinations) do
    local name, position = entry[1], entry[2]
    controls[#controls + 1] = {
        Caption = name, Control = "Button", Label = "GO · " .. name, Width = 132,
        OnClick = function()
            local jk = runtime
            local player = jk and jk.Services.Players.LocalPlayer
            local character = player and player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if not character or not humanoid or humanoid.Health <= 0 or not root then
                if jk and jk.UI then jk.UI:Notify("Brookhaven", "Living character / root unavailable", "Warning", 4) end
                return
            end
            local target = CFrame.new(position) * (root.CFrame - root.Position)
            local ok, err = pcall(function() character:PivotTo(target) end)
            if jk and jk.UI then
                jk.UI:Notify("Brookhaven Landmark", ok and ("Local move requested: " .. name) or tostring(err), ok and "Success" or "Warning", 4)
            end
        end,
    }
end
return {
    {
        Name = "BrookhavenLandmarks", Description = "22 source-recovered Brookhaven landmark presets; local character movement only",
        Category = "Brookhaven", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Brookhaven Landmarks", Collapsible = true, Collapsed = true, Controls = controls },
        Init = function(env) runtime = env.Jkrouzt end,
    },
}
