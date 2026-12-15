-- Core/ToolDropFind: bounded local drop requests and conservative Workspace Tool discovery.
-- No private remotes, synthetic key/touch input, or direct pickup reparenting.
local ToolDropFind = {}
ToolDropFind.__index = ToolDropFind

local MAX_BATCH = 20
local MAX_CYCLES = 10
local MIN_INTERVAL = 0.1
local MAX_INTERVAL = 5
local MAX_PROMPT_HOLD = 5
local RETRIEVE_CONFIRM_SECONDS = 2

local function safeGet(instance, property)
    local ok, value = pcall(function() return instance[property] end)
    return ok and value or nil
end

local function isTool(instance)
    local ok, value = pcall(function() return instance:IsA("Tool") end)
    return ok and value == true
end

local function getBackpack(player)
    local backpack = safeGet(player, "Backpack")
    if backpack then return backpack end
    local ok, found = pcall(function()
        return player:FindFirstChildOfClass("Backpack") or player:FindFirstChild("Backpack")
    end)
    return ok and found or nil
end

local function getRoot(player)
    local character = safeGet(player, "Character")
    if not character then return nil end
    local ok, root = pcall(function() return character:FindFirstChild("HumanoidRootPart") end)
    return ok and root or nil
end

local function getHumanoid(player)
    local character = safeGet(player, "Character")
    if not character then return nil end
    local ok, humanoid = pcall(function() return character:FindFirstChildOfClass("Humanoid") end)
    return ok and humanoid or nil
end

local function getToolPart(tool)
    local handle = safeGet(tool, "Handle")
    if handle and safeGet(handle, "Position") then return handle end
    local ok, part = pcall(function() return tool:FindFirstChildWhichIsA("BasePart", true) end)
    return ok and part or nil
end

local function getPickupPrompt(tool)
    local ok, prompt = pcall(function() return tool:FindFirstChildWhichIsA("ProximityPrompt", true) end)
    return ok and prompt or nil
end

local function isOwnedParent(player, parent)
    if not parent then return false end
    return parent == getBackpack(player) or parent == safeGet(player, "Character")
end

local function waitForParent(instance, expectedParent, timeout)
    local deadline = os.clock() + (timeout or 0.5)
    repeat
        if safeGet(instance, "Parent") == expectedParent then return true end
        task.wait(0.05)
    until os.clock() >= deadline
    return safeGet(instance, "Parent") == expectedParent
end

local function getWorkspacePath(instance, workspaceService)
    local names = { tostring(safeGet(instance, "Name") or "Tool") }
    local current = safeGet(instance, "Parent")
    local depth = 0
    while current and current ~= workspaceService and depth < 16 do
        table.insert(names, 1, tostring(safeGet(current, "Name") or "?"))
        current = safeGet(current, "Parent")
        depth += 1
    end
    if #names == 0 then return "Workspace" end
    return "Workspace/" .. table.concat(names, "/")
end

local function describeEntry(entry, root, workspaceService)
    local tool = entry.Tool
    local part = getToolPart(tool)
    local prompt = getPickupPrompt(tool)
    local distance
    if root and part then
        local ok, value = pcall(function() return (root.Position - part.Position).Magnitude end)
        if ok then distance = value end
    end
    local status
    local promptEnabled = prompt ~= nil and safeGet(prompt, "Enabled") == true
    local promptDistance = prompt and tonumber(safeGet(prompt, "MaxActivationDistance")) or 0
    if prompt and not promptEnabled then
        status = "Pickup prompt disabled; not currently retrievable"
    elseif prompt and distance and distance > promptDistance then
        status = "Pickup prompt detected; not currently retrievable (out of range)"
    elseif prompt and not distance then
        status = "Pickup prompt detected; distance unknown"
    elseif prompt then
        status = "Found · Pickup prompt detected"
    elseif part then
        status = "Located · Interaction required; retrieval unknown"
    else
        status = "Found · Retrieval unknown; no pickup part or prompt detected"
    end
    return {
        Id = entry.Id,
        Tool = tool,
        Name = entry.Name,
        ParentName = entry.ParentName,
        Location = getWorkspacePath(tool, workspaceService),
        Distance = distance,
        Status = status,
        Prompt = prompt,
        Part = part,
        CanInteract = promptEnabled and distance ~= nil and distance <= promptDistance,
    }
end

local function clampInterval(value)
    value = tonumber(value) or 0.25
    if value ~= value then value = 0.25 end
    return math.clamp(value, MIN_INTERVAL, MAX_INTERVAL)
end

