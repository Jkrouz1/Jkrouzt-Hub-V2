-- Core/ToolOperationEngine: bounded, cancellable, reusable Tool action sequences.
-- Uses standard Humanoid and Tool APIs only; server/game scripts remain authoritative.
local ToolOperationEngine = {}
ToolOperationEngine.__index = ToolOperationEngine

local MAX_TOOLS = 20
local MAX_CYCLES = 10
local MIN_INTERVAL_MS = 100
local MAX_INTERVAL_MS = 5000
local MAX_ACTIONS_PER_TOOL = 8
local MAX_OPERATION_SECONDS = 300

local function finiteNumber(value, fallback)
    local number = tonumber(value)
    if not number or number ~= number or number == math.huge or number == -math.huge then return fallback end
    return number
end

local function safeParent(instance)
    local ok, parent = pcall(function() return instance.Parent end)
    return ok and parent or nil
end

local function getHumanoid(player)
    local character = player and player.Character
    if not character then return nil end
    local ok, humanoid = pcall(function() return character:FindFirstChildOfClass("Humanoid") end)
    return ok and humanoid or nil
end

local function isTool(tool)
    if not tool then return false end
    local ok, result = pcall(function() return tool:IsA("Tool") end)
    return ok and result == true
end

function ToolOperationEngine.new(registry, player, options)
    options = options or {}
    return setmetatable({
        Registry = registry,
        Player = player,
        _running = false,
        _cancelled = false,
        _externalStopped = false,
        _timedOut = false,
        _paused = false,
        _checkpoint = false,
        _jobId = 0,
        _status = { State = "Idle", Message = "Ready", Cycle = 0, Step = 0, TotalSteps = 0 },
        _wait = options.Wait or task.wait,
        _clock = options.Clock or os.clock,
    }, ToolOperationEngine)
end

function ToolOperationEngine:GetStatus()
    local status = self._status
    return {
        State = status.State,
        Message = status.Message,
        Cycle = status.Cycle,
        Step = status.Step,
        TotalSteps = status.TotalSteps,
        ToolName = status.ToolName,
        Action = status.Action,
        StartedAt = status.StartedAt,
        FinishedAt = status.FinishedAt,
        Cancelled = status.Cancelled,
        TimedOut = status.TimedOut,
        Failed = status.Failed,
        Missing = status.Missing,
    }
end

function ToolOperationEngine:IsRunning()
    return self._running
end

function ToolOperationEngine:Cancel(reason)
    if not self._running then return false, "No Tool operation is running." end
    self._cancelled = true
    self._status.State = "Cancelling"
    self._status.Message = reason or "Cancellation requested"
    return true
end

function ToolOperationEngine:Pause()
    if not self._running then return false, "No Tool operation is running." end
    self._paused = true
    self._status.State = "Paused"
    self._status.Message = "Paused"
    return true
end

function ToolOperationEngine:Resume()
    if not self._running or not self._paused then return false, "No paused operation is available." end
    self._paused = false
    self._status.State = "Running"
    self._status.Message = "Running"
    return true
end

function ToolOperationEngine:ContinueCheckpoint()
    self._checkpoint = true
end

function ToolOperationEngine:_alive(tool)
    if not isTool(tool) or not safeParent(tool) then return false end
    if self.Registry then
        local entry = self.Registry:GetEntry(tool)
        return entry ~= nil and entry.Available == true
    end
    return true
end

function ToolOperationEngine:_owned(tool)
    if not self:_alive(tool) then return false end
    if self.Registry then
        local entry = self.Registry:GetEntry(tool)
        return entry ~= nil and entry.Context == "Owned"
    end
    local parent = safeParent(tool)
    local character = self.Player and self.Player.Character
    local backpack
    pcall(function() backpack = self.Player:FindFirstChildOfClass("Backpack") end)
    return parent == character or parent == backpack
end

