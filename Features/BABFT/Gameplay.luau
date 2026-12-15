-- Build A Boat For Treasure: progression telemetry and a cancellable, source-derived reward farm.
-- Seasonal/event systems are intentionally excluded. No Universal feature is duplicated here.
local runtime

local function notify(title, message, level)
    if runtime and runtime.UI then
        runtime.UI:Notify(title, message, level or "Info", 4)
    end
end

local function getDataValue(player, name)
    local data = player and player:FindFirstChild("Data")
    local value = data and data:FindFirstChild(name)
    return value and value.Value or nil
end

local function getNormalStages(workspace)
    local boatStages = workspace:FindFirstChild("BoatStages")
    local normalStages = boatStages and boatStages:FindFirstChild("NormalStages")
    if not normalStages then return {}, "BoatStages.NormalStages is unavailable" end

    local stages = {}
    for _, child in ipairs(normalStages:GetChildren()) do
        local index = tonumber(string.match(child.Name, "^CaveStage(%d+)$"))
        local darkness = child:FindFirstChild("DarknessPart")
        if index and darkness and darkness:IsA("BasePart") then
            stages[#stages + 1] = { Index = index, Model = child, Part = darkness }
        end
    end
    table.sort(stages, function(a, b) return a.Index < b.Index end)
    return stages
end

local function getLivingCharacter(player)
    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not humanoid or humanoid.Health <= 0 or not root then
        return nil
    end
    return character, humanoid, root
end

local function updateProgress(jk, player, session)
    local gold = getDataValue(player, "Gold")
    local blocks = getDataValue(player, "GoldBlock")
    if session.StartGold == nil and type(gold) == "number" then session.StartGold = gold end
    if session.StartBlocks == nil and type(blocks) == "number" then session.StartBlocks = blocks end
    local goldDelta = type(gold) == "number" and session.StartGold ~= nil and gold - session.StartGold or 0
    local blockDelta = type(blocks) == "number" and session.StartBlocks ~= nil and blocks - session.StartBlocks or 0
    local elapsed = math.max(1, os.clock() - session.StartedAt)
    jk.State:Set("runtime.babft.gold", tostring(goldDelta))
    jk.State:Set("runtime.babft.goldBlocks", tostring(blockDelta))
    jk.State:Set("runtime.babft.goldPerMinute", tostring(math.floor(goldDelta * 60 / elapsed)))
end

local function refreshStageIndex()
    local jk = runtime
    if not jk then return end
    local stages, reason = getNormalStages(jk.Services.Workspace)
    if #stages == 0 then
        jk.State:Set("runtime.babft.stageSummary", reason or "No stages found")
        jk.State:Set("runtime.babft.stageCount", "0")
        return
    end

    local stageInfo = jk.Services.Workspace:FindFirstChild("BoatStages")
    stageInfo = stageInfo and stageInfo:FindFirstChild("StageInfo")
    local described = 0
    if stageInfo then
        for _, item in ipairs(stageInfo:GetChildren()) do
            if item.Name:match("^Stage%d+$") then
                described += 1
            end
        end
    end
    jk.State:Set("runtime.babft.stageCount", tostring(#stages))
    jk.State:Set("runtime.babft.stageSummary", string.format("%d route stages · %d metadata entries", #stages, described))
end

local function runTracker(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local player = jk.Services.Players.LocalPlayer
    local initialGold = tonumber(getDataValue(player, "Gold"))
    local initialBlocks = tonumber(getDataValue(player, "GoldBlock"))
    local session = { StartGold = initialGold, StartBlocks = initialBlocks, StartedAt = os.clock() }
    refreshStageIndex()

    scope:Connect(player.ChildAdded, function(child)
        if child.Name == "Data" then task.defer(refreshStageIndex) end
    end)
    scope:Spawn(function()
        while true do
            updateProgress(jk, player, session)
            refreshStageIndex()
            task.wait(1)
        end
    end)
end

local function stageBrowserRefresh()
    refreshStageIndex()
    local jk = runtime
    if jk then
        notify("BABFT Stage Intelligence", jk.State:Get("runtime.babft.stageSummary") or "Stage scan completed", "Info")
    end
end

local function farmGold(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local player, workspace = jk.Services.Players.LocalPlayer, jk.Services.Workspace
    local tweenService = jk.Services.TweenService
    local activeTween
    local active = true
    local currentCharacter, returnCFrame
    local lastGold = tonumber(getDataValue(player, "Gold")) or 0
    local lastBlocks = tonumber(getDataValue(player, "GoldBlock")) or 0
    local lastCycleAt = os.clock()

    -- The scope cancels the worker first, then restores the character position if the
    -- feature is switched off mid-route. The farm avoids global physics changes.
    scope:OnCleanup(function()
        active = false
        if activeTween then pcall(function() activeTween:Cancel() end); activeTween = nil end
        if currentCharacter and player.Character == currentCharacter and returnCFrame then
            local humanoid = currentCharacter:FindFirstChildOfClass("Humanoid")
            local root = currentCharacter:FindFirstChild("HumanoidRootPart")
            if humanoid and humanoid.Health > 0 and root then
                pcall(function() currentCharacter:PivotTo(returnCFrame) end)
            end
        end
    end)

    local function waitActive(seconds)
        local deadline = os.clock() + seconds
        while active and os.clock() < deadline do task.wait(0.1) end
        return active
    end

    local function waitForCharacter(timeout)
        local deadline = os.clock() + timeout
        while active and os.clock() < deadline do
            local character, humanoid, root = getLivingCharacter(player)
            if character then return character, humanoid, root end
            task.wait(0.1)
        end
        return nil
    end

    local function waitForRewardStats(timeout)
        local deadline = os.clock() + timeout
        while active and os.clock() < deadline do
            local gold = tonumber(getDataValue(player, "Gold"))
            local blocks = tonumber(getDataValue(player, "GoldBlock"))
            if gold ~= nil and blocks ~= nil then return gold, blocks end
            task.wait(0.2)
        end
        return nil, nil
    end

    local function holdAt(targetCFrame, seconds, root)
        local deadline = os.clock() + seconds
        while active and os.clock() < deadline do
            if not root.Parent then return false end
            root.CFrame = targetCFrame
            root.AssemblyAngularVelocity = Vector3.zero
            root.AssemblyLinearVelocity = Vector3.zero
            if not waitActive(0.1) then return false end
        end
        return active
    end

    local function collectGoldenChest(root)
        local boatStages = workspace:FindFirstChild("BoatStages")
        local normal = boatStages and boatStages:FindFirstChild("NormalStages")
        local endStage = normal and normal:FindFirstChild("TheEnd")
        local chest = endStage and endStage:FindFirstChild("GoldenChest")
        local trigger = chest and chest:FindFirstChild("Trigger")
        if not trigger or not trigger:IsA("BasePart") then
            return false, "Golden Chest trigger not found"
        end

        for attempt = 1, 3 do
            if not active or not root.Parent then return false, "Stopped" end
            root.AssemblyAngularVelocity = Vector3.zero
            root.AssemblyLinearVelocity = Vector3.zero
            local chestPosition = trigger.CFrame + Vector3.new(0, 3, 0)
            if not holdAt(chestPosition, 0.9, root) then return false, "Stopped" end
        end
        return true
    end

    local function claimReward(beforeGold, beforeBlocks)
        local remote = workspace:FindFirstChild("ClaimRiverResultsGold")
        if not remote or not remote:IsA("RemoteEvent") then
            notify("BABFT Gold Farm", "ClaimRiverResultsGold RemoteEvent was not found", "Warning")
            return
        end
        local deadline = os.clock() + 3
        repeat
            if not active then return end
            pcall(function() remote:FireServer() end)
            if not waitActive(0.25) then return end
            local gold = tonumber(getDataValue(player, "Gold")) or beforeGold
            local blocks = tonumber(getDataValue(player, "GoldBlock")) or beforeBlocks
            if gold ~= beforeGold or blocks ~= beforeBlocks then break end
        until os.clock() >= deadline
    end

    scope:Spawn(function()
        while active do
            local character, humanoid, root = waitForCharacter(12)
            if not character then
                notify("BABFT Gold Farm", "Waiting for a living character timed out", "Warning")
                break
            end
            currentCharacter = character
            returnCFrame = root.CFrame
            local statGold, statBlocks = waitForRewardStats(10)
            if statGold == nil or statBlocks == nil then
                notify("BABFT Gold Farm", "Gold / GoldBlock stats were not ready; farm stopped safely", "Warning")
                break
            end
            lastGold, lastBlocks = statGold, statBlocks

            local stages, reason = getNormalStages(workspace)
            if #stages == 0 then
                notify("BABFT Gold Farm", reason or "No valid CaveStage route found", "Warning")
                break
            end

            local mode = jk.State:Get("settings.babft.farmMode") or "Gold + Gold Blocks"
            local blocksOnly = mode == "Gold Blocks Only"
            local goldOnly = mode == "Gold Only"
            local stageLimit = blocksOnly and 1 or #stages
            local beforeGold = tonumber(getDataValue(player, "Gold")) or lastGold
            local beforeBlocks = tonumber(getDataValue(player, "GoldBlock")) or lastBlocks
            local routeFailed = false

            if blocksOnly then
                local stage = stages[1]
                if not stage or not stage.Part.Parent then
                    routeFailed = true
                else
                    jk.State:Set("runtime.babft.farmStatus", "Triggering Gold Block route")
                    for attempt = 1, 3 do
                        if not active or player.Character ~= character or humanoid.Health <= 0 then routeFailed = true; break end
                        root.AssemblyAngularVelocity = Vector3.zero
                        root.AssemblyLinearVelocity = Vector3.zero
                        root.CFrame = stage.Part.CFrame + Vector3.new(0, 3, 0)
                        activeTween = tweenService:Create(root, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = stage.Part.CFrame + Vector3.new(0, 3, 0) })
                        activeTween:Play()
                        if not waitActive(0.7) then return end
                    end
                    if not routeFailed and active then
                        root.AssemblyAngularVelocity = Vector3.zero
                        root.AssemblyLinearVelocity = Vector3.zero
                        local blockTarget = stage.Part.CFrame + Vector3.new(0, 3, 0)
                        root.CFrame = blockTarget
                        if not holdAt(blockTarget, 2.0, root) then return end
                        activeTween = nil
                    end
                end
            else
                for index = 1, stageLimit do
                    if not active or player.Character ~= character or humanoid.Health <= 0 then
                        routeFailed = true
                        break
                    end
                    local stage = stages[index]
                    if not stage or not stage.Part.Parent then
                        routeFailed = true
                        break
                    end
                    local stageTarget = stage.Part.CFrame + Vector3.new(0, 3, 0)
                    jk.State:Set("runtime.babft.farmStatus", string.format("Stage %d / %d", stage.Index, stageLimit))
                    if not holdAt(stageTarget, 2.5, root) then return end
                end
            end

            if not active then return end
            if routeFailed then
                jk.State:Set("runtime.babft.farmStatus", "Route interrupted · retrying")
                if not waitActive(1) then return end
            else
                if not goldOnly then
                    jk.State:Set("runtime.babft.farmStatus", "Collecting Golden Chest")
                    local ok, chestReason = collectGoldenChest(root)
                    if not ok and chestReason ~= "Stopped" then
                        notify("BABFT Gold Farm", chestReason, "Warning")
                    end
                    if not active then return end
                end

                if player.Character == character and humanoid.Health > 0 then
                    -- The source farm marks the humanoid before resetting. Preserve that
                    -- game-specific marker when available, but never depend on it.
                    pcall(function() humanoid:AddTag("PreDeathN7N7N7yk") end)
                    jk.State:Set("runtime.babft.farmStatus", "Resetting for reward")
                    humanoid.Health = 0
                end

                local respawned = false
                local deadline = os.clock() + 12
                while active and os.clock() < deadline do
                    local nextCharacter, nextHumanoid, nextRoot = getLivingCharacter(player)
                    if nextCharacter and nextCharacter ~= character then
                        currentCharacter = nextCharacter
                        returnCFrame = nil
                        respawned = true
                        break
                    end
                    task.wait(0.1)
                end

                if active and respawned then
                    jk.State:Set("runtime.babft.farmStatus", "Claiming run reward")
                    claimReward(beforeGold, beforeBlocks)
                    local newGold = tonumber(getDataValue(player, "Gold")) or beforeGold
                    local newBlocks = tonumber(getDataValue(player, "GoldBlock")) or beforeBlocks
                    local elapsed = math.max(1, os.clock() - lastCycleAt)
                    local earned = math.max(0, newGold - beforeGold)
                    jk.State:Set("runtime.babft.lastRun", string.format("+%d Gold · +%d Gold Blocks", newGold - beforeGold, newBlocks - beforeBlocks))
                    jk.State:Set("runtime.babft.goldPerMinute", tostring(math.floor(earned * 60 / elapsed)))
                    lastGold, lastBlocks, lastCycleAt = newGold, newBlocks, os.clock()
                    jk.State:Set("runtime.babft.farmStatus", "Ready · next run")
                    waitActive(0.5)
                elseif active then
                    notify("BABFT Gold Farm", "Respawn was not detected; farm stopped safely", "Warning")
                    break
                end
            end
        end
        jk.State:Set("runtime.babft.farmStatus", "Stopped")
    end)
end


local function inspectOwnBoat()
    local jk = runtime
    local player = jk and jk.Services.Players.LocalPlayer
    local workspace = jk and jk.Services.Workspace
    if not player or not workspace then return end

    local bestModel, bestScore, bestParts = nil, 0, 0
    local descendants = workspace:GetDescendants()
    for _, model in ipairs(descendants) do
        if model:IsA("Model") then
            local seat = model:FindFirstChildWhichIsA("VehicleSeat", true) or model:FindFirstChildWhichIsA("Seat", true)
            if seat then
                local score = 0
                if model.Name == player.Name then score += 100 end
                if model.Parent and model.Parent.Name == player.Name then score += 80 end
                for key, value in pairs(model:GetAttributes()) do
                    local keyLower = string.lower(tostring(key))
                    if string.find(keyLower, "owner", 1, true) or string.find(keyLower, "creator", 1, true) then
                        if value == player.Name or value == player.UserId then score += 120 end
                    end
                end
                local owner = model:FindFirstChild("Owner")
                if owner and (owner:IsA("ObjectValue") and owner.Value == player
                    or (owner:IsA("StringValue") and owner.Value == player.Name)
                    or (owner:IsA("IntValue") and owner.Value == player.UserId)) then
                    score += 150
                end
                if score > 0 and score >= bestScore then
                    local count = 0
                    for _, part in ipairs(model:GetDescendants()) do if part:IsA("BasePart") then count += 1 end end
                    if score > bestScore or count > bestParts then
                        bestModel, bestScore, bestParts = model, score, count
                    end
                end
            end
        end
    end

    if not bestModel then
        jk.State:Set("runtime.babft.boatName", "No owner-matched build found")
        jk.State:Set("runtime.babft.boatParts", "—")
        jk.State:Set("runtime.babft.boatMass", "—")
        jk.State:Set("runtime.babft.boatConstraints", "—")
        jk.State:Set("runtime.babft.boatBounds", "—")
        notify("BABFT Boat Inspector", "No build could be matched confidently to the local player. No other player's boat was selected.", "Warning")
        return
    end

    local mass, constraints, parts = 0, 0, 0
    for _, item in ipairs(bestModel:GetDescendants()) do
        if item:IsA("BasePart") then
            parts += 1
            mass += item:GetMass()
        elseif item:IsA("Constraint") or item:IsA("JointInstance") then
            constraints += 1
        end
    end
    local _, bounds = bestModel:GetBoundingBox()
    jk.State:Set("runtime.babft.boatName", bestModel.Name .. " · owner match")
    jk.State:Set("runtime.babft.boatParts", tostring(parts))
    jk.State:Set("runtime.babft.boatMass", string.format("%.1f", mass))
    jk.State:Set("runtime.babft.boatConstraints", tostring(constraints))
    jk.State:Set("runtime.babft.boatBounds", string.format("%.1f × %.1f × %.1f", bounds.X, bounds.Y, bounds.Z))
    notify("BABFT Boat Inspector", string.format("Inspected %s · %d parts", bestModel.Name, parts), "Success")
end

return {
    {
        Name = "BABFTProgressTracker",
        Description = "Tracks session Gold, Gold Blocks, gold-per-minute and the live CaveStage / StageInfo counts",
        Category = "Build A Boat For Treasure",
        Type = "Feature",
        DefaultState = true,
        UI = {
            Control = "Group", Title = "Progress & Stage Intelligence", Collapsible = true, Collapsed = false, Gap = 5, Width = 250,
            Controls = {
                { Caption = "Gold earned", Control = "Stat", Label = "Gold this session", Value = "0", StatePath = "runtime.babft.gold", Width = 112 },
                { Caption = "Gold Blocks earned", Control = "Stat", Label = "Blocks this session", Value = "0", StatePath = "runtime.babft.goldBlocks", Width = 112 },
                { Caption = "Gold per minute", Control = "Stat", Label = "Gold / min", Value = "0", StatePath = "runtime.babft.goldPerMinute", Width = 112 },
                { Caption = "Stage index", Control = "Status", Name = "Stage index", Status = "Scanning", StatePath = "runtime.babft.stageSummary", Tone = "Info", Width = 220 },
                { Caption = "Refresh stage index", Control = "Button", Label = "REFRESH STAGE INDEX", Width = 190, OnClick = stageBrowserRefresh },
            },
        },
        Init = function(env)
            runtime = env.Jkrouzt
            local state = runtime.State
            if state:Get("runtime.babft.farmStatus") == nil then state:Set("runtime.babft.farmStatus", "Idle") end
            if state:Get("runtime.babft.stageSummary") == nil then state:Set("runtime.babft.stageSummary", "Not scanned") end
        end,
        Start = runTracker,
    },
    {
        Name = "BABFTBoatInspector",
        Description = "Read-only build diagnostics: matches the local player's boat using owner signals, then reports part count, mass, constraints and dimensions without modifying the build",
        Category = "Build A Boat For Treasure",
        Type = "Feature",
        UI = {
            Control = "Group", Title = "Boat Inspector", Collapsible = true, Collapsed = true, Gap = 5, Width = 250,
            Controls = {
                { Caption = "Boat match", Control = "Status", Name = "Detected build", Status = "Not scanned", StatePath = "runtime.babft.boatName", Tone = "Info", Width = 220 },
                { Caption = "Parts", Control = "Stat", Label = "BaseParts", Value = "—", StatePath = "runtime.babft.boatParts", Width = 100 },
                { Caption = "Mass", Control = "Stat", Label = "Approx. mass", Value = "—", StatePath = "runtime.babft.boatMass", Width = 100 },
                { Caption = "Constraints", Control = "Stat", Label = "Joints / constraints", Value = "—", StatePath = "runtime.babft.boatConstraints", Width = 110 },
                { Caption = "Dimensions", Control = "Status", Name = "Bounds", Status = "—", StatePath = "runtime.babft.boatBounds", Tone = "Info", Width = 220 },
                { Caption = "Scan", Control = "Button", Label = "SCAN MY BOAT", Width = 150, OnClick = inspectOwnBoat },
            },
        },
        Init = function(env)
            runtime = env.Jkrouzt
            local defaults = {
                ["runtime.babft.boatName"] = "Not scanned",
                ["runtime.babft.boatParts"] = "—",
                ["runtime.babft.boatMass"] = "—",
                ["runtime.babft.boatConstraints"] = "—",
                ["runtime.babft.boatBounds"] = "—",
            }
            for path, value in pairs(defaults) do if runtime.State:Get(path) == nil then runtime.State:Set(path, value) end end
        end,
    },
    {
        Name = "BABFTGoldFarm",
        Description = "Source-derived CaveStage traversal, Golden Chest collection and reward claiming; cancellable and without global gravity changes or event routes",
        Category = "Build A Boat For Treasure",
        Type = "Feature",
        DefaultState = false,
        UI = {
            Control = "Group", Title = "Gold Autofarm", Collapsible = true, Collapsed = false, Gap = 5, Width = 250,
            Controls = {
                -- Master on/off switch for this feature; a Group has no enable control of its own, so one must be
                -- placed inline here (no StatePath — it binds to the feature's own Start/Stop).
                { Caption = "Gold Autofarm", Control = "Toggle", Width = 62 },
                { Caption = "Farm mode", Control = "Dropdown", StatePath = "settings.babft.farmMode", Value = "Gold + Gold Blocks", Options = { "Gold + Gold Blocks", "Gold Only", "Gold Blocks Only" }, Width = 190 },
                { Caption = "Farm status", Control = "Status", Name = "Farm status", Status = "Idle", StatePath = "runtime.babft.farmStatus", Tone = "Info", Width = 220 },
                { Caption = "Last reward", Control = "Status", Name = "Last run", Status = "No run yet", StatePath = "runtime.babft.lastRun", Tone = "Success", Width = 220 },
            },
        },
        Init = function(env)
            runtime = env.Jkrouzt
            if runtime.State:Get("settings.babft.farmMode") == nil then
                runtime.State:Set("settings.babft.farmMode", "Gold + Gold Blocks")
            end
            if runtime.State:Get("runtime.babft.lastRun") == nil then
                runtime.State:Set("runtime.babft.lastRun", "No run yet")
            end
        end,
        Start = farmGold,
    },
}
