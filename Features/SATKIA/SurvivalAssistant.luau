-- SATKIA Adaptive Survival Assistant
-- Health/threat telemetry and native equip of a verified loaded backup weapon.
-- Does not fire weapons, alter damage, or invoke remotes.
local runtime
local lastHealthBand
local lastThreatNotice = 0

local function notify(title, message, level)
    if runtime and runtime.UI then runtime.UI:Notify(title, message, level or "Info", 5) end
end

local function context()
    local players = runtime and runtime.Services and runtime.Services.Players
    local player = players and players.LocalPlayer
    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not player or not character or not humanoid or humanoid.Health <= 0 or not root then return end
    return player, character, humanoid, root
end

local function ammoScore(tool)
    local found, total = false, 0
    for _, value in ipairs(tool:GetDescendants()) do
        if value:IsA("IntValue") or value:IsA("NumberValue") then
            local name = string.lower(value.Name)
            if string.find(name, "ammo", 1, true) or string.find(name, "clip", 1, true)
                or string.find(name, "reserve", 1, true) then
                found = true
                total += math.max(0, value.Value)
            end
        end
    end
    return found, total
end

local function nearestKiller(root)
    local folder = workspace:FindFirstChild("Killers")
    if not folder then return nil end
    local nearest, nearestDistance
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") then
            local h = model:FindFirstChildOfClass("Humanoid")
            local part = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso") or model:FindFirstChild("UpperTorso")
            if h and h.Health > 0 and part and part:IsA("BasePart") then
                local d = (root.Position - part.Position).Magnitude
                if not nearestDistance or d < nearestDistance then nearest, nearestDistance = model, d end
            end
        end
    end
    return nearest, nearestDistance
end

local function report()
    local player, character, humanoid, root = context()
    if not player then notify("SATKIA Survival", "A living character is required.", "Warning"); return end
    local killer, distance = nearestKiller(root)
    local equippedText = "No equipped tool"
    for _, child in ipairs(character:GetChildren()) do
        if child:IsA("Tool") then
            local known, amount = ammoScore(child)
            equippedText = known and (child.Name .. " · ammo values: " .. amount) or (child.Name .. " · ammo unreadable")
            break
        end
    end
    local threatText = killer and (killer.Name .. " · " .. math.floor(distance) .. " studs") or "No replicated killer detected"
    notify("SATKIA Survival Report", string.format("Health: %d/%d (%.0f%%)\nWeapon: %s\nNearest threat: %s",
        math.floor(humanoid.Health), math.floor(humanoid.MaxHealth), 100 * humanoid.Health / math.max(1, humanoid.MaxHealth),
        equippedText, threatText), "Info")
end

local function monitor(env)
    runtime = env.Jkrouzt
    local scope = env.Scope
    local active = true
    scope:OnCleanup(function() active = false end)
    scope:Spawn(function()
        local lastEquip = 0
        while active do
            local player, character, humanoid, root = context()
            if player then
                local ratio = humanoid.Health / math.max(1, humanoid.MaxHealth)
                local band = ratio <= 0.2 and "critical" or (ratio <= 0.4 and "low" or (ratio <= 0.7 and "wounded" or "healthy"))
                if band ~= lastHealthBand then
                    lastHealthBand = band
                    if band == "critical" then notify("SATKIA Survival", "Critical health — seek a safe recovery point.", "Warning")
                    elseif band == "low" then notify("SATKIA Survival", "Health is low.", "Warning")
                    elseif band == "healthy" then notify("SATKIA Survival", "Health recovered.", "Success") end
                end
                local equipped
                for _, child in ipairs(character:GetChildren()) do if child:IsA("Tool") then equipped = child; break end end
                if equipped and os.clock() - lastEquip >= 1.5 then
                    local known, amount = ammoScore(equipped)
                    if known and amount <= 0 then
                        local backpack = player:FindFirstChildOfClass("Backpack")
                        local backup, backupAmmo
                        if backpack then
                            for _, tool in ipairs(backpack:GetChildren()) do
                                if tool:IsA("Tool") then
                                    local hasAmmo, value = ammoScore(tool)
                                    if hasAmmo and value > 0 then backup, backupAmmo = tool, value; break end
                                end
                            end
                        end
                        if backup then
                            local ok = pcall(function() humanoid:EquipTool(backup) end)
                            if ok then
                                lastEquip = os.clock()
                                notify("SATKIA Survival", "Equipped " .. backup.Name .. " (verified ammo values: " .. backupAmmo .. ").", "Success")
                            end
                        end
                    end
                end
                local killer, distance = nearestKiller(root)
                if killer and distance and distance <= 24 and os.clock() - lastThreatNotice >= 8 then
                    lastThreatNotice = os.clock()
                    notify("SATKIA Threat Alert", killer.Name .. " is nearby (" .. math.floor(distance) .. " studs).", "Warning")
                end
            end
            task.wait(0.4)
        end
    end)
end

local function init(env) runtime = env.Jkrouzt end

return {
    { Name="SATKIAAdaptiveSurvival", Description="Monitors replicated health and nearby killers; automatically equips a backup Tool only when the equipped Tool exposes recognized ammo values and is empty, and the backup exposes positive ammo. No firing or remote calls.", Category="SATKIA", Type="Feature", DefaultState=false, UI={Control="Toggle", Label="ADAPTIVE SURVIVAL + AUTO EQUIP"}, Init=init, Start=monitor },
    { Name="SATKIASurvivalReport", Description="Reports current health, equipped weapon ammo readability, and nearest replicated killer distance.", Category="SATKIA", Type="Feature", UI={Control="Button", Label="SURVIVAL STATUS REPORT", Width=210, OnClick=report}, Init=init },
}
