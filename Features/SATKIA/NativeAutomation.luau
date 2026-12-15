-- SATKIA Classic native-interaction helpers.
-- Uses character navigation and game-native prompts/touch surfaces only.
-- Never writes Backpack.Secrets values or invokes hidden server remotes.
local runtime

local function notify(title, message, level)
    if runtime and runtime.UI then runtime.UI:Notify(title, message, level or "Info", 5) end
end

local function getContext()
    local jk = runtime
    local players = jk and jk.Services and jk.Services.Players
    local player = players and players.LocalPlayer
    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not player or not character or not humanoid or humanoid.Health <= 0 or not root then return end
    return player, character, humanoid, root
end

local function resolvePath(root, path)
    local node = root
    for _, name in ipairs(path) do
        node = node and node:FindFirstChild(name)
        if not node then return nil end
    end
    return node
end

local function moveToPart(part, maxSeconds)
    local player, character, humanoid, root = getContext()
    if not player or not part or not part:IsA("BasePart") then return false, "character or target unavailable" end
    if not part:IsDescendantOf(workspace) then return false, "target is no longer in Workspace" end
    local target = part.Position + Vector3.new(0, math.max(1.5, part.Size.Y * 0.5), 0)
    local PathfindingService = game:GetService("PathfindingService")
    local path = PathfindingService:CreatePath({ AgentCanJump = true, WaypointSpacing = 5 })
    local computed = pcall(function() path:ComputeAsync(root.Position, target) end)
    local waypoints = computed and path.Status == Enum.PathStatus.Success and path:GetWaypoints() or nil
    local deadline = os.clock() + (maxSeconds or 18)
    local function move(position)
        if player.Character ~= character or humanoid.Health <= 0 then return false end
        humanoid:MoveTo(position)
        local reached = false
        local finished = false
        local connection = humanoid.MoveToFinished:Connect(function(ok) reached = ok; finished = true end)
        while not finished and os.clock() < deadline and player.Character == character and humanoid.Health > 0 do task.wait(0.05) end
        connection:Disconnect()
        return reached or (root.Position - position).Magnitude <= 5
    end
    if waypoints then
        for _, waypoint in ipairs(waypoints) do
            if os.clock() >= deadline then return false, "navigation timed out" end
            if waypoint.Action == Enum.PathWaypointAction.Jump then humanoid.Jump = true end
            if not move(waypoint.Position) then return false, "path waypoint was not reached" end
        end
    else
        if not move(target) then return false, "no navigable path to target" end
    end
    if player.Character ~= character or humanoid.Health <= 0 then return false, "character changed during navigation" end
    local touchRadius = math.max(4, part.Size.Magnitude * 0.5 + 1)
    return (root.Position - part.Position).Magnitude <= touchRadius, "arrived near interaction"
end

local function activatePrompt(prompt)
    if not prompt or not prompt:IsA("ProximityPrompt") then return false, "native prompt unavailable" end
    if not prompt.Enabled then return false, "native prompt is disabled by the game" end
    local _, _, _, root = getContext()
    local host = prompt.Parent
    local part = host and (host:IsA("BasePart") and host or host:FindFirstChildWhichIsA("BasePart", true))
    if not root or not part then return false, "prompt host part unavailable" end
    local distance = (root.Position - part.Position).Magnitude
    if distance > prompt.MaxActivationDistance + 1 then return false, "outside native prompt activation distance" end
    local ok, err = pcall(function()
        prompt:InputHoldBegin()
        task.wait(math.max(prompt.HoldDuration, 0.1) + 0.08)
        prompt:InputHoldEnd()
    end)
    if not ok then return false, "native prompt input failed: " .. tostring(err) end
    return true, "native prompt input sent"
end

local function readChecklist(player)
    local backpack = player and player:FindFirstChildOfClass("Backpack")
    local secrets = backpack and backpack:FindFirstChild("Secrets")
    return secrets
end

local function isClassicPlace()
    return game.PlaceId == 2092166489 or game.PlaceId == 5740483929 or game.PlaceId == 3182083477
end

local function teleportCharacterToPart(part, yOffset)
    local player, character, humanoid, root = getContext()
    if not player or not part or not part:IsA("BasePart") then return false, "character or target unavailable" end
    if not part:IsDescendantOf(workspace) then return false, "target is no longer in Workspace" end
    local old = character:GetPivot()
    local destination = CFrame.new(part.Position + Vector3.new(0, yOffset or 1.25, 0)) * root.CFrame.Rotation
    local ok, err = pcall(function() character:PivotTo(destination) end)
    if not ok then return false, tostring(err) end
    task.wait(0.35)
    if player.Character ~= character or humanoid.Health <= 0 then return false, "character changed during interaction" end
    return (root.Position - part.Position).Magnitude <= math.max(8, part.Size.Magnitude), old
end

