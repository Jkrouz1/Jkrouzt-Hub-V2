-- Read-only discovery of username-matched Brookhaven prop candidates.
-- A username substring is not authoritative proof of server ownership, so this pack does not mutate candidates.
local ctx = ...
local runtime
local function scan()
    local jk = runtime
    if not jk then return end
    local player = jk.Services.Players.LocalPlayer
    local root = jk.Services.Workspace:FindFirstChild("WorkspaceCom")
    if not root or not player then
        jk.UI:Notify("Brookhaven Props", "WorkspaceCom or LocalPlayer unavailable", "Warning", 4)
        return
    end
    local names, count = {}, 0
    for _, folder in ipairs(root:GetChildren()) do
        for _, prop in ipairs(folder:GetChildren()) do
            local marker = prop:FindFirstChild("SetCurrentCFrame")
            if prop.Name:find(player.Name, 1, true) and marker and marker:IsA("RemoteFunction") then
                count += 1
                if #names < 8 then names[#names + 1] = prop.Name end
            end
        end
    end
    local preview = #names > 0 and table.concat(names, "\n") or "No candidates found"
    jk.UI:Notify("Brookhaven Props", string.format("%d username-matched candidate(s)\n%s\nName matching is not proof of ownership; no remote actions were sent.", count, preview), "Info", 8)
end
return {
    {
        Name = "BrookhavenPropCandidateScan", Description = "Read-only scan of username-matched prop candidates; no remote mutation",
        Category = "Brookhaven", Type = "Feature", DefaultState = false,
        UI = { Control = "Button", Label = "SCAN PROP CANDIDATES", Width = 150, OnClick = scan },
        Init = function(env) runtime = env.Jkrouzt end,
    },
}
