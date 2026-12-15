-- Core/SharedReach: one shared local Tool Handle visual-scale controller.
-- This is a client-side visual/testing adjustment only; it does not extend server hit validation,
-- change character hitboxes, invoke remotes, or bypass a game's combat rules.
local SharedReach = {}

local saved = setmetatable({}, { __mode = "k" })
local MIN_SCALE, MAX_SCALE = 1, 5

local function equippedTool(player)
    local character = player and player.Character
    if not character then return nil end
    for _, child in ipairs(character:GetChildren()) do
        if child:IsA("Tool") then return child end
    end
    return nil
end

local function handleFor(player)
    local tool = equippedTool(player)
    local handle = tool and tool:FindFirstChild("Handle")
    if handle and handle:IsA("BasePart") then return tool, handle end
    return tool, nil
end

function SharedReach.GetEquipped(player)
    local tool, handle = handleFor(player)
    if not tool then return nil, nil, "No Tool is equipped." end
    if not handle then return tool, nil, "The equipped Tool has no BasePart Handle." end
    return tool, handle
end

function SharedReach.Apply(player, scale)
    scale = tonumber(scale)
    if not scale or scale ~= scale or scale < MIN_SCALE or scale > MAX_SCALE then
        return false, "Scale must be between 1x and 5x."
    end
    local tool, handle, reason = SharedReach.GetEquipped(player)
    if not handle then return false, reason end
    local record = saved[handle]
    if not record then
        record = { Size = handle.Size, Tool = tool }
        saved[handle] = record
    end
    local ok, err = pcall(function() handle.Size = record.Size * scale end)
    if not ok then return false, "Handle size could not be changed: " .. tostring(err) end
    record.LastScale = scale
    return true, string.format("Local Tool Handle visual scale set to %.2fx; server hit validation is unchanged.", scale)
end

function SharedReach.Reset(player)
    local _, handle, reason = SharedReach.GetEquipped(player)
    if not handle then return false, reason end
    local record = saved[handle]
    if not record then return false, "No saved visual adjustment exists for the equipped Tool." end
    local ok = pcall(function() handle.Size = record.Size end)
    saved[handle] = nil
    if not ok then return false, "Original Handle size could not be restored." end
    return true, "Equipped Tool Handle visual size restored."
end

function SharedReach.ResetAll()
    local restored = 0
    for handle, record in pairs(saved) do
        if handle and handle.Parent then
            local ok = pcall(function() handle.Size = record.Size end)
            if ok then restored += 1 end
        end
        saved[handle] = nil
    end
    return restored
end

function SharedReach.GetStatus(player)
    local tool, handle = handleFor(player)
    if not tool then return { Equipped = false, Adjusted = false } end
    local record = handle and saved[handle]
    return {
        Equipped = true,
        HasHandle = handle ~= nil,
        Adjusted = record ~= nil,
        Scale = record and record.LastScale or 1,
        ToolName = tool.Name,
    }
end

return SharedReach
