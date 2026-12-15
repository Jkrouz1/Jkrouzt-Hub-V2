-- Survive and Kill the Killers in Area 51: local survival utilities.
-- Original objectives are retained where practical; destructive local edits are reversible.
local runtime

local function notify(title, message, level)
    if runtime and runtime.UI then runtime.UI:Notify(title, message, level or "Info", 4) end
end

local function getCharacter(player)
    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if character and humanoid and humanoid.Health > 0 and root then return character, humanoid, root end
end

local function getWorldFolder(workspace, name)
    return workspace:FindFirstChild(name)
end

local function isLivingModel(model)
    local humanoid = model and model:IsA("Model") and model:FindFirstChildOfClass("Humanoid")
    return humanoid ~= nil and humanoid.Health > 0
end

local function makeMarker(folder, model, color, labelText)
    if not model or not model:IsA("Model") then return nil end
    local adornee = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso")
        or model:FindFirstChild("UpperTorso") or model:FindFirstChild("Head")
    if not adornee or not isLivingModel(model) then return nil end

    local holder = Instance.new("Folder")
    holder.Name = "EntityMarker"
    holder.Parent = folder

    local highlight = Instance.new("Highlight")
    highlight.Name = "JkrouztSATKIAHighlight"
    highlight.Adornee = model
    highlight.FillColor = color
    highlight.OutlineColor = color
    highlight.FillTransparency = 0.78
    highlight.OutlineTransparency = 0.05
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.Parent = holder

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "JkrouztSATKIALabel"
    billboard.Adornee = adornee
    billboard.Size = UDim2.fromOffset(170, 30)
    billboard.StudsOffset = Vector3.new(0, 2.4, 0)
    billboard.AlwaysOnTop = true
    billboard.Parent = holder

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamBold
    label.TextSize = 13
    label.TextStrokeTransparency = 0.2
    label.TextColor3 = color
    label.Text = labelText or model.Name
    label.Parent = billboard
    return { Holder = holder, Label = label, Model = model }
end