function ToolOperationEngine:_perform(tool, action)
    local actionName = type(action) == "table" and action.Type or action
    if actionName == "Delay" then return true, "delay" end
    if actionName == "Checkpoint" then return true, "checkpoint" end
    if actionName == "Equip" then
        if not self:_owned(tool) then return false, "Tool is not in the local Backpack or Character." end
        local humanoid = getHumanoid(self.Player)
        if not humanoid then return false, "Character Humanoid is unavailable." end
        local ok, err = pcall(function() humanoid:EquipTool(tool) end)
        if not ok then return false, "EquipTool failed: " .. tostring(err) end
        local character = self.Player and self.Player.Character
        if safeParent(tool) == character then return true, "equipped" end
        return true, "requested; equip state not confirmed"
    elseif actionName == "Activate" then
        if not self:_alive(tool) then return false, "Tool is unavailable." end
        local character = self.Player and self.Player.Character
        if safeParent(tool) ~= character then return false, "Tool is not equipped; activation was not requested." end
        local ok, err = pcall(function() tool:Activate() end)
        if not ok then return false, "Tool:Activate failed: " .. tostring(err) end
        return true, "activation requested; gameplay effect is not confirmed"
    elseif actionName == "Unequip" then
        local character = self.Player and self.Player.Character
        if safeParent(tool) ~= character then
            return false, "Selected Tool is not currently equipped; no other Tool was unequipped."
        end
        local humanoid = getHumanoid(self.Player)
        if not humanoid then return false, "Character Humanoid is unavailable." end
        local ok, err = pcall(function() humanoid:UnequipTools() end)
        if not ok then return false, "UnequipTools failed: " .. tostring(err) end
        return true, "unequip requested"
    end
    return false, "Unknown Tool action: " .. tostring(actionName)
end

function ToolOperationEngine:_waitForCheckpoint(options, shouldContinue)
    local timeout = math.clamp(finiteNumber(options.CheckpointTimeoutMs, 10000), 1000, 60000) / 1000
    local started = self._clock()
    self._checkpoint = false
    while shouldContinue() and self._clock() - started < timeout do
        while self._paused and shouldContinue() do self._wait(0.05) end
        if not shouldContinue() then break end
        if self._checkpoint then return true, "continued" end
        self._wait(0.05)
    end
    if not shouldContinue() then return false, "cancelled" end
    return true, "checkpoint timed out; continued safely"
end

function ToolOperationEngine:_waitInterval(seconds, shouldContinue)
    local remaining = seconds
    while remaining > 0 and shouldContinue() do
        while self._paused and shouldContinue() do self._wait(0.05) end
        if not shouldContinue() then return false end
        local slice = math.min(remaining, 0.05)
        self._wait(slice)
        remaining -= slice
    end
    return shouldContinue()
end

