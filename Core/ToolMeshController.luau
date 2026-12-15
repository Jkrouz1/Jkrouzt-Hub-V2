-- Core/ToolMeshController: Infinite Yield-style local Tool mesh removal.
-- Removes descendant SpecialMesh instances only. MeshPart geometry and other mesh classes are untouched.
-- This is destructive for the current live instance and has no built-in undo; changes are client-local.
local ToolMeshController = {}

local MAX_BATCH = 20

local function safeGet(instance, property)
    local ok, value = pcall(function() return instance[property] end)
    return ok and value or nil
end

local function isTool(instance)
    if not instance then return false end
    local ok, result = pcall(function() return instance:IsA("Tool") end)
    return ok and result == true
end

local function getOwnedContainers(player)
    if not player then return nil, nil end
    local backpack
    local classOk, classBackpack = pcall(function() return player:FindFirstChildOfClass("Backpack") end)
    if classOk then backpack = classBackpack end
    if not backpack then
        local ok, found = pcall(function() return player:FindFirstChild("Backpack") end)
        if ok then backpack = found end
    end
    local character = safeGet(player, "Character")
    return backpack, character
end

local function isLocallyOwnedTool(tool, player)
    if not isTool(tool) then return false, "Instance is not a Tool." end
    local backpack, character = getOwnedContainers(player)
    local parent = safeGet(tool, "Parent")
    if parent == backpack and backpack ~= nil then return true, "Backpack" end
    if parent == character and character ~= nil then return true, "Character" end
    return false, "Tool must be a direct child of the local Backpack or Character."
end

local function getSpecialMeshes(tool)
    local ok, descendants = pcall(function() return tool:GetDescendants() end)
    if not ok or type(descendants) ~= "table" then return nil, "Tool descendants could not be inspected." end
    local meshes = {}
    for _, descendant in ipairs(descendants) do
        local checkOk, matches = pcall(function() return descendant:IsA("SpecialMesh") end)
        if checkOk and matches then meshes[#meshes + 1] = descendant end
    end
    return meshes
end

function ToolMeshController.Inspect(tool, player)
    local owned, location = isLocallyOwnedTool(tool, player)
    if not owned then return false, location, { Meshes = 0 } end
    local meshes, reason = getSpecialMeshes(tool)
    if not meshes then return false, reason, { Meshes = 0 } end
    return true, string.format("%d SpecialMesh instance(s) found in %s Tool %s.", #meshes, location, tostring(safeGet(tool, "Name") or "Tool")), {
        Meshes = #meshes,
        Location = location,
    }
end

function ToolMeshController.Remove(tool, player)
    local owned, location = isLocallyOwnedTool(tool, player)
    if not owned then return false, location, { MeshesFound = 0, MeshesRemoved = 0, Failed = 1 } end
    local meshes, reason = getSpecialMeshes(tool)
    if not meshes then return false, reason, { MeshesFound = 0, MeshesRemoved = 0, Failed = 1 } end

    local stats = { MeshesFound = #meshes, MeshesRemoved = 0, Failed = 0, Location = location }
    for _, mesh in ipairs(meshes) do
        local stillOwned = isLocallyOwnedTool(tool, player)
        if not stillOwned then
            stats.Failed += 1
            break
        end
        local ok = pcall(function()
            if mesh:IsA("SpecialMesh") and mesh.Parent and mesh:IsDescendantOf(tool) then mesh:Destroy() end
        end)
        if ok and safeGet(mesh, "Parent") == nil then
            stats.MeshesRemoved += 1
        else
            stats.Failed += 1
        end
    end

    local success = stats.Failed == 0
    local message
    if stats.MeshesFound == 0 then
        message = string.format("No SpecialMesh descendants found in %s Tool %s. MeshPart geometry is not affected.", location, tostring(safeGet(tool, "Name") or "Tool"))
    else
        message = string.format("Removed %d/%d SpecialMesh instance(s) from %s Tool %s. This local change has no built-in undo.",
            stats.MeshesRemoved, stats.MeshesFound, location, tostring(safeGet(tool, "Name") or "Tool"))
    end
    if stats.Failed > 0 then message ..= string.format(" %d removal(s) failed or Tool ownership changed.", stats.Failed) end
    return success, message, stats
end

function ToolMeshController.RemoveMany(tools, player)
    local stats = {
        Requested = 0,
        ToolsProcessed = 0,
        MeshesFound = 0,
        MeshesRemoved = 0,
        NoMesh = 0,
        Failed = 0,
        Skipped = 0,
        Duplicates = 0,
        Errors = {},
    }
    if type(tools) ~= "table" then return false, "Tool list must be a table.", stats end
    local seen = {}
    for _, tool in ipairs(tools) do
        if tool and seen[tool] then
            stats.Duplicates += 1
        elseif stats.Requested >= MAX_BATCH then
            stats.Skipped += 1
        else
            if tool then seen[tool] = true end
            stats.Requested += 1
            local ok, message, result = ToolMeshController.Remove(tool, player)
            if result then
                stats.MeshesFound += result.MeshesFound or 0
                stats.MeshesRemoved += result.MeshesRemoved or 0
            end
            if ok then
                stats.ToolsProcessed += 1
                if result and result.MeshesFound == 0 then stats.NoMesh += 1 end
            else
                stats.Failed += 1
                if #stats.Errors < 5 then
                    stats.Errors[#stats.Errors + 1] = tostring(safeGet(tool, "Name") or "Tool") .. ": " .. tostring(message)
                end
            end
        end
    end
    local success = stats.Failed == 0 and stats.Skipped == 0
    local message = string.format("Processed %d/%d Tool(s); removed %d/%d SpecialMesh instance(s); %d had no SpecialMesh, %d failed, %d skipped, %d duplicate reference(s) ignored.",
        stats.ToolsProcessed, stats.Requested, stats.MeshesRemoved, stats.MeshesFound, stats.NoMesh, stats.Failed, stats.Skipped, stats.Duplicates)
    if stats.MeshesRemoved > 0 then message ..= " Removal is destructive for these live instances and has no built-in undo." end
    return success, message, stats
end

function ToolMeshController.RemoveEquipped(player)
    local _, character = getOwnedContainers(player)
    if not character then
        return false, "Local Character is unavailable.", { Requested = 0, ToolsProcessed = 0, MeshesFound = 0, MeshesRemoved = 0, NoMesh = 0, Failed = 0, Skipped = 0, Duplicates = 0 }
    end
    local ok, children = pcall(function() return character:GetChildren() end)
    if not ok then return false, "Local Character children could not be inspected.", { Failed = 1 } end
    local tools = {}
    for _, child in ipairs(children) do
        if isTool(child) then tools[#tools + 1] = child end
    end
    return ToolMeshController.RemoveMany(tools, player)
end

ToolMeshController.Limits = { MaxBatch = MAX_BATCH }
return ToolMeshController
