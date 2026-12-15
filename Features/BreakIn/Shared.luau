-- Features/BreakIn/Shared: helpers and data shared by the Break In (Story) lobby and gameplay modules.
-- Integrated from the "Break In Production GUI v5" reference script. Jkrouzt owns UI, lifecycle and state;
-- this module only provides remote access, tool handling and world lookups.
local ctx = ...
local S = { Runtime = nil }

-- ---------------------------------------------------------------------------------------------------------------------
-- Places (Break In Story universe 1318971886)
S.LOBBY_PLACE_ID = 3851622790
S.GAME_PLACE_ID = 4620170611

-- ---------------------------------------------------------------------------------------------------------------------
-- Runtime access
function S.SetRuntime(jk) S.Runtime = jk end

function S.Notify(text, level)
    local jk = S.Runtime
    if jk and jk.UI and type(jk.UI.Notify) == "function" then
        pcall(jk.UI.Notify, jk.UI, "Break In", tostring(text), level or "Info", 3)
    end
end

function S.Services()
    return S.Runtime and S.Runtime.Services or nil
end

function S.State(path, default)
    local jk = S.Runtime
    if not (jk and jk.State) then return default end
    local ok, value = pcall(function() return jk.State:Get(path) end)
    if ok and value ~= nil then return value end
    return default
end

function S.Number(path, default, minimum, maximum)
    local value = tonumber(S.State(path, default)) or default
    if minimum and value < minimum then value = minimum end
    if maximum and value > maximum then value = maximum end
    return value
end

function S.Player()
    local s = S.Services()
    return s and s.Players.LocalPlayer or nil
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Remotes. Only failures are announced; successful sends stay quiet so loops never spam the notification stack.
function S.Remote(name)
    local s = S.Services()
    local folder = s and s.ReplicatedStorage:FindFirstChild("RemoteEvents")
    local obj = folder and folder:FindFirstChild(name)
    if obj and obj:IsA("RemoteEvent") then return obj end
    return nil
end

function S.Fire(name, ...)
    local obj = S.Remote(name)
    if not obj then
        S.Notify("Unsupported remote: " .. tostring(name), "Warning")
        return false
    end
    local args = table.pack(...)
    local ok, err = pcall(function() obj:FireServer(table.unpack(args, 1, args.n)) end)
    if not ok then S.Notify(tostring(err), "Warning") end
    return ok
end

-- Same as Fire but never notifies (used by loops and probing sequences).
function S.FireQuiet(name, ...)
    local obj = S.Remote(name)
    if not obj then return false end
    local args = table.pack(...)
    return (pcall(function() obj:FireServer(table.unpack(args, 1, args.n)) end))
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Character helpers
function S.Character()
    local p = S.Player()
    return p and p.Character or nil
end

function S.Root()
    local c = S.Character()
    return c and c:FindFirstChild("HumanoidRootPart") or nil
end

