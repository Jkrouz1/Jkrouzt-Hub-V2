-- Features/BreakIn/World: Break In (Story) doors, ladder, quests, Uncle Pete, egg hunt, auto money and items,
-- and the cat helpers, integrated from the "Break In Production GUI v5" reference script.
local ctx = ...
local S = ctx.Require("Features/BreakIn/Shared")
local Button = S.Button
local init = function(env) S.SetRuntime(env.Jkrouzt) end

-- ---------------------------------------------------------------------------------------------------------------------
-- Progress
local function readVaultCode()
    local s = S.Services()
    local note = s and s.Workspace:FindFirstChild("CodeNote")
    if not note then return "" end
    local surface = note:FindFirstChildOfClass("SurfaceGui")
    if not surface then
        local player = S.Player()
        local gui = player and player:FindFirstChildOfClass("PlayerGui")
        if gui then
            for _, v in ipairs(gui:GetDescendants()) do
                if v:IsA("SurfaceGui") and v.Adornee == note then surface = v; break end
            end
        end
    end
    local label = surface and surface:FindFirstChildOfClass("TextLabel")
    return label and label.Text or ""
end

local function finishLadder()
    local s = S.Services()
    local check = s and s.Workspace:FindFirstChild("LadderCheck")
    if not check then S.Notify("LadderCheck missing", "Warning"); return end
    local root = S.Root()
    if not root then S.Notify("No character", "Warning"); return end
    if type(firetouchinterest) ~= "function" then S.Notify("firetouchinterest unavailable in this executor", "Warning"); return end
    local ok = pcall(function()
        firetouchinterest(root, check, 0)
        task.wait(0.05)
        firetouchinterest(root, check, 1)
    end)
    S.Notify(ok and "Ladder finished" or "Touch fire failed", ok and "Success" or "Warning")
end

local function eggGuard(action)
    if not S.CharliePresent() then S.Notify("Charlie hasn't appeared yet", "Warning"); return end
    action()
end

local progressControls = {
    Button("Basement", "UNLOCK BASEMENT", function() if S.Fire("UnlockDoor") then S.Notify("Basement unlocked", "Success") end end, 160),
    Button("Vault", "OPEN VAULT (AUTO-READ)", function()
        local code = readVaultCode()
        if code ~= "" then
            if S.Fire("Safe", code) then S.Notify("Vault opened (" .. code .. ")", "Success") end
        else
            S.Notify("Vault code unavailable", "Warning")
        end
    end, 185),
    Button("Ladder", "GET LADDER", function() if S.Fire("Ladder", 1) then S.Notify("Ladder claimed", "Success") end end, 130),
    Button("Finish ladder", "FINISH LADDER", finishLadder, 145),
    Button("Light", "BASEMENT LIGHT", function() if S.Fire("BasementMission") then S.Notify("Basement light toggled", "Success") end end, 160),
    Button("Cutscene", "SKIP TV CUTSCENE", function() S.Fire("SkipTele") end, 160),
    Button("Reveal", "REVEAL PETE ITEMS", function()
        local n = S.ClickPete()
        S.Notify(("Clicked Pete (%d detectors)"):format(n), n > 0 and "Success" or "Warning")
    end, 165),
    { Caption = "Item for Pete", Control = "Dropdown", StatePath = "settings.breakin.world.peteItem", Value = "Apple", Options = S.CONSUMABLES, Width = 180 },
    Button("Add", "ADD SELECTED TO PETE", function()
        local item = S.State("settings.breakin.world.peteItem", "Apple")
        if not S.AcquireTool(item, 1.5) then S.Notify("Could not acquire " .. tostring(item), "Warning"); return end
        if S.Fire("AddCrazy", item) then S.Notify("Sent " .. tostring(item) .. " to Pete", "Success") end
    end, 175),
    Button("Egg 1", "EGG HUNT PART 1", function() eggGuard(function() S.Fire("EggHuntEvent", 3, "IcePart1") end) end, 155),
    Button("Egg 2", "EGG HUNT PART 2", function() eggGuard(function() S.Fire("EggHuntEvent", 1, "IcePart2") end) end, 155),
    Button("Egg 8", "EGG HUNT PART 8", function() eggGuard(function() S.Fire("EggHuntEvent", 2, "IcePart8") end) end, 155),
}

-- ---------------------------------------------------------------------------------------------------------------------
-- Auto money / auto items (click detectors, de-duplicated per detector)
local moneyClicked = setmetatable({}, { __mode = "k" })
local itemsClicked = setmetatable({}, { __mode = "k" })

