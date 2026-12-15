-- SATKIA Adaptive Respawn Recovery
-- Remembers the last actually equipped Tool and restores it after respawn
-- only when the same Tool is still present in the player's Backpack.
-- No inventory creation, remote calls, teleportation, or forced item use.
local runtime
local lastEquippedName
local lastRestoreAt = 0

local function notify(title, message, level)
    if runtime and runtime.UI then runtime.UI:Notify(title, message, level or "Info", 5) end
end

local function findTool(container, name)
    if not container or not name then return nil end
    for _, child in ipairs(container:GetChildren()) do
        if child:IsA("Tool") and child.Name == name then return child end
    end
    return nil
end

local function currentEquipped(character)
    if not character then return nil end
    for _, child in ipairs(character:GetChildren()) do
        if child:IsA("Tool") then return child end
    end
end

local function restoreAfterSpawn(player, character)
    local started = os.clock()
    local humanoid
    repeat
        if player.Character ~= character then return end
        humanoid = character:FindFirstChildOfClass("Humanoid")
        if not humanoid then task.wait(0.15) end
    until humanoid or os.clock() - started > 8
    if not humanoid or humanoid.Health <= 0 or player.Character ~= character then return end

    local backpack = player:FindFirstChildOfClass("Backpack")
    local deadline = os.clock() + 8
    local tool
    repeat
        tool = findTool(backpack, lastEquippedName)
        if tool then break end
        task.wait(0.2)
        backpack = player:FindFirstChildOfClass("Backpack")
    until os.clock() >= deadline or player.Character ~= character

    if player.Character ~= character or humanoid.Health <= 0 then return end
    if not tool then
        notify("SATKIA Respawn Recovery", lastEquippedName and ("Previous weapon '" .. lastEquippedName .. "' was not restored because it was not present in Backpack.") or "No previous equipped weapon was recorded.", "Warning")
        return
    end
    if os.clock() - lastRestoreAt < 1 then return end
    lastRestoreAt = os.clock()
    local ok, err = pcall(function() humanoid:EquipTool(tool) end)
    if ok then
        task.wait(0.2)
        local equipped = currentEquipped(character)
        if equipped and equipped.Name == lastEquippedName then
            notify("SATKIA Respawn Recovery", "Restored previous weapon: " .. lastEquippedName, "Success")
        else
            notify("SATKIA Respawn Recovery", "Equip was requested, but the weapon is not confirmed equipped.", "Warning")
        end
    else
        notify("SATKIA Respawn Recovery", "Could not restore previous weapon: " .. tostring(err), "Warning")
    end
end

local function start(env)
    runtime = env.Jkrouzt
    local player = runtime and runtime.Services and runtime.Services.Players and runtime.Services.Players.LocalPlayer
    if not player then notify("SATKIA Respawn Recovery", "LocalPlayer is unavailable.", "Warning"); return end
    local scope = env.Scope

    local function watchCharacter(character)
        if not character then return end
        local equipped = currentEquipped(character)
        if equipped then lastEquippedName = equipped.Name end
        scope:Connect(character.ChildAdded, function(child)
            if child:IsA("Tool") then lastEquippedName = child.Name end
        end)
        scope:Spawn(function()
            restoreAfterSpawn(player, character)
        end)
    end

    if player.Character then watchCharacter(player.Character) end
    scope:Connect(player.CharacterAdded, watchCharacter)
    scope:Connect(player.CharacterRemoving, function(character)
        local equipped = currentEquipped(character)
        if equipped then lastEquippedName = equipped.Name end
    end)
    notify("SATKIA Respawn Recovery", "Monitoring equipped weapon and respawn restoration.", "Success")
end

return {
    {
        Name = "SATKIARespawnLoadoutRecovery",
        Description = "Remembers the last equipped Tool and restores that same Tool after respawn only if it remains in Backpack; verifies the equip result.",
        Category = "SATKIA",
        Type = "Feature",
        DefaultState = false,
        UI = { Control = "Toggle", Label = "RESPAWN LOADOUT RECOVERY" },
        Start = start,
    },
}
