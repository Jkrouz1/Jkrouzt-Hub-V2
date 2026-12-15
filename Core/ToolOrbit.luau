-- Core/ToolOrbit: reversible local presentation for existing Tool instances.
-- No Handle clones, new joints, arbitrary remotes, or inventory destruction.
-- Backpack Tools may be temporarily parented to Workspace and are restored on stop
-- if the original Backpack still exists and the game has not moved/destroyed them.
local ToolOrbit = {}

local MAX_TOOLS = 6
local active = nil

local function clamp(value, low, high, fallback)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge or value == -math.huge then value = fallback end
    return math.clamp(value, low, high)
end

function ToolOrbit.ComputeCFrame(rootCFrame, mode, index, count, elapsed, options)
    -- Backward-compatible signature: ComputeCFrame(root, index, count, elapsed, options).
    if type(mode) ~= "string" then
        options = elapsed or {}
        elapsed = count
        count = index
        index = mode
        mode = "Tool Orbit"
    end
    options = options or {}
    count = math.max(1, math.floor(tonumber(count) or 1))
    index = math.clamp(math.floor(tonumber(index) or 1), 1, count)
    local radius = clamp(options.Radius, 2, 8, 3.25)
    local speed = clamp(options.Speed, 0.1, 3, 0.85)
    local height = clamp(options.Height, 0.5, 5, 1.6)
    local spacing = clamp(options.Spacing, 1, 5, 2)
    local distance = clamp(options.FollowDistance, 2, 12, 5)
    local time = clamp(elapsed, 0, 1e9, 0)
    local angle = time * speed + ((index - 1) * math.pi * 2 / count)
    local bob = math.sin(time * 1.4 + index * 0.7) * 0.18
    local offset
    if mode == "Following Trail" then
        offset = -rootCFrame.LookVector * (distance + (index - 1) * spacing) + Vector3.new(0, height + bob, 0)
    elseif mode == "Tool Pets" then
        local row = math.floor((index - 1) / 3)
        local column = (index - 1) % 3
        local side = (column - 1) * spacing
        local back = distance + row * spacing
        offset = -rootCFrame.LookVector * back + rootCFrame.RightVector * side + Vector3.new(0, height + bob, 0)
    else
        offset = Vector3.new(math.cos(angle) * radius, height + bob, math.sin(angle) * radius)
    end
    local position = rootCFrame.Position + offset
    local yaw = mode == "Tool Orbit" and (-angle + math.pi / 2) or 0
    return CFrame.new(position) * CFrame.Angles(0, yaw, 0)
end

local function safeGet(fn, fallback)
    local ok, value = pcall(fn)
    if ok then return value end
    return fallback
end

local function disconnectAll(list)
    for index = #list, 1, -1 do
        local connection = list[index]
        list[index] = nil
        pcall(function() connection:Disconnect() end)
    end
end

local function restoreItem(item, workspaceService)
    local tool, handle = item.Tool, item.Handle
    if not tool or not safeGet(function() return tool.Parent end, nil) then
        return false, "Tool was destroyed; original instance cannot be restored."
    end
    -- Never override a game/server move that happened while the effect was active.
    if tool.Parent ~= workspaceService then
        return false, "Tool was moved externally; original parent was left untouched."
    end
    if handle and safeGet(function() return handle.Parent end, nil) then
        pcall(function() handle.CFrame = item.CFrame end)
        pcall(function() handle.Anchored = item.Anchored end)
        pcall(function() handle.CanCollide = item.CanCollide end)
        pcall(function() handle.CanTouch = item.CanTouch end)
        pcall(function() handle.CanQuery = item.CanQuery end)
        pcall(function() handle.Massless = item.Massless end)
        pcall(function() handle.AssemblyLinearVelocity = item.LinearVelocity end)
        pcall(function() handle.AssemblyAngularVelocity = item.AngularVelocity end)
    end
    if item.OriginalParent then
        local parentAlive = safeGet(function() return item.OriginalParent.Parent end, true) ~= nil
        if not parentAlive then return false, "Original Tool parent no longer exists." end
        local ok = pcall(function() tool.Parent = item.OriginalParent end)
        if not ok then return false, "Could not restore original Tool parent." end
    end
    return true
