-- Core/ToolUtilities: bounded, client-requested inventory helpers.
-- Uses standard Humanoid:EquipTool and Tool:Activate only. No remotes, cooldown edits,
-- input spoofing, or server-validation bypasses. A game remains authoritative over tool effects.
local ToolUtilities = {}

local MAX_BATCH = 20
local MIN_INTERVAL_MS = 100
local MAX_INTERVAL_MS = 5000

local function isTool(item)
    return item ~= nil and item:IsA("Tool")
end

local function getBackpack(player)
    if not player then return nil end
    local ok, backpack = pcall(function()
        return player:FindFirstChildOfClass("Backpack") or player:FindFirstChild("Backpack")
    end)
    return ok and backpack or nil
end

local function getHumanoid(player)
    local character = player and player.Character
    if not character then return nil end
    local ok, humanoid = pcall(function() return character:FindFirstChildOfClass("Humanoid") end)
    return ok and humanoid or nil
end

function ToolUtilities.GetTools(player)
    local tools, seen = {}, {}
    local character = player and player.Character
    local backpack = getBackpack(player)
    local containers = {}
    if character then containers[#containers + 1] = character end
    if backpack then containers[#containers + 1] = backpack end
    for _, container in ipairs(containers) do
        if container then
            local ok, children = pcall(function() return container:GetChildren() end)
            if ok and type(children) == "table" then
                for _, item in ipairs(children) do
                    if isTool(item) and not seen[item] then
                        seen[item] = true
                        tools[#tools + 1] = item
                    end
                end
            end
        end
    end
    table.sort(tools, function(a, b)
        local an, bn = tostring(a.Name):lower(), tostring(b.Name):lower()
        if an == bn then return tostring(a.Name) < tostring(b.Name) end
        return an < bn
    end)
    return tools
end

function ToolUtilities.GetTool(player, name)
    if type(name) ~= "string" or name == "" then return nil, "Choose a Tool first." end
    for _, tool in ipairs(ToolUtilities.GetTools(player)) do
        if tool.Name == name then return tool end
    end
    return nil, "Tool '" .. name .. "' is not in your Backpack or character."
end

function ToolUtilities.GetEquipped(player)
    local character = player and player.Character
    if not character then return nil end
    for _, item in ipairs(character:GetChildren()) do
        if isTool(item) then return item end
    end
    return nil
end

function ToolUtilities.Equip(player, name)
    local tool, reason = ToolUtilities.GetTool(player, name)
    if not tool then return false, reason end
    local humanoid = getHumanoid(player)
    if not humanoid then return false, "Character Humanoid is unavailable." end
    local ok, err = pcall(function() humanoid:EquipTool(tool) end)
    if not ok then return false, "Could not equip Tool: " .. tostring(err) end
    return true, "Equipped " .. tool.Name .. "."
end

function ToolUtilities.Activate(tool)
    if not isTool(tool) then return false, "A valid Tool is required." end
    local ok, err = pcall(function() tool:Activate() end)
    if not ok then return false, tostring(err) end
    return true
end

function ToolUtilities.ActivateAll(player)
    local tools = ToolUtilities.GetTools(player)
    if #tools == 0 then return false, "No Tools found." end
    local attempted, failed = 0, 0
    for index, tool in ipairs(tools) do
        if index > MAX_BATCH then break end
        attempted += 1
        local ok = ToolUtilities.Activate(tool)
        if not ok then failed += 1 end
    end
    local message = string.format("Activation requested for %d/%d Tools", attempted, #tools)
    if #tools > MAX_BATCH then message ..= string.format(" (capped at %d)", MAX_BATCH) end
    if failed > 0 then message ..= string.format("; %d call(s) failed", failed) end
    message ..= ". Unequipped Tools may ignore activation; Tool scripts and server validation decide whether an action succeeds."
    return failed == 0, message, { Attempted = attempted, Failed = failed, Total = #tools }
end

function ToolUtilities.EquipAll(player)
    -- Roblox Humanoids support one equipped Tool at a time; repeated EquipTool calls
    -- unequip the previous Tool. Do not pretend that all inventory items can stay equipped.
    return false, "Roblox supports one equipped Tool per Humanoid. Choose a Tool from the selector instead."
end

function ToolUtilities.RunSequence(player, names, intervalMs, shouldContinue, waitFn, onStep)
    if type(names) ~= "table" or #names == 0 then return false, "The selected setup contains no Tools." end
    intervalMs = tonumber(intervalMs) or MIN_INTERVAL_MS
    if intervalMs ~= intervalMs then intervalMs = MIN_INTERVAL_MS end
    intervalMs = math.clamp(math.floor(intervalMs), MIN_INTERVAL_MS, MAX_INTERVAL_MS)
    waitFn = waitFn or task.wait
    shouldContinue = shouldContinue or function() return true end

    local previous = ToolUtilities.GetEquipped(player)
    local attempted, failed, missing, processed = 0, 0, 0, 0
    local limit = math.min(#names, MAX_BATCH)
    for index = 1, limit do
        if not shouldContinue() then break end
        processed += 1
        local name = names[index]
        local tool = ToolUtilities.GetTool(player, name)
        if tool then
            local equipped, equipReason = ToolUtilities.Equip(player, name)
            if equipped then
                local activated = ToolUtilities.Activate(tool)
                attempted += 1
                if not activated then failed += 1 end
                if onStep then pcall(onStep, index, #names, tool.Name, activated, nil) end
            else
                failed += 1
                if onStep then pcall(onStep, index, #names, tostring(name), false, equipReason) end
            end
        else
            missing += 1
            if onStep then pcall(onStep, index, #names, tostring(name), false, "Tool not found") end
        end
        if index < limit and shouldContinue() then waitFn(intervalMs / 1000) end
    end

    if previous then
        local stillAvailable = false
        for _, tool in ipairs(ToolUtilities.GetTools(player)) do
            if tool == previous then stillAvailable = true; break end
        end
        if stillAvailable then pcall(function() getHumanoid(player):EquipTool(previous) end) end
    end

    local message = string.format("Sequence finished: %d activated, %d failed, %d missing.", attempted, failed, missing)
    if #names > MAX_BATCH then message ..= string.format(" Only the first %d entries were processed.", MAX_BATCH) end
    return failed == 0 and missing == 0, message, { Attempted = attempted, Failed = failed, Missing = missing, Processed = processed }
end

ToolUtilities.Limits = { MaxBatch = MAX_BATCH, MinIntervalMs = MIN_INTERVAL_MS, MaxIntervalMs = MAX_INTERVAL_MS }
return ToolUtilities
