-- Brookhaven Couch tool acquisition and inventory verification only.
-- Uses the source-mapped 1Too1l/PickingTools RemoteFunction family; no target interaction is performed.
local ctx = ...
local runtime
local lifetime
local lastRequest = 0
local function findCouch(jk)
    local player = jk.Services.Players.LocalPlayer
    local character = player and player.Character
    local backpack = player and player:FindFirstChildOfClass("Backpack")
    local equipped = character and character:FindFirstChild("Couch")
    local stored = backpack and backpack:FindFirstChild("Couch")
    return equipped or stored, equipped and "Equipped" or (stored and "Backpack" or nil)
end
local function notify(text, level)
    if runtime and runtime.UI then runtime.UI:Notify("Brookhaven Couch", text, level or "Info", 5) end
end
return {
    {
        Name = "BrookhavenCouchTool", Description = "Explicit Couch request and local inventory verification; no target action",
        Category = "Brookhaven", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Couch Tool · Acquisition", Collapsible = true, Collapsed = true, Controls = {
            { Caption = "Check", Control = "Button", Label = "CHECK COUCH INVENTORY", Width = 160, OnClick = function()
                local jk = runtime; if not jk then return end
                local _, location = findCouch(jk)
                notify(location and ("Couch found · " .. location) or "Couch not present in Character or Backpack", location and "Success" or "Warning")
            end },
            { Caption = "Acquire", Control = "Button", Label = "REQUEST COUCH TOOL", Width = 150, OnClick = function()
                local jk = runtime; if not jk then return end
                local existing, location = findCouch(jk)
                if existing then notify("Couch already present · " .. location); return end
                if os.clock() - lastRequest < 0.8 then notify("Please wait before another tool request", "Warning"); return end
                lastRequest = os.clock()
                local folder = jk.Services.ReplicatedStorage:FindFirstChild("RE")
                local remote = folder and folder:FindFirstChild("1Too1l")
                if not remote or not remote:IsA("RemoteFunction") then notify("1Too1l RemoteFunction unavailable", "Warning"); return end
                local ok, result = pcall(function() return remote:InvokeServer("PickingTools", "Couch") end)
                if not ok or result == false then notify("Couch request failed/rejected · " .. tostring(result), "Warning"); return end
                lifetime:Delay(0.35, function()
                    if runtime ~= jk then return end
                    local couch, where = findCouch(jk)
                    notify(couch and ("Couch confirmed in " .. where) or "Request invoked, but Couch was not found in inventory; server grant unverified", couch and "Success" or "Warning")
                end)
            end },
        } },
        Init = function(env) runtime = env.Jkrouzt; lifetime = env.Lifetime end,
    },
}