end

function ToolOrbit.Stop(reason)
    local session = active
    active = nil
    if not session then return false, "No Fun Tool Works effect is running." end
    session.Stopping = true
    disconnectAll(session.Connections)
    if session.Connection then pcall(function() session.Connection:Disconnect() end) end
    local restored, failed = 0, 0
    for _, item in ipairs(session.Items) do
        local ok = restoreItem(item, session.Workspace)
        if ok then restored += 1 else failed += 1 end
    end
    session.Items = {}
    local suffix = reason and (" Reason: " .. tostring(reason)) or ""
    return failed == 0, string.format("%s stopped. Restored %d Tool(s); %d could not be restored.%s", session.Mode, restored, failed, suffix), {
        Restored = restored, Failed = failed,
    }
end

function ToolOrbit.StopAll(reason)
    return ToolOrbit.Stop(reason or "Stop All requested")
end

local function validateTool(tool, workspaceService, backpack)
    if not tool or not safeGet(function() return tool:IsA("Tool") end, false) then
        return nil, "Selection is not a Tool instance."
    end
    local parent = safeGet(function() return tool.Parent end, nil)
    if parent ~= workspaceService and parent ~= backpack then
        return nil, "Only Workspace-dropped or Backpack-owned Tools are supported; equipped/Character Tools are excluded."
    end
    local handle = safeGet(function() return tool:FindFirstChild("Handle") end, nil)
    if not handle or not safeGet(function() return handle:IsA("BasePart") end, false) then
        return nil, "Tool has no usable BasePart Handle."
    end
    local partCount = 0
    for _, descendant in ipairs(safeGet(function() return tool:GetDescendants() end, {})) do
        if safeGet(function() return descendant:IsA("BasePart") end, false) then partCount += 1 end
    end
    if partCount ~= 1 then
        return nil, "This mode currently supports single-part Tools only; multi-part assemblies are left untouched."
    end
    return { Tool = tool, Handle = handle, OriginalParent = parent }
end

