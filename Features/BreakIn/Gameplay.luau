-- Features/BreakIn/Gameplay: Break In (Story) in-game tools, teleports and player actions, integrated from the
-- "Break In Production GUI v5" reference. The Dialogue Burst and Infinite Planks features are retained from the
-- previous Jkrouzt module unchanged. World, quest and cat features live in Features/BreakIn/World.
local ctx = ...
local S = ctx.Require("Features/BreakIn/Shared")
local Button = S.Button
local init = function(env) S.SetRuntime(env.Jkrouzt) end

-- ---------------------------------------------------------------------------------------------------------------------
-- Tools
local function giveSelected()
    local name = S.State("settings.breakin.tools.selected", "MedKit")
    local amount = math.max(1, math.min(99, math.floor(S.Number("settings.breakin.tools.amount", 1))))
    for _ = 1, amount do
        S.FireQuiet("GiveTool", name)
        task.wait(0.1)
    end
    S.Notify(("Gave %d × %s"):format(amount, tostring(name)), "Success")
end

local function eatSelected()
    local name = S.State("settings.breakin.tools.eat", "Apple")
    local energy = S.ConsumeItem(name)
    if energy then S.Notify(("Ate %s (+%d energy)"):format(name, energy), "Success")
    else S.Notify("Could not eat " .. tostring(name), "Warning") end
end