function ToolDropFind.new(player, registry, workspaceService, options)
    options = options or {}
    return setmetatable({
        Player = player,
        Registry = registry,
        Workspace = workspaceService,
        MaxBatch = math.clamp(math.floor(tonumber(options.MaxBatch) or MAX_BATCH), 1, MAX_BATCH),
        MaxCycles = math.clamp(math.floor(tonumber(options.MaxCycles) or MAX_CYCLES), 1, MAX_CYCLES),
        Destroyed = false,
        LastStatus = "Drop & Find ready.",
    }, ToolDropFind)
end

function ToolDropFind:_refresh()
    if self.Registry then self.Registry:Refresh() end
end

function ToolDropFind:_owned(tool)
    return isTool(tool) and isOwnedParent(self.Player, safeGet(tool, "Parent"))
end

function ToolDropFind:Drop(tool)
    if self.Destroyed then return false, "Drop & Find is unavailable." end
    if not isTool(tool) then return false, "Select a valid Tool instance." end
    local originalParent = safeGet(tool, "Parent")
    if not isOwnedParent(self.Player, originalParent) then
        return false, "Only a Tool directly in the local Backpack or Character can be dropped."
    end
    if not self.Workspace then return false, "Workspace service is unavailable; Tool was not moved." end
    if safeGet(tool, "CanBeDropped") ~= true then
        return false, "This Tool has CanBeDropped disabled; the game's drop restriction is respected."
    end
    if originalParent == safeGet(self.Player, "Character") then
        local humanoid = getHumanoid(self.Player)
        if not humanoid then return false, "Character Humanoid is unavailable; Tool was not moved." end
        local ok, err = pcall(function() humanoid:UnequipTools() end)
        if not ok then return false, "Could not unequip Tool: " .. tostring(err) end
        local backpackAfterUnequip = getBackpack(self.Player)
        if not backpackAfterUnequip or not waitForParent(tool, backpackAfterUnequip, 0.5) then
            return false, "Humanoid did not move the equipped Tool back to Backpack; drop cancelled."
        end
        originalParent = safeGet(tool, "Parent")
    end
    local backpack = getBackpack(self.Player)
    if originalParent ~= backpack then
        return false, "Tool is no longer in the local Backpack after unequip; drop cancelled."
    end
    local ok, err = pcall(function() tool.Parent = self.Workspace end)
    if not ok or safeGet(tool, "Parent") ~= self.Workspace then
        return false, "Local drop request was rejected or overridden: " .. tostring(err or "parent did not change")
    end
    self:_refresh()
    self.LastStatus = "Local Workspace drop requested for " .. tostring(safeGet(tool, "Name") or "Tool") .. ". Server-authoritative drop is unconfirmed."
    return true, self.LastStatus, { LocalDrop = true, ServerConfirmed = false }
end

function ToolDropFind:ActivateAndDrop(tool)
    if not self:_owned(tool) then return false, "Tool must be in the local Backpack or Character." end
    if safeGet(tool, "CanBeDropped") ~= true then return false, "This Tool has CanBeDropped disabled; activation was not requested." end
    local humanoid = getHumanoid(self.Player)
    if not humanoid then return false, "Character Humanoid is unavailable." end
    local equipOk, equipError = pcall(function() humanoid:EquipTool(tool) end)
    if not equipOk or safeGet(tool, "Parent") ~= safeGet(self.Player, "Character") then
        return false, "Could not equip Tool for activation: " .. tostring(equipError or "equip not observed")
    end
    local activateOk, activateError = pcall(function() tool:Activate() end)
    pcall(function() humanoid:UnequipTools() end)
    if not activateOk then return false, "Activation call failed; drop was not attempted: " .. tostring(activateError) end
    local backpack = getBackpack(self.Player)
    if not backpack or not waitForParent(tool, backpack, 0.5) then
        return false, "Activation was requested, but Tool did not return to Backpack; drop was not attempted."
    end
    local dropped, message, detail = self:Drop(tool)
    if not dropped then return false, "Activation was requested; " .. tostring(message), { ActivationRequested = true, Drop = false } end
    return true, "Activation requested; " .. message, { ActivationRequested = true, Drop = detail }
end