function ToolOrbit.Start(mode, player, tools, workspaceService, runService, options)
    ToolOrbit.Stop("Replaced by a new Fun Tool Works effect")
    options = options or {}
    if mode ~= "Tool Orbit" and mode ~= "Following Trail" and mode ~= "Tool Pets" then
        return false, "Unknown Fun Tool Works mode."
    end
    if not player or not player.Character then return false, "Local character is unavailable." end
    if not workspaceService or not runService then return false, "Workspace or RunService is unavailable." end
    local root = options.TargetRoot or player.Character:FindFirstChild("HumanoidRootPart")
    if not root or not safeGet(function() return root:IsA("BasePart") end, false) then
        return false, "Target character root is unavailable."
    end
    if type(tools) ~= "table" or #tools == 0 then return false, "Select at least one Tool instance." end
    if #tools > MAX_TOOLS then return false, "Fun Tool Works is limited to six Tools per effect." end

    local backpack = safeGet(function() return player:FindFirstChildOfClass("Backpack") end, nil)
    local items, seen = {}, {}
    for _, tool in ipairs(tools) do
        if not seen[tool] then
            seen[tool] = true
            local item, reason = validateTool(tool, workspaceService, backpack)
            if not item then return false, tostring(tool and tool.Name or "Tool") .. ": " .. reason end
            item.CFrame = item.Handle.CFrame
            item.Anchored = item.Handle.Anchored
            item.CanCollide = item.Handle.CanCollide
            item.CanTouch = item.Handle.CanTouch
            item.CanQuery = safeGet(function() return item.Handle.CanQuery end, true)
            item.Massless = item.Handle.Massless
            item.LinearVelocity = item.Handle.AssemblyLinearVelocity
            item.AngularVelocity = item.Handle.AssemblyAngularVelocity
            items[#items + 1] = item
        end
    end
    if #items == 0 then return false, "No unique eligible Tool instances were selected." end

    -- Move only Backpack-owned instances, and only for the lifetime of this local effect.
    for _, item in ipairs(items) do
        if item.OriginalParent == backpack then
            local ok = pcall(function() item.Tool.Parent = workspaceService end)
            if not ok or item.Tool.Parent ~= workspaceService then
                for _, rollback in ipairs(items) do
                    if rollback.Tool.Parent == workspaceService and rollback.OriginalParent == backpack then
                        pcall(function() rollback.Tool.Parent = backpack end)
                    end
                end
                return false, "Could not temporarily present a Backpack Tool in Workspace; no effect started."
            end
        end
        local ok = pcall(function()
            item.Handle.Anchored = true
            item.Handle.CanCollide = false
            item.Handle.CanTouch = false
            pcall(function() item.Handle.CanQuery = false end)
        end)
        if not ok then
            for _, rollback in ipairs(items) do restoreItem(rollback, workspaceService) end
            return false, "Could not prepare Tool Handle; prior changes were rolled back where possible."
        end
    end

    local settings = {
        Radius = clamp(options.Radius, 2, 8, 3.25),
        Speed = clamp(options.Speed, 0.1, 3, 0.85),
        Height = clamp(options.Height, 0.5, 5, 1.6),
        Spacing = clamp(options.Spacing, 1, 5, 2),
        FollowDistance = clamp(options.FollowDistance, 2, 12, 5),
    }
    local session = {
        Mode = mode, Items = items, Root = root, Workspace = workspaceService,
        Time = 0, Settings = settings, Connections = {}, Stopping = false,
    }
    active = session

    for _, item in ipairs(items) do
        local connection = safeGet(function()
            return item.Tool.AncestryChanged:Connect(function(_, parent)
                if active == session and parent ~= workspaceService then
                    ToolOrbit.Stop("Tool left Workspace (unequipped, transferred, or game override detected)")
                end
            end)
        end, nil)
        if connection then session.Connections[#session.Connections + 1] = connection end
    end
    local character = player.Character
    local diedConnection = safeGet(function()
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        return humanoid and humanoid.Died:Connect(function()
            if active == session then ToolOrbit.Stop("Character died") end
        end)
    end, nil)
    if diedConnection then session.Connections[#session.Connections + 1] = diedConnection end
    local characterConnection = safeGet(function()
        return player.CharacterAdded:Connect(function()
            if active == session then ToolOrbit.Stop("Character respawned") end
        end)
    end, nil)
    if characterConnection then session.Connections[#session.Connections + 1] = characterConnection end

    local connected, connection = pcall(function()
        return runService.RenderStepped:Connect(function(dt)
            if active ~= session or session.Stopping then return end
            if not session.Root.Parent then ToolOrbit.Stop("Target root unavailable"); return end
            session.Time += math.min(tonumber(dt) or 0, 0.1)
            for index, item in ipairs(session.Items) do
                if item.Tool.Parent ~= workspaceService or not item.Handle.Parent then
                    ToolOrbit.Stop("Tool destroyed, transferred, or no longer available")
                    return
                end
                local ok, frame = pcall(ToolOrbit.ComputeCFrame, session.Root.CFrame, mode, index, #session.Items, session.Time, settings)
                if ok then
                    local moved = pcall(function() item.Handle.CFrame = frame end)
                    if not moved then ToolOrbit.Stop("Handle movement failed"); return end
                end
            end
        end)
    end)
    if not connected or not connection then
        ToolOrbit.Stop("RenderStepped connection failed")
        return false, "Could not start the frame update connection."
    end
    session.Connection = connection
    return true, string.format("%s started for %d actual Tool instance(s). Local presentation only; game/server changes may override it.", mode, #items), #items
end

function ToolOrbit.GetStatus()
    local session = active
    return {
        Running = session ~= nil,
        Mode = session and session.Mode or nil,
        Count = session and #session.Items or 0,
        Tools = session and (function()
            local names = {}
            for _, item in ipairs(session.Items) do names[#names + 1] = item.Tool.Name end
            return names
        end)() or {},
    }
end

ToolOrbit.Limits = { MaxTools = MAX_TOOLS, MinRadius = 2, MaxRadius = 8, MinSpeed = 0.1, MaxSpeed = 3 }
return ToolOrbit
