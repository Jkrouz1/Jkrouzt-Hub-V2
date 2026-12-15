-- Core/GripController: shared, per-instance local Tool Grip controller.
-- Grip changes affect only the selected Tool instance's local presentation. They do not
-- extend hit range, alter Handle size, invoke remotes, or bypass game/server validation.
local GripController = {}

-- Weak keys ensure destroyed/unreferenced Tool instances are not retained indefinitely.
-- Each Tool owns its own original baseline; later applies never replace that baseline.
local saved = setmetatable({}, { __mode = "k" })
local MIN_POSITION, MAX_POSITION = -3, 3
local MIN_ROTATION, MAX_ROTATION = -180, 180
local MAX_BATCH = 20

local BUILTIN_PRESETS = {
    Classic = { X = 0, Y = -0.1, Z = 0, RX = 0, RY = 0, RZ = 0 },
    Forward = { X = 0, Y = 0, Z = -0.8, RX = 0, RY = 0, RZ = 0 },
    Side = { X = 0.8, Y = 0, Z = 0, RX = 0, RY = 0, RZ = 90 },
    Back = { X = 0, Y = 0, Z = 0.8, RX = 0, RY = 180, RZ = 0 },
    High = { X = 0, Y = 0.8, Z = 0, RX = 0, RY = 0, RZ = 0 },
    Low = { X = 0, Y = -0.8, Z = 0, RX = 0, RY = 0, RZ = 0 },
    Hat = { X = 0, Y = 1.15, Z = 0, RX = 0, RY = 0, RZ = 0 },
    ShoulderLeft = { X = -0.95, Y = 0.35, Z = 0, RX = 0, RY = 0, RZ = -90 },
    ShoulderRight = { X = 0.95, Y = 0.35, Z = 0, RX = 0, RY = 0, RZ = 90 },
    Shoulder = { X = 0.95, Y = 0.35, Z = 0, RX = 0, RY = 0, RZ = 90 },
}

local function finiteNumber(value, fallback)
    local number = tonumber(value)
    if not number or number ~= number or number == math.huge or number == -math.huge then
        return fallback
    end
    return number
end

local function validTool(tool)
    if not tool then return false end
    local ok, result = pcall(function() return tool:IsA("Tool") end)
    return ok and result == true
end

local function copyConfig(config)
    if type(config) ~= "table" then return nil end
    return { X = config.X, Y = config.Y, Z = config.Z, RX = config.RX, RY = config.RY, RZ = config.RZ }
end

function GripController.Normalize(config)
    if type(config) ~= "table" then return nil, "Grip settings must be a table." end
    return {
        X = math.clamp(finiteNumber(config.X, 0), MIN_POSITION, MAX_POSITION),
        Y = math.clamp(finiteNumber(config.Y, 0), MIN_POSITION, MAX_POSITION),
        Z = math.clamp(finiteNumber(config.Z, 0), MIN_POSITION, MAX_POSITION),
        RX = math.clamp(finiteNumber(config.RX, 0), MIN_ROTATION, MAX_ROTATION),
        RY = math.clamp(finiteNumber(config.RY, 0), MIN_ROTATION, MAX_ROTATION),
        RZ = math.clamp(finiteNumber(config.RZ, 0), MIN_ROTATION, MAX_ROTATION),
    }
end

function GripController.GetBuiltins()
    local result = {}
    for name, config in pairs(BUILTIN_PRESETS) do result[name] = copyConfig(config) end
    return result
end

function GripController.GetBuiltin(name)
    local config = BUILTIN_PRESETS[name]
    return config and copyConfig(config) or nil
end

function GripController.Capture(tool)
    if not validTool(tool) then return nil, "Choose a valid Tool first." end
    local ok, grip = pcall(function() return tool.Grip end)
    if not ok or typeof(grip) ~= "CFrame" then return nil, "Tool Grip is unavailable." end
    local rx, ry, rz = grip:ToOrientation()
    return {
        X = grip.Position.X, Y = grip.Position.Y, Z = grip.Position.Z,
        RX = math.deg(rx), RY = math.deg(ry), RZ = math.deg(rz),
    }
end

function GripController.CaptureOriginal(tool)
    if not validTool(tool) then return false, "Choose a valid Tool first." end
    if saved[tool] then return true, "Original Grip baseline is already captured for this Tool." end
    local ok, original = pcall(function() return tool.Grip end)
    if not ok or typeof(original) ~= "CFrame" then return false, "Original Tool Grip could not be read." end
    saved[tool] = { Original = original, Config = nil, Persistent = false }
    return true, "Original Grip baseline captured for this Tool instance."
