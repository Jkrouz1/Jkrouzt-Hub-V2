-- SATKIA Unified Resource Automation (Phase 2)
-- Discovers source-backed pickups, prioritizes by current utility, uses native
-- prompt/touch interactions, returns to the saved pivot, and verifies replicated
-- inventory/world-state changes. Unknown recovery candidates are collected only;
-- they are never automatically activated or treated as confirmed healing items.
local runtime
local running = false
local cancelRequested = false

local MAX_ATTEMPTS = 40
local MAX_SECONDS = 180
local RECOVERY_TOKENS = {"heal", "health", "medkit", "med-kit", "medic", "bandage", "firstaid", "first_aid", "stim", "syringe", "regen"}

local function notify(title, message, level)
    if runtime and runtime.UI then runtime.UI:Notify(title, message, level or "Info", 7) end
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

local function classicPlace()
    return game.PlaceId == 2092166489 or game.PlaceId == 5740483929 or game.PlaceId == 3182083477
end

local function recoveryName(name)
    local lower = string.lower(tostring(name or ""))
    for _, token in ipairs(RECOVERY_TOKENS) do
        if string.find(lower, token, 1, true) then return true, token end
    end
    return false
end

local function toolCounts(player)
    local counts = {}
    local function visit(container)
        if not container then return end
        for _, obj in ipairs(container:GetDescendants()) do
            if obj:IsA("Tool") then counts[obj.Name] = (counts[obj.Name] or 0) + 1 end
        end
    end
    visit(player:FindFirstChildOfClass("Backpack"))
    visit(player.Character)
    return counts
end

local function hasTool(player, name)
    local counts = toolCounts(player)
    return (counts[name] or 0) > 0 or (counts["PAP" .. name] or 0) > 0
end