local function isMoneyDetector(d)
    if not d:IsA("ClickDetector") then return false end
    local p = d.Parent
    if not p or not p.Name:match("^[Mm]oney") then return false end
    return not S.InShopFolder(p)
end
local function isItemDetector(d)
    if not d:IsA("ClickDetector") then return false end
    local p = d.Parent
    if not p or not S.IsItemName(p.Name) then return false end
    return not S.InShopFolder(p)
end

local function clickIfNew(detector, seen)
    if seen[detector] then return end
    if type(fireclickdetector) ~= "function" then return end
    pcall(fireclickdetector, detector)
    seen[detector] = true
end

-- `getSeen` returns the current dedup table so a "reset dedup" button takes effect on a running collector.
local function collectorStart(matches, getSeen)
    return function(env)
        local s = S.Services()
        local ws = s.Workspace
        for _, d in ipairs(ws:GetDescendants()) do
            if matches(d) then clickIfNew(d, getSeen()) end
        end
        env.Scope:Connect(ws.DescendantAdded, function(d)
            if matches(d) then clickIfNew(d, getSeen()) end
        end)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Visual money
local function visualMoney(env)
    env.Scope:Spawn(function()
        while true do
            local player = S.Player()
            local gui = player and player:FindFirstChildOfClass("PlayerGui")
            local bar = gui and gui:FindFirstChild("EnergyBar")
            local money = bar and bar:FindFirstChild("Money")
            local inner = money and money:FindFirstChild("Money")
            local label = inner and inner:FindFirstChild("TextLabel")
            if label then label.Text = "∞" end
            task.wait(0.5)
        end
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Cat
local function catHouseSound(soundName, parentName)
    local s = S.Services()
    local house = s and s.Workspace:FindFirstChild("TheHouse")
    local parent = house and house:FindFirstChild(parentName)
    return parent and parent:FindFirstChild(soundName) or nil
end
local function hissLoudness() return S.Number("settings.breakin.world.hissLoudness", 1.5, 0.1, 10) end
local function hiss()
    local sound = catHouseSound("Hiss", "SmallCat")
    if sound then S.FireQuiet("Sounds", sound, true, hissLoudness()) end
    return sound ~= nil
end
local function tvNoise()
    local sound = catHouseSound("Sound", "TV")
    if sound then S.FireQuiet("Sounds", sound, true) end
    return sound ~= nil
end

local utilityControls = {
    Button("Respawn", "PREVENT AUTO-LOBBY RESPAWN", function()
        local player = S.Player()
        local gui = player and player:FindFirstChildOfClass("PlayerGui")
        local respawn = gui and gui:FindFirstChild("Respawn")
        if respawn then pcall(function() respawn:Destroy() end) end
        if S.Fire("MakeStay") then S.Notify("Respawn suppressed", "Success") end
    end, 215),
    Button("Money dedup", "RESET MONEY DEDUP", function() moneyClicked = setmetatable({}, { __mode = "k" }); S.Notify("Money dedup reset") end, 165),
    Button("Items dedup", "RESET ITEMS DEDUP", function() itemsClicked = setmetatable({}, { __mode = "k" }); S.Notify("Items dedup reset") end, 165),
    Button("Cat +1", "CAT ENERGY +1", function() if S.Fire("Energy", "Cat") then S.Notify("Cat +1", "Success") end end, 145),
    { Caption = "Cat heal × amount (1-200)", Control = "TextInput", StatePath = "settings.breakin.world.catAmount", Value = "10", Width = 90 },
    Button("Cat heal", "CAT HEAL ×AMOUNT", function()
        local n = math.min(math.floor(S.Number("settings.breakin.world.catAmount", 10, 1, 200)), 200)
        for _ = 1, n do S.FireQuiet("Energy", "Cat"); task.wait(0.04) end
        S.Notify(("Cat healed ×%d"):format(n), "Success")
    end, 160),
    Button("Cat jump", "MAKE CAT JUMP", function() S.Fire("CatJumped") end, 145),
    Button("Befriend", "BEFRIEND CAT", function() S.Fire("Cattery") end, 145),
    { Caption = "Auto cat heal interval (s)", Control = "Slider", StatePath = "settings.breakin.world.catHealInterval", Value = 0.2, Minimum = 0.05, Maximum = 2, Step = 0.05, Decimals = 2, Width = 190 },
    { Caption = "Auto cat jump interval (s)", Control = "Slider", StatePath = "settings.breakin.world.catJumpInterval", Value = 0.3, Minimum = 0.05, Maximum = 2, Step = 0.05, Decimals = 2, Width = 190 },
    { Caption = "Befriend interval (s)", Control = "Slider", StatePath = "settings.breakin.world.befriendInterval", Value = 1, Minimum = 0.2, Maximum = 5, Step = 0.1, Decimals = 1, Width = 190 },
    { Caption = "Hiss loudness", Control = "Slider", StatePath = "settings.breakin.world.hissLoudness", Value = 1.5, Minimum = 0.1, Maximum = 10, Step = 0.1, Decimals = 1, Width = 190 },
    Button("Hiss", "CAT HISS (ONCE)", function()
        if hiss() then S.Notify(("Hiss @ %.2f"):format(hissLoudness()), "Success") else S.Notify("Cat hiss not found", "Warning") end
    end, 160),
    Button("TV", "TV NOISE (ONCE)", function()
        if tvNoise() then S.Notify("TV noise fired", "Success") else S.Notify("TV sound not found", "Warning") end
    end, 160),
    { Caption = "Hiss / TV loop interval (s)", Control = "Slider", StatePath = "settings.breakin.world.soundInterval", Value = 0.5, Minimum = 0.1, Maximum = 3, Step = 0.1, Decimals = 1, Width = 190 },
}

local function loopFeature(name, description, action, intervalPath, default, minimum, maximum)
    return {
        Name = name, Description = description, Category = "Break In", Type = "Feature", DefaultState = false,
        UI = { Control = "Toggle" }, Init = init,
        Start = function(env) S.Loop(env, action, function() return S.Number(intervalPath, default, minimum, maximum) end) end,
    }
end

return {
    {
        Name = "BreakInProgress", Description = "Basement and vault doors, ladder, quest helpers, Uncle Pete items and the Chilly Charlie egg hunt",
        Category = "Break In", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Progress", Collapsible = true, Collapsed = true, Gap = 5, Width = 245, Controls = progressControls },
        Init = init,
    },
    {
        Name = "BreakInUtilities", Description = "Respawn suppression, dedup resets, cat heal/jump/befriend, hiss and TV noise with loop intervals",
        Category = "Break In", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Utilities & Cat", Collapsible = true, Collapsed = true, Gap = 5, Width = 245, Controls = utilityControls },
        Init = init,
    },
    {
        Name = "BreakInAutoMoney", Description = "Clicks every Money click detector outside shop folders, including newly spawned ones",
        Category = "Break In", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" }, Init = init,
        Start = function(env) collectorStart(isMoneyDetector, function() return moneyClicked end)(env) end,
    },
    {
        Name = "BreakInAutoItems", Description = "Clicks item click detectors by name prefix outside shop folders, including newly spawned ones",
        Category = "Break In", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" }, Init = init,
        Start = function(env) collectorStart(isItemDetector, function() return itemsClicked end)(env) end,
    },
    {
        Name = "BreakInVisualMoney", Description = "Shows an infinity symbol in the local money display; visual only",
        Category = "Break In", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" }, Init = init,
        Start = visualMoney,
    },
    loopFeature("BreakInAutoCatHeal", "Repeats the cat energy heal at the interval chosen in Utilities & Cat",
        function() S.FireQuiet("Energy", "Cat") end, "settings.breakin.world.catHealInterval", 0.2, 0.05, 2),
    loopFeature("BreakInAutoCatJump", "Repeats the cat jump request at the interval chosen in Utilities & Cat",
        function() S.FireQuiet("CatJumped") end, "settings.breakin.world.catJumpInterval", 0.3, 0.05, 2),
    loopFeature("BreakInLoopBefriendCat", "Repeats the Cattery befriend request at the interval chosen in Utilities & Cat",
        function() S.FireQuiet("Cattery") end, "settings.breakin.world.befriendInterval", 1, 0.2, 5),
    loopFeature("BreakInLoopCatHiss", "Repeats the cat hiss sound at the chosen loudness and interval",
        hiss, "settings.breakin.world.soundInterval", 0.5, 0.1, 3),
    loopFeature("BreakInLoopTVNoise", "Repeats the TV noise sound at the chosen interval",
        tvNoise, "settings.breakin.world.soundInterval", 0.5, 0.1, 3),
}