local function killerESP(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local workspace = jk.Services.Workspace
    local folder = scope:Instance(Instance.new("Folder"))
    folder.Name = "JkrouztSATKIAESP"
    folder.Parent = workspace
    local records = {}
    local active = true
    scope:OnCleanup(function() active = false end)
    local killerColor = Color3.fromRGB(255, 75, 82)
    local targetColor = Color3.fromRGB(70, 220, 255)

    local function remove(model)
        local record = records[model]
        if record then
            records[model] = nil
            if record.Holder then record.Holder:Destroy() end
        end
    end

    local function add(model, color, label)
        if records[model] then return end
        local marker = makeMarker(folder, model, color, label)
        if marker then records[model] = marker end
    end

    local function scan()
        if not active then return end
        local killers = getWorldFolder(workspace, "Killers")
        local targets = getWorldFolder(workspace, "Characters to kill")
        if killers then
            for _, model in ipairs(killers:GetChildren()) do
                if model:IsA("Model") then add(model, killerColor, model.Name) end
            end
        end
        if targets then
            for _, model in ipairs(targets:GetChildren()) do
                if model:IsA("Model") then add(model, targetColor, "TARGET") end
            end
        end
        for model in pairs(records) do
            if not model.Parent or not isLivingModel(model) then remove(model) end
        end
    end

    scope:Connect(workspace.ChildAdded, function(child)
        if active and (child.Name == "Killers" or child.Name == "Characters to kill") then task.defer(scan) end
    end)
    scope:Spawn(function()
        while true do scan(); task.wait(0.75) end
    end)
    scope:OnCleanup(function() active = false; table.clear(records) end)
end

local function weaponESP(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local workspace = jk.Services.Workspace
    local weapons
    local active = true
    scope:OnCleanup(function() active = false end)
    local folder = scope:Instance(Instance.new("Folder"))
    folder.Name = "JkrouztSATKIAWeaponMarkers"
    folder.Parent = workspace
    local markers = {}

    local function remove(model)
        local marker = markers[model]
        if marker then markers[model] = nil; marker:Destroy() end
    end

    local function add(model)
        if not active or markers[model] or not model:IsA("Model") then return end
        local part = model:FindFirstChild("Hitbox") or model:FindFirstChildWhichIsA("BasePart", true)
        if not part then return end
        local holder = Instance.new("Folder")
        holder.Name = "WeaponMarker"
        holder.Parent = folder
        local highlight = Instance.new("Highlight")
        highlight.Adornee = model
        highlight.FillColor = Color3.fromRGB(255, 205, 80)
        highlight.OutlineColor = Color3.fromRGB(255, 240, 175)
        highlight.FillTransparency = 0.82
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.Parent = holder
        local billboard = Instance.new("BillboardGui")
        billboard.Adornee = part
        billboard.Size = UDim2.fromOffset(150, 24)
        billboard.StudsOffset = Vector3.new(0, 2, 0)
        billboard.AlwaysOnTop = true
        billboard.Parent = holder
        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Size = UDim2.fromScale(1, 1)
        label.Font = Enum.Font.GothamBold
        label.TextSize = 12
        label.TextStrokeTransparency = 0.2
        label.TextColor3 = Color3.fromRGB(255, 220, 125)
        label.Text = model.Name
        label.Parent = billboard
        markers[model] = holder
    end

    scope:Spawn(function()
        local deadline = os.clock() + 12
        while active and not weapons and os.clock() < deadline do
            weapons = workspace:FindFirstChild("Weapons")
            if not weapons then task.wait(0.25) end
        end
        if not active then return end
        if not weapons then
            notify("SATKIA Weapon Locator", "Workspace.Weapons did not appear within 12 seconds", "Warning")
            return
        end
        for _, item in ipairs(weapons:GetChildren()) do add(item) end
        scope:Connect(weapons.ChildAdded, function(item) if active then task.defer(add, item) end end)
        scope:Connect(weapons.ChildRemoved, remove)
    end)
    scope:OnCleanup(function() active = false; table.clear(markers) end)
end

local function localHazardMitigation(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local workspace = jk.Services.Workspace
    local area = workspace:FindFirstChild("AREA51")
    if not area then
        notify("SATKIA Hazard Mitigation", "Workspace.AREA51 was not found", "Warning")
        return
    end

    local hazardNames = {
        MapLimit = true, Liquide = true, Barbeles = true, Cactus = true,
        Kill = true, ["Polluted Water"] = true, Deadly = true, Spinner = true, Spikes = true,
        Damage = true, ToxicFlow = true, Damager = true, ["Spinner Manager"] = true, Toxic = true,
    }
    local scriptNames = { Damage = true, ToxicFlow = true, Damager = true, ["Spinner Manager"] = true, Toxic = true }
    local originalParts, originalScripts = {}, {}
    local active = true
    scope:OnCleanup(function() active = false end)

    local function insideNamedHazard(inst)
        local cursor = inst
        while cursor and cursor ~= area do
            if hazardNames[cursor.Name] then return true end
            cursor = cursor.Parent
        end
        return false
    end

    local function suppress(inst)
        if not active then return end
        if inst:IsA("BasePart") and insideNamedHazard(inst) then
            if originalParts[inst] == nil then originalParts[inst] = { CanTouch = inst.CanTouch } end
            inst.CanTouch = false
        elseif (inst:IsA("Script") or inst:IsA("LocalScript")) and scriptNames[inst.Name] then
            if originalScripts[inst] == nil then originalScripts[inst] = inst.Disabled end
            inst.Disabled = true
        end
    end

    for _, inst in ipairs(area:GetDescendants()) do suppress(inst) end
    local radioactive = area:FindFirstChild("RadioactiveArea")
    if radioactive then
        local entrance = radioactive:FindFirstChild("Entrance")
        if entrance then
            for _, inst in ipairs(entrance:GetDescendants()) do
                if inst:IsA("BasePart") then
                    if originalParts[inst] == nil then originalParts[inst] = { CanTouch = inst.CanTouch } end
                    inst.CanTouch = false
                end
            end
            if entrance:IsA("BasePart") then
                if originalParts[entrance] == nil then originalParts[entrance] = { CanTouch = entrance.CanTouch } end
                entrance.CanTouch = false
            end
        end
    end

    scope:Connect(area.DescendantAdded, function(inst) suppress(inst) end)
    scope:OnCleanup(function()
        active = false
        for part, properties in pairs(originalParts) do
            if part.Parent then pcall(function() part.CanTouch = properties.CanTouch end) end
        end
        for scriptObject, disabled in pairs(originalScripts) do
            if scriptObject.Parent then pcall(function() scriptObject.Disabled = disabled end) end
        end
        table.clear(originalParts)
        table.clear(originalScripts)
    end)
    env.Log:Info("Local hazard mitigation applied to %d parts and %d scripts", (function() local n=0 for _ in pairs(originalParts) do n+=1 end return n end)(), (function() local n=0 for _ in pairs(originalScripts) do n+=1 end return n end)())
end

local function killerSuppression(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local workspace = jk.Services.Workspace
    local killers
    local originals = {}
    local active = true

    local function suppress(inst)
        if not active or not inst:IsA("BasePart") then return end
        if originals[inst] == nil then originals[inst] = inst.CanTouch end
        inst.CanTouch = false
    end

    scope:OnCleanup(function()
        active = false
        for part, canTouch in pairs(originals) do
            if part.Parent then pcall(function() part.CanTouch = canTouch end) end
        end
        table.clear(originals)
    end)

    scope:Spawn(function()
        local deadline = os.clock() + 12
        while active and not killers and os.clock() < deadline do
            killers = workspace:FindFirstChild("Killers")
            if not killers then task.wait(0.25) end
        end
        if not active then return end
        if not killers then
            notify("SATKIA Killer Suppression", "Workspace.Killers did not appear within 12 seconds", "Warning")
            return
        end
        for _, inst in ipairs(killers:GetDescendants()) do suppress(inst) end
        scope:Connect(killers.DescendantAdded, suppress)
        notify("SATKIA Killer Suppression", "Applied reversible local CanTouch mitigation. Server-authoritative damage may still apply.", "Info")
    end)
end

local function hitboxExpander(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local workspace = jk.Services.Workspace
    local originals = {}
    local active = true
    local function restore(part, data)
        if part and part.Parent then
            pcall(function()
                part.Size = data.Size
                part.Transparency = data.Transparency
                part.CanCollide = data.CanCollide
            end)
        end
    end
    local function isTarget(model)
        if not isLivingModel(model) then return false end
        local killers = workspace:FindFirstChild("Killers")
        local targets = workspace:FindFirstChild("Characters to kill")
        return (killers and model:IsDescendantOf(killers)) or (targets and model:IsDescendantOf(targets))
    end
    local function apply()
        local size = math.clamp(tonumber(jk.State:Get("settings.satkia.hitboxSize")) or 10, 2, 30)
        local transparency = math.clamp(tonumber(jk.State:Get("settings.satkia.hitboxTransparency")) or 0.85, 0, 1)
        local current = {}
        for _, folderName in ipairs({ "Killers", "Characters to kill" }) do
            local folder = workspace:FindFirstChild(folderName)
            if folder then
                for _, model in ipairs(folder:GetChildren()) do
                    if isTarget(model) then
                        local part = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso")
                        if part and part:IsA("BasePart") then
                            current[part] = true
                            if not originals[part] then
                                originals[part] = { Size = part.Size, Transparency = part.Transparency, CanCollide = part.CanCollide }
                            end
                            part.Size = Vector3.new(size, size, size)
                            part.Transparency = transparency
                            part.CanCollide = false
                        end
                    end
                end
            end
        end
        for part, data in pairs(originals) do
            if not current[part] then restore(part, data); originals[part] = nil end
        end
    end
    scope:OnCleanup(function()
        active = false
        for part, data in pairs(originals) do restore(part, data) end
        table.clear(originals)
    end)
    scope:Spawn(function()
        while active do apply(); task.wait(0.15) end
    end)
end

local function isTargetModel(model, playerCharacter)
    if not model or not model:IsA("Model") or model == playerCharacter then return false end
    local humanoid = model:FindFirstChildOfClass("Humanoid")
    if not humanoid or humanoid.Health <= 0 then return false end
    local workspace = runtime and runtime.Services.Workspace
    local killers = workspace and workspace:FindFirstChild("Killers")
    local targets = workspace and workspace:FindFirstChild("Characters to kill")
    return (killers and model:IsDescendantOf(killers)) or (targets and model:IsDescendantOf(targets))
end


local function touchPart(root, part)
    if not root or not part or not part:IsA("BasePart") then return false end
    local touch = firetouchinterest
    if type(touch) == "function" then
        local ok = pcall(function() touch(root, part, 0); task.wait(0.05); touch(root, part, 1) end)
        if ok then return true end
    end
    local character = root.Parent
    if not character or not character:IsA("Model") then return false end
    local original = root.CFrame
    local ok = pcall(function()
        character:PivotTo(part.CFrame + Vector3.new(0, 2, 0))
        task.wait(0.15)
        character:PivotTo(original)
    end)
    return ok
end

local function applyZombieMorph()
    local jk = runtime
    local player = jk and jk.Services.Players.LocalPlayer
    local character, humanoid, root = getCharacter(player)
    local workspace = jk and jk.Services.Workspace
    local area = workspace and workspace:FindFirstChild("AREA51")
    local outside = area and area:FindFirstChild("Outside")
    local hangar = outside and outside:FindFirstChild("Hangar")
    local right = hangar and hangar:FindFirstChild("Right")
    local morph = right and right:FindFirstChild("Zombie Morph")
    local button = morph and morph:FindFirstChild("TheButton")
    if not character or not humanoid or not root or not button or not button:IsA("BasePart") then
        notify("SATKIA Morph", "Character or Zombie Morph button is unavailable", "Warning")
        return false
    end
    local ok = touchPart(root, button)
    notify("SATKIA Morph", ok and "Zombie Morph interaction requested" or "Could not interact with the morph button", ok and "Success" or "Warning")
    return ok
end

local function autoMorph(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local player = jk.Services.Players.LocalPlayer
    local active = true
    scope:OnCleanup(function() active = false end)
    scope:Connect(player.CharacterAdded, function()
        task.delay(1, function() if active and player.Character then applyZombieMorph() end end)
    end)
end

local function collectAllWeapons()
    local jk = runtime
    local player = jk and jk.Services.Players.LocalPlayer
    local workspace = jk and jk.Services.Workspace
    local weapons = workspace and workspace:FindFirstChild("Weapons")
    local character, humanoid, root = getCharacter(player)
    if not weapons or not character or not humanoid or not root then
        notify("SATKIA Smart Weapons", "Weapons folder or living character unavailable", "Warning")
        return
    end

    local origin = character:GetPivot()
    local attemptedParts = setmetatable({}, { __mode = "k" })
    local acquired, attempted, alreadyOwned, failed = 0, 0, 0, 0
    local maxPickups = 80

    local function ownedNames()
        local owned = {}
        local backpack = player:FindFirstChildOfClass("Backpack")
        for _, container in ipairs({ backpack, character }) do
            if container then
                for _, tool in ipairs(container:GetChildren()) do
                    if tool:IsA("Tool") then
                        local name = tool.Name
                        if string.sub(name, 1, 3) == "PAP" then name = string.sub(name, 4) end
                        owned[name] = true
                    end
                end
            end
        end
        return owned
    end

    local initialOwned = ownedNames()
    local function discoverNext()
        if not weapons.Parent then return nil end
        local owned = ownedNames()
        local best, bestDistance
        for _, weapon in ipairs(weapons:GetChildren()) do
            if weapon:IsA("Model") and not owned[weapon.Name] then
                local hitbox = weapon:FindFirstChild("Hitbox")
                if hitbox and hitbox:IsA("BasePart") and hitbox:IsDescendantOf(workspace) and not attemptedParts[hitbox] then
                    local distance = (root.Position - hitbox.Position).Magnitude
                    if not bestDistance or distance < bestDistance then
                        best, bestDistance = { Model = weapon, Part = hitbox, Distance = distance }, distance
                    end
                end
            end
        end
        return best
    end

    local function touchAndReturn(part)
        if player.Character ~= character or humanoid.Health <= 0 then return false, "character unavailable" end
        if not part or not part:IsA("BasePart") or not part:IsDescendantOf(workspace) then return false, "pickup disappeared" end
        local saved = character:GetPivot()
        local destination = CFrame.new(part.Position + Vector3.new(0, math.max(1.5, part.Size.Y * 0.5 + 0.5), 0)) * root.CFrame.Rotation
        local moved, moveError = pcall(function() character:PivotTo(destination) end)
        if not moved then return false, "teleport failed: " .. tostring(moveError) end
        task.wait(0.12)
        local touch = firetouchinterest
        local touchOK = false
        if type(touch) == "function" then
            touchOK = pcall(function()
                touch(root, part, 0)
                task.wait(0.08)
                touch(root, part, 1)
            end)
        else
            -- Allow the engine's ordinary physical overlap to process the pickup.
            task.wait(0.35)
        end
        task.wait(0.2)
        local alive = player.Character == character and humanoid.Health > 0
        local returned, returnError = pcall(function()
            if player.Character == character then character:PivotTo(saved) end
        end)
        if not returned then return false, "return failed: " .. tostring(returnError) end
        if not alive then return false, "character changed or died during pickup" end
        if type(touch) == "function" and not touchOK then return false, "touch interaction failed" end
        return true, "interaction attempted"
    end

    -- Re-discover after every interaction. Pickups that disappear or are acquired
    -- are naturally removed from the candidate set; failed candidates are not looped.
    while attempted < maxPickups and player.Character == character and humanoid.Health > 0 do
        local candidate = discoverNext()
        if not candidate then break end
        attemptedParts[candidate.Part] = true
        attempted += 1
        local ok, reason = touchAndReturn(candidate.Part)
        if not ok then
            failed += 1
            if runtime and runtime.Log then runtime.Log:Warn("Weapon sweep %s: %s", candidate.Model.Name, tostring(reason)) end
        else
            local deadline = os.clock() + 2.0
            local confirmed = false
            while os.clock() < deadline and player.Character == character and humanoid.Health > 0 do
                if ownedNames()[candidate.Model.Name] then confirmed = true; break end
                task.wait(0.1)
            end
            if confirmed then
                acquired += 1
            else
                failed += 1
            end
        end
        task.wait(0.08)
    end

    if player.Character == character and humanoid.Health > 0 then
        pcall(function() character:PivotTo(origin) end)
    end
    local finalOwned = ownedNames()
    local alreadyCount = 0
    for name in pairs(initialOwned) do if finalOwned[name] then alreadyCount += 1 end end
    local remaining = 0
    for _, weapon in ipairs(weapons:GetChildren()) do
        if weapon:IsA("Model") and weapon:FindFirstChild("Hitbox") and not finalOwned[weapon.Name] then remaining += 1 end
    end
    notify("SATKIA Smart Weapons", string.format(
        "Confirmed acquired: %d | Attempts: %d | Already owned at start: %d | Failed/unconfirmed: %d | Remaining visible pickups: %d%s",
        acquired, attempted, alreadyCount, failed, remaining, attempted >= maxPickups and " | Safety limit reached" or ""),
        acquired > 0 and "Success" or (attempted > 0 and "Info" or "Warning"))
end

local function getWeaponOptions()
    local workspace = runtime and runtime.Services.Workspace
    local weapons = workspace and workspace:FindFirstChild("Weapons")
    local options = {}
    if weapons then
        for _, weapon in ipairs(weapons:GetChildren()) do
            if weapon:IsA("Model") and weapon:FindFirstChild("Hitbox") then
                options[#options + 1] = weapon.Name
            end
        end
    end
    table.sort(options)
    return options
end

local function collectSelectedWeapon()
    local jk = runtime
    local player = jk and jk.Services.Players.LocalPlayer
    local workspace = jk and jk.Services.Workspace
    local state = jk and jk.State
    local selected = state and state:Get("settings.satkia.selectedWeapon")
    local weapons = workspace and workspace:FindFirstChild("Weapons")
    local character, humanoid, root = getCharacter(player)
    if not selected or selected == "" then
        notify("SATKIA Weapons", "Select a weapon first", "Warning")
        return false
    end
    if not weapons or not character or not humanoid or not root then
        notify("SATKIA Weapons", "Weapons folder or living character unavailable", "Warning")
        return false
    end

    local weapon = weapons:FindFirstChild(selected)
    local hitbox = weapon and weapon:IsA("Model") and weapon:FindFirstChild("Hitbox")
    if not hitbox or not hitbox:IsA("BasePart") then
        notify("SATKIA Weapons", selected .. " is no longer available", "Warning")
        return false
    end

    local function ownsWeapon()
        local backpack = player:FindFirstChildOfClass("Backpack")
        local function matches(container)
            if not container then return false end
            for _, tool in ipairs(container:GetChildren()) do
                if tool:IsA("Tool") then
                    local name = tool.Name
                    if string.sub(name, 1, 3) == "PAP" then name = string.sub(name, 4) end
                    if name == selected then return true end
                end
            end
            return false
        end
        return matches(character) or matches(backpack)
    end

    if ownsWeapon() then
        notify("SATKIA Weapons", "Already carrying " .. selected, "Info")
        return true
    end

    local origin = root.CFrame
    local attempted = touchPart(root, hitbox)
    task.wait(0.25)
    local acquired = ownsWeapon()
    if player.Character == character and humanoid.Health > 0 and root.Parent then
        pcall(function() character:PivotTo(origin) end)
    end
    notify("SATKIA Weapons", acquired and ("Acquired " .. selected) or (attempted and ("Pickup interaction attempted for " .. selected .. "; acquisition not confirmed") or ("Could not interact with " .. selected)), acquired and "Success" or "Warning")
    return acquired
end

local SATKIA_ROOM_NAMES = {
    "AdminRoom", "AlienLabRoom", "AliensExperimentRoom", "AliensRoom", "AmmoRoom",
    "Amory2Room", "Armory1Room", "CafeRoom", "CentralSewerRoom", "CodeDoorRoom",
    "ColdStorageRoom", "ComputersRoom", "CostumeRoom", "DeadOfficeRoom", "ElectricityRoom",
    "ElevatorRoom", "ExecutionRoom", "ExperimentRoom", "FoodSupplyRoom", "FreezerRoom",
    "GeneratorsRoom", "JailsRoom", "Kitchen", "MachineryRoom", "MainRoom", "MedicalRoom",
    "MeetingRoom", "OfficeRoom", "PackAPunchSquareRoom", "PlantRoom", "RadioactiveArea",
    "RayGunRoom", "SecretRoom", "SecretTeleportRoom", "ShootingRangeRoom", "StorageRoom",
    "SVDRoom", "TeleporterRoom", "TheWayOut",
}

local function getLocationOptions()
    local workspace = runtime and runtime.Services.Workspace
    local options = {}
    local spawns = workspace and workspace:FindFirstChild("Spawns")
    if spawns then
        for _, item in ipairs(spawns:GetChildren()) do
            if item:IsA("BasePart") then options[#options + 1] = "Spawn: " .. item.Name end
        end
    end
    local area = workspace and workspace:FindFirstChild("AREA51")
    if area then
        for _, name in ipairs(SATKIA_ROOM_NAMES) do
            local room = area:FindFirstChild(name)
            if room and room:IsA("Model") then options[#options + 1] = "Area 51: " .. name end
        end
    end
    if workspace and workspace:FindFirstChild("TeleportPads") then
        for _, item in ipairs(workspace.TeleportPads:GetChildren()) do
            if item:IsA("BasePart") or item:IsA("Model") then options[#options + 1] = "Teleport Pad: " .. item.Name end
        end
    end
    table.sort(options)
    return options
end

local function resolveLocation(label)
    local workspace = runtime and runtime.Services.Workspace
    if not workspace or type(label) ~= "string" then return nil end
    local kind, name = label:match("^(.-): (.+)$")
    if kind == "Spawn" then
        local folder = workspace:FindFirstChild("Spawns")
        local part = folder and folder:FindFirstChild(name)
        return part and part:IsA("BasePart") and part or nil
    elseif kind == "Area 51" then
        local area = workspace:FindFirstChild("AREA51")
        local model = area and area:FindFirstChild(name)
        return model and model:IsA("Model") and model or nil
    elseif kind == "Teleport Pad" then
        local folder = workspace:FindFirstChild("TeleportPads")
        local item = folder and folder:FindFirstChild(name)
        return item and (item:IsA("BasePart") or item:IsA("Model")) and item or nil
    end
    return nil
end

local function teleportToLocation()
    local jk = runtime
    local player = jk and jk.Services.Players.LocalPlayer
    local state = jk and jk.State
    local selected = state and state:Get("settings.satkia.selectedLocation")
    local character, humanoid, root = getCharacter(player)
    local destination = resolveLocation(selected)
    if not character or not humanoid or not root then
        notify("SATKIA Navigator", "A living character is required", "Warning")
        return false
    end
    if not destination then
        notify("SATKIA Navigator", "Selected location is unavailable; refresh the selector", "Warning")
        return false
    end
    local targetCFrame
    if destination:IsA("BasePart") then
        targetCFrame = destination.CFrame + Vector3.new(0, 4, 0)
    else
        local ok, pivot = pcall(function() return destination:GetPivot() end)
        if ok and pivot then targetCFrame = pivot + Vector3.new(0, 4, 0) end
    end
    if not targetCFrame then
        notify("SATKIA Navigator", "Could not resolve a safe destination", "Warning")
        return false
    end
    local ok = pcall(function() character:PivotTo(targetCFrame) end)
    notify("SATKIA Navigator", ok and ("Moved locally to " .. selected) or "Teleport failed", ok and "Success" or "Warning")
    return ok
end

local function autoCollectWeapons(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local player = jk.Services.Players.LocalPlayer
    local active = true
    scope:OnCleanup(function() active = false end)
    scope:Connect(player.CharacterAdded, function()
        task.delay(1, function()
            if active and player.Character then collectAllWeapons() end
        end)
    end)
end

local function autoCollectSkinLoot(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local workspace = jk.Services.Workspace
    local player = jk.Services.Players.LocalPlayer
    local moved = setmetatable({}, { __mode = "k" })
    local active = true
    scope:OnCleanup(function() active = false end)
    local function collect(inst)
        if not active then return end
        local fire = inst:FindFirstChild("Fire")
        local _, _, root = getCharacter(player)
        if not fire or not root then return end
        local part = inst:IsA("BasePart") and inst or inst:FindFirstChildWhichIsA("BasePart", true)
        if not part then return end
        if moved[part] == nil then moved[part] = { CFrame = part.CFrame, CanCollide = part.CanCollide } end
        pcall(function() part.CanCollide = false; part.CFrame = root.CFrame end)
    end
    for _, child in ipairs(workspace:GetChildren()) do collect(child) end
    scope:Connect(workspace.ChildAdded, function(child) if active then task.defer(collect, child) end end)
    scope:OnCleanup(function()
        active = false
        for part, properties in pairs(moved) do
            if part.Parent then
                pcall(function() part.CFrame = properties.CFrame; part.CanCollide = properties.CanCollide end)
            end
        end
        table.clear(moved)
    end)
end


local function playerESP(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local players = jk.Services.Players
    local workspace = jk.Services.Workspace
    local localPlayer = players.LocalPlayer
    local folder = scope:Instance(Instance.new("Folder"))
    folder.Name = "JkrouztSATKIAPlayerESP"
    folder.Parent = workspace
    local records = {}
    local active = true
    scope:OnCleanup(function() active = false end)

    local function classify(player, character)
        local placeId = game.PlaceId
        if placeId == 1076129670 then
            local teamName = player.Team and player.Team.Name or "Unknown"
            if teamName == "Infected" then return Color3.fromRGB(255, 75, 82), "INFECTED · " .. player.Name end
            if teamName == "Survivors" then return Color3.fromRGB(70, 220, 255), "SURVIVOR · " .. player.Name end
            return Color3.fromRGB(190, 190, 190), "PLAYER · " .. player.Name
        elseif placeId == 2092167559 then
            local teamName = player.Team and player.Team.Name or "Unknown"
            if teamName == "Killers" then return Color3.fromRGB(255, 75, 82), "KILLER · " .. player.Name end
            if teamName == "Survivors" then return Color3.fromRGB(70, 220, 255), "SURVIVOR · " .. player.Name end
            local killers = workspace:FindFirstChild("Killers")
            if killers and character:IsDescendantOf(killers) then
                return Color3.fromRGB(255, 75, 82), "KILLER · " .. player.Name
            end
            return Color3.fromRGB(190, 190, 190), "PLAYER · " .. player.Name
        elseif placeId == 4678052190 then
            local killers = workspace:FindFirstChild("Killers")
            if killers and character:IsDescendantOf(killers) then
                return Color3.fromRGB(255, 75, 82), "JUGGERNAUT · " .. player.Name
            end
            local playing = character:FindFirstChild("Playing")
            if playing and playing:IsA("BoolValue") and playing.Value == false then
                return Color3.fromRGB(165, 165, 175), "SPECTATOR · " .. player.Name
            end
            return Color3.fromRGB(70, 220, 255), "SURVIVOR · " .. player.Name
        end
        return Color3.fromRGB(105, 235, 145), "PLAYER · " .. player.Name
    end

    local function remove(player)
        local record = records[player]
        if record then
            records[player] = nil
            if record.Holder then record.Holder:Destroy() end
        end
    end

    local function scan()
        if not active then return end
        local seen = {}
        for _, player in ipairs(players:GetPlayers()) do
            if player ~= localPlayer then
                local character = player.Character
                local humanoid = character and character:FindFirstChildOfClass("Humanoid")
                if character and humanoid and humanoid.Health > 0 then
                    seen[player] = true
                    local color, label = classify(player, character)
                    local record = records[player]
                    if not record or record.Model ~= character or record.LabelText ~= label then
                        remove(player)
                        local marker = makeMarker(folder, character, color, label)
                        if marker then
                            marker.LabelText = label
                            records[player] = marker
                        end
                    end
                else
                    remove(player)
                end
            end
        end
        for player in pairs(records) do
            if not seen[player] or player.Parent ~= players then remove(player) end
        end
    end

    scope:Connect(players.PlayerAdded, function(player)
        scope:Connect(player.CharacterAdded, function() task.defer(scan) end)
        task.defer(scan)
    end)
    scope:Connect(players.PlayerRemoving, remove)
    for _, player in ipairs(players:GetPlayers()) do
        scope:Connect(player.CharacterAdded, function() task.defer(scan) end)
        scope:Connect(player:GetPropertyChangedSignal("Team"), function() task.defer(scan) end)
    end
    scope:Spawn(function()
        while active do scan(); task.wait(0.75) end
    end)
    scope:OnCleanup(function()
        active = false
        for player in pairs(records) do remove(player) end
        table.clear(records)
    end)
end

return {
    {
        Name = "SATKIAPlayerESP",
        Description = "Highlights other players; in Juggernaut it distinguishes Juggernaut, participating survivors and spectators, and in Infection it distinguishes Survivors and Infected by Team.",
        Category = "SATKIA",
        Type = "Feature", DefaultState = false,
        UI = { Control = "Toggle", Label = "PLAYER / ROLE ESP" },
        Start = playerESP,
    },
    {
        Name = "SATKIAKillerESP",
        Description = "Highlights all living Killer models and Characters to kill without hardcoded character-name lists",
        Category = "SATKIA",
        Type = "Feature", DefaultState = false,
        UI = { Control = "Toggle", Label = "KILLER & TARGET ESP" },
        Start = killerESP,
    },
    {
        Name = "SATKIAWeaponLocator",
        Description = "Highlights weapon pickups discovered under Workspace.Weapons and tracks newly spawned pickups",
        Category = "SATKIA",
        Type = "Feature", DefaultState = false,
        UI = { Control = "Toggle", Label = "WEAPON LOCATOR" },
        Start = weaponESP,
    },
    {
        Name = "SATKIALocalHazardMitigation",
        Description = "Client-local, reversible equivalent of the source hazard-removal routines; disables local touch hazards and damage scripts, restoring original properties on stop. Server-authoritative damage may still apply.",
        Category = "SATKIA",
        Type = "Feature", DefaultState = false,
        UI = { Control = "Toggle", Label = "DISABLE LOCAL HAZARDS" },
        Start = localHazardMitigation,
    },
    {
        Name = "SATKIAKillerSuppression",
        Description = "Applies reversible local CanTouch mitigation to killer BaseParts without detaching game-owned objects. Server-authoritative damage may still apply.",
        Category = "SATKIA",
        Type = "Feature", DefaultState = false,
        UI = { Control = "Toggle", Label = "LOCAL KILLER TOUCH PROTECTION" },
        Start = killerSuppression,
    },
    {
        Name = "SATKIAZombieMorph",
        Description = "Interacts with the game's Zombie Morph button using touch simulation when available and a short local movement fallback otherwise",
        Category = "SATKIA",
        Type = "Feature", DefaultState = false,
        UI = { Control = "Button", Label = "APPLY ZOMBIE MORPH", Width = 170, OnClick = applyZombieMorph },
        Init = function(env) runtime = env.Jkrouzt end,
    },
    {
        Name = "SATKIAAutoZombieMorph",
        Description = "Re-applies the game's Zombie Morph interaction after character respawn",
        Category = "SATKIA",
        Type = "Feature", DefaultState = false,
        UI = { Control = "Toggle", Label = "AUTO MORPH ON RESPAWN" },
        Init = function(env) runtime = env.Jkrouzt end,
        Start = autoMorph,
    },
    {
        Name = "SATKIAGetAllWeapons",
        Description = "Adaptive nearest-first pickup sweep: rescans Workspace.Weapons after each interaction, skips owned and already-attempted pickups, teleports to the mapped Hitbox and returns to the saved pivot, then confirms acquisition through inventory read-back",
        Category = "SATKIA",
        Type = "Feature",
        UI = { Control = "Button", Label = "GET ALL WEAPONS", Width = 170, OnClick = collectAllWeapons },
        Init = function(env) runtime = env.Jkrouzt end,
    },
    {
        Name = "SATKIAGetSelectedWeapon",
        Description = "Attempts a normal pickup interaction for the selected weapon and verifies acquisition through the player's Character / Backpack inventory",
        Category = "SATKIA",
        Type = "Feature",
        UI = {
            Control = "Group", Title = "Individual Weapon Pickup", Collapsible = true, Collapsed = false, Gap = 5, Width = 250,
            Controls = {
                { Caption = "Weapon", Control = "Dropdown", StatePath = "settings.satkia.selectedWeapon", Value = "", Options = getWeaponOptions, Searchable = true, Width = 190 },
                { Caption = "Collect selected", Control = "Button", Label = "COLLECT SELECTED WEAPON", Width = 190, OnClick = collectSelectedWeapon },
            },
        },
        Init = function(env)
            runtime = env.Jkrouzt
            if runtime.State:Get("settings.satkia.selectedWeapon") == nil then runtime.State:Set("settings.satkia.selectedWeapon", "") end
        end,
    },
    {
        Name = "SATKIANavigation",
        Description = "Discovers verified Classic Mode spawn points and named AREA51 rooms from the live workspace; teleport destinations are resolved at click time",
        Category = "SATKIA",
        Type = "Feature",
        UI = {
            Control = "Group", Title = "Classic Mode Location Navigator", Collapsible = true, Collapsed = true, Gap = 5, Width = 250,
            Controls = {
                { Caption = "Destination", Control = "Dropdown", StatePath = "settings.satkia.selectedLocation", Value = "", Options = getLocationOptions, Searchable = true, Width = 190 },
                { Caption = "Go to destination", Control = "Button", Label = "TELEPORT TO LOCATION", Width = 190, OnClick = teleportToLocation },
            },
        },
        Init = function(env)
            runtime = env.Jkrouzt
            if runtime.State:Get("settings.satkia.selectedLocation") == nil then runtime.State:Set("settings.satkia.selectedLocation", "") end
        end,
    },
    {
        Name = "SATKIAAutoGetWeapons",
        Description = "Runs the adaptive nearest-first weapon sweep after each respawn; rescans the live pickup folder, skips owned/attempted weapons, teleports to each mapped Hitbox, returns to the saved pivot, and verifies Backpack/Character inventory",
        Category = "SATKIA",
        Type = "Feature", DefaultState = false,
        UI = { Control = "Toggle", Label = "AUTO GET WEAPONS" },
        Init = function(env) runtime = env.Jkrouzt end,
        Start = autoCollectWeapons,
    },
    {
        Name = "SATKIAHitboxExpander",
        Description = "Reversible local hitbox expansion for living models in Killers and Characters to kill; restores exact original size, transparency and collision state",
        Category = "SATKIA",
        Type = "Feature", DefaultState = false,
        UI = {
            Control = "Group", Title = "Hitbox Expander", Collapsible = true, Collapsed = true, Gap = 5, Width = 250,
            Controls = {
                { Caption = "Hitbox size", Control = "Slider", StatePath = "settings.satkia.hitboxSize", Value = 10, Minimum = 2, Maximum = 30, Step = 1, Width = 190 },
                { Caption = "Transparency", Control = "Slider", StatePath = "settings.satkia.hitboxTransparency", Value = 0.85, Minimum = 0, Maximum = 1, Step = 0.05, Width = 190 },
            },
        },
        Init = function(env)
            runtime = env.Jkrouzt
            if runtime.State:Get("settings.satkia.hitboxSize") == nil then runtime.State:Set("settings.satkia.hitboxSize", 10) end
            if runtime.State:Get("settings.satkia.hitboxTransparency") == nil then runtime.State:Set("settings.satkia.hitboxTransparency", 0.85) end
        end,
        Start = hitboxExpander,
    },
    {
        Name = "SATKIAAutoCollectSkinLoot",
        Description = "Moves newly spawned skin-loot parts with a Fire child to the local character; original local part state is restored if the item remains when stopped",
        Category = "SATKIA",
        Type = "Feature", DefaultState = false,
        UI = { Control = "Toggle", Label = "AUTO COLLECT SKIN LOOT" },
        Start = autoCollectSkinLoot,
    },
}