local function eatAll()
    local eaten, failed = 0, 0
    for _, name in ipairs(S.CONSUMABLES) do
        if S.ConsumeItem(name, 1.5) then eaten += 1 else failed += 1 end
        task.wait(0.1)
    end
    S.Notify(("Eaten %d / %d (failed %d)"):format(eaten, #S.CONSUMABLES, failed), eaten > 0 and "Success" or "Warning")
end

local toolControls = {
    { Caption = "Give tool", Control = "Dropdown", StatePath = "settings.breakin.tools.selected", Value = "MedKit", Options = S.TOOLS, Searchable = true, Width = 180 },
    { Caption = "Amount (1-99)", Control = "TextInput", StatePath = "settings.breakin.tools.amount", Value = "1", Width = 90 },
    Button("Give", "GIVE TOOL", giveSelected, 120),
    { Caption = "Basement weapon", Control = "Dropdown", StatePath = "settings.breakin.tools.basement", Value = "Hammer", Options = S.BASEMENT_WEAPONS, Width = 180 },
    Button("Basement", "GIVE BASEMENT WEAPON", function()
        if S.Fire("BasementWeapon", true, S.State("settings.breakin.tools.basement", "Hammer")) then S.Notify("Basement weapon sent", "Success") end
    end, 190),
    { Caption = "Buy item (costs money)", Control = "Dropdown", StatePath = "settings.breakin.tools.buy", Value = "MedKit", Options = S.SHOP_ITEMS, Width = 180 },
    Button("Buy", "BUY SELECTED", function()
        local item = S.State("settings.breakin.tools.buy", "MedKit")
        if S.Fire("BuyItem", item) then S.Notify("Purchased: " .. tostring(item), "Success") end
    end, 140),
    { Caption = "Eat item", Control = "Dropdown", StatePath = "settings.breakin.tools.eat", Value = "Apple", Options = S.CONSUMABLES, Width = 180 },
    Button("Eat", "EAT SELECTED ITEM", eatSelected, 160),
    Button("Eat all", "EAT ALL ITEMS", eatAll, 140),
}

-- ---------------------------------------------------------------------------------------------------------------------
-- Teleport
local function nearestBadGuy()
    local s = S.Services()
    local folder = s and s.Workspace:FindFirstChild("BadGuys")
    local root = S.Root()
    if not (folder and root) then return nil end
    local bestPosition, bestDistance
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") then
            local position = S.ModelPosition(model)
            if position then
                local distance = (position - root.Position).Magnitude
                if not bestDistance or distance < bestDistance then bestDistance, bestPosition = distance, position end
            end
        end
    end
    return bestPosition
end

local teleportControls = {
    { Caption = "Destination", Control = "Dropdown", StatePath = "settings.breakin.teleport.destination", Value = "House", Options = S.LocationNames(), Width = 180 },
    Button("Go", "TELEPORT TO DESTINATION", function()
        local selected = S.State("settings.breakin.teleport.destination", "House")
        for _, loc in ipairs(S.LOCATIONS) do
            if loc[1] == selected then
                if S.TeleportTo(loc[2]) then S.Notify("Moved to " .. selected, "Success") end
                return
            end
        end
    end, 195),
    Button("Charlie", "→ CHILLY CHARLIE", function()
        local s = S.Services()
        local model = S.FirstModel(s and s.Workspace:FindFirstChild("EggMission"))
        if not model then S.Notify("Charlie not spawned", "Warning"); return end
        if S.TeleportTo(S.ModelPosition(model)) then S.Notify("TP to Charlie", "Success") else S.Notify("Charlie not locatable", "Warning") end
    end, 160),
    Button("Pete", "→ UNCLE PETE", function()
        local model = S.FirstModel(S.PeteModel())
        if not model then S.Notify("Pete not spawned", "Warning"); return end
        if S.TeleportTo(S.ModelPosition(model)) then S.Notify("TP to Pete", "Success") else S.Notify("Pete not locatable", "Warning") end
    end, 145),
    Button("BadGuy", "→ NEAREST BADGUY", function()
        local position = nearestBadGuy()
        if position and S.TeleportTo(position) then S.Notify("TP nearest BadGuy", "Success") else S.Notify("No BadGuys found", "Warning") end
    end, 160),
    { Caption = "Custom (x, y, z)", Control = "TextInput", StatePath = "settings.breakin.teleport.custom", Value = "0, 0, 0", Width = 180 },
    Button("Custom", "TELEPORT TO CUSTOM", function()
        local text = tostring(S.State("settings.breakin.teleport.custom", ""))
        local x, y, z = text:match("([%-%d%.]+)%s*,%s*([%-%d%.]+)%s*,%s*([%-%d%.]+)")
        if not (x and y and z) then S.Notify("Invalid coordinates", "Warning"); return end
        if S.TeleportTo(Vector3.new(tonumber(x), tonumber(y), tonumber(z))) then S.Notify("Teleported", "Success") end
    end, 175),
}

-- ---------------------------------------------------------------------------------------------------------------------
-- Player: healing, cure, combat, effects, toxic drown
local function bedHeal()
    S.FireQuiet("BedTime", "Bright blue"); task.wait(0.05)
    S.FireQuiet("BedTime", "Carnation pink"); task.wait(0.05)
    S.FireQuiet("BedTime", "Dark green")
end

-- Cure needs a fresh tool each use: destroy the old one, request a new one, equip it, then target.
local function cureTarget(target)
    S.ClearTool("Cure")
    task.wait(0.12)
    if not S.AcquireTool("Cure", 2) then S.Notify("Cure item unavailable", "Warning"); return false end
    if not S.EquipTool("Cure") then S.Notify("Could not equip Cure", "Warning"); return false end
    task.wait(0.1)
    return S.FireQuiet("CurePlayer", target)
end

local function hostileDamage() return S.Number("settings.breakin.player.damage", 10, 0, 1000) end

local function hitEveryBadGuy()
    local s = S.Services()
    local folder = s and s.Workspace:FindFirstChild("BadGuys")
    if not folder then S.Notify("BadGuys missing", "Warning"); return 0 end
    local damage, count = hostileDamage(), 0
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") then
            S.FireQuiet("HitBadguy", model, damage); count += 1; task.wait(0.03)
        end
    end
    return count, damage
end

local function drown(target) return S.FireQuiet("ToxicDrown", 1, target) end

local playerControls = {
    Button("Health", "REFRESH HEALTH", function() S.Fire("GetHealth") end, 150),
    Button("Sleep", "SLEEP (HEAL VIA BED)", function() bedHeal(); S.Notify("Bed heal applied", "Success") end, 175),
    Button("Cure self", "CURE MYSELF", function()
        if cureTarget(S.Player()) then S.Notify("Cured self", "Success") end
    end, 140),
    Button("Cure others", "CURE ALL OTHERS", function()
        local n = 0
        for _, p in ipairs(S.OtherPlayers()) do if cureTarget(p) then n += 1 end; task.wait(0.1) end
        S.Notify(("Cured %d player(s)"):format(n), n > 0 and "Success" or "Warning")
    end, 160),
    Button("Cure everyone", "CURE EVERYONE", function()
        local n = cureTarget(S.Player()) and 1 or 0
        for _, p in ipairs(S.OtherPlayers()) do if cureTarget(p) then n += 1 end; task.wait(0.1) end
        S.Notify(("Cured %d player(s)"):format(n), n > 0 and "Success" or "Warning")
    end, 150),
    { Caption = "Damage per bad guy", Control = "Slider", StatePath = "settings.breakin.player.damage", Value = 10, Minimum = 1, Maximum = 200, Step = 1, Width = 190 },
    Button("Combat", "HIT EVERY BADGUY (ONCE)", function()
        local n, damage = hitEveryBadGuy()
        S.Notify(("Hit %d BadGuy(s) @ %s"):format(n, tostring(damage or 0)), n > 0 and "Success" or "Warning")
    end, 185),
    Button("Egg boss", "HIT EGG BOSS", function() if S.Fire("HitEggBoss") then S.Notify("Egg boss hit", "Success") end end, 140),
    Button("Ice", "SLIP ON ICE", function() S.Fire("IceSlip") end, 130),
    Button("Jump", "MAKE JUMP", function() S.Fire("makeJump") end, 120),
    Button("Drown self", "DROWN MYSELF", function() if drown(S.Player()) then S.Notify("Drowned self", "Success") end end, 140),
    Button("Drown others", "DROWN ALL OTHERS", function()
        local n = 0
        for _, p in ipairs(S.OtherPlayers()) do if drown(p) then n += 1 end; task.wait(0.05) end
        S.Notify(("Drowned %d player(s)"):format(n), n > 0 and "Success" or "Info")
    end, 165),
    Button("Drown everyone", "DROWN EVERYONE", function()
        drown(S.Player()); task.wait(0.05)
        for _, p in ipairs(S.OtherPlayers()) do drown(p); task.wait(0.05) end
        S.Notify("Drowned everyone", "Success")
    end, 160),
    { Caption = "Single target", Control = "Dropdown", StatePath = "settings.breakin.player.drownTarget", Value = "", Options = S.OtherPlayerNames, EmptyText = "(no other players)", Width = 180 },
    Button("Drown single", "DROWN SINGLE (PICKED)", function()
        local name = S.State("settings.breakin.player.drownTarget", "")
        local s = S.Services()
        local target = name ~= "" and s and s.Players:FindFirstChild(name)
        if not target then S.Notify("Pick a player first", "Warning"); return end
        drown(target); S.Notify("Drowned " .. name, "Success")
    end, 175),
    { Caption = "Auto bed interval (s)", Control = "Slider", StatePath = "settings.breakin.player.bedInterval", Value = 1, Minimum = 0.2, Maximum = 5, Step = 0.1, Decimals = 1, Width = 190 },
    { Caption = "Auto damage interval (s)", Control = "Slider", StatePath = "settings.breakin.player.damageInterval", Value = 0.3, Minimum = 0.1, Maximum = 3, Step = 0.1, Decimals = 1, Width = 190 },
}

-- ---------------------------------------------------------------------------------------------------------------------
-- Retained features (unchanged behaviour from the previous Jkrouzt Break In module)
local dialogueRunning = false
local function dialogueBurst()
    if dialogueRunning then S.Notify("Dialogue burst is already running"); return end
    dialogueRunning = true
    local sent = 0
    for _ = 1, 20 do
        if S.FireQuiet("SkipTele") then sent += 1 end
        task.wait(0.8)
    end
    dialogueRunning = false
    S.Notify("Sent " .. sent .. " dialogue-skip request(s)")
end

return {
    {
        Name = "BreakInTools", Description = "Give tools with an amount, basement weapons, shop purchases and automatic eating with learned energy values",
        Category = "Break In", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Tools & Items", Collapsible = true, Collapsed = false, Gap = 5, Width = 245, Controls = toolControls },
        Init = init,
    },
    {
        Name = "BreakInTeleport", Description = "Named destinations, Chilly Charlie, Uncle Pete, the nearest bad guy and custom coordinates",
        Category = "Break In", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Teleport", Collapsible = true, Collapsed = true, Gap = 5, Width = 245, Controls = teleportControls },
        Init = init,
    },
    {
        Name = "BreakInPlayer", Description = "Bed heal, Cure recharge and equip, bad-guy combat, egg boss, ice slip, jump and Toxic Drown actions",
        Category = "Break In", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Player", Collapsible = true, Collapsed = true, Gap = 5, Width = 245, Controls = playerControls },
        Init = init,
    },
    {
        Name = "BreakInAutoBedHeal", Description = "Repeats the bed heal sequence at the interval chosen in the Player group",
        Category = "Break In", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" }, Init = init,
        Start = function(env) S.Loop(env, bedHeal, function() return S.Number("settings.breakin.player.bedInterval", 1, 0.2, 5) end) end,
    },
    {
        Name = "BreakInAutoDamageBadGuys", Description = "Repeatedly sends the chosen damage to every bad guy at the interval chosen in the Player group",
        Category = "Break In", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" }, Init = init,
        Start = function(env)
            S.Loop(env, function()
                local s = S.Services()
                local folder = s and s.Workspace:FindFirstChild("BadGuys")
                if not folder then return end
                local damage = hostileDamage()
                for _, model in ipairs(folder:GetChildren()) do
                    if model:IsA("Model") then S.FireQuiet("HitBadguy", model, damage) end
                end
            end, function() return S.Number("settings.breakin.player.damageInterval", 0.3, 0.1, 3) end)
        end,
    },
    {
        Name = "BreakInStoryDialogueBurst", Description = "Sends twenty SkipTele requests 0.8 seconds apart to skip the TV dialogue sequence",
        Category = "Break In", Type = "Feature", DefaultState = false,
        UI = { Control = "Button", Label = "SKIP TV DIALOGUE SEQUENCE", Width = 190, OnClick = function()
            local ok, err = pcall(dialogueBurst)
            dialogueRunning = false
            if not ok then S.Notify(tostring(err), "Warning") end
        end },
        Init = init,
    },
    {
        Name = "BreakInStoryInfinitePlanks", Description = "Repeats the source RefreshPlanks request at a controlled interval while enabled",
        Category = "Break In", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" }, Init = init,
        Start = function(env) env.Scope:Spawn(function() while true do S.FireQuiet("RefreshPlanks"); task.wait(1) end end) end,
    },
}
