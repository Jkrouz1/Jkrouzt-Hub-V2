-- Brookhaven roleplay name/bio color cycle, self-only and throttled to 4 updates/sec.
local ctx = ...
local function makeModule(name, description, command)
    return {
        Name = name, Description = description, Category = "Brookhaven", Type = "Feature", DefaultState = false,
        UI = { Control = "Toggle" },
        Start = function(env)
            local jk, scope = env.Jkrouzt, env.Scope
            local player = jk.Services.Players.LocalPlayer
            local remoteFolder = jk.Services.ReplicatedStorage:FindFirstChild("RE")
            local remote = remoteFolder and remoteFolder:FindFirstChild("1RPNam1eColo1r")
            if not remote or not remote:IsA("RemoteEvent") then error("Brookhaven RP color RemoteEvent unavailable", 0) end
            scope:Spawn(function()
                while true do
                    if not player or player.Parent == nil then break end
                    local color = Color3.fromHSV((os.clock() * 0.2) % 1, 1, 1)
                    local ok, err = pcall(function() remote:FireServer(command, color) end)
                    if not ok then error("RP color request failed: " .. tostring(err), 0) end
                    task.wait(0.25)
                end
            end)
        end,
    }
end
return {
    makeModule("BrookhavenNameRGB", "Cycles your own Brookhaven roleplay-name color at 4Hz", "PickingRPNameColor"),
    makeModule("BrookhavenBioRGB", "Cycles your own Brookhaven roleplay-bio color at 4Hz", "PickingRPBioColor"),
}