function ToolDropFind:DropMany(tools, activate, interval, shouldContinue, onStep)
    if type(tools) ~= "table" then return false, "Tool list is invalid.", { Failed = 1 } end
    interval = clampInterval(interval)
    if type(shouldContinue) ~= "function" then shouldContinue = function() return true end end
    local stats = { Requested = #tools, Attempted = 0, Dropped = 0, Failed = 0, Duplicates = 0, Cancelled = false, Errors = {} }
    local seen = {}
    for index, tool in ipairs(tools) do
        if index > self.MaxBatch then break end
        if not shouldContinue() then stats.Cancelled = true; break end
        if seen[tool] then
            stats.Duplicates += 1
        else
            seen[tool] = true
            stats.Attempted += 1
            local ok, message
            if activate then ok, message = self:ActivateAndDrop(tool) else ok, message = self:Drop(tool) end
            if ok then stats.Dropped += 1 else stats.Failed += 1; stats.Errors[#stats.Errors + 1] = tostring(message) end
            if onStep then pcall(onStep, index, math.min(#tools, self.MaxBatch), tool, ok, message) end
        end
        if index < math.min(#tools, self.MaxBatch) and shouldContinue() then task.wait(interval) end
    end
    stats.Skipped = math.max(0, #tools - stats.Attempted - stats.Duplicates)
    return stats.Failed == 0 and stats.Dropped > 0 and not stats.Cancelled,
        string.format("Drop sequence: %d local drop(s), %d failed, %d duplicate(s), %d skipped%s. Server confirmation is unavailable.", stats.Dropped, stats.Failed, stats.Duplicates, stats.Skipped, stats.Cancelled and "; cancelled" or ""), stats
end

function ToolDropFind:Find()
    self:_refresh()
    local findings = {}
    local root = getRoot(self.Player)
    local entries = self.Registry and self.Registry:GetEntries({ AvailableOnly = true, Location = "Workspace" }) or {}
    for _, entry in ipairs(entries) do
        findings[#findings + 1] = describeEntry(entry, root, self.Workspace)
    end
    table.sort(findings, function(a, b)
        if a.Distance and b.Distance and a.Distance ~= b.Distance then return a.Distance < b.Distance end
        if a.Distance ~= nil then return true end
        if b.Distance ~= nil then return false end
        return a.Name:lower() < b.Name:lower()
    end)
    local withPrompt = 0
    for _, item in ipairs(findings) do if item.Prompt then withPrompt += 1 end end
    return findings, { Count = #findings, WithPrompt = withPrompt }
end

function ToolDropFind:GetFinding(value)
    if not self.Registry then return nil end
    local entry
    if type(value) == "string" then
        entry = self.Registry:GetById(value)
    elseif isTool(value) then
        entry = self.Registry:GetEntry(value)
    elseif type(value) == "table" and type(value.Id) == "string" then
        entry = self.Registry:GetById(value.Id)
    end
    if not entry or not entry.Available or entry.Location ~= "Workspace" then return nil end
    return describeEntry(entry, getRoot(self.Player), self.Workspace)
end

function ToolDropFind:Locate(value)
    local finding = self:GetFinding(value)
    if not finding then return false, "Selected Tool is no longer in Workspace." end
    local distanceText = finding.Distance and string.format("%.1f studs", finding.Distance) or "distance unavailable"
    return true, string.format("Located %s · %s · %s · %s", finding.Name, finding.Location or finding.ParentName or "Workspace", distanceText, finding.Status), finding
end

function ToolDropFind:Retrieve(value)
    if self.Destroyed then return false, "Drop & Find is unavailable." end
    local finding = self:GetFinding(value)
    if not finding then return false, "Tool is no longer discoverable in Workspace." end
    local prompt = finding.Prompt
    if not prompt then return false, finding.Status .. ". No supported automatic retrieval interaction is available." end
    if safeGet(prompt, "Enabled") ~= true then return false, "Pickup prompt is disabled; manual interaction or another game-supported method is required." end
    if not finding.Distance then return false, "Character position or Tool position is unavailable; move near the Tool and refresh." end
    local maxDistance = tonumber(safeGet(prompt, "MaxActivationDistance")) or 0
    if finding.Distance > maxDistance then
        return false, string.format("Too far from pickup prompt (%.1f / %.1f studs). Move closer first.", finding.Distance, maxDistance)
    end
    local hold = math.clamp(tonumber(safeGet(prompt, "HoldDuration")) or 0, 0, MAX_PROMPT_HOLD)
    local began, beginError = pcall(function() prompt:InputHoldBegin() end)
    if not began then return false, "Supported ProximityPrompt interaction could not begin: " .. tostring(beginError) end
    task.wait(hold)
    pcall(function() prompt:InputHoldEnd() end)
    local deadline = os.clock() + RETRIEVE_CONFIRM_SECONDS
    repeat
        task.wait(0.1)
        local parent = safeGet(finding.Tool, "Parent")
        if isOwnedParent(self.Player, parent) then
            self:_refresh()
            return true, "Pickup confirmed locally: Tool returned to Backpack or Character. Server ownership state is not independently verified."
        end
    until os.clock() >= deadline
    self:_refresh()
    if safeGet(finding.Tool, "Parent") ~= self.Workspace then
        return false, "Prompt interaction attempted; Tool moved, but local Backpack/Character retrieval was not confirmed."
    end
    return false, "Pickup prompt interaction attempted, but Tool remains in Workspace. Retrieval was not confirmed."
end

function ToolDropFind:RetrieveMany(findings, interval, shouldContinue, onStep)
    if type(findings) ~= "table" then return false, "Finding list is invalid.", { Failed = 1 } end
    interval = clampInterval(interval)
    if type(shouldContinue) ~= "function" then shouldContinue = function() return true end end
    local stats = { Requested = #findings, Attempted = 0, Retrieved = 0, Failed = 0, Cancelled = false, Errors = {} }
    local seen = {}
    for index, finding in ipairs(findings) do
        if index > self.MaxBatch then break end
        if not shouldContinue() then stats.Cancelled = true; break end
        local id = type(finding) == "table" and finding.Id or finding
        if not seen[id] then
            seen[id] = true
            stats.Attempted += 1
            local ok, message = self:Retrieve(id)
            if ok then stats.Retrieved += 1 else stats.Failed += 1; stats.Errors[#stats.Errors + 1] = tostring(message) end
            if onStep then pcall(onStep, index, math.min(#findings, self.MaxBatch), id, ok, message) end
        end
        if index < math.min(#findings, self.MaxBatch) and shouldContinue() then task.wait(interval) end
    end
    stats.Skipped = math.max(0, #findings - stats.Attempted)
    return stats.Failed == 0 and stats.Retrieved > 0 and not stats.Cancelled,
        string.format("Retrieval sequence: %d confirmed, %d failed, %d attempted, %d skipped%s.", stats.Retrieved, stats.Failed, stats.Attempted, stats.Skipped, stats.Cancelled and "; cancelled" or ""), stats
end

function ToolDropFind:LoopDropRetrieve(tools, cycles, interval, activate, shouldContinue, onStep)
    if type(tools) ~= "table" or #tools == 0 then return false, "Select at least one Tool for the loop.", { Failed = 0, Requested = 0 } end
    cycles = math.clamp(math.floor(tonumber(cycles) or 1), 1, self.MaxCycles)
    interval = clampInterval(interval)
    if type(shouldContinue) ~= "function" then shouldContinue = function() return true end end
    local stats = { Requested = #tools, Skipped = math.max(0, #tools - self.MaxBatch), Cycles = 0, Dropped = 0, Retrieved = 0, Failed = 0, Cancelled = false }
    for cycle = 1, cycles do
        if not shouldContinue() then stats.Cancelled = true; break end
        stats.Cycles = cycle
        for index, tool in ipairs(tools) do
            if index > self.MaxBatch then break end
            if not shouldContinue() then stats.Cancelled = true; break end
            local inWorkspace = false
            if self.Workspace then
                local parentOk, result = pcall(function() return tool:IsDescendantOf(self.Workspace) end)
                inWorkspace = parentOk and result == true
            end
            local ok, message
            if inWorkspace then
                ok, message = self:Retrieve(tool)
                if ok then stats.Retrieved += 1 else stats.Failed += 1 end
            else
                if activate then ok, message = self:ActivateAndDrop(tool) else ok, message = self:Drop(tool) end
                if ok then stats.Dropped += 1 else stats.Failed += 1 end
            end
            if onStep then pcall(onStep, cycle, cycles, index, #tools, tool, ok, message) end
            if index < math.min(#tools, self.MaxBatch) then task.wait(interval) end
        end
        if cycle < cycles and not stats.Cancelled then task.wait(interval) end
    end
    return stats.Failed == 0 and not stats.Cancelled and (stats.Dropped + stats.Retrieved > 0),
        string.format("Drop/retrieve loop ended after %d cycle(s): %d local drop(s), %d confirmed retrieval(s), %d failed, %d skipped%s. Server drop/ownership confirmation is unavailable.", stats.Cycles, stats.Dropped, stats.Retrieved, stats.Failed, stats.Skipped, stats.Cancelled and "; cancelled" or ""), stats
end

function ToolDropFind:Destroy()
    self.Destroyed = true
    self.Player = nil
    self.Registry = nil
    self.Workspace = nil
end

ToolDropFind.Limits = { MaxBatch = MAX_BATCH, MaxCycles = MAX_CYCLES, MinInterval = MIN_INTERVAL, MaxInterval = MAX_INTERVAL }
return ToolDropFind