local function addCandidate(out, seen, kind, label, part, prompt, weight, object)
    if not part or not part:IsA("BasePart") or not part:IsDescendantOf(workspace) then return end
    if seen[part] then return end
    local touch = part:FindFirstChildOfClass("TouchTransmitter") ~= nil
    local usablePrompt = prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled and prompt or nil
    if not usablePrompt and not touch then return end
    seen[part] = true
    out[#out + 1] = {Kind=kind, Label=label, Part=part, Prompt=usablePrompt, Weight=weight or 0, Object=object}
end

local function discover()
    local out, seen = {}, {}
    local player = context()
    if not player then return out end

    -- Weapon pickup contract confirmed by the existing client profile:
    -- Workspace.Weapons/<weapon>/Hitbox, with ownership read from Backpack/Character.
    local weapons = workspace:FindFirstChild("Weapons")
    if weapons then
        for _, weapon in ipairs(weapons:GetChildren()) do
            if not hasTool(player, weapon.Name) then
                local hitbox = weapon:FindFirstChild("Hitbox")
                if hitbox and hitbox:IsA("BasePart") then
                    addCandidate(out, seen, "Weapon", weapon.Name, hitbox,
                        hitbox:FindFirstChildWhichIsA("ProximityPrompt", true), 100, weapon)
                end
            end
        end
    end

    -- The two inspected shell-box paths are Classic-family only.
    if classicPlace() then
        local area = workspace:FindFirstChild("AREA51")
        local paths = {
            {"PlantRoom", "Box of Shells", "Box"},
            {"ShootingRangeRoom", "Box of Shells", "Box"},
        }
        for _, path in ipairs(paths) do
            local node = area
            for _, name in ipairs(path) do node = node and node:FindFirstChild(name) end
            if node and node:IsA("BasePart") and node:FindFirstChild("Ammo") then
                addCandidate(out, seen, "Ammo", table.concat(path, "/"), node,
                    node:FindFirstChildWhichIsA("ProximityPrompt", true), 85, node)
            end
        end
    end

    -- Existing SATKIA loot mapping identifies root-level drops by a Fire child.
    for _, item in ipairs(workspace:GetChildren()) do
        if item:FindFirstChild("Fire") then
            local part = item:IsA("BasePart") and item or item:FindFirstChildWhichIsA("BasePart", true)
            local prompt = item:FindFirstChildWhichIsA("ProximityPrompt", true)
            if part then addCandidate(out, seen, "SkinLoot", item.Name, part, prompt, 75, item) end
        end
    end

    -- Recovery-name candidates are discovered only when they are actual world
    -- Tools with a touch handle or native prompt. They are picked up, never used.
    local _, _, humanoid = context()
    if humanoid and humanoid.Health < humanoid.MaxHealth then
        for _, obj in ipairs(workspace:GetDescendants()) do
            if obj:IsA("Tool") then
                local relevant = recoveryName(obj.Name)
                if relevant then
                    local handle = obj:FindFirstChild("Handle")
                    local prompt = obj:FindFirstChildWhichIsA("ProximityPrompt", true)
                    if handle and handle:IsA("BasePart") then
                        addCandidate(out, seen, "RecoveryCandidate", obj.Name, handle, prompt, 90, obj)
                    end
                end
            end
        end
    end
    return out
end

local function snapshot(player)
    local result = {Tools=toolCounts(player), Values={}, AmmoBag=false}
    local function visit(container)
        if not container then return end
        for _, obj in ipairs(container:GetDescendants()) do
            if obj:IsA("IntValue") or obj:IsA("NumberValue") then
                local name = string.lower(obj.Name)
                if string.find(name,"ammo",1,true) or string.find(name,"clip",1,true)
                    or string.find(name,"reserve",1,true) or string.find(name,"skin",1,true)
                    or string.find(name,"metal",1,true) or string.find(name,"coin",1,true)
                    or string.find(name,"loot",1,true) then
                    result.Values[obj] = {Value=obj.Value, Name=obj.Name}
                end
            end
        end
    end
    visit(player:FindFirstChildOfClass("Backpack"))
    visit(player.Character)
    local backpack = player:FindFirstChildOfClass("Backpack")
    local secrets = backpack and backpack:FindFirstChild("Secrets")
    local ammoBag = secrets and secrets:FindFirstChild("AmmoBag")
    result.AmmoBag = ammoBag and ammoBag:IsA("BoolValue") and ammoBag.Value or false
    return result
end

local function valueNameAllowed(name, allowed)
    if not allowed then return true end
    local lower = string.lower(tostring(name or ""))
    for token in pairs(allowed) do
        if string.find(lower, token, 1, true) then return true end
    end
    return false
end

local function positiveValueDelta(before, after, allowed)
    for instance, current in pairs(after.Values) do
        local previous = before.Values[instance]
        if previous and current.Value > previous.Value and valueNameAllowed(current.Name, allowed) then
            return true, current.Name .. " increased"
        end
    end
    -- Some game versions replace value objects while moving a Tool between
    -- Character and Backpack. Compare matching names conservatively as fallback.
    local oldByName = {}
    for _, entry in pairs(before.Values) do oldByName[string.lower(entry.Name)] = entry.Value end
    for _, entry in pairs(after.Values) do
        local key = string.lower(entry.Name)
        if oldByName[key] ~= nil and entry.Value > oldByName[key] and valueNameAllowed(entry.Name, allowed) then
            return true, entry.Name .. " increased"
        end
    end
    return false
end

local function confirmed(candidate, before, player)
    local after = snapshot(player)
    if candidate.Kind == "Weapon" or candidate.Kind == "RecoveryCandidate" then
        local oldCount = before.Tools[candidate.Label] or 0
        local newCount = after.Tools[candidate.Label] or 0
        if newCount > oldCount then return true, "matching Tool appeared in inventory" end
        if candidate.Kind == "Weapon" then
            local oldPap = before.Tools["PAP" .. candidate.Label] or 0
            local newPap = after.Tools["PAP" .. candidate.Label] or 0
            if newPap > oldPap then return true, "matching upgraded Tool appeared in inventory" end
        end
        if candidate.Object and candidate.Object:IsA("Tool") then
            local backpack = player:FindFirstChildOfClass("Backpack")
            local currentCharacter = player.Character
            if (currentCharacter and candidate.Object:IsDescendantOf(currentCharacter))
                or (backpack and candidate.Object:IsDescendantOf(backpack)) then
                return true, "world Tool moved into player inventory"
            end
        end
    elseif candidate.Kind == "Ammo" then
        local changed, evidence = positiveValueDelta(before, after, {ammo=true, clip=true, reserve=true})
        if changed then return true, evidence end
        if not before.AmmoBag and after.AmmoBag then return true, "AmmoBag checklist flag became true" end
    elseif candidate.Kind == "SkinLoot" then
        local allowed = {skin=true, metal=true, coin=true, loot=true}
        local changed, evidence = positiveValueDelta(before, after, allowed)
        if changed then return true, evidence end
        if candidate.Object and not candidate.Object:IsDescendantOf(workspace) then
            return true, "world loot object was removed from Workspace"
        end
    end
    return false, "no matching replicated resource change observed"
end

local function priority(candidate, player, root)
    local _, _, humanoid = context()
    local base = candidate.Weight
    if candidate.Kind == "RecoveryCandidate" and humanoid then
        local ratio = humanoid.MaxHealth > 0 and humanoid.Health / humanoid.MaxHealth or 1
        base = ratio <= 0.35 and 125 or (ratio <= 0.65 and 105 or 60)
    elseif candidate.Kind == "Ammo" then
        local backpack = player:FindFirstChildOfClass("Backpack")
        local secrets = backpack and backpack:FindFirstChild("Secrets")
        local flag = secrets and secrets:FindFirstChild("AmmoBag")
        if flag and flag:IsA("BoolValue") and flag.Value then base = 60 end
    end
    local distance = (root.Position - candidate.Part.Position).Magnitude
    return base * 100 - distance
end

local function interact(candidate)
    local player, character, humanoid, root = context()
    if not player or not candidate.Part or not candidate.Part:IsDescendantOf(workspace) then
        return false, "character or pickup disappeared"
    end
    local origin = character:GetPivot()
    local part = candidate.Part
    local destination = CFrame.new(part.Position + Vector3.new(0, math.max(1.25, part.Size.Y * 0.5), 0)) * root.CFrame.Rotation
    local protected, interactionOK, interactionMessage = xpcall(function()
        character:PivotTo(destination)
        task.wait(0.18)
        if player.Character ~= character or humanoid.Health <= 0 then
            return false, "character changed or died before interaction"
        end
        if candidate.Prompt and candidate.Prompt.Enabled then
            candidate.Prompt:InputHoldBegin()
            task.wait(math.max(candidate.Prompt.HoldDuration, 0.1) + 0.08)
            candidate.Prompt:InputHoldEnd()
            return true, "native ProximityPrompt input attempted"
        elseif type(firetouchinterest) == "function" then
            firetouchinterest(root, part, 0)
            task.wait(0.08)
            firetouchinterest(root, part, 1)
            return true, "native touch simulation attempted"
        else
            -- The engine may process physical overlap. Do not report this as a
            -- simulated touch; the replicated inventory check decides success.
            task.wait(0.45)
            return true, "physical overlap attempted; executor touch API unavailable"
        end
    end, function(err) return tostring(err) end)

    local returned, returnError = pcall(function()
        if player.Character == character then character:PivotTo(origin) end
    end)
    if not returned then return false, "return-to-origin failed: " .. tostring(returnError) end
    if not protected then return false, "interaction raised an error: " .. tostring(interactionOK) end
    if not interactionOK then return false, tostring(interactionMessage or "interaction could not complete") end
    return true, tostring(interactionMessage or "interaction attempted; awaiting replicated confirmation")
end

local function scanReport()
    local items = discover()
    local counts = {Weapon=0, Ammo=0, SkinLoot=0, RecoveryCandidate=0}
    for _, item in ipairs(items) do counts[item.Kind] = (counts[item.Kind] or 0) + 1 end
    notify("SATKIA Resource Scan", string.format(
        "Found %d supported resources | Weapons: %d | Ammo: %d | Skin loot: %d | Recovery candidates: %d. Recovery candidates are not confirmed healing items and will never be auto-used.",
        #items, counts.Weapon, counts.Ammo, counts.SkinLoot, counts.RecoveryCandidate), "Info")
end

local function runSweep()
    if running then notify("SATKIA Resource Automation", "A resource run is already active.", "Warning"); return end
    running, cancelRequested = true, false
    task.spawn(function()
        local player, character, humanoid, root = context()
        if not player then running = false; notify("SATKIA Resource Automation", "A living character is required.", "Warning"); return end
        local original = character:GetPivot()
        local attempted, confirmedCount, unconfirmed, unavailable, attempts = {}, 0, 0, 0, 0
        local totals = {Weapon=0, Ammo=0, SkinLoot=0, RecoveryCandidate=0}
        local started = os.clock()
        local ok, err = xpcall(function()
            while not cancelRequested and attempts < MAX_ATTEMPTS and os.clock() - started < MAX_SECONDS do
                if player.Character ~= character or humanoid.Health <= 0 then break end
                local candidates = discover()
                local best, bestScore
                for _, item in ipairs(candidates) do
                    if not attempted[item.Part] then
                        local score = priority(item, player, root)
                        if not bestScore or score > bestScore then best, bestScore = item, score end
                    end
                end
                if not best then break end
                attempted[best.Part] = true
                attempts += 1
                totals[best.Kind] = (totals[best.Kind] or 0) + 1
                local before = snapshot(player)
                local actionWorked, actionMessage = interact(best)
                if not actionWorked then
                    unavailable += 1
                    if runtime and runtime.Log then runtime.Log:Warn("Resource interaction %s (%s): %s", best.Label, best.Kind, tostring(actionMessage)) end
                else
                    task.wait(0.65)
                    local acquired, evidence = confirmed(best, before, player)
                    if acquired then
                        confirmedCount += 1
                    else
                        unconfirmed += 1
                    end
                    if runtime and runtime.Log then
                        runtime.Log:Info("Resource %s [%s]: %s — %s", best.Label, best.Kind, acquired and "confirmed" or "unconfirmed", evidence)
                    end
                end
                task.wait(0.12)
            end
        end, function(problem) return tostring(problem) end)
        pcall(function()
            if player.Character == character and humanoid.Health > 0 then character:PivotTo(original) end
        end)
        running = false
        if not ok and runtime and runtime.Log then runtime.Log:Error("Resource automation stopped: %s", tostring(err)) end
        local remaining = 0
        for _, item in ipairs(discover()) do if not attempted[item.Part] then remaining += 1 end end
        local status = confirmedCount > 0 and "Success" or "Info"
        notify("SATKIA Resource Automation", string.format(
            "Finished%s. Attempts: %d | Confirmed: %d | Unconfirmed: %d | Unavailable: %d | Remaining visible: %d | Weapons: %d, Ammo: %d, Loot: %d, Recovery candidates: %d. Recovery candidates are collected only; their healing effect is unverified.",
            cancelRequested and " (stopped)" or (ok and "" or " (error)"), attempts, confirmedCount, unconfirmed, unavailable, remaining,
            totals.Weapon, totals.Ammo, totals.SkinLoot, totals.RecoveryCandidate), status)
    end)
end

local function stopSweep()
    if not running then notify("SATKIA Resource Automation", "No resource run is active.", "Info"); return end
    cancelRequested = true
    notify("SATKIA Resource Automation", "Stop requested. The current interaction will complete its return step first.", "Warning")
end

local function init(env) runtime = env.Jkrouzt end

return {
    { Name="SATKIAWorldResourceScan", Description="Discovers source-backed weapons, Classic shell boxes, mapped skin drops, and recognizable recovery Tool candidates with native touch/prompt interactions; read-only scan.", Category="SATKIA", Type="Feature", UI={Control="Button", Label="SCAN WORLD RESOURCES", Width=220, OnClick=scanReport}, Init=init },
    { Name="SATKIAAdaptiveWorldCollector", Description="Unified bounded resource automation: prioritizes missing weapons, ammo, mapped skin loot, and recovery Tool candidates; uses native touch/prompts, returns to the saved pivot, and verifies category-specific replicated changes. Never activates unknown recovery items or writes inventory.", Category="SATKIA", Type="Feature", UI={Control="Button", Label="RUN RESOURCE AUTOMATION", Width=230, OnClick=runSweep}, Init=init },
    { Name="SATKIAStopWorldCollector", Description="Requests a cooperative stop after the current native interaction returns to the saved position.", Category="SATKIA", Type="Feature", UI={Control="Button", Label="STOP RESOURCE AUTOMATION", Width=200, OnClick=stopSweep}, Init=init },
}
