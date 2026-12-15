-- Core/MultiToolGripTemplates: ordered per-instance Grip template and recorder engine.
-- Tool.Grip is a hand-relative transform; these templates do not create simultaneous world-space formations.
local MultiToolGripTemplates = {}
local MAX_STEPS, MAX_NAME = 20, 24

local function config(x, y, z, rx, ry, rz)
    return { X = x or 0, Y = y or 0, Z = z or 0, RX = rx or 0, RY = ry or 0, RZ = rz or 0 }
end

local BUILTINS = {
    ["Head Tower"] = {
        { Config = config(0, 1.1, 0, 0, 0, 0) },
        { Config = config(0, 0.65, 0, 0, 0, 0) },
        { Config = config(0, 0.2, 0, 0, 0, 0) },
        { Config = config(0, -0.25, 0, 0, 0, 0) },
    },
    ["Long Stick"] = {
        { Config = config(0, 0, -1.0, 0, 0, 0) },
        { Config = config(0, 0, -0.5, 0, 0, 0) },
        { Config = config(0, 0, 0.0, 0, 0, 0) },
        { Config = config(0, 0, 0.5, 0, 0, 0) },
        { Config = config(0, 0, 1.0, 0, 0, 0) },
    },
    ["Floating Aura"] = {
        { Config = config(1.0, 0.35, 0, 0, 0, 90) },
        { Config = config(0.7, 0.35, 0.7, 0, 45, 90) },
        { Config = config(0, 0.35, 1.0, 0, 90, 90) },
        { Config = config(-0.7, 0.35, 0.7, 0, 135, 90) },
        { Config = config(-1.0, 0.35, 0, 0, 180, 90) },
        { Config = config(-0.7, 0.35, -0.7, 0, -135, 90) },
        { Config = config(0, 0.35, -1.0, 0, -90, 90) },
        { Config = config(0.7, 0.35, -0.7, 0, -45, 90) },
    },
}

local function copyConfig(value, grip)
    local normalized = grip.Normalize(value)
    return normalized
end

local function copySteps(steps, grip)
    local result = {}
    for index, step in ipairs(steps) do
        result[index] = {
            SourceToolId = type(step.SourceToolId) == "string" and step.SourceToolId or nil,
            SourceToolName = type(step.SourceToolName) == "string" and string.sub(step.SourceToolName, 1, 64) or nil,
            Config = copyConfig(step.Config, grip),
        }
    end
    return result
end

function MultiToolGripTemplates.GetBuiltins(grip)
    local result = {}
    for name, steps in pairs(BUILTINS) do result[name] = copySteps(steps, grip) end
    return result
end

function MultiToolGripTemplates.GetBuiltin(name, grip)
    local steps = BUILTINS[name]
    return steps and copySteps(steps, grip) or nil
end

function MultiToolGripTemplates.ValidateName(name)
    if type(name) ~= "string" then return false, "Template name must be text." end
    name = string.match(name, "^%s*(.-)%s*$")
    if name == "" or #name > MAX_NAME or not string.match(name, "^[%w_]+$") then
        return false, "Name must be 1–24 letters, numbers, or underscores (compatible with settings persistence)."
    end
    return true, name
end

function MultiToolGripTemplates.Validate(template, grip)
    if type(template) ~= "table" or type(template.Steps) ~= "table" then return nil, "Template data is invalid." end
    local steps = {}
    for index, step in ipairs(template.Steps) do
        if index > MAX_STEPS then return nil, "A template may contain at most 20 Tool steps." end
        if type(step) ~= "table" then return nil, "Template step " .. index .. " is invalid." end
        local normalized = copyConfig(step.Config, grip)
        if not normalized then return nil, "Template step " .. index .. " has invalid Grip values." end
        steps[index] = {
            SourceToolId = type(step.SourceToolId) == "string" and string.sub(step.SourceToolId, 1, 96) or nil,
            SourceToolName = type(step.SourceToolName) == "string" and string.sub(step.SourceToolName, 1, 64) or nil,
            Config = normalized,
        }
    end
    if #steps == 0 then return nil, "Template must contain at least one Tool step." end
    return { Name = tostring(template.Name or "Custom"), SessionToken = type(template.SessionToken) == "string" and template.SessionToken or nil, Steps = steps }
end

function MultiToolGripTemplates.NewRecorder(name, sessionToken)
    local valid, normalized = MultiToolGripTemplates.ValidateName(name)
    if not valid then return nil, normalized end
    return { Name = normalized, SessionToken = type(sessionToken) == "string" and sessionToken or nil, Steps = {}, Seen = setmetatable({}, { __mode = "k" }), Active = true }
end