function S.OtherPlayers()
    local s, me = S.Services(), S.Player()
    local out = {}
    if not s then return out end
    for _, p in ipairs(s.Players:GetPlayers()) do
        if p ~= me then out[#out + 1] = p end
    end
    return out
end

function S.OtherPlayerNames()
    local names = {}
    for _, p in ipairs(S.OtherPlayers()) do names[#names + 1] = p.Name end
    return names
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Tools
function S.HasTool(name)
    local char = S.Character()
    local player = S.Player()
    local bp = player and player:FindFirstChildOfClass("Backpack")
    if char and char:FindFirstChild(name) then return true end
    if bp and bp:FindFirstChild(name) then return true end
    return false
end

function S.AcquireTool(name, timeout)
    if S.HasTool(name) then return true end
    if name == "Hammer" or name == "Breaker" or name == "Pitchfork" or name == "Spanner" then
        S.FireQuiet("BasementWeapon", true, name)
    else
        S.FireQuiet("GiveTool", name)
    end
    local started = os.clock()
    while os.clock() - started < (timeout or 3) do
        if S.HasTool(name) then return true end
        task.wait(0.08)
    end
    return false
end

function S.EquipTool(name)
    local char = S.Character()
    if not char then return false end
    if char:FindFirstChild(name) then return true end
    local player = S.Player()
    local bp = player and player:FindFirstChildOfClass("Backpack")
    local tool = bp and bp:FindFirstChild(name)
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not tool or not hum then return false end
    local ok = pcall(function() hum:EquipTool(tool) end)
    if ok then task.wait(0.12) end
    return ok
end

function S.ClearTool(name)
    local player = S.Player()
    for _, container in ipairs({ S.Character(), player and player:FindFirstChildOfClass("Backpack") }) do
        if container then
            local tool = container:FindFirstChild(name)
            if tool then pcall(function() tool:Destroy() end) end
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- World helpers
function S.ModelPosition(model)
    if not model then return nil end
    local hrp = model:FindFirstChild("HumanoidRootPart")
    if hrp then return hrp.Position end
    local ok, cf = pcall(function() return model:GetBoundingBox() end)
    if ok and cf then return cf.Position end
    if model.PrimaryPart then return model.PrimaryPart.Position end
    return nil
end

function S.TeleportTo(position)
    local root = S.Root()
    if not (position and root) then return false end
    root.CFrame = CFrame.new(position + Vector3.new(0, 3, 0))
    return true
end

function S.FirstModel(container)
    if not container then return nil end
    for _, child in ipairs(container:GetChildren()) do
        if child:IsA("Model") then return child end
    end
    return nil
end

function S.InShopFolder(instance)
    local s = S.Services()
    local ws = s and s.Workspace
    local cur = instance
    while cur and cur ~= ws do
        if cur.Name:lower():find("shop", 1, true) then return true end
        cur = cur.Parent
    end
    return false
end

local ITEM_PREFIXES = {
    "apple", "bloxy", "chips", "cookie", "cure", "medkit",
    "expired", "epicpizza", "pizza", "pie", "teddy",
    "lollipop", "plank", "carkey", "pan", "bat", "sword",
}
function S.IsItemName(name)
    local lower = tostring(name):lower()
    for _, prefix in ipairs(ITEM_PREFIXES) do
        if lower:sub(1, #prefix) == prefix then return true end
    end
    return false
end

function S.CharliePresent()
    local s = S.Services()
    local folder = s and s.Workspace:FindFirstChild("EggMission")
    return folder ~= nil and S.FirstModel(folder) ~= nil
end

function S.PeteModel()
    local s = S.Services()
    local neighbours = s and s.Workspace:FindFirstChild("Neighbours")
    return neighbours and neighbours:FindFirstChild("Crazy") or nil
end

function S.ClickPete()
    local crazy = S.PeteModel()
    if not crazy then S.Notify("Pete not found", "Warning"); return 0 end
    if type(fireclickdetector) ~= "function" then S.Notify("fireclickdetector unavailable in this executor", "Warning"); return 0 end
    local n = 0
    for _, d in ipairs(crazy:GetDescendants()) do
        if d:IsA("ClickDetector") then pcall(fireclickdetector, d); n += 1 end
    end
    return n
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Energy / consumables. The per-item energy amount is learnt once (a consumed tool disappears) and then reused.
local knownEnergy = { Apple = 15 }
function S.ConsumeItem(toolName, timeout)
    if not S.HasTool(toolName) and not S.AcquireTool(toolName, timeout or 2) then return nil end
    local known = knownEnergy[toolName]
    if known then
        S.FireQuiet("Energy", known, toolName); task.wait(0.08)
        if not S.HasTool(toolName) then return known end
        knownEnergy[toolName] = nil
    end
    for amount = 1, 100 do
        S.FireQuiet("Energy", amount, toolName); task.wait(0.06)
        if not S.HasTool(toolName) then
            knownEnergy[toolName] = amount
            return amount
        end
    end
    return nil
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Data
S.ROLES = {
    { name = "Bat", kid = false }, { name = "Chips", kid = true },
    { name = "MedKit", kid = false }, { name = "TeddyBloxpin", kid = true },
}
S.OUTSIDE_ROLES = { "Gun", "LinkedSword", "Lollipop", "SwatGun", "Sword" }
S.TOOLS = {
    "Apple", "Bat", "BloxyCola", "CarKey", "Chips", "Cookie", "Cure",
    "EpicPizza", "ExpiredBloxyCola", "Key", "LinkedSword", "Lollipop",
    "MedKit", "Pie", "Pizza2", "Pizza3", "Plank", "TeddyBloxpin",
}
S.BASEMENT_WEAPONS = { "Breaker", "Hammer", "Pitchfork", "Spanner" }
S.CONSUMABLES = {
    "Apple", "BloxyCola", "Chips", "Cookie", "EpicPizza",
    "ExpiredBloxyCola", "MedKit", "Pie", "Pizza2", "Pizza3",
}
S.SHOP_ITEMS = { "Pan", "BloxyCola", "Chips", "Cookie", "Cure", "ExpiredBloxyCola", "MedKit", "TeddyBloxpin" }
S.LOCATIONS = {
    { "Basement", Vector3.new(71, -14, -163) },
    { "House", Vector3.new(-36, 4, -200) },
    { "Attic", Vector3.new(-16, 36, -220) },
    { "Store", Vector3.new(-422, 5, -121) },
    { "Sewer", Vector3.new(129, 4, -125) },
    { "Boss Room", Vector3.new(-39, -287, -1480) },
    { "EggBoss Arena", Vector3.new(2916, 4335, -2303) },
    { "Petes Car", Vector3.new(54, 12, -51) },
    { "Sewer Man", Vector3.new(112, -267, -1520) },
    { "Waiting Place", Vector3.new(-34, -199, 1143) },
}
function S.LocationNames()
    local names = {}
    for _, loc in ipairs(S.LOCATIONS) do names[#names + 1] = loc[1] end
    return names
end

-- UI helper: a button control whose callback can never throw into the UI layer.
function S.Button(caption, label, fn, width)
    return {
        Caption = caption, Control = "Button", Label = label, Width = width or 150,
        OnClick = function()
            local ok, err = pcall(fn)
            if not ok then S.Notify(tostring(err), "Warning") end
        end,
    }
end

-- Loop helper: runs `action` repeatedly inside the module scope; the interval is re-read every pass.
function S.Loop(env, action, interval)
    env.Scope:Spawn(function()
        while true do
            pcall(action)
            local wait = type(interval) == "function" and interval() or interval
            task.wait(math.max(0.05, tonumber(wait) or 0.3))
        end
    end)
end

return S