-- Fast client-side interaction primitive: save the exact character pivot,
-- move to the mapped native trigger, stimulate its TouchTransmitter when the
-- executor exposes firetouchinterest, then restore the original position.
-- The server remains authoritative; callers must verify replicated results.
local function teleportTouchAndReturn(part, yOffset, settleSeconds)
    local player, character, humanoid, root = getContext()
    if not player or not part or not part:IsA("BasePart") then return false, "character or touch target unavailable" end
    if not part:IsDescendantOf(workspace) then return false, "touch target is no longer in Workspace" end
    if not part:FindFirstChildOfClass("TouchTransmitter") then return false, "mapped part has no TouchTransmitter; refusing to guess" end
    local originalPivot = character:GetPivot()
    local destination = CFrame.new(part.Position + Vector3.new(0, yOffset or 1.25, 0)) * root.CFrame.Rotation
    local moved, moveError = pcall(function() character:PivotTo(destination) end)
    if not moved then return false, "teleport failed: " .. tostring(moveError) end
    task.wait(0.12)
    local touchOK, touchError = false, nil
    if type(firetouchinterest) == "function" then
        touchOK, touchError = pcall(function()
            firetouchinterest(root, part, 0)
            task.wait(0.08)
            firetouchinterest(root, part, 1)
        end)
    else
        -- Position overlap is still attempted; physical touch may be handled
        -- by the game engine, but is not claimed as a simulated touch.
        task.wait(settleSeconds or 0.45)
        touchError = "firetouchinterest unavailable; only physical overlap was attempted"
    end
    task.wait(settleSeconds or 0.35)
    local stillAlive = player.Character == character and humanoid.Health > 0
    local returned, returnError = pcall(function()
        if player.Character == character then character:PivotTo(originalPivot) end
    end)
    if not returned then return false, "interaction attempted but return failed: " .. tostring(returnError) end
    if not stillAlive then return false, "character changed or died during interaction" end
    if type(firetouchinterest) == "function" and not touchOK then
        return false, "touch simulation failed: " .. tostring(touchError)
    end
    return true, touchError or "touch interaction attempted; awaiting server confirmation"
end

local function teleportPromptAndReturn(prompt)
    if not prompt or not prompt:IsA("ProximityPrompt") then return false, "native prompt unavailable" end
    local player, character, humanoid, root = getContext()
    local host = prompt.Parent
    local part = host and (host:IsA("BasePart") and host or host:FindFirstChildWhichIsA("BasePart", true))
    if not player or not part then return false, "prompt host unavailable" end
    local originalPivot = character:GetPivot()
    local destination = CFrame.new(part.Position + Vector3.new(0, 1.5, 0)) * root.CFrame.Rotation
    local moved, moveError = pcall(function() character:PivotTo(destination) end)
    if not moved then return false, tostring(moveError) end
    task.wait(0.15)
    local activated, activationError = activatePrompt(prompt)
    task.wait(0.35)
    local returned, returnError = pcall(function()
        if player.Character == character then character:PivotTo(originalPivot) end
    end)
    if not returned then return false, "prompt attempted but return failed: " .. tostring(returnError) end
    if not activated then return false, activationError end
    return true, "native prompt activated; awaiting checklist confirmation"
end