function MultiToolGripTemplates.RecordStep(recorder, entry, configValue, grip)
    if type(recorder) ~= "table" or recorder.Active ~= true then return false, "Recorder is not active." end
    if type(entry) ~= "table" or not entry.Tool or type(entry.Id) ~= "string" then return false, "Select an available registered Tool instance." end
    if recorder.Seen[entry.Tool] then return false, "This exact Tool instance is already recorded. Select another instance." end
    if #recorder.Steps >= MAX_STEPS then return false, "Recorder limit reached (20 Tool instances)." end
    local normalized = copyConfig(configValue, grip)
    if not normalized then return false, "Grip configuration is invalid." end
    recorder.Seen[entry.Tool] = true
    recorder.Steps[#recorder.Steps + 1] = {
        Tool = entry.Tool, SourceToolId = entry.Id, SourceToolName = tostring(entry.Name or entry.Tool.Name), Config = normalized,
    }
    return true, string.format("Recorded step %d: %s (%s).", #recorder.Steps, tostring(entry.Name or entry.Tool.Name), entry.Id)
end

function MultiToolGripTemplates.FinishRecording(recorder, grip)
    if type(recorder) ~= "table" or recorder.Active ~= true then return nil, "Recorder is not active." end
    recorder.Active = false
    if #recorder.Steps == 0 then return nil, "No Tool steps were recorded." end
    local template = { Name = recorder.Name, SessionToken = recorder.SessionToken, Steps = {} }
    for index, step in ipairs(recorder.Steps) do
        template.Steps[index] = { SourceToolId = step.SourceToolId, SourceToolName = step.SourceToolName, Config = copyConfig(step.Config, grip) }
    end
    return MultiToolGripTemplates.Validate(template, grip)
end

-- Exact recorded IDs win within the same registry session. If unavailable (e.g. after rejoin),
-- steps map by explicit selected-instance order; Tool names are display metadata only, never keys.
function MultiToolGripTemplates.Resolve(template, selectedEntries, registry)
    local resolved, used, missing = {}, {}, 0
    selectedEntries = type(selectedEntries) == "table" and selectedEntries or {}
    local nextIndex = 1
    for index, step in ipairs(template.Steps) do
        local entry
        if step.SourceToolId and registry and template.SessionToken ~= nil
            and template.SessionToken == registry.SessionToken then
            local tool = registry:GetToolById(step.SourceToolId)
            if tool then
                for _, candidate in ipairs(selectedEntries) do
                    if candidate.Tool == tool then entry = candidate; break end
                end
            end
        end
        if not entry then
            while nextIndex <= #selectedEntries and used[selectedEntries[nextIndex].Tool] do nextIndex += 1 end
            entry = selectedEntries[nextIndex]
            nextIndex += 1
        end
        if entry and entry.Tool and not used[entry.Tool] then
            used[entry.Tool] = true
            resolved[#resolved + 1] = { Index = index, Entry = entry, Config = step.Config }
        else
            missing += 1
        end
    end
    return resolved, missing
end

function MultiToolGripTemplates.Apply(template, selectedEntries, registry, grip, options)
    local valid, reason = MultiToolGripTemplates.Validate(template, grip)
    local stats = { Requested = 0, Applied = 0, Failed = 0, Missing = 0, Errors = {} }
    if not valid then return false, reason, stats end
    local resolved, missing = MultiToolGripTemplates.Resolve(valid, selectedEntries, registry)
    stats.Missing = missing
    stats.Requested = #valid.Steps
    for _, item in ipairs(resolved) do
        local ok, message = grip.Apply(item.Entry.Tool, item.Config, options)
        if ok then stats.Applied += 1
        else
            stats.Failed += 1
            if #stats.Errors < 5 then stats.Errors[#stats.Errors + 1] = tostring(item.Entry.Name) .. ": " .. tostring(message) end
        end
    end
    local ok = stats.Failed == 0 and stats.Missing == 0 and stats.Applied == stats.Requested
    return ok, string.format("Applied %d/%d ordered Grip steps (%d failed, %d unmatched).", stats.Applied, stats.Requested, stats.Failed, stats.Missing), stats
end

function MultiToolGripTemplates.Clone(template, grip)
    return MultiToolGripTemplates.Validate(template, grip)
end

-- Core/Persistence intentionally accepts string-keyed records, not numeric array keys.
-- Encode ordered steps as step_1..step_N so custom templates survive settings sanitization.
function MultiToolGripTemplates.Serialize(template, grip)
    local valid, reason = MultiToolGripTemplates.Validate(template, grip)
    if not valid then return nil, reason end
    local stored = { Name = string.sub(valid.Name, 1, 24), Count = #valid.Steps, SessionToken = valid.SessionToken }
    for index, step in ipairs(valid.Steps) do
        stored["step_" .. tostring(index)] = {
            SourceToolId = step.SourceToolId,
            SourceToolName = step.SourceToolName,
            Config = step.Config,
        }
    end
    return stored
end

function MultiToolGripTemplates.Deserialize(stored, grip)
    if type(stored) ~= "table" then return nil, "Stored template is invalid." end
    local count = tonumber(stored.Count)
    if not count or count < 1 or count > MAX_STEPS or count % 1 ~= 0 then return nil, "Stored template step count is invalid." end
    local template = { Name = type(stored.Name) == "string" and stored.Name or "Custom", SessionToken = type(stored.SessionToken) == "string" and stored.SessionToken or nil, Steps = {} }
    for index = 1, count do
        local step = stored["step_" .. tostring(index)]
        if type(step) ~= "table" then return nil, "Stored template is missing step " .. index .. "." end
        template.Steps[index] = step
    end
    return MultiToolGripTemplates.Validate(template, grip)
end

MultiToolGripTemplates.Limits = { MaxSteps = MAX_STEPS, MaxName = MAX_NAME, MaxBuiltins = 3 }
return MultiToolGripTemplates