function ToolOperationEngine:Run(tools, actions, options)
    options = options or {}
    if self._running then return false, "A Tool operation is already running." end
    if type(tools) ~= "table" or #tools == 0 then return false, "Select at least one Tool." end
    if type(actions) ~= "table" or #actions == 0 or #actions > MAX_ACTIONS_PER_TOOL then
        return false, "The operation needs 1–8 valid actions."
    end

    local ordered, seen = {}, {}
    local selectedTotal = #tools
    for _, item in ipairs(tools) do
        local tool = type(item) == "table" and item.Tool or item
        if isTool(tool) and not seen[tool] then
            seen[tool] = true
            ordered[#ordered + 1] = tool
            if #ordered >= MAX_TOOLS then break end
        end
    end
    if #ordered == 0 then return false, "No valid Tool instances were selected." end

    local intervalMs = math.clamp(math.floor(finiteNumber(options.IntervalMs, 250)), MIN_INTERVAL_MS, MAX_INTERVAL_MS)
    local loop = options.Loop == true
    local maxCycles = loop and math.clamp(math.floor(finiteNumber(options.MaxCycles, 3)), 1, MAX_CYCLES) or 1
    local restorePrevious = options.RestorePrevious == true
    local maxDurationSeconds = math.clamp(finiteNumber(options.MaxDurationSeconds, MAX_OPERATION_SECONDS), 5, MAX_OPERATION_SECONDS)
    local previous = nil
    local character = self.Player and self.Player.Character
    if character then
        for _, child in ipairs(character:GetChildren()) do
            if isTool(child) then previous = child; break end
        end
    end

    self._jobId += 1
    local jobId = self._jobId
    self._running, self._cancelled, self._externalStopped, self._timedOut, self._paused = true, false, false, false, false
    local startedAt = self._clock()
    self._status = {
        State = "Running", Message = "Running", Cycle = 0,
        Step = 0, TotalSteps = #ordered * #actions * maxCycles,
        StartedAt = startedAt, Cancelled = false, TimedOut = false, Failed = 0, Missing = 0,
    }

    local function shouldContinue()
        if self._jobId ~= jobId or self._cancelled then return false end
        if self._clock() - startedAt >= maxDurationSeconds then
            self._timedOut = true
            return false
        end
        if type(options.ShouldContinue) == "function" then
            local ok, result = pcall(options.ShouldContinue)
            if not ok or result == false then
                self._externalStopped = true
                return false
            end
        end
        return true
    end

    local stats = { Attempted = 0, Failed = 0, Missing = 0, Processed = 0, Cycles = 0, CheckpointTimeouts = 0, Total = #ordered, SelectedTotal = selectedTotal, Truncated = selectedTotal > #ordered }
    for cycle = 1, maxCycles do
        if not shouldContinue() then break end
        stats.Cycles = cycle
        self._status.Cycle = cycle
        for index, tool in ipairs(ordered) do
            if not shouldContinue() then break end
            if not self:_alive(tool) then
                stats.Missing += 1
                self._status.Missing = stats.Missing
                if options.OnStep then pcall(options.OnStep, cycle, index, #ordered, tool, "Unavailable", false, "Tool was removed or destroyed.") end
            else
                stats.Processed += 1
                for actionIndex, action in ipairs(actions) do
                    if not shouldContinue() then break end
                    while self._paused and shouldContinue() do self._wait(0.05) end
                    if not shouldContinue() then break end
                    if not self:_alive(tool) then
                        stats.Missing += 1
                        self._status.Missing = stats.Missing
                        if options.OnStep then pcall(options.OnStep, cycle, index, #ordered, tool, "Unavailable", false, "Tool was removed or destroyed during the sequence.") end
                        break
                    end
                    local actionName = type(action) == "table" and action.Type or action
                    self._status.Step += 1
                    self._status.ToolName = tostring(safeParent(tool) and tool.Name or "Unavailable")
                    self._status.Action = tostring(actionName)
                    local ok, result
                    if actionName == "Checkpoint" then
                        ok, result = self:_waitForCheckpoint(options, shouldContinue)
                        if result and result:find("timed out", 1, true) then stats.CheckpointTimeouts += 1 end
                    elseif actionName == "Delay" then
                        local delayMs = math.clamp(math.floor(finiteNumber(type(action) == "table" and action.Milliseconds, intervalMs)), MIN_INTERVAL_MS, MAX_INTERVAL_MS)
                        ok = self:_waitInterval(delayMs / 1000, shouldContinue)
                        result = ok and ("waited " .. tostring(delayMs) .. "ms") or "cancelled"
                    else
                        ok, result = self:_perform(tool, action)
                    end
                    stats.Attempted += 1
                    if not ok then
                        stats.Failed += 1
                    end
                    if options.OnStep then pcall(options.OnStep, cycle, index, #ordered, tool, actionName, ok, result) end
                    if not shouldContinue() then break end
                    if actionName ~= "Delay" and (actionIndex < #actions or index < #ordered) then
                        if not self:_waitInterval(intervalMs / 1000, shouldContinue) then break end
                    end
                end
            end
        end
        if cycle < maxCycles and shouldContinue() then
            self:_waitInterval(intervalMs / 1000, shouldContinue)
        end
        if not loop then break end
    end

    if restorePrevious and previous and self:_owned(previous) then
        local humanoid = getHumanoid(self.Player)
        if humanoid then pcall(function() humanoid:EquipTool(previous) end) end
    end

    -- Resolve the final stop reason without invoking the external callback a second time.
    stats.Cancelled = self._cancelled or self._externalStopped or self._jobId ~= jobId
    stats.TimedOut = self._timedOut
    self._running = false
    self._paused = false
    if stats.TimedOut then
        self._status.State = "TimedOut"
    elseif stats.Cancelled then
        self._status.State = "Cancelled"
    elseif stats.Failed > 0 or stats.Missing > 0 then
        self._status.State = "CompletedWithWarnings"
    else
        self._status.State = "Completed"
    end
    local truncatedText = stats.Truncated and string.format(" Selection capped at %d of %d Tools.", #ordered, selectedTotal) or ""
    local timeoutText = stats.TimedOut and " Operation time limit reached." or ""
    self._status.Message = string.format("%s: %d action(s), %d failed, %d unavailable across %d cycle(s).%s%s", self._status.State, stats.Attempted, stats.Failed, stats.Missing, stats.Cycles, truncatedText, timeoutText)
    self._status.FinishedAt = self._clock()
    self._status.Cancelled = stats.Cancelled
    self._status.TimedOut = stats.TimedOut
    self._status.Failed = stats.Failed
    self._status.Missing = stats.Missing
    local success = stats.Failed == 0 and stats.Missing == 0 and not stats.Cancelled and not stats.TimedOut
    return success, self._status.Message, stats
end

function ToolOperationEngine:Destroy()
    self:Cancel("Engine destroyed")
    self._jobId += 1
    self._running, self._paused = false, false
end

ToolOperationEngine.Limits = {
    MaxTools = MAX_TOOLS,
    MaxCycles = MAX_CYCLES,
    MinIntervalMs = MIN_INTERVAL_MS,
    MaxIntervalMs = MAX_INTERVAL_MS,
    MaxActionsPerTool = MAX_ACTIONS_PER_TOOL,
    MaxOperationSeconds = MAX_OPERATION_SECONDS,
}
return ToolOperationEngine