end

function GripController.Apply(tool, config, options)
    if not validTool(tool) then return false, "Choose a valid Tool first." end
    local normalized, reason = GripController.Normalize(config)
    if not normalized then return false, reason end
    local entry = saved[tool]
    if not entry then
        local ok, original = pcall(function() return tool.Grip end)
        if not ok or typeof(original) ~= "CFrame" then return false, "Original Tool Grip could not be read." end
        entry = { Original = original, Config = nil, Persistent = false }
        saved[tool] = entry
    end
    local target = CFrame.new(normalized.X, normalized.Y, normalized.Z)
        * CFrame.Angles(math.rad(normalized.RX), math.rad(normalized.RY), math.rad(normalized.RZ))
    local ok, err = pcall(function() tool.Grip = target end)
    if not ok then return false, "Tool Grip could not be updated: " .. tostring(err) end
    entry.Config = normalized
    entry.Persistent = options == true or (type(options) == "table" and options.Persistent == true) or entry.Persistent
    return true, string.format("Local Grip updated (%.2f, %.2f, %.2f). %sGame/server validation is unchanged.",
        normalized.X, normalized.Y, normalized.Z, entry.Persistent and "Persistent for this live Tool instance. " or "")
end

function GripController.ApplyPersistent(tool, config)
    return GripController.Apply(tool, config, { Persistent = true })
end

function GripController.ApplyBuiltin(tool, name, options)
    local config = GripController.GetBuiltin(name)
    if not config then return false, "Unknown built-in Grip template." end
    return GripController.Apply(tool, config, options)
end

function GripController.ApplyAll(tools, config, options)
    local stats = { Requested = 0, Applied = 0, Failed = 0, Skipped = 0, Duplicates = 0, Errors = {} }
    if type(tools) ~= "table" then return false, "Tool list must be a table.", stats end
    local seen = {}
    for _, tool in ipairs(tools) do
        if tool ~= nil and seen[tool] then
            stats.Duplicates += 1
        elseif stats.Requested >= MAX_BATCH then
            stats.Skipped += 1
        else
            if tool ~= nil then seen[tool] = true end
            stats.Requested += 1
            local ok, message = GripController.Apply(tool, config, options)
            if ok then stats.Applied += 1
            else
                stats.Failed += 1
                if #stats.Errors < 5 then stats.Errors[#stats.Errors + 1] = tostring(tool and tool.Name or "Tool") .. ": " .. tostring(message) end
            end
        end
    end
    return stats.Failed == 0 and stats.Skipped == 0, string.format("Grip applied to %d/%d Tool instances (%d failed, %d skipped, %d duplicates ignored).", stats.Applied, stats.Requested, stats.Failed, stats.Skipped, stats.Duplicates), stats
end

function GripController.RestoreOriginal(tool)
    if not validTool(tool) then return false, "Choose a valid Tool first." end
    local entry = saved[tool]
    if not entry then return false, "No saved Grip baseline exists for this Tool." end
    local ok = pcall(function() tool.Grip = entry.Original end)
    if not ok then return false, "Original Tool Grip could not be restored; baseline retained for retry." end
    saved[tool] = nil
    return true, "Original Tool Grip restored."
end

function GripController.Reset(tool)
    return GripController.RestoreOriginal(tool)
end

function GripController.ResetAll()
    local stats = { Restored = 0, Failed = 0, Discarded = 0 }
    for tool, entry in pairs(saved) do
        if validTool(tool) and tool.Parent then
            local ok = pcall(function() tool.Grip = entry.Original end)
            if ok then
                stats.Restored += 1
                saved[tool] = nil
            else
                stats.Failed += 1 -- keep the original baseline so a later restore can retry
            end
        else
            stats.Discarded += 1
            saved[tool] = nil
        end
    end
    return stats.Restored, stats
end

function GripController.GetTrackedTools()
    local result = {}
    for tool in pairs(saved) do
        if validTool(tool) and tool.Parent then result[#result + 1] = tool end
    end
    return result
end

function GripController.GetStatus(tool)
    local entry = tool and saved[tool] or nil
    return {
        Adjusted = entry ~= nil,
        OriginalCaptured = entry ~= nil,
        Persistent = entry ~= nil and entry.Persistent == true,
        Config = entry and copyConfig(entry.Config) or nil,
    }
end

GripController.Limits = {
    MinPosition = MIN_POSITION, MaxPosition = MAX_POSITION,
    MinRotation = MIN_ROTATION, MaxRotation = MAX_ROTATION,
    MaxBatch = MAX_BATCH,
}
return GripController