local function getAmmoTargets()
    local area = workspace:FindFirstChild("AREA51")
    local targets = {}
    local paths = {
        { "PlantRoom", "Box of Shells", "Box" },
        { "ShootingRangeRoom", "Box of Shells", "Box" },
    }
    for _, path in ipairs(paths) do
        local node = resolvePath(area, path)
        if node and node:IsA("BasePart") and node:FindFirstChild("Ammo") and node:FindFirstChildOfClass("TouchTransmitter") then
            targets[#targets + 1] = { Name = table.concat(path, "."), Part = node }
        end
    end
    return targets
end

local function snapshotAmmoValues(player)
    local snapshot = {}
    local roots = { player and player:FindFirstChildOfClass("Backpack"), player and player.Character }
    for _, root in ipairs(roots) do
        if root then
            for _, item in ipairs(root:GetDescendants()) do
                if item:IsA("IntValue") or item:IsA("NumberValue") then
                    local name = string.lower(item.Name)
                    if string.find(name, "ammo", 1, true) or string.find(name, "clip", 1, true) or string.find(name, "reserve", 1, true) then
                        snapshot[item:GetFullName()] = item.Value
                    end
                end
            end
        end
    end
    return snapshot
end

local function ammoIncreased(before, after)
    for key, value in pairs(after) do
        -- A weapon may be equipped or moved while the pickup is processed, so
        -- newly replicated ammo values count as a state change too.
        if before[key] == nil or value > before[key] then return true end
    end
    return false
end

local function waitForAmmoFeedback(player, before, secrets, timeout)
    local deadline = os.clock() + (timeout or 3.5)
    local ammoChanged, checklistChanged = false, false
    while os.clock() < deadline do
        if ammoIncreased(before, snapshotAmmoValues(player)) then ammoChanged = true end
        local flag = secrets and secrets:FindFirstChild("AmmoBag")
        if flag and flag:IsA("BoolValue") and flag.Value then checklistChanged = true end
        if ammoChanged or checklistChanged then break end
        task.wait(0.2)
    end
    return ammoChanged, checklistChanged
end

local function getAmmo()
    if not isClassicPlace() then
        notify("SATKIA Get Ammo", "This pickup route is restricted to Classic, Hard Classic and Extreme Classic", "Warning")
        return
    end
    local player = getContext()
    if not player then notify("SATKIA Get Ammo", "Living player character unavailable", "Warning"); return end
    local backpack = player:FindFirstChildOfClass("Backpack")
    local secrets = backpack and backpack:FindFirstChild("Secrets")
    local targets = getAmmoTargets()
    if #targets == 0 then
        notify("SATKIA Get Ammo", "The two inspected Ammo touch parts were not found. No substitute target was guessed.", "Warning")
        return
    end
    local visited, ammoConfirmed, checklistConfirmed, failed = 0, 0, 0, 0
    for _, target in ipairs(targets) do
        if not getContext() then failed += 1; break end
        local before = snapshotAmmoValues(player)
        -- Teleport to the mapped native touch part, stimulate the touch if the
        -- executor supports it, and return to the exact starting pivot.
        local ok, reason = teleportTouchAndReturn(target.Part, 1.25, 0.45)
        if ok then
            visited += 1
            local ammoChanged, checklistChanged = waitForAmmoFeedback(player, before, secrets, 4.5)
            if ammoChanged then ammoConfirmed += 1 end
            if checklistChanged then checklistConfirmed += 1 end
        else
            failed += 1
            if runtime and runtime.Log then runtime.Log:Warn("Ammo touch route %s: %s", target.Name, tostring(reason)) end
        end
    end
    local level = (ammoConfirmed > 0 or checklistConfirmed > 0) and "Success" or (visited > 0 and "Info" or "Warning")
    notify("SATKIA Get Ammo", string.format("Visited %d/%d inspected shell-box touch parts; %d ammo increases and %d AmmoBag checklist confirmations observed; %d failures. No ammo or checklist values were written.", visited, #targets, ammoConfirmed, checklistConfirmed, failed), level)
end

local CLASSIC_PAP_REQUIREMENTS = {
    ["M14"] = 5, ["RayGun"] = 30, ["MP5k"] = 20, ["SVD"] = 15,
    ["R870"] = 10, ["M16A2/M203"] = 25, ["M1911"] = 20,
    ["G36C"] = 40, ["Desert Eagle"] = 10, ["Crossbow"] = 100,
    ["AWP"] = 45, ["M4A1"] = 25, ["AK-47"] = 35, ["AN-94"] = 25,
    ["DB Shotgun"] = 15, ["M1014"] = 20, ["P90"] = 45,
    ["Colt Anaconda"] = 40, ["Flamethrower"] = 35, ["MG42"] = 50,
    ["FreezeGun"] = 20,
}

local function getClassicKills()
    local replicated = game:GetService("ReplicatedStorage")
    local folder = replicated:FindFirstChild("Remote Functions")
    local query = folder and folder:FindFirstChild("Get Player Killers Killed")
    if not query or not query:IsA("RemoteFunction") then return nil, "native kill-count query unavailable" end
    local ok, value = pcall(function() return query:InvokeServer() end)
    if not ok or type(value) ~= "number" then return nil, "native kill-count query failed" end
    return value
end

local function getOwnedEligibleWeapons(kills)
    local player = getContext()
    local names, seen = {}, {}
    local backpack = player and player:FindFirstChildOfClass("Backpack")
    local roots = { backpack, player and player.Character }
    for _, root in ipairs(roots) do
        if root then
            for _, tool in ipairs(root:GetChildren()) do
                if tool:IsA("Tool") and not tool:FindFirstChild("DownWeapon") then
                    local name = tool.Name
                    if string.sub(name, 1, 3) == "PAP" then name = string.sub(name, 4) end
                    local required = CLASSIC_PAP_REQUIREMENTS[name]
                    if required and kills >= required and not seen[name] and string.sub(tool.Name, 1, 3) ~= "PAP" then
                        seen[name] = true
                        names[#names + 1] = name
                    end
                end
            end
        end
    end
    table.sort(names)
    return names
end

local function fireNativeGuiClick(button)
    if not button or not button:IsA("GuiButton") or not button.Visible or not button.Active then
        return false, "native GUI button is not active"
    end
    if type(firesignal) == "function" then
        local ok, err = pcall(function() firesignal(button.MouseButton1Click) end)
        return ok, ok and "native button callback invoked" or tostring(err)
    end
    return false, "executor firesignal is unavailable; refusing to call PAP remotes directly"
end

local function runAutoPackAPunch(mode)
    if not isClassicPlace() then
        notify("SATKIA Auto Pack-a-Punch", "This automation is restricted to Classic, Hard Classic and Extreme Classic", "Warning")
        return
    end
    local player, character, humanoid, root = getContext()
    if not player then notify("SATKIA Auto Pack-a-Punch", "Living character unavailable", "Warning"); return end
    local kills, eligible
    if mode == "Direct" then
        local queryError
        kills, queryError = getClassicKills()
        if not kills then notify("SATKIA Auto Pack-a-Punch", queryError, "Warning"); return end
        eligible = getOwnedEligibleWeapons(kills)
        if #eligible == 0 then
            notify("SATKIA Auto Pack-a-Punch", string.format("No owned, unupgraded weapon currently meets the Classic kill thresholds (%d kills).", kills), "Warning")
            return
        end
    end
    local pap = workspace:FindFirstChild("PACKAPUNCH")
    local guiPart = pap and pap:FindFirstChild("GUI")
    if not guiPart or not guiPart:IsA("BasePart") or not guiPart:FindFirstChildOfClass("TouchTransmitter") then
        notify("SATKIA Auto Pack-a-Punch", "The inspected PACKAPUNCH.GUI touch trigger is unavailable", "Warning")
        return
    end
    local gui = player:FindFirstChildOfClass("PlayerGui")
    local papGui = gui and gui:FindFirstChild("PAP")
    local frame = papGui and papGui:FindFirstChild("Frame")
    local weaponsFrame = frame and frame:FindFirstChild("Weapons")
    local upgradeFrame = frame and frame:FindFirstChild("PAP Upgrade")
    if not papGui or not weaponsFrame or not upgradeFrame then
        notify("SATKIA Auto Pack-a-Punch", "Native PlayerGui.PAP interface is not ready", "Warning")
        return
    end
    if mode == "Stepwise" then
        notify("SATKIA Auto Pack-a-Punch", "Step 1/3: approaching the native machine trigger; eligibility will be checked after the native GUI opens", "Info")
    else
        notify("SATKIA Auto Pack-a-Punch", string.format("Direct preflight passed: %d kills; eligible owned weapon(s): %s", kills, table.concat(eligible, ", ")), "Info")
    end
    local oldPivot = character:GetPivot()
    local target = CFrame.new(guiPart.Position + Vector3.new(0, math.max(1, guiPart.Size.Y * 0.35), 0)) * root.CFrame.Rotation
    local moved, moveError = pcall(function() character:PivotTo(target) end)
    if not moved then notify("SATKIA Auto Pack-a-Punch", "Could not reach the machine trigger: " .. tostring(moveError), "Warning"); return end
    local deadline = os.clock() + 8
    while os.clock() < deadline and player.Character == character and humanoid.Health > 0 and not papGui.Enabled do task.wait(0.1) end
    if not papGui.Enabled then
        notify("SATKIA Auto Pack-a-Punch", "Machine touch did not open the native PAP GUI. The character was returned to its prior position.", "Warning")
        pcall(function() character:PivotTo(oldPivot) end)
        return
    end
    task.wait(0.2)
    if mode == "Stepwise" then
        local queryError
        kills, queryError = getClassicKills()
        if not kills then
            notify("SATKIA Auto Pack-a-Punch", "Native PAP GUI opened, but eligibility query failed: " .. tostring(queryError), "Warning")
            pcall(function() if player.Character == character then character:PivotTo(oldPivot) end end)
            return
        end
        eligible = getOwnedEligibleWeapons(kills)
        if #eligible == 0 then
            notify("SATKIA Auto Pack-a-Punch", string.format("Native PAP GUI opened, but no owned unupgraded weapon meets the Classic thresholds (%d kills).", kills), "Warning")
            pcall(function() character:PivotTo(oldPivot) end)
            return
        end
        notify("SATKIA Auto Pack-a-Punch", string.format("Step 2/3: native GUI opened; %d kills verified; eligible weapon(s): %s", kills, table.concat(eligible, ", ")), "Info")
    end
    local chosen
    for _, name in ipairs(eligible) do
        local button = weaponsFrame:FindFirstChild(name)
        if button and button:IsA("GuiButton") and button.Active then
            local check = button:FindFirstChild("Check")
            if not (check and check.Visible) then chosen = button; break end
        end
    end
    if not chosen then
        notify("SATKIA Auto Pack-a-Punch", "No eligible weapon button is active in the native PAP GUI", "Warning")
        pcall(function() if player.Character == character then character:PivotTo(oldPivot) end end)
        return
    end
    local selected, selectError = fireNativeGuiClick(chosen)
    if not selected then notify("SATKIA Auto Pack-a-Punch", selectError, "Warning"); pcall(function() if player.Character == character then character:PivotTo(oldPivot) end end); return end
    task.wait(0.25)
    local confirm = upgradeFrame:FindFirstChild("Confirm")
    local message = upgradeFrame:FindFirstChild("Message")
    if not confirm or not confirm.Visible or (message and message.Visible) then
        notify("SATKIA Auto Pack-a-Punch", "The native game did not expose Confirm for " .. chosen.Name .. ". No transaction was forced.", "Warning")
        pcall(function() if player.Character == character then character:PivotTo(oldPivot) end end)
        return
    end
    notify("SATKIA Auto Pack-a-Punch", "Applying native upgrade to " .. chosen.Name .. "; the game's original PAPStarted/PAPFinished callbacks will handle the transaction.", "Info")
    local before = {}
    local backpack = player:FindFirstChildOfClass("Backpack")
    for _, container in ipairs({ backpack, character }) do
        if container then for _, tool in ipairs(container:GetChildren()) do if tool:IsA("Tool") then before[tool.Name] = true end end end
    end
    local clicked, clickError = fireNativeGuiClick(confirm)
    if not clicked then notify("SATKIA Auto Pack-a-Punch", clickError, "Warning"); pcall(function() if player.Character == character then character:PivotTo(oldPivot) end end); return end
    local finishDeadline = os.clock() + 32
    local upgraded = false
    while os.clock() < finishDeadline and player.Character == character and humanoid.Health > 0 do
        task.wait(0.25)
        for _, container in ipairs({ backpack, character }) do
            if container then
                for _, tool in ipairs(container:GetChildren()) do
                    if tool:IsA("Tool") and tool.Name == "PAP" .. chosen.Name then upgraded = true; break end
                end
            end
            if upgraded then break end
        end
        if upgraded then break end
    end
    if upgraded then
        notify("SATKIA Auto Pack-a-Punch", "Verified native upgrade: PAP" .. chosen.Name, "Success")
    else
        notify("SATKIA Auto Pack-a-Punch", "Native confirmation was sent, but PAP" .. chosen.Name .. " was not observed in inventory before timeout. Check the game result manually.", "Warning")
    end
    -- Return after the native transaction, regardless of its outcome.
    pcall(function() if player.Character == character then character:PivotTo(oldPivot) end end)
end

local PERSONNEL_STEPS = {
    { Name = "Paper1", Kind = "Prompt", Path = { "AREA51", "RadioactiveArea", "Floor1", "Paper", "ProximityPrompt" }, Evidence = "Client mapping confirmed" },
    { Name = "Paper2", Kind = "Prompt", Path = { "AREA51", "YellowBedRoom", "Buro", "Paper", "ProximityPrompt" }, Evidence = "Client mapping confirmed" },
    { Name = "Paper3", Kind = "Prompt", Path = { "AREA51", "MeetingRoom", "DeadGuy", "Paper", "ProximityPrompt" }, Evidence = "Client mapping confirmed" },
    { Name = "SecretPath1", Kind = "Touch", Path = { "AREA51", "SecretPath1", "Reward" }, Evidence = "World trigger lead" },
    { Name = "SecretPath2", Kind = "Touch", Path = { "AREA51", "SecretPath2", "Reward" }, Evidence = "World trigger lead" },
    { Name = "SecretPath3", Kind = "Touch", Path = { "AREA51", "SecretPath3", "Reward" }, Evidence = "World trigger lead" },
    { Name = "SecretPath4", Kind = "Touch", Path = { "AREA51", "SecretPath4", "Reward" }, Evidence = "World trigger lead" },
    { Name = "SecretPath5", Kind = "Touch", Path = { "AREA51", "SecretPath5", "Reward" }, Evidence = "World trigger lead" },
    { Name = "SecretPath6", Kind = "Touch", Path = { "AREA51", "SecretPath6", "Reward" }, Evidence = "World trigger lead" },
    { Name = "Alien", Kind = "Touch", Path = { "AREA51", "AlienExit", "Reward" }, Evidence = "World trigger lead; objective relation unverified" },
    { Name = "ExecutionRoom", Kind = "Touch", Path = { "AREA51", "ExecutionRoom", "Reward" }, Evidence = "World trigger lead" },
    { Name = "Giant", Kind = "Touch", Path = { "AREA51", "RadioactiveArea", "GiantZombieRoom", "GiantZombieEngine", "Trigger" }, Evidence = "World trigger lead; server condition unknown" },
    { Name = "ZombieMorph", Kind = "Touch", Path = { "AREA51", "Outside", "Hangar", "Right", "Zombie Morph", "TheButton" }, Evidence = "World trigger lead; checklist relation unverified" },
    { Name = "M14", Kind = "Weapon", Path = { "Weapons", "M14" }, Evidence = "Weapon interaction surface; requirement unknown" },
    { Name = "M16A2/M203", Kind = "Weapon", Path = { "Weapons", "M16A2/M203" }, Evidence = "Weapon interaction surface; requirement unknown" },
    { Name = "MP5k", Kind = "Weapon", Path = { "Weapons", "MP5k" }, Evidence = "Weapon interaction surface; requirement unknown" },
    { Name = "R870", Kind = "Weapon", Path = { "Weapons", "R870" }, Evidence = "Weapon interaction surface; requirement unknown" },
    { Name = "RayGun", Kind = "Weapon", Path = { "Weapons", "RayGun" }, Evidence = "Weapon interaction surface; requirement unknown" },
    { Name = "SVD", Kind = "Weapon", Path = { "Weapons", "SVD" }, Evidence = "Weapon interaction surface; requirement unknown" },
    { Name = "Desert Eagle", Kind = "Weapon", Path = { "Weapons", "Desert Eagle" }, Evidence = "Weapon interaction surface; requirement unknown" },
    { Name = "PackAPunch", Kind = "PAP", Path = { "PACKAPUNCH", "GUI" }, Evidence = "Native PAP GUI transaction path; checklist flag is verified by read-back only" },
    { Name = "AmmoBag", Kind = "Ammo", Path = { "AREA51", "PlantRoom", "Box of Shells", "Box" }, Evidence = "AmmoBag checklist entry; shell-box Ammo Script and TouchInterest mapped" },
}

local function waitForChecklistFlag(flag, timeout)
    if not flag or not flag:IsA("BoolValue") then return false end
    local deadline = os.clock() + (timeout or 2.5)
    repeat
        if flag.Value then return true end
        task.wait(0.15)
    until os.clock() >= deadline
    return flag.Value
end

local function runPersonnelAssistant()
    if game.PlaceId ~= 2092166489 and game.PlaceId ~= 5740483929 and game.PlaceId ~= 3182083477 then
        notify("SATKIA Personnel Assistant", "This assistant is restricted to Classic, Hard Classic and Extreme Classic", "Warning")
        return
    end
    local player, character, humanoid = getContext()
    local secrets = readChecklist(player)
    if not player or not secrets then
        notify("SATKIA Personnel Assistant", "Backpack.Secrets checklist is unavailable", "Warning")
        return
    end
    local completed, attempted, changed, unavailable = 0, 0, 0, 0
    local startCharacter = character
    for _, step in ipairs(PERSONNEL_STEPS) do
        if player.Character ~= startCharacter or humanoid.Health <= 0 then break end
        local flag = secrets:FindFirstChild(step.Name)
        if flag and flag:IsA("BoolValue") and flag.Value then
            completed += 1
            continue
        end
        if step.Kind == "Unknown" or not step.Path then
            unavailable += 1
            continue
        end
        if step.Kind == "PAP" then
            runAutoPackAPunch("Direct")
            if waitForChecklistFlag(flag, 3) then changed += 1; completed += 1 else unavailable += 1 end
            continue
        elseif step.Kind == "Ammo" then
            local ammoTargets = getAmmoTargets()
            local ammoVisited = false
            for _, ammoTarget in ipairs(ammoTargets) do
                local arrived = teleportTouchAndReturn(ammoTarget.Part, 1.25, 0.45)
                if arrived then ammoVisited = true; task.wait(0.8) end
            end
            if ammoVisited then attempted += 1 else unavailable += 1 end
            if waitForChecklistFlag(flag, 2.5) then changed += 1; completed += 1 end
            continue
        end
        local target = resolvePath(workspace, step.Path)
        if not target then
            unavailable += 1
            continue
        end
        local prompt = step.Kind == "Prompt" and target or nil
        local part
        if target:IsA("BasePart") then
            part = target
        elseif target:IsA("ProximityPrompt") then
            part = target.Parent
        elseif step.Kind == "Weapon" then
            local hitbox = target:FindFirstChild("Hitbox")
            part = hitbox
            prompt = hitbox and hitbox:FindFirstChildOfClass("ProximityPrompt")
        else
            part = target:FindFirstChildWhichIsA("BasePart", true)
        end
        if not part or not part:IsA("BasePart") then unavailable += 1; continue end
        local arrived, interactionMessage
        if prompt then
            arrived, interactionMessage = teleportPromptAndReturn(prompt)
        elseif step.Kind == "Touch" then
            arrived, interactionMessage = teleportTouchAndReturn(part, 1.25, 0.4)
        elseif step.Kind == "Weapon" and part:FindFirstChildOfClass("TouchTransmitter") then
            arrived, interactionMessage = teleportTouchAndReturn(part, 1.25, 0.4)
        else
            -- Unknown interaction type: do not blindly trigger an arbitrary part.
            arrived, interactionMessage = false, "no verified native interaction mechanism for this target"
        end
        if not arrived then
            unavailable += 1
            if runtime and runtime.Log then runtime.Log:Warn("Personnel %s: %s", step.Name, tostring(interactionMessage)) end
            continue
        end
        attempted += 1
        if waitForChecklistFlag(flag, 2.5) then changed += 1; completed += 1 end
    end
    local remaining = 0
    for _, child in ipairs(secrets:GetChildren()) do
        if child:IsA("BoolValue") and not child.Value then remaining += 1 end
    end
    notify("SATKIA Personnel Assistant", string.format("Checklist read-back: %d complete / %d remaining. Visited %d mapped interaction leads; %d newly completed during this run; %d unavailable or intentionally skipped because their source requirements are unknown. No checklist values were written.", completed, remaining, attempted, changed, unavailable), changed > 0 and "Success" or "Info")
end

-- Adaptive Objective Runner: re-resolves incomplete checklist tasks after every
-- interaction, prioritizes the nearest supported native target, and confirms via
-- replicated checklist read-back. It never writes checklist values.
local function objectiveTarget(step, root)
    if step.Kind == "PAP" then
        local machine = workspace:FindFirstChild("PACKAPUNCH")
        if not machine then return nil end
        if machine:IsA("BasePart") then return machine end
        return machine:FindFirstChildWhichIsA("BasePart", true)
    elseif step.Kind == "Ammo" then
        local best, bestDistance
        for _, entry in ipairs(getAmmoTargets()) do
            local distance = (root.Position - entry.Part.Position).Magnitude
            if not bestDistance or distance < bestDistance then best, bestDistance = entry.Part, distance end
        end
        return best
    end
    if not step.Path then return nil end
    local target = resolvePath(workspace, step.Path)
    if not target then return nil end
    if target:IsA("ProximityPrompt") then
        local host = target.Parent
        local part = host and (host:IsA("BasePart") and host or host:FindFirstChildWhichIsA("BasePart", true))
        return part, target
    end
    if target:IsA("BasePart") then
        if step.Kind == "Weapon" then
            local hitbox = target:FindFirstChild("Hitbox")
            if hitbox and hitbox:IsA("BasePart") then return hitbox, hitbox:FindFirstChildOfClass("ProximityPrompt") end
        end
        return target
    end
    if step.Kind == "Weapon" then
        local hitbox = target:FindFirstChild("Hitbox")
        if hitbox and hitbox:IsA("BasePart") then return hitbox, hitbox:FindFirstChildOfClass("ProximityPrompt") end
    end
    local part = target:FindFirstChildWhichIsA("BasePart", true)
    local prompt = target:FindFirstChildWhichIsA("ProximityPrompt", true)
    return part, prompt
end

local function executeObjectiveStep(step, part, prompt)
    if step.Kind == "PAP" then
        runAutoPackAPunch("Direct")
        return true, "native Pack-a-Punch workflow requested"
    elseif step.Kind == "Ammo" then
        getAmmo()
        return true, "native shell-box workflow requested"
    elseif prompt then
        return teleportPromptAndReturn(prompt)
    elseif step.Kind == "Touch" or step.Kind == "Weapon" then
        if not part or not part:FindFirstChildOfClass("TouchTransmitter") then
            return false, "mapped target has no verified TouchTransmitter"
        end
        return teleportTouchAndReturn(part, 1.25, 0.4)
    end
    return false, "no verified native interaction for this objective"
end

local function runAdaptiveObjectiveRunner()
    if not isClassicPlace() then
        notify("SATKIA Objective Runner", "Currently supported in Classic, Hard Classic and Extreme Classic only.", "Warning")
        return
    end
    local player, character, humanoid, root = getContext()
    local secrets = readChecklist(player)
    if not player or not secrets then
        notify("SATKIA Objective Runner", "Backpack.Secrets checklist is unavailable.", "Warning")
        return
    end
    local attempted, confirmed, failed, unsupported = {}, 0, 0, 0
    local initialPivot = character:GetPivot()
    local maxActions, actionCount = #PERSONNEL_STEPS, 0
    local started = os.clock()
    while actionCount < maxActions and os.clock() - started < 150 do
        if player.Character ~= character or humanoid.Health <= 0 then break end
        local bestStep, bestPart, bestPrompt, bestDistance
        local remaining = 0
        -- Re-read checklist state and re-discover targets after each interaction.
        for _, step in ipairs(PERSONNEL_STEPS) do
            local flag = secrets:FindFirstChild(step.Name)
            if flag and flag:IsA("BoolValue") and not flag.Value then
                remaining += 1
                if not attempted[step.Name] then
                    local part, prompt = objectiveTarget(step, root)
                    if part and part:IsA("BasePart") and part:IsDescendantOf(workspace) then
                        local distance = (root.Position - part.Position).Magnitude
                        if not bestDistance or distance < bestDistance then
                            bestStep, bestPart, bestPrompt, bestDistance = step, part, prompt, distance
                        end
                    else
                        attempted[step.Name] = true
                        unsupported += 1
                    end
                end
            end
        end
        if remaining == 0 or not bestStep then break end
        attempted[bestStep.Name] = true
        actionCount += 1
        local flag = secrets:FindFirstChild(bestStep.Name)
        local ok, reason = executeObjectiveStep(bestStep, bestPart, bestPrompt)
        if ok and waitForChecklistFlag(flag, 4.0) then
            confirmed += 1
            if runtime and runtime.Log then runtime.Log:Info("Objective confirmed: %s", bestStep.Name) end
        else
            failed += 1
            if runtime and runtime.Log then runtime.Log:Warn("Objective not confirmed: %s (%s)", bestStep.Name, tostring(reason)) end
        end
        task.wait(0.15)
    end
    pcall(function()
        if player.Character == character and humanoid.Health > 0 then character:PivotTo(initialPivot) end
    end)
    local completed, stillRemaining = 0, 0
    for _, child in ipairs(secrets:GetChildren()) do
        if child:IsA("BoolValue") then
            if child.Value then completed += 1 else stillRemaining += 1 end
        end
    end
    local stopped = (player.Character ~= character or humanoid.Health <= 0) and " Character changed or died; stopped safely." or ""
    notify("SATKIA Adaptive Objective Runner", string.format(
        "Checklist read-back: %d complete / %d remaining. Newly confirmed: %d. Attempted: %d. Unconfirmed: %d. Unsupported/unmapped: %d.%s",
        completed, stillRemaining, confirmed, actionCount, failed, unsupported, stopped
    ), confirmed > 0 and "Success" or "Info")
end

-- Full Mission Director: one bounded controller for all source-mapped Classic
-- personnel tasks. It re-resolves each target, ranks by task utility and distance,
-- verifies the real Secrets BoolValue after each native workflow, and supports a
-- cooperative stop. Unknown or unmapped objectives are reported, never guessed.
local missionRunning = false
local missionStopRequested = false

local function missionTaskWeight(step)
    if step.Kind == "PAP" then return 95 end
    if step.Kind == "Ammo" then return 85 end
    if step.Kind == "Prompt" then return 70 end
    if step.Kind == "Touch" then return 55 end
    if step.Kind == "Weapon" then return 40 end
    return 0
end

local function missionChecklistSnapshot(secrets, root)
    local known = {}
    for _, step in ipairs(PERSONNEL_STEPS) do known[step.Name] = step end
    local rows = { Total = 0, Complete = 0, Remaining = 0, Ready = {}, Unmapped = {}, MissingTarget = {} }
    for _, flag in ipairs(secrets:GetChildren()) do
        if flag:IsA("BoolValue") then
            rows.Total += 1
            if flag.Value then
                rows.Complete += 1
            else
                rows.Remaining += 1
                local step = known[flag.Name]
                if not step or step.Kind == "Unknown" or not step.Path then
                    table.insert(rows.Unmapped, flag.Name)
                else
                    local part, prompt = objectiveTarget(step, root)
                    if part and part:IsA("BasePart") and part:IsDescendantOf(workspace) then
                        table.insert(rows.Ready, { Step = step, Flag = flag, Part = part, Prompt = prompt })
                    else
                        table.insert(rows.MissingTarget, flag.Name)
                    end
                end
            end
        end
    end
    table.sort(rows.Unmapped)
    table.sort(rows.MissingTarget)
    return rows
end

local function runMissionDirector()
    if missionRunning then
        notify("SATKIA Mission Director", "A mission run is already active.", "Warning")
        return
    end
    if not isClassicPlace() then
        notify("SATKIA Mission Director", "Personnel mission automation is currently mapped for Classic, Hard Classic and Extreme Classic.", "Warning")
        return
    end
    local player, character, humanoid, root = getContext()
    local secrets = readChecklist(player)
    if not player or not secrets then
        notify("SATKIA Mission Director", "Backpack.Secrets checklist is unavailable.", "Warning")
        return
    end

    missionRunning, missionStopRequested = true, false
    task.spawn(function()
        local origin = character:GetPivot()
        local attempts, confirmed, failed, unavailable = {}, 0, 0, 0
        local actionCount, started = 0, os.clock()
        local maxActions = #PERSONNEL_STEPS * 2
        local maxDuration = 210
        local fatalError

        local ok, err = xpcall(function()
            while not missionStopRequested and actionCount < maxActions and os.clock() - started < maxDuration do
                if player.Character ~= character or humanoid.Health <= 0 then break end

                -- Rebuild the candidate set from the live checklist and live world every pass.
                local snapshot = missionChecklistSnapshot(secrets, root)
                local best, bestScore
                for _, candidate in ipairs(snapshot.Ready) do
                    local name = candidate.Step.Name
                    local used = attempts[name] or 0
                    if used < 2 then
                        local distance = (root.Position - candidate.Part.Position).Magnitude
                        local score = missionTaskWeight(candidate.Step) * 100 - distance
                        if not bestScore or score > bestScore then
                            best, bestScore = candidate, score
                        end
                    end
                end

                -- No supported candidates remain. Unknown and missing targets are reported below,
                -- rather than being repeatedly rescanned for the entire run timeout.
                if not best then break end
                local step, flag = best.Step, best.Flag
                attempts[step.Name] = (attempts[step.Name] or 0) + 1
                actionCount += 1

                -- Resolve again immediately before acting to avoid stale streamed-out instances.
                local part, prompt = objectiveTarget(step, root)
                local actionOK, reason = false, "target disappeared before execution"
                if part and part:IsA("BasePart") and part:IsDescendantOf(workspace) then
                    actionOK, reason = executeObjectiveStep(step, part, prompt)
                end
                local verified = actionOK and waitForChecklistFlag(flag, 4.5)
                if verified then
                    confirmed += 1
                    if runtime and runtime.Log then runtime.Log:Info("Mission Director confirmed: %s", step.Name) end
                else
                    failed += 1
                    if runtime and runtime.Log then runtime.Log:Warn("Mission Director did not confirm %s: %s", step.Name, tostring(reason)) end
                    if attempts[step.Name] >= 2 then unavailable += 1 end
                    task.wait(0.35)
                end
                task.wait(0.12)
            end
        end, function(message)
            return debug and debug.traceback and debug.traceback(tostring(message), 2) or tostring(message)
        end)
        if not ok then fatalError = tostring(err) end

        -- Restore only the same living character; never move a replacement character.
        pcall(function()
            if player.Character == character and humanoid.Health > 0 then character:PivotTo(origin) end
        end)

        local final = missionChecklistSnapshot(secrets, root)
        local attemptedNames = {}
        for name in pairs(attempts) do table.insert(attemptedNames, name) end
        table.sort(attemptedNames)
        local stopReason = missionStopRequested and " User stop requested." or ""
        if player.Character ~= character or humanoid.Health <= 0 then
            stopReason = stopReason .. " Character changed or died; stopped safely."
        elseif os.clock() - started >= maxDuration then
            stopReason = stopReason .. " Time limit reached."
        elseif actionCount >= maxActions then
            stopReason = stopReason .. " Action limit reached."
        end
        missionRunning = false
        if fatalError then
            notify("SATKIA Mission Director", "Run stopped after an internal error: " .. string.sub(fatalError, 1, 240), "Error")
            if runtime and runtime.Log then runtime.Log:Error("Mission Director error: %s", fatalError) end
            return
        end
        notify("SATKIA Mission Director", string.format(
            "Mission pass finished. Checklist: %d/%d complete (%d remaining). Newly confirmed: %d. Actions: %d. Unconfirmed attempts: %d. Mapped targets unavailable: %d. Unmapped entries: %d.%s",
            final.Complete, final.Total, final.Remaining, confirmed, actionCount, failed, #final.MissingTarget + unavailable, #final.Unmapped, stopReason
        ), confirmed > 0 and "Success" or "Info")
        if runtime and runtime.Log then
            runtime.Log:Info("Mission Director attempted tasks: %s", #attemptedNames > 0 and table.concat(attemptedNames, ", ") or "none")
        end
    end)
end

local function stopMissionDirector()
    if not missionRunning then
        notify("SATKIA Mission Director", "No mission run is active.", "Info")
        return
    end
    missionStopRequested = true
    notify("SATKIA Mission Director", "Stop requested. The current native interaction will finish and return before the controller stops.", "Warning")
end

local function init(env)
    runtime = env.Jkrouzt
end

return {
    {
        Name = "SATKIAAutoPackAPunchStepwise",
        Description = "Stepwise Classic Auto PAP: checks native kill eligibility, teleports into the PACKAPUNCH.GUI touch trigger, waits for the game's PAP GUI, selects an eligible owned weapon, and activates the original GUI callbacks. Never calls PAPStarted/PAPFinished directly.",
        Category = "SATKIA",
        Type = "Feature",
        UI = { Control = "Button", Label = "AUTO PACK-A-PUNCH (STEPWISE)", Width = 250, OnClick = function() runAutoPackAPunch("Stepwise") end },
        Init = init,
    },
    {
        Name = "SATKIAAutoPackAPunchDirect",
        Description = "Direct Classic Auto PAP: preflights kill count and owned weapon eligibility, opens the native machine GUI by touching its GUI part, then selects and confirms through the game's original GUI callbacks.",
        Category = "SATKIA",
        Type = "Feature",
        UI = { Control = "Button", Label = "AUTO PACK-A-PUNCH (DIRECT)", Width = 250, OnClick = function() runAutoPackAPunch("Direct") end },
        Init = init,
    },
    {
        Name = "SATKIAGetAmmo",
        Description = "Teleports to each source-mapped Classic shell-box TouchTransmitter, uses firetouchinterest when available, returns to the saved character pivot, then verifies ammo/checklist feedback. Never writes ammo or checklist values.",
        Category = "SATKIA",
        Type = "Feature",
        UI = { Control = "Button", Label = "GET AMMO (TELEPORT + TOUCH + RETURN)", Width = 220, OnClick = getAmmo },
        Init = init,
    },
    {
        Name = "SATKIAPersonnelRouteAssistant",
        Description = "Classic Personnel automation. Uses teleport-interact-return for mapped touch parts and prompts, native PAP GUI flow, and checklist read-back after each task. Unknown interactions are skipped rather than guessed; never writes checklist values or directly fires PAP transaction remotes.",
        Category = "SATKIA",
        Type = "Feature",
        UI = { Control = "Button", Label = "AUTO PERSONNEL (TELEPORT + RETURN)", Width = 240, OnClick = runPersonnelAssistant },
        Init = init,
    },
    {
        Name = "SATKIAAdaptiveObjectiveRunner",
        Description = "Dynamically selects the nearest incomplete supported personnel objective, performs its native interaction, and re-reads checklist state before continuing.",
        Category = "SATKIA",
        Type = "Feature",
        UI = { Control = "Button", Label = "NEXT OBJECTIVE", Width = 245, OnClick = runAdaptiveObjectiveRunner },
        Init = init,
    },
    {
        Name = "SATKIAMissionDirector",
        Description = "Unified Classic mission controller: discovers all live checklist flags, ranks resolvable mapped objectives by utility and distance, executes native interactions, verifies replicated flags, retries once, reports unmapped/missing targets, and restores the starting pivot.",
        Category = "SATKIA",
        Type = "Feature",
        UI = { Control = "Button", Label = "RUN FULL MISSION", Width = 270, OnClick = runMissionDirector },
        Init = init,
    },
    {
        Name = "SATKIAStopMissionDirector",
        Description = "Requests a cooperative stop after the current native interaction and return step.",
        Category = "SATKIA",
        Type = "Feature",
        UI = { Control = "Button", Label = "STOP MISSION DIRECTOR", Width = 220, OnClick = stopMissionDirector },
        Init = init,
    },
}
