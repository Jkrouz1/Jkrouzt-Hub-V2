-- Features/Universal/ToolUtilities: shared instance-aware inventory, equipment and activation controls.
-- Standard Roblox Tool APIs only. Local calls do not guarantee server/gameplay effects.
local ctx = ...
local Tools = ctx.Require("Core/ToolUtilities")
local ToolRegistry = ctx.Require("Core/ToolRegistry")
local ToolVault = ctx.Require("Core/ToolVault")
local ToolDropFind = ctx.Require("Core/ToolDropFind")
local ToolOperationEngine = ctx.Require("Core/ToolOperationEngine")
local Grip = ctx.Require("Core/GripController")
local MultiGrip = ctx.Require("Core/MultiToolGripTemplates")
local Orbit = ctx.Require("Core/ToolOrbit")
local ToolMeshController = ctx.Require("Core/ToolMeshController")

local jkRef
local registry
local operationEngine
local vault
local vaultInitError
local registryDisconnect
local sequenceToken = 0
local sequenceRunning = false
local inventoryChecklistHandle
local inventorySummaryHandle
local operationStatusHandle
local selectedToolDropdownHandle
local funToolChecklistHandle
local vaultListHandle
local vaultStatusHandle
local dropFind
local dropFindDropdownHandle
local dropFindStatusHandle
local toolMeshStatusHandle
local dropFindings = {}
local dropLoopToken = 0
local dropLoopRunning = false
local updateInventorySummary, selectedToolsOrWarn, syncLiveSelection
local legacySelectionPending = false
local multiGripRecorder

local KEY_OPTIONS = {
    { Label = "E", Value = "E" }, { Label = "F", Value = "F" },
    { Label = "Q", Value = "Q" }, { Label = "R", Value = "R" },
    { Label = "T", Value = "T" }, { Label = "G", Value = "G" },
    { Label = "Z", Value = "Z" }, { Label = "X", Value = "X" },
    { Label = "C", Value = "C" }, { Label = "V", Value = "V" },
    { Label = "B", Value = "B" }, { Label = "Space", Value = "Space" },
    { Label = "Left Shift", Value = "LeftShift" }, { Label = "Right Shift", Value = "RightShift" },
}

local function notify(title, message, level)
    if jkRef and jkRef.UI then jkRef.UI:Notify(title, message, level or "Info", 5) end
end

local function player()
    return jkRef and jkRef.Services and jkRef.Services.Players and jkRef.Services.Players.LocalPlayer
end

local function getRegistryEntries(ownedOnly)
    if registry then
        return registry:GetEntries({ AvailableOnly = true, OwnedOnly = ownedOnly == true })
    end
    local result = {}
    for index, tool in ipairs(Tools.GetTools(player())) do
        result[#result + 1] = { Id = "legacy-" .. tostring(index), Tool = tool, Name = tool.Name, Location = "Backpack", Context = "Owned", Available = true }
    end
    return result
end

local function toolNames()
    local names = {}
    for _, entry in ipairs(getRegistryEntries(true)) do names[#names + 1] = entry.Name end
    return names
end

-- Kept for migration and compatibility with older name-keyed saved selections.
local function legacyToolOptions()
    local options, seen = {}, {}
    for _, name in ipairs(toolNames()) do
        if not seen[name] then
            seen[name] = true
            options[#options + 1] = { Label = name, Value = name }
        end
    end
    return options
end

local function toolOptions()
    local options = {}
    for _, entry in ipairs(getRegistryEntries(true)) do
        options[#options + 1] = {
            Label = string.format("%s · %s · %s", entry.Name, entry.Location, entry.Id),
            Value = entry.Id,
        }
    end
    return options
end

local function funToolOptions()
    local options = {}
    for _, entry in ipairs(getRegistryEntries(false)) do
        if entry.ParentName == "Backpack" or entry.ParentName == "Workspace" then
            options[#options + 1] = {
                Label = string.format("%s · %s · %s", entry.Name, entry.Location, entry.Id),
                Value = entry.Id,
            }
        end
    end
    return options
end

local function getFunSelectedTools()
    local selected = jkRef and jkRef.State:Get("settings.tools.funSelectedTools")
    if type(selected) ~= "table" or not registry then return {} end
    local result, seen = {}, {}
    for _, entry in ipairs(getRegistryEntries(false)) do
        if selected[entry.Id] == true and entry.Available and not seen[entry.Tool] then
            seen[entry.Tool] = true
            result[#result + 1] = entry.Tool
        end
    end
    return result
end

local function syncFunToolSelection()
    if not jkRef or not registry then return end
    local entries = getRegistryEntries(false)
    local valid = {}
    for _, entry in ipairs(entries) do
        if entry.ParentName == "Backpack" or entry.ParentName == "Workspace" then valid[entry.Id] = true end
    end
    local previous = jkRef.State:Get("settings.tools.funSelectedTools")
    local cleaned = {}
    if type(previous) == "table" then
        for id, checked in pairs(previous) do
            if checked == true and valid[id] then cleaned[id] = true end
        end
    end
    jkRef.State:Set("settings.tools.funSelectedTools", cleaned)
    if funToolChecklistHandle and funToolChecklistHandle.Root and funToolChecklistHandle.Root.Parent then
        pcall(function()
            funToolChecklistHandle.SetItems(funToolOptions())
            funToolChecklistHandle.SetValue(cleaned)
        end)
    end
end

local function vaultOptions()
    local options = {}
    if not vault then return options end
    for _, entry in ipairs(vault:GetEntries()) do
        if entry.Tool and entry.Tool.Parent == vault.Folder then
            options[#options + 1] = {
                Label = string.format("%s · %s", entry.Name, entry.Id),
                Value = entry.Id,
            }
        end
    end
    return options
end

local function syncVaultUI(statusText)
    if not jkRef then return end
    local stats = vault and vault:GetStats() or { Stored = 0, Total = 0, Capacity = 20, Missing = 0 }
    local text = statusText or (not vault and ("Vault unavailable: " .. tostring(vaultInitError or "initialization failed"))
        or string.format("Vault: %d stored / %d capacity · %d unavailable", stats.Stored or 0, stats.Capacity or 20, stats.Missing or 0))
    jkRef.State:Set("settings.tools.vaultStatus", text)
    if vaultStatusHandle and vaultStatusHandle.Root and vaultStatusHandle.Root.Parent then
        pcall(function() vaultStatusHandle.SetValue(text) end)
    end
    if vaultListHandle and vaultListHandle.Root and vaultListHandle.Root.Parent then
        pcall(function()
            vaultListHandle.SetOptions(vaultOptions())
            local selected = jkRef.State:Get("settings.tools.vaultSelectedToolId")
            local valid = false
            for _, option in ipairs(vaultOptions()) do if option.Value == selected then valid = true; break end end
            if not valid then
                local options = vaultOptions()
                selected = options[1] and options[1].Value or nil
                jkRef.State:Set("settings.tools.vaultSelectedToolId", selected)
            end
            vaultListHandle.SetValue(selected)
        end)
    end
    updateInventorySummary()
end

local function storeSelectedTools()
    if not vault then notify("Tool Vault", "Vault is unavailable.", "Warning"); return end
    local entries = selectedToolsOrWarn()
    if #entries == 0 then return end
    local tools = {}
    for _, entry in ipairs(entries) do tools[#tools + 1] = entry.Tool end
    local ok, message, stats = vault:StoreMany(tools)
    syncLiveSelection()
    syncVaultUI(message)
    notify("Tool Vault", message, ok and "Success" or "Warning")
end

local function storeAllOwnedTools()
    if not vault then notify("Tool Vault", "Vault is unavailable.", "Warning"); return end
    local tools = {}
    for _, entry in ipairs(getRegistryEntries(true)) do tools[#tools + 1] = entry.Tool end
    if #tools == 0 then notify("Tool Vault", "No locally owned Tools are available to store.", "Info"); return end
    local ok, message = vault:StoreMany(tools)
    syncLiveSelection()
    syncVaultUI(message)
    notify("Tool Vault", message, ok and "Success" or "Warning")
end

local function restoreSelectedVaultTool()
    if not vault then notify("Tool Vault", "Vault is unavailable.", "Warning"); return end
    local id = jkRef and jkRef.State:Get("settings.tools.vaultSelectedToolId")
    if type(id) ~= "string" or id == "" then notify("Tool Vault", "Select a stored Tool first.", "Warning"); return end
    local ok, message = vault:Restore(id)
    syncLiveSelection()
    syncVaultUI(message)
    notify("Tool Vault", message, ok and "Success" or "Warning")
end

local function restoreAllVaultTools()
    if not vault then notify("Tool Vault", "Vault is unavailable.", "Warning"); return end
    local ok, message = vault:RestoreAll()
    syncLiveSelection()
    syncVaultUI(message)
    notify("Tool Vault", message, ok and "Success" or "Warning")
end

local function removeSelectedVaultTool()
    if not vault then notify("Tool Vault", "Vault is unavailable.", "Warning"); return end
    local id = jkRef and jkRef.State:Get("settings.tools.vaultSelectedToolId")
    if type(id) ~= "string" or id == "" then notify("Tool Vault", "Select a stored Tool first.", "Warning"); return end
    local ok, message = vault:Remove(id)
    syncLiveSelection()
    syncVaultUI(message)
    notify("Tool Vault", message, ok and "Success" or "Warning")
end

local function clearUnavailableVaultRecords()
    if not vault then notify("Tool Vault", "Vault is unavailable.", "Warning"); return end
    local ok, message = vault:ForgetUnavailableAll()
    syncVaultUI(message)
    notify("Tool Vault", message, ok and "Success" or "Warning")
end

local function dropFindOptions()
    local options = {}
    local workspaceService = jkRef and jkRef.Services and jkRef.Services:Get("Workspace")
    for _, finding in ipairs(dropFindings) do
        local inWorkspace = false
        if finding.Tool and workspaceService then
            local ok, result = pcall(function() return finding.Tool:IsDescendantOf(workspaceService) end)
            inWorkspace = ok and result == true
        end
        if inWorkspace then
            local distance = finding.Distance and string.format("%.1f studs", finding.Distance) or "distance ?"
            options[#options + 1] = {
                Label = string.format("%s · %s · %s · %s · %s", finding.Name, finding.Location or "Workspace", distance, finding.Status, finding.Id),
                Value = finding.Id,
            }
        end
    end
    return options
end

local function syncDropFindUI(statusText)
    if not jkRef then return end
    local status = statusText or jkRef.State:Get("settings.tools.dropFindStatus") or "Find Tools to inspect Workspace."
    jkRef.State:Set("settings.tools.dropFindStatus", status)
    if dropFindStatusHandle and dropFindStatusHandle.Root and dropFindStatusHandle.Root.Parent then
        pcall(function() dropFindStatusHandle.SetValue(status) end)
    end
    if dropFindDropdownHandle and dropFindDropdownHandle.Root and dropFindDropdownHandle.Root.Parent then
        pcall(function()
            dropFindDropdownHandle.SetOptions(dropFindOptions())
            local selected = jkRef.State:Get("settings.tools.dropFindSelectedId")
            local valid = false
            for _, option in ipairs(dropFindOptions()) do if option.Value == selected then valid = true; break end end
            if not valid then
                local options = dropFindOptions()
                selected = options[1] and options[1].Value or nil
                jkRef.State:Set("settings.tools.dropFindSelectedId", selected)
            end
            dropFindDropdownHandle.SetValue(selected)
        end)
    end
end

local function refreshDropFind()
    if not dropFind then notify("Drop & Find", "Drop & Find is unavailable.", "Warning"); return end
    local findings, stats = dropFind:Find()
    dropFindings = findings
    local withPrompt = stats and stats.WithPrompt or 0
    syncDropFindUI(string.format("Workspace Tools found: %d · pickup prompts: %d. Prompt detection is not retrieval confirmation.", #findings, withPrompt))
    notify("Drop & Find", string.format("Found %d Workspace Tool(s); %d have enabled pickup prompts.", #findings, withPrompt), "Info")
end

local function selectedFoundTool()
    if not dropFind or not registry then return nil end
    local id = jkRef and jkRef.State:Get("settings.tools.dropFindSelectedId")
    if type(id) ~= "string" then return nil end
    local tool = registry:GetToolById(id)
    local workspaceService = jkRef.Services and jkRef.Services:Get("Workspace")
    if tool and workspaceService then
        local ok, inWorkspace = pcall(function() return tool:IsDescendantOf(workspaceService) end)
        if ok and inWorkspace then return tool end
    end
    return nil
end

local function locateSelectedFoundTool()
    local tool = selectedFoundTool()
    if not tool then notify("Drop & Find", "Select a currently discovered Workspace Tool first.", "Warning"); return end
    local ok, message, finding = dropFind:Locate(tool)
    if finding then
        dropFindings = dropFind:Find()
    end
    syncDropFindUI(message)
    notify("Drop & Find", message, ok and "Info" or "Warning")
end

local function runDropBatch(tools, activate, title)
    if not dropFind then notify("Drop & Find", "Drop & Find is unavailable.", "Warning"); return end
    if dropLoopRunning then notify("Drop & Find", "A Drop & Find operation is already running.", "Warning"); return end
    if type(tools) ~= "table" or #tools == 0 then notify("Drop & Find", "No eligible owned Tools were selected.", "Warning"); return end
    dropLoopToken += 1
    local mine = dropLoopToken
    dropLoopRunning = true
    task.spawn(function()
        local interval = (jkRef and jkRef.State:Get("settings.tools.intervalMs") or 250) / 1000
        local ok, message = dropFind:DropMany(tools, activate, interval, function() return dropLoopRunning and dropLoopToken == mine end)
        dropLoopRunning = false
        if registry then registry:Refresh() end
        refreshDropFind()
        notify(title or "Drop & Find", message, ok and "Success" or "Warning")
    end)
end

local function dropSelectedTool()
    local tool = selectedTool()
    if not tool then notify("Drop & Find", "Select an owned Tool first.", "Warning"); return end
    runDropBatch({ tool }, false, "Drop Tool")
end

local function dropSelectedTools()
    local entries = selectedToolsOrWarn()
    local tools = {}
    for _, entry in ipairs(entries) do tools[#tools + 1] = entry.Tool end
    runDropBatch(tools, false, "Drop selected Tools")
end

local function dropAllOwnedTools()
    local tools = registry and registry:GetOwnedTools() or Tools.GetTools(player())
    runDropBatch(tools, false, "Drop all owned Tools")
end

local function activateAndDropSelectedTools()
    local entries = selectedToolsOrWarn()
    local tools = {}
    for _, entry in ipairs(entries) do tools[#tools + 1] = entry.Tool end
    runDropBatch(tools, true, "Activate and drop selected Tools")
end

local function activateAndDropAllOwnedTools()
    local tools = registry and registry:GetOwnedTools() or Tools.GetTools(player())
    runDropBatch(tools, true, "Activate and drop all owned Tools")
end

local function retrieveSelectedFoundTool()
    local tool = selectedFoundTool()
    if not tool then notify("Drop & Find", "Select a discovered Workspace Tool first.", "Warning"); return end
    task.spawn(function()
        local ok, message = dropFind:Retrieve(tool)
        refreshDropFind()
        if registry then registry:Refresh() end
        notify("Drop & Find", message, ok and "Success" or "Warning")
    end)
end

local function retrieveAllPromptedTools()
    if not dropFind then return end
    local findings = dropFind:Find()
    local eligible = {}
    for _, finding in ipairs(findings) do if finding.Prompt then eligible[#eligible + 1] = finding end end
    if #eligible == 0 then notify("Drop & Find", "No enabled ProximityPrompt pickup interactions were detected.", "Info"); return end
    if dropLoopRunning then notify("Drop & Find", "A Drop & Find operation is already running.", "Warning"); return end
    dropLoopToken += 1
    local mine = dropLoopToken
    dropLoopRunning = true
    task.spawn(function()
        local interval = (jkRef and jkRef.State:Get("settings.tools.intervalMs") or 250) / 1000
        local ok, message = dropFind:RetrieveMany(eligible, interval, function() return dropLoopRunning and dropLoopToken == mine end)
        dropLoopRunning = false
        if registry then registry:Refresh() end
        refreshDropFind()
        notify("Drop & Find", message, ok and "Success" or "Warning")
    end)
end

local function startDropRetrieveLoop(activate)
    if not dropFind then return end
    local entries = selectedToolsOrWarn()
    local tools = {}
    for _, entry in ipairs(entries) do tools[#tools + 1] = entry.Tool end
    if #tools == 0 then return end
    if dropLoopRunning then notify("Drop & Find", "A Drop & Find operation is already running.", "Warning"); return end
    dropLoopToken += 1
    local mine = dropLoopToken
    dropLoopRunning = true
    task.spawn(function()
        local cycles = jkRef.State:Get("settings.tools.loopCycles") or 3
        local interval = (jkRef.State:Get("settings.tools.intervalMs") or 250) / 1000
        local ok, message = dropFind:LoopDropRetrieve(tools, cycles, interval, activate, function()
            return dropLoopRunning and dropLoopToken == mine
        end)
        dropLoopRunning = false
        if registry then registry:Refresh() end
        refreshDropFind()
        notify("Drop & Find", message, ok and "Success" or "Warning")
    end)
end

local function stopDropFindLoop()
    dropLoopToken += 1
    local wasRunning = dropLoopRunning
    dropLoopRunning = false
    syncDropFindUI(wasRunning and "Drop & Find loop cancellation requested." or "No Drop & Find loop is running.")
    notify("Drop & Find", wasRunning and "Cancellation requested; current prompt hold may finish first." or "No active loop.", "Info")
end

local function setupOptions()
    local options = {}
    local saved = jkRef and jkRef.State:Get("settings.tools.savedSetups") or {}
    if type(saved) == "table" then
        for name in pairs(saved) do options[#options + 1] = { Label = name, Value = name } end
    end
    table.sort(options, function(a, b) return a.Label:lower() < b.Label:lower() end)
    return options
end

local function decodeNames(raw)
    if type(raw) ~= "table" then return nil end
    local indexed = {}
    for key, value in pairs(raw) do
        local index = type(key) == "string" and tonumber(key:match("^tool_(%d+)$")) or nil
        if index and index >= 1 and index <= Tools.Limits.MaxBatch and type(value) == "string" and value ~= "" then
            indexed[index] = value
        end
    end
    local names = {}
    for index = 1, Tools.Limits.MaxBatch do
        if indexed[index] then names[#names + 1] = indexed[index] end
    end
    return #names > 0 and names or nil
end

local function selectedName()
    return jkRef and jkRef.State:Get("settings.tools.selectedTool")
end

local function selectedTool()
    if not jkRef then return nil end
    local id = jkRef.State:Get("settings.tools.selectedToolId")
    if type(id) == "string" and registry then
        local tool = registry:GetToolById(id)
        if tool then return tool end
    end
    local legacyName = selectedName()
    if type(legacyName) == "string" then return Tools.GetTool(player(), legacyName) end
    return nil
end

local function selectedToolEntries()
    local selected = jkRef and jkRef.State:Get("settings.tools.selectedTools")
    if type(selected) ~= "table" then return {} end
    local entries = {}
    for _, entry in ipairs(getRegistryEntries(true)) do
        if selected[entry.Id] == true then entries[#entries + 1] = entry end
    end
    return entries
end

-- Legacy helper retained so existing name-keyed selections can be migrated safely.
local function selectedToolNames()
    local selected = jkRef and jkRef.State:Get("settings.tools.selectedTools")
    if type(selected) ~= "table" then return {} end
    local names, seen = {}, {}
    for _, tool in ipairs(Tools.GetTools(player())) do
        if selected[tool.Name] == true and not seen[tool.Name] then
            seen[tool.Name] = true
            names[#names + 1] = tool.Name
        end
    end
    return names
end

updateInventorySummary = function()
    if not jkRef or not registry then return end
    local stats = registry:GetStats()
    local counts = stats.Counts
    local text = string.format("Backpack: %d  |  Equipped: %d  |  Workspace: %d  |  Vault: %d  |  Other: %d",
        counts.Backpack or 0, counts.Character or 0, counts.Workspace or 0, counts.Vault or 0, counts.Other or 0)
    if stats.WorkspaceTruncated then text ..= string.format("  |  Workspace scan capped at %d nodes", stats.MaxWorkspaceNodes) end
    jkRef.State:Set("settings.tools.inventorySummary", text)
    if inventorySummaryHandle and inventorySummaryHandle.Root and inventorySummaryHandle.Root.Parent then
        pcall(function() inventorySummaryHandle.SetValue(text) end)
    end
end

syncLiveSelection = function()
    if not jkRef or not registry then return end
    local entries = getRegistryEntries(true)
    local byId, byName = {}, {}
    for _, entry in ipairs(entries) do
        byId[entry.Id] = true
        byName[entry.Name] = byName[entry.Name] or {}
        table.insert(byName[entry.Name], entry)
    end
    local selected = jkRef.State:Get("settings.tools.selectedTools")
    local cleaned = {}
    if type(selected) == "table" then
        for key, checked in pairs(selected) do
            if checked == true and byId[key] then cleaned[key] = true end
        end
        if legacySelectionPending and #entries > 0 then
            for name, checked in pairs(selected) do
                if checked == true and byName[name] then
                    for _, entry in ipairs(byName[name]) do cleaned[entry.Id] = true end
                end
            end
            legacySelectionPending = false
        elseif legacySelectionPending then
            cleaned = table.clone(selected)
        end
    end
    jkRef.State:Set("settings.tools.selectedTools", cleaned)
    local selectedId = jkRef.State:Get("settings.tools.selectedToolId")
    if not byId[selectedId] then
        local nextEntry = entries[1]
        jkRef.State:Set("settings.tools.selectedToolId", nextEntry and nextEntry.Id or nil)
        jkRef.State:Set("settings.tools.selectedTool", nextEntry and nextEntry.Name or nil)
    end
    if inventoryChecklistHandle and inventoryChecklistHandle.Root and inventoryChecklistHandle.Root.Parent then
        pcall(function()
            inventoryChecklistHandle.SetItems(toolOptions())
            inventoryChecklistHandle.SetValue(cleaned)
        end)
    end
    if selectedToolDropdownHandle and selectedToolDropdownHandle.Root and selectedToolDropdownHandle.Root.Parent then
        pcall(function()
            selectedToolDropdownHandle.SetOptions(toolOptions())
            selectedToolDropdownHandle.SetValue(jkRef.State:Get("settings.tools.selectedToolId"))
        end)
    end
    syncFunToolSelection()
    updateInventorySummary()
    syncVaultUI()
end

local function refreshInventory()
    if not jkRef then return end
    if registry then registry:Refresh() end
    local entries = getRegistryEntries(true)
    local currentId = jkRef.State:Get("settings.tools.selectedToolId")
    local currentLegacyName = selectedName()
    local byId, byName = {}, {}
    for _, entry in ipairs(entries) do
        byId[entry.Id] = true
        byName[entry.Name] = byName[entry.Name] or {}
        table.insert(byName[entry.Name], entry)
    end

    if not byId[currentId] then
        local migrated
        if type(currentLegacyName) == "string" and byName[currentLegacyName] then migrated = byName[currentLegacyName][1] end
        migrated = migrated or entries[1]
        if migrated then
            jkRef.State:Set("settings.tools.selectedToolId", migrated.Id)
            jkRef.State:Set("settings.tools.selectedTool", migrated.Name)
        else
            jkRef.State:Set("settings.tools.selectedToolId", nil)
            jkRef.State:Set("settings.tools.selectedTool", nil)
        end
    else
        local selected = registry:GetToolById(currentId)
        if selected then jkRef.State:Set("settings.tools.selectedTool", selected.Name) end
    end

    local oldSelection = jkRef.State:Get("settings.tools.selectedTools")
    local cleaned = {}
    if type(oldSelection) == "table" then
        for key, checked in pairs(oldSelection) do
            if checked == true and byId[key] then cleaned[key] = true end
        end
        -- One-time compatibility migration: old versions keyed this map by Tool.Name.
        if legacySelectionPending and #entries > 0 then
            for name, checked in pairs(oldSelection) do
                if checked == true and byName[name] then
                    for _, entry in ipairs(byName[name]) do cleaned[entry.Id] = true end
                end
            end
            legacySelectionPending = false
        elseif legacySelectionPending then
            cleaned = table.clone(oldSelection)
        end
    end
    jkRef.State:Set("settings.tools.selectedTools", cleaned)
    if inventoryChecklistHandle and inventoryChecklistHandle.Root and inventoryChecklistHandle.Root.Parent then
        pcall(function()
            inventoryChecklistHandle.SetItems(toolOptions())
            inventoryChecklistHandle.SetValue(cleaned)
        end)
    end
    if selectedToolDropdownHandle and selectedToolDropdownHandle.Root and selectedToolDropdownHandle.Root.Parent then
        pcall(function()
            selectedToolDropdownHandle.SetOptions(toolOptions())
            selectedToolDropdownHandle.SetValue(jkRef.State:Get("settings.tools.selectedToolId"))
        end)
    end
    updateInventorySummary()
    syncVaultUI()
end

selectedToolsOrWarn = function()
    local entries = selectedToolEntries()
    if #entries == 0 then notify("Tool Utilities", "Select one or more Tool instances first.", "Warning") end
    return entries
end

local function updateToolMeshStatus(message)
    if not jkRef then return end
    local value = tostring(message or "Ready")
    jkRef.State:Set("settings.tools.meshStatus", value)
    if toolMeshStatusHandle and toolMeshStatusHandle.Root and toolMeshStatusHandle.Root.Parent then
        pcall(function() toolMeshStatusHandle.SetValue(value) end)
    end
end

local function runToolMeshRemoval(tools, title)
    if not jkRef or type(tools) ~= "table" or #tools == 0 then
        notify("Tool Mesh Removal", "No eligible locally owned Tool instances were selected.", "Warning")
        return
    end
    local ok, message, stats = ToolMeshController.RemoveMany(tools, player())
    updateToolMeshStatus(message)
    local level = not ok and "Warning" or ((stats and stats.MeshesRemoved or 0) > 0 and "Success" or "Info")
    notify(title or "Tool Mesh Removal", message, level)
end

local function blockSelectedToolMeshes()
    local entries = selectedToolsOrWarn()
    if #entries == 0 then return end
    local tools = {}
    for _, entry in ipairs(entries) do
        if entry.Context == "Owned" and (entry.Location == "Backpack" or entry.Location == "Character") then
            tools[#tools + 1] = entry.Tool
        end
    end
    runToolMeshRemoval(tools, "Block Selected Tools")
end

local function blockEquippedToolMeshes()
    if not player() then return end
    local callOk, success, message, resultStats = pcall(function()
        return ToolMeshController.RemoveEquipped(player())
    end)
    if not callOk then
        local failure = "Equipped Tool mesh removal failed: " .. tostring(success)
        updateToolMeshStatus(failure)
        notify("Block Equipped Tools", failure, "Warning")
        return
    end
    updateToolMeshStatus(message)
    local level = not success and "Warning" or ((resultStats and resultStats.MeshesRemoved or 0) > 0 and "Success" or "Info")
    notify("Block Equipped Tools", message, level)
end

local function updateOperationStatus(text)
    if not jkRef then return end
    jkRef.State:Set("settings.tools.operationStatus", tostring(text or "Ready"))
    if operationStatusHandle and operationStatusHandle.Root and operationStatusHandle.Root.Parent then
        pcall(function() operationStatusHandle.SetValue(tostring(text or "Ready")) end)
    end
end

local function runOperation(entries, actions, title, options)
    if not jkRef or not operationEngine then return end
    if sequenceRunning or operationEngine:IsRunning() then
        notify("Tool Utilities", "A Tool operation is already running. Cancel it first.", "Warning")
        return
    end
    if type(entries) ~= "table" or #entries == 0 then
        notify("Tool Utilities", "No eligible Tool instances are selected.", "Warning")
        return
    end
    options = options or {}
    sequenceToken += 1
    local mine = sequenceToken
    sequenceRunning = true
    local settings = jkRef.State
    local interval = settings:Get("settings.tools.intervalMs") or 250
    local runOptions = {
        IntervalMs = interval,
        Loop = options.Loop == true,
        MaxCycles = settings:Get("settings.tools.loopCycles") or 3,
        MaxDurationSeconds = settings:Get("settings.tools.maxDurationSeconds") or 180,
        RestorePrevious = options.RestorePrevious == true,
        CheckpointTimeoutMs = settings:Get("settings.tools.checkpointTimeoutMs") or 10000,
        ShouldContinue = function() return sequenceRunning and sequenceToken == mine and jkRef ~= nil end,
        OnStep = function(cycle, index, total, tool, action, ok, result)
            local toolName = tool and tostring(tool.Name) or "Tool"
            updateOperationStatus(string.format("%s · cycle %d · %d/%d · %s · %s", title, cycle, index, total, toolName, tostring(action)))
            if jkRef and jkRef.Log then
                jkRef.Log:Info("ToolUtilities", "%s cycle %d %d/%d %s %s: %s", title, cycle, index, total, toolName, tostring(action), tostring(result))
            end
        end,
    }
    updateOperationStatus(title .. " started")
    notify("Tool Utilities", title .. " started.", "Info")
    task.spawn(function()
        local callOk, success, message, stats = pcall(function()
            return operationEngine:Run(entries, actions, runOptions)
        end)
        if sequenceToken == mine then
            sequenceRunning = false
            if callOk then
                updateOperationStatus(message)
                notify("Tool Utilities", message, success and "Success" or "Warning")
            else
                updateOperationStatus("Operation stopped after an internal error")
                notify("Tool Utilities", "Operation stopped after an internal error: " .. tostring(success), "Warning")
            end
        end
    end)
end

local function equipSelected()
    local tool = selectedTool()
    if not tool then notify("Tool Utilities", "Choose an available Tool instance first.", "Warning"); return end
    runOperation({ tool }, { "Equip" }, "Equip selected Tool", { RestorePrevious = false })
end

local function unequipCurrent()
    local tool = Tools.GetEquipped(player())
    if not tool then notify("Tool Utilities", "No Tool is currently equipped.", "Info"); return end
    runOperation({ tool }, { "Unequip" }, "Unequip current Tool", { RestorePrevious = false })
end

local function equipSelectedSequential()
    runOperation(selectedToolsOrWarn(), { "Equip" }, "Equip selected Tools sequentially", { RestorePrevious = false })
end

local function equipAllSequential()
    local entries = getRegistryEntries(true)
    runOperation(entries, { "Equip" }, "Equip All sequentially (one Tool remains equipped)", { RestorePrevious = false })
end

local function activateSelected()
    local tool = selectedTool()
    if not tool then notify("Tool Utilities", "Choose an available Tool instance first.", "Warning"); return end
    runOperation({ tool }, { "Equip", "Activate" }, "Equip and activate selected Tool", { RestorePrevious = false })
end

local function activateAll()
    if not jkRef then return end
    -- Retain the legacy best-effort direct activation control for compatibility.
    local ok, message = Tools.ActivateAll(player())
    notify("Tool Utilities", message, ok and "Success" or "Warning")
end

local function sequence(names, title)
    local entries, used = {}, {}
    if type(names) == "table" then
        for _, name in ipairs(names) do
            for _, entry in ipairs(getRegistryEntries(true)) do
                if entry.Name == name and not used[entry.Tool] then
                    used[entry.Tool] = true
                    entries[#entries + 1] = entry
                    break
                end
            end
        end
    end
    runOperation(entries, { "Equip", "Activate" }, title or "Tool activation sequence", { RestorePrevious = true })
end

local function activateSelectedSequential()
    local names = {}
    for _, entry in ipairs(selectedToolEntries()) do names[#names + 1] = entry.Name end
    sequence(names, "Selected Tool activation")
end

local function activateInventorySequential()
    runOperation(getRegistryEntries(true), { "Equip", "Activate" }, "Inventory activation sequence", { RestorePrevious = true })
end

local function getLoadedSetupEntries()
    local raw = jkRef and jkRef.State:Get("settings.tools.activeSetup")
    local names = decodeNames(raw)
    if not names then return nil end
    local entries, used = {}, {}
    local available = getRegistryEntries(true)
    for _, name in ipairs(names) do
        for _, entry in ipairs(available) do
            if entry.Name == name and not used[entry.Tool] then
                used[entry.Tool] = true
                entries[#entries + 1] = entry
                break
            end
        end
    end
    return entries
end

local function equipSetupSequential()
    local entries = getLoadedSetupEntries()
    if not entries then notify("Tool Utilities", "Load a saved setup first.", "Warning"); return end
    runOperation(entries, { "Equip" }, "Equip saved setup sequentially", { RestorePrevious = false })
end

local function activateSetupSequential()
    local entries = getLoadedSetupEntries()
    if not entries then notify("Tool Utilities", "Load a saved setup first.", "Warning"); return end
    runOperation(entries, { "Equip", "Activate" }, "Saved setup activation", { RestorePrevious = true })
end

local function equipActivateUnequip()
    runOperation(selectedToolsOrWarn(), { "Equip", "Activate", "Unequip" }, "Equip / activate / unequip sequence", { RestorePrevious = true })
end

local function loopEquipUnequip()
    runOperation(selectedToolsOrWarn(), { "Equip", { Type = "Delay", Milliseconds = 250 }, "Unequip" }, "Loop equip and unequip", { Loop = true, RestorePrevious = true })
end

local function loopEquipUnequipAll()
    runOperation(getRegistryEntries(true), { "Equip", { Type = "Delay", Milliseconds = 250 }, "Unequip" }, "Loop equip and unequip all", { Loop = true, RestorePrevious = true })
end

local function loopEquipSelected()
    runOperation(selectedToolsOrWarn(), { "Equip" }, "Loop selected equipment sequence", { Loop = true, RestorePrevious = true })
end

local function loopActivateSelected()
    runOperation(selectedToolsOrWarn(), { "Equip", "Activate", "Unequip" }, "Loop selected activation", { Loop = true, RestorePrevious = true })
end

local function loopActivateAll()
    runOperation(getRegistryEntries(true), { "Equip", "Activate", "Unequip" }, "Loop all Tool activation", { Loop = true, RestorePrevious = true })
end

local function runCheckpointSequence()
    runOperation(selectedToolsOrWarn(), { "Equip", "Activate", "Checkpoint", "Unequip" }, "Checkpointed Tool sequence", { RestorePrevious = true })
end

local function pauseSequence()
    if operationEngine then
        local ok, message = operationEngine:Pause()
        updateOperationStatus(ok and "Operation paused" or message)
        if not ok then notify("Tool Utilities", message, "Info") end
    end
end

local function resumeSequence()
    if operationEngine then
        local ok, message = operationEngine:Resume()
        updateOperationStatus(ok and "Operation resumed" or message)
        if not ok then notify("Tool Utilities", message, "Info") end
    end
end

local function continueCheckpoint()
    if operationEngine then
        operationEngine:ContinueCheckpoint()
        notify("Tool Utilities", "Sequence checkpoint continued.", "Info")
    end
end

local function cancelSequence()
    if not sequenceRunning then notify("Tool Utilities", "No sequence is running.", "Info"); return end
    sequenceToken += 1
    sequenceRunning = false
    if operationEngine then operationEngine:Cancel("User requested cancellation") end
    updateOperationStatus("Cancellation requested")
    notify("Tool Utilities", "Sequence cancellation requested.", "Warning")
end

local function saveSetup(namesOverride)
    if not jkRef then return end
    local name = tostring(jkRef.State:Get("settings.tools.setupName") or ""):match("^%s*(.-)%s*$")
    if name == "" or #name > 24 or not name:match("^[%w_]+$") then
        notify("Tool Utilities", "Setup name must be 1–24 letters, numbers, or underscores.", "Warning")
        return
    end
    local names = type(namesOverride) == "table" and namesOverride or toolNames()
    if #names == 0 then notify("Tool Utilities", "No Tools found to save.", "Warning"); return end
    local encoded = {}
    for index = 1, math.min(#names, Tools.Limits.MaxBatch) do encoded["tool_" .. tostring(index)] = names[index] end
    local saved = jkRef.State:Get("settings.tools.savedSetups")
    local copy = {}
    if type(saved) == "table" then for key, value in pairs(saved) do copy[key] = value end end
    copy[name] = encoded
    jkRef.State:Set("settings.tools.savedSetups", copy)
    jkRef.State:Set("settings.tools.selectedSetup", name)
    local savedCount = math.min(#names, Tools.Limits.MaxBatch)
    local suffix = #names > savedCount and string.format(" (capped at %d)", savedCount) or ""
    notify("Tool Utilities", string.format("Saved '%s' with %d Tool name(s)%s.", name, savedCount, suffix), "Success")
end

local function saveSelectedSetup()
    local names = {}
    for _, entry in ipairs(selectedToolEntries()) do names[#names + 1] = entry.Name end
    if #names == 0 then
        notify("Tool Utilities", "Select one or more Tools before saving a selected setup.", "Warning")
        return
    end
    saveSetup(names)
end

local function loadSetup()
    if not jkRef then return end
    local name = jkRef.State:Get("settings.tools.selectedSetup")
    local saved = jkRef.State:Get("settings.tools.savedSetups")
    local names = type(saved) == "table" and decodeNames(saved[name]) or nil
    if not names then notify("Tool Utilities", "Choose a valid saved setup first.", "Warning"); return end
    local available = getRegistryEntries(true)
    local used, selected, matched = {}, {}, {}
    for _, toolName in ipairs(names) do
        for _, entry in ipairs(available) do
            if entry.Name == toolName and not used[entry.Tool] then
                used[entry.Tool] = true
                selected[entry.Id] = true
                matched[#matched + 1] = toolName
                break
            end
        end
    end
    if #matched == 0 then notify("Tool Utilities", "None of the saved Tools are currently in your inventory.", "Warning"); return end
    local encoded = {}
    for index, toolName in ipairs(matched) do encoded["tool_" .. tostring(index)] = toolName end
    jkRef.State:Set("settings.tools.activeSetup", encoded)
    jkRef.State:Set("settings.tools.selectedTools", selected)
    if inventoryChecklistHandle and inventoryChecklistHandle.SetValue then pcall(function() inventoryChecklistHandle.SetValue(selected) end) end
    notify("Tool Utilities", string.format("Loaded '%s': %d matching Tool instance(s) selected.", name, #matched), "Success")
end

local function gripConfigFromState()
    local state = jkRef and jkRef.State
    if not state then return nil end
    return {
        X = state:Get("settings.tools.gripX") or 0,
        Y = state:Get("settings.tools.gripY") or 0,
        Z = state:Get("settings.tools.gripZ") or 0,
        RX = state:Get("settings.tools.gripRX") or 0,
        RY = state:Get("settings.tools.gripRY") or 0,
        RZ = state:Get("settings.tools.gripRZ") or 0,
    }
end

local function setGripConfig(config)
    if not jkRef or type(config) ~= "table" then return end
    local normalized = Grip.Normalize(config)
    if not normalized then return end
    for key, value in pairs(normalized) do jkRef.State:Set("settings.tools.grip" .. key, value) end
end

local function gripPresetOptions()
    local options = {}
    for name in pairs(Grip.GetBuiltins()) do options[#options + 1] = { Label = "Built-in: " .. name, Value = "builtin:" .. name } end
    local saved = jkRef and jkRef.State:Get("settings.tools.gripPresets") or {}
    if type(saved) == "table" then
        for name in pairs(saved) do options[#options + 1] = { Label = "Custom: " .. name, Value = "custom:" .. name } end
    end
    table.sort(options, function(a, b) return a.Label:lower() < b.Label:lower() end)
    return options
end

local function saveGripTemplate()
    if not jkRef then return end
    local name = tostring(jkRef.State:Get("settings.tools.gripPresetName") or ""):match("^%s*(.-)%s*$")
    if name == "" or #name > 24 or not name:match("^[%w_]+$") then
        notify("Grip Templates", "Template name must be 1–24 letters, numbers, or underscores.", "Warning")
        return
    end
    local config = Grip.Normalize(gripConfigFromState())
    if not config then notify("Grip Templates", "Grip values are invalid.", "Warning"); return end
    local saved = jkRef.State:Get("settings.tools.gripPresets")
    local copy = {}
    if type(saved) == "table" then for key, value in pairs(saved) do copy[key] = value end end
    local exists, count = copy[name] ~= nil, 0
    for _ in pairs(copy) do count += 1 end
    if not exists and count >= 12 then
        notify("Grip Templates", "The custom template limit is 12. Replace or remove an existing template first.", "Warning")
        return
    end
    copy[name] = config
    jkRef.State:Set("settings.tools.gripPresets", copy)
    jkRef.State:Set("settings.tools.selectedGripPreset", "custom:" .. name)
    notify("Grip Templates", "Saved custom Grip template '" .. name .. "'.", "Success")
end

local function resolveGripTemplate(selected)
    if type(selected) ~= "string" then return nil end
    if selected:sub(1, 8) == "builtin:" then return Grip.GetBuiltin(selected:sub(9)) end
    if selected:sub(1, 7) == "custom:" then
        local saved = jkRef and jkRef.State:Get("settings.tools.gripPresets")
        return type(saved) == "table" and saved[selected:sub(8)] or nil
    end
    return nil
end

local function loadGripTemplate()
    local config = resolveGripTemplate(jkRef and jkRef.State:Get("settings.tools.selectedGripPreset"))
    if not config then notify("Grip Templates", "The selected Grip template is unavailable.", "Warning"); return end
    setGripConfig(config)
    notify("Grip Templates", "Loaded Grip template into the editor. Press Apply to update the selected Tool.", "Info")
end

local function applyGrip(config, persistent)
    local tool = selectedTool()
    if not tool then notify("Grip Customization", "Choose an available Tool instance first.", "Warning"); return end
    local ok, message
    if persistent then ok, message = Grip.ApplyPersistent(tool, config)
    else ok, message = Grip.Apply(tool, config) end
    notify("Grip Customization", message, ok and "Success" or "Warning")
end

local function applyGripEditor()
    applyGrip(gripConfigFromState(), false)
end

local function applyGripEditorPersistent()
    applyGrip(gripConfigFromState(), true)
end

local function applySelectedGripTemplate()
    local config = resolveGripTemplate(jkRef and jkRef.State:Get("settings.tools.selectedGripPreset"))
    if not config then notify("Grip Customization", "Choose a valid built-in or custom template.", "Warning"); return end
    applyGrip(config, false)
end

local function applyGripToSelectedTools(persistent)
    local entries = selectedToolsOrWarn()
    if #entries == 0 then return end
    local tools = {}
    for _, entry in ipairs(entries) do tools[#tools + 1] = entry.Tool end
    local ok, message, stats = Grip.ApplyAll(tools, gripConfigFromState(), { Persistent = persistent == true })
    notify("Grip Customization", message, ok and "Success" or "Warning")
end

local function applyGripToAllOwned()
    local tools = {}
    for _, entry in ipairs(getRegistryEntries(true)) do tools[#tools + 1] = entry.Tool end
    if #tools == 0 then notify("Grip Customization", "No owned Tool instances are currently available.", "Warning"); return end
    local ok, message = Grip.ApplyAll(tools, gripConfigFromState())
    notify("Grip Customization", message, ok and "Success" or "Warning")
end

local function resetGrip()
    local tool = selectedTool()
    if not tool then notify("Grip Customization", "Choose an available Tool instance first.", "Warning"); return end
    local ok, message = Grip.RestoreOriginal(tool)
    notify("Grip Customization", message, ok and "Success" or "Warning")
end

local function resetAllGrips()
    local restored, stats = Grip.ResetAll()
    notify("Grip Customization", string.format("Restored %d Tool Grip(s); %d failed and %d destroyed/unavailable baseline(s) discarded.",
        restored, stats.Failed, stats.Discarded), stats.Failed == 0 and "Success" or "Warning")
end

local function renameGripTemplate()
    if not jkRef then return end
    local selected = jkRef.State:Get("settings.tools.selectedGripPreset")
    if type(selected) ~= "string" or selected:sub(1, 7) ~= "custom:" then
        notify("Grip Templates", "Select a custom template before renaming it.", "Warning")
        return
    end
    local oldName = selected:sub(8)
    local newName = tostring(jkRef.State:Get("settings.tools.gripPresetRename") or ""):match("^%s*(.-)%s*$")
    if newName == "" or #newName > 24 or not newName:match("^[%w_]+$") then
        notify("Grip Templates", "New name must be 1–24 letters, numbers, or underscores.", "Warning")
        return
    end
    local saved = jkRef.State:Get("settings.tools.gripPresets")
    if type(saved) ~= "table" or type(saved[oldName]) ~= "table" then
        notify("Grip Templates", "The selected custom template no longer exists.", "Warning")
        return
    end
    if newName ~= oldName and saved[newName] ~= nil then
        notify("Grip Templates", "A custom template with that name already exists.", "Warning")
        return
    end
    local copy = {}
    for name, config in pairs(saved) do if name ~= oldName then copy[name] = config end end
    copy[newName] = saved[oldName]
    jkRef.State:Set("settings.tools.gripPresets", copy)
    jkRef.State:Set("settings.tools.selectedGripPreset", "custom:" .. newName)
    jkRef.State:Set("settings.tools.gripPresetName", newName)
    jkRef.State:Set("settings.tools.gripPresetRename", newName)
    notify("Grip Templates", "Renamed '" .. oldName .. "' to '" .. newName .. "'.", "Success")
end

local function deleteGripTemplate()
    if not jkRef then return end
    local selected = jkRef.State:Get("settings.tools.selectedGripPreset")
    if type(selected) ~= "string" or selected:sub(1, 7) ~= "custom:" then
        notify("Grip Templates", "Select a custom template before deleting it.", "Warning")
        return
    end
    local name = selected:sub(8)
    local saved = jkRef.State:Get("settings.tools.gripPresets")
    if type(saved) ~= "table" or saved[name] == nil then
        notify("Grip Templates", "The selected custom template no longer exists.", "Warning")
        return
    end
    local copy = {}
    for key, config in pairs(saved) do if key ~= name then copy[key] = config end end
    jkRef.State:Set("settings.tools.gripPresets", copy)
    jkRef.State:Set("settings.tools.selectedGripPreset", "builtin:Classic")
    notify("Grip Templates", "Deleted custom Grip template '" .. name .. "'.", "Success")
end


local function multiGripTemplateOptions()
    local options = {}
    for name in pairs(MultiGrip.GetBuiltins(Grip)) do
        options[#options + 1] = { Label = "Built-in: " .. name, Value = "builtin:" .. name }
    end
    local saved = jkRef and jkRef.State:Get("settings.tools.multiGripTemplates") or {}
    if type(saved) == "table" then
        for name in pairs(saved) do options[#options + 1] = { Label = "Custom: " .. name, Value = "custom:" .. name } end
    end
    table.sort(options, function(a, b) return a.Label:lower() < b.Label:lower() end)
    return options
end

local function resolveMultiGripTemplate(selection)
    if type(selection) ~= "string" then return nil end
    if selection:sub(1, 8) == "builtin:" then
        local name = selection:sub(9)
        local steps = MultiGrip.GetBuiltin(name, Grip)
        return steps and { Name = name, Steps = steps, Builtin = true } or nil
    elseif selection:sub(1, 7) == "custom:" then
        local name = selection:sub(8)
        local saved = jkRef and jkRef.State:Get("settings.tools.multiGripTemplates")
        if type(saved) == "table" and type(saved[name]) == "table" then
            local template = MultiGrip.Deserialize(saved[name], Grip)
            if template then template.Name = name end
            return template
        end
    end
    return nil
end

local function applyMultiGripTemplate()
    if not jkRef then return end
    local template = resolveMultiGripTemplate(jkRef.State:Get("settings.tools.selectedMultiGripTemplate"))
    if not template then notify("Multi-Tool Grip", "Choose a valid multi-Tool template.", "Warning"); return end
    local entries = selectedToolsOrWarn()
    if #entries == 0 then return end
    local ok, message, stats = MultiGrip.Apply(template, entries, registry, Grip)
    notify("Multi-Tool Grip", message .. (stats.Missing > 0 and " Select enough Tool instances in the intended order to map every step." or ""), ok and "Success" or "Warning")
end

local function startMultiGripRecording()
    if not jkRef then return end
    local name = tostring(jkRef.State:Get("settings.tools.multiGripName") or "MyArrangement")
    local recorder, reason = MultiGrip.NewRecorder(name, registry and registry.SessionToken or nil)
    if not recorder then notify("Multi-Tool Grip", reason, "Warning"); return end
    multiGripRecorder = recorder
    jkRef.State:Set("settings.tools.multiGripRecorderStatus", "Recording started. Select a Tool and record each step in order.")
    notify("Multi-Tool Grip", "Recorder started. Select the first Tool instance.", "Success")
end

local function recordMultiGripCurrent()
    if not jkRef or not multiGripRecorder then notify("Multi-Tool Grip", "Start the recorder first.", "Warning"); return end
    local id = jkRef.State:Get("settings.tools.selectedToolId")
    local entry
    for _, candidate in ipairs(getRegistryEntries(true)) do if candidate.Id == id then entry = candidate; break end end
    if not entry then notify("Multi-Tool Grip", "Select an available owned Tool instance.", "Warning"); return end
    local config, reason = Grip.Capture(entry.Tool)
    if not config then notify("Multi-Tool Grip", reason, "Warning"); return end
    local ok, message = MultiGrip.RecordStep(multiGripRecorder, entry, config, Grip)
    jkRef.State:Set("settings.tools.multiGripRecorderStatus", message)
    notify("Multi-Tool Grip", message, ok and "Success" or "Warning")
end

local function recordMultiGripEditor()
    if not jkRef or not multiGripRecorder then notify("Multi-Tool Grip", "Start the recorder first.", "Warning"); return end
    local id = jkRef.State:Get("settings.tools.selectedToolId")
    local entry
    for _, candidate in ipairs(getRegistryEntries(true)) do if candidate.Id == id then entry = candidate; break end end
    if not entry then notify("Multi-Tool Grip", "Select an available owned Tool instance.", "Warning"); return end
    local ok, message = MultiGrip.RecordStep(multiGripRecorder, entry, gripConfigFromState(), Grip)
    jkRef.State:Set("settings.tools.multiGripRecorderStatus", message)
    notify("Multi-Tool Grip", message, ok and "Success" or "Warning")
end

local function finishMultiGripRecording()
    if not jkRef or not multiGripRecorder then notify("Multi-Tool Grip", "No active recording exists.", "Warning"); return end
    local template, reason = MultiGrip.FinishRecording(multiGripRecorder, Grip)
    multiGripRecorder = nil
    if not template then
        jkRef.State:Set("settings.tools.multiGripRecorderStatus", reason)
        notify("Multi-Tool Grip", reason, "Warning")
        return
    end
    local storedDraft, storeReason = MultiGrip.Serialize(template, Grip)
    if not storedDraft then notify("Multi-Tool Grip", storeReason, "Warning"); return end
    jkRef.State:Set("settings.tools.multiGripDraft", storedDraft)
    jkRef.State:Set("settings.tools.multiGripRecorderStatus", string.format("Recording finished: %d ordered Tool steps. Save the draft to persist it.", #template.Steps))
    notify("Multi-Tool Grip", string.format("Finished %d ordered steps. Save the draft to keep it.", #template.Steps), "Success")
end

local function cancelMultiGripRecording()
    multiGripRecorder = nil
    if jkRef then jkRef.State:Set("settings.tools.multiGripRecorderStatus", "Recording cancelled.") end
    notify("Multi-Tool Grip", "Recording cancelled.", "Info")
end

local function saveMultiGripDraft()
    if not jkRef then return end
    local draft = jkRef.State:Get("settings.tools.multiGripDraft")
    local valid, nameOrReason = MultiGrip.ValidateName(jkRef.State:Get("settings.tools.multiGripName") or "")
    if not valid then notify("Multi-Tool Grip", nameOrReason, "Warning"); return end
    if type(draft) ~= "table" then notify("Multi-Tool Grip", "Finish a recording before saving a draft.", "Warning"); return end
    local template, reason = MultiGrip.Deserialize(draft, Grip)
    if not template then notify("Multi-Tool Grip", reason, "Warning"); return end
    local saved = jkRef.State:Get("settings.tools.multiGripTemplates")
    local copy = {}
    if type(saved) == "table" then for key, value in pairs(saved) do copy[key] = value end end
    local count, exists = 0, copy[nameOrReason] ~= nil
    for _ in pairs(copy) do count += 1 end
    if not exists and count >= 12 then notify("Multi-Tool Grip", "Custom template limit is 12.", "Warning"); return end
    template.Name = nameOrReason
    local storedTemplate, storeReason = MultiGrip.Serialize(template, Grip)
    if not storedTemplate then notify("Multi-Tool Grip", storeReason, "Warning"); return end
    copy[nameOrReason] = storedTemplate
    jkRef.State:Set("settings.tools.multiGripTemplates", copy)
    jkRef.State:Set("settings.tools.selectedMultiGripTemplate", "custom:" .. nameOrReason)
    jkRef.State:Set("settings.tools.multiGripDraft", nil)
    notify("Multi-Tool Grip", string.format("Saved '%s' with %d ordered steps.", nameOrReason, #template.Steps), "Success")
end

local function renameMultiGripTemplate()
    if not jkRef then return end
    local selected = jkRef.State:Get("settings.tools.selectedMultiGripTemplate")
    if type(selected) ~= "string" or selected:sub(1, 7) ~= "custom:" then notify("Multi-Tool Grip", "Select a custom template to rename.", "Warning"); return end
    local oldName, saved = selected:sub(8), jkRef.State:Get("settings.tools.multiGripTemplates")
    local valid, newName = MultiGrip.ValidateName(jkRef.State:Get("settings.tools.multiGripRename") or "")
    if not valid then notify("Multi-Tool Grip", newName, "Warning"); return end
    if type(saved) ~= "table" or type(saved[oldName]) ~= "table" then notify("Multi-Tool Grip", "Selected template no longer exists.", "Warning"); return end
    if newName ~= oldName and saved[newName] ~= nil then notify("Multi-Tool Grip", "A template with that name already exists.", "Warning"); return end
    local copy = {}
    for name, value in pairs(saved) do if name ~= oldName then copy[name] = value end end
    copy[newName] = saved[oldName]
    jkRef.State:Set("settings.tools.multiGripTemplates", copy)
    jkRef.State:Set("settings.tools.selectedMultiGripTemplate", "custom:" .. newName)
    jkRef.State:Set("settings.tools.multiGripName", newName)
    jkRef.State:Set("settings.tools.multiGripRename", newName)
    notify("Multi-Tool Grip", "Renamed template to '" .. newName .. "'.", "Success")
end

local function deleteMultiGripTemplate()
    if not jkRef then return end
    local selected = jkRef.State:Get("settings.tools.selectedMultiGripTemplate")
    if type(selected) ~= "string" or selected:sub(1, 7) ~= "custom:" then notify("Multi-Tool Grip", "Select a custom template to delete.", "Warning"); return end
    local name, saved = selected:sub(8), jkRef.State:Get("settings.tools.multiGripTemplates")
    if type(saved) ~= "table" or saved[name] == nil then notify("Multi-Tool Grip", "Selected template no longer exists.", "Warning"); return end
    local copy = {}
    for key, value in pairs(saved) do if key ~= name then copy[key] = value end end
    jkRef.State:Set("settings.tools.multiGripTemplates", copy)
    jkRef.State:Set("settings.tools.selectedMultiGripTemplate", "builtin:Head Tower")
    notify("Multi-Tool Grip", "Deleted '" .. name .. "'.", "Success")
end

local function duplicateMultiGripTemplate()
    if not jkRef then return end
    local template = resolveMultiGripTemplate(jkRef.State:Get("settings.tools.selectedMultiGripTemplate"))
    if not template then notify("Multi-Tool Grip", "Select a valid template to duplicate.", "Warning"); return end
    local valid, name = MultiGrip.ValidateName(jkRef.State:Get("settings.tools.multiGripDuplicateName") or "")
    if not valid then notify("Multi-Tool Grip", name, "Warning"); return end
    local saved = jkRef.State:Get("settings.tools.multiGripTemplates")
    local copy = {}
    if type(saved) == "table" then for key, value in pairs(saved) do copy[key] = value end end
    local count = 0; for _ in pairs(copy) do count += 1 end
    if copy[name] then notify("Multi-Tool Grip", "A template with that name already exists.", "Warning"); return end
    if count >= 12 then notify("Multi-Tool Grip", "Custom template limit is 12.", "Warning"); return end
    template.Name = name
    local storedTemplate, storeReason = MultiGrip.Serialize(template, Grip)
    if not storedTemplate then notify("Multi-Tool Grip", storeReason, "Warning"); return end
    copy[name] = storedTemplate
    jkRef.State:Set("settings.tools.multiGripTemplates", copy)
    jkRef.State:Set("settings.tools.selectedMultiGripTemplate", "custom:" .. name)
    notify("Multi-Tool Grip", "Duplicated template as '" .. name .. "'.", "Success")
end

local function startFunToolEffect()
    if not jkRef then return end
    local selectedTools = getFunSelectedTools()
    if #selectedTools == 0 then
        notify("Fun Tool Works", "Select one or more actual Tool instances first.", "Warning")
        return
    end
    local services = jkRef.Services
    local workspaceService = services and services:Get("Workspace")
    local runService = services and services:Get("RunService")
    local mode = jkRef.State:Get("settings.tools.funMode") or "Tool Orbit"
    local ok, message = Orbit.Start(mode, player(), selectedTools, workspaceService, runService, {
        Radius = jkRef.State:Get("settings.tools.orbitRadius") or 3.25,
        Speed = jkRef.State:Get("settings.tools.orbitSpeed") or 0.85,
        Height = jkRef.State:Get("settings.tools.funHeight") or 1.6,
        Spacing = jkRef.State:Get("settings.tools.funSpacing") or 2,
        FollowDistance = jkRef.State:Get("settings.tools.funFollowDistance") or 5,
    })
    notify("Fun Tool Works", message, ok and "Success" or "Warning")
end

local function stopFunToolWorks()
    local ok, message = Orbit.StopAll("User requested Stop All")
    notify("Fun Tool Works", message, ok and "Success" or "Warning")
end

-- Compatibility alias for lifecycle and older UI callbacks.
local startOrbit = startFunToolEffect
local stopOrbit = stopFunToolWorks

return {
    {
        Name = "ToolUtilities",
        Description = "Instance-aware Tool inventory, bounded equipment and activation sequences, Grip customization, multi-Tool templates, and reversible local Fun Tool Works effects; cooldowns and server validation remain authoritative.",
        Category = "Misc",
        Type = "Feature",
        DefaultState = true,
        AlwaysActive = true,
        UI = {
            Control = "Group", Title = "Tool Utilities", Collapsible = true, Collapsed = false, Width = 220, Gap = 6,
            Controls = {
                { Control = "Label", Text = "Inventory status", StatePath = "settings.tools.inventorySummary", TextWrapped = true, Height = 34, OnReady = function(handle) inventorySummaryHandle = handle end },
                { Caption = "Select Tool instances", Control = "Checklist", Name = "SelectedToolInstances", StatePath = "settings.tools.selectedTools", Items = toolOptions, SelectAll = true, Columns = 1, Width = 190, RowHeight = 26, OnReady = function(handle) inventoryChecklistHandle = handle end },
                { Caption = "Selected Tool instance", Control = "Dropdown", StatePath = "settings.tools.selectedToolId", Value = "", Options = toolOptions, Searchable = true, Width = 190, OnReady = function(handle) selectedToolDropdownHandle = handle end },
                { Caption = "Refresh inventory / Workspace scan", Control = "Button", Label = "REFRESH", Width = 150, OnClick = refreshInventory },
                {
                    Control = "Group", Title = "Equipment & Activation", Key = "ToolUtilitiesEquipment", Collapsible = true, Collapsed = false, Gap = 5,
                    Controls = {
                        { Control = "Label", Text = "Equipment uses Humanoid:EquipTool. Roblox normally keeps one Tool equipped; multi-select actions process instances sequentially.", TextWrapped = true, Height = 44 },
                        { Caption = "Equip selected instance", Control = "Button", Label = "EQUIP SELECTED", Width = 145, OnClick = equipSelected, Cooldown = 1 },
                        { Caption = "Unequip current Tool", Control = "Button", Label = "UNEQUIP CURRENT", Width = 145, Variant = "Ghost", OnClick = unequipCurrent },
                        { Caption = "Equip selected Tools sequentially", Control = "Button", Label = "EQUIP SELECTED SEQUENCE", Width = 190, OnClick = equipSelectedSequential, Cooldown = 2 },
                        { Caption = "Loop equip selected sequence", Control = "Button", Label = "LOOP EQUIP SELECTED", Width = 180, OnClick = loopEquipSelected, Cooldown = 2 },
                        { Caption = "Equip all owned Tools sequentially", Control = "Button", Label = "EQUIP ALL SEQUENTIALLY", Width = 190, OnClick = equipAllSequential, Confirm = true, ConfirmLabel = "CONFIRM", Cooldown = 2 },
                        { Caption = "Equip and activate one selected Tool", Control = "Button", Label = "ACTIVATE SELECTED", Width = 160, OnClick = activateSelected, Cooldown = 1 },
                        { Caption = "Activate selected Tools sequentially", Control = "Button", Label = "ACTIVATE SELECTED SEQUENCE", Width = 190, OnClick = activateSelectedSequential, Cooldown = 2 },
                        { Caption = "Activate all owned Tools sequentially", Control = "Button", Label = "RUN INVENTORY SEQUENCE", Width = 190, OnClick = activateInventorySequential, Confirm = true, ConfirmLabel = "CONFIRM", Cooldown = 2 },
                        { Caption = "Legacy best-effort activation", Control = "Button", Label = "ACTIVATE ALL (BEST EFFORT)", Width = 190, Variant = "Ghost", OnClick = activateAll, Confirm = true, ConfirmLabel = "CONFIRM", Cooldown = 2 },
                        { Caption = "Equip / activate / unequip selected sequence", Control = "Button", Label = "EQUIP → ACTIVATE → UNEQUIP", Width = 190, OnClick = equipActivateUnequip, Cooldown = 2 },
                        { Caption = "Loop equip / unequip selected Tools", Control = "Button", Label = "LOOP EQUIP / UNEQUIP", Width = 180, OnClick = loopEquipUnequip, Cooldown = 2 },
                        { Caption = "Loop equip / unequip all owned Tools", Control = "Button", Label = "LOOP EQUIP / UNEQUIP ALL", Width = 190, OnClick = loopEquipUnequipAll, Confirm = true, ConfirmLabel = "CONFIRM", Cooldown = 2 },
                        { Caption = "Loop activation of selected Tools", Control = "Button", Label = "LOOP ACTIVATE SELECTED", Width = 180, OnClick = loopActivateSelected, Cooldown = 2 },
                        { Caption = "Loop activation of all owned Tools", Control = "Button", Label = "LOOP ACTIVATE ALL", Width = 180, OnClick = loopActivateAll, Confirm = true, ConfirmLabel = "CONFIRM", Cooldown = 2 },
                        { Caption = "Loop cycles (bounded)", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.loopCycles", Value = 3, Minimum = 1, Maximum = 10, Step = 1, Width = 190 },
                        { Caption = "Maximum operation time", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.maxDurationSeconds", Value = 180, Minimum = 30, Maximum = 300, Step = 30, Suffix = " s", Width = 190 },
                        { Caption = "Action interval", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.intervalMs", Value = 250, Minimum = 100, Maximum = 5000, Step = 50, Suffix = " ms", Width = 190 },
                        { Caption = "Checkpoint key", Control = "Dropdown", StatePath = "settings.tools.checkpointKey", Value = "E", Options = KEY_OPTIONS, Width = 150 },
                        { Caption = "Checkpoint timeout", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.checkpointTimeoutMs", Value = 10000, Minimum = 1000, Maximum = 30000, Step = 1000, Suffix = " ms", Width = 190 },
                        { Caption = "Run key / touch checkpoint sequence", Control = "Button", Label = "RUN CHECKPOINT SEQUENCE", Width = 190, OnClick = runCheckpointSequence, Cooldown = 2 },
                        { Caption = "Continue checkpoint (PC / Mobile)", Control = "Button", Label = "CONTINUE SEQUENCE", Width = 160, OnClick = continueCheckpoint },
                        { Caption = "Pause operation", Control = "Button", Label = "PAUSE", Width = 90, Variant = "Ghost", OnClick = pauseSequence },
                        { Caption = "Resume operation", Control = "Button", Label = "RESUME", Width = 90, OnClick = resumeSequence },
                        { Caption = "Cancel operation", Control = "Button", Label = "CANCEL SEQUENCE", Width = 150, Variant = "Danger", OnClick = cancelSequence },
                        { Control = "Label", Text = "Operation status", StatePath = "settings.tools.operationStatus", TextWrapped = true, Height = 42, OnReady = function(handle) operationStatusHandle = handle end },
                    },
                },
                {
                    Control = "Group", Title = "Saved Tool Setups", Key = "ToolUtilitiesSetups", Collapsible = true, Collapsed = true, Gap = 5,
                    Controls = {
                        { Caption = "Setup name", Control = "TextInput", StatePath = "settings.tools.setupName", Value = "Default", Placeholder = "e.g. Default", MaxLength = 24, Width = 190 },
                        { Caption = "Save current inventory", Control = "Button", Label = "SAVE INVENTORY", Width = 130, OnClick = saveSetup, Cooldown = 1 },
                        { Caption = "Save selected Tool instances", Control = "Button", Label = "SAVE SELECTED", Width = 130, OnClick = saveSelectedSetup, Cooldown = 1 },
                        { Caption = "Saved setup", Control = "Dropdown", StatePath = "settings.tools.selectedSetup", Value = "", Options = setupOptions, Searchable = true, Width = 190 },
                        { Caption = "Load setup", Control = "Button", Label = "LOAD SETUP", Width = 100, OnClick = loadSetup },
                        { Caption = "Equip loaded setup sequentially", Control = "Button", Label = "EQUIP SAVED SETUP", Width = 160, OnClick = equipSetupSequential },
                        { Caption = "Activate loaded setup", Control = "Button", Label = "RUN SAVED SETUP", Width = 150, OnClick = activateSetupSequential, Cooldown = 2 },
                    },
                },
                {
                    Control = "Group", Title = "Tools Save Management / Vault", Key = "ToolUtilitiesVault", Collapsible = true, Collapsed = true, Gap = 5,
                    Controls = {
                        { Control = "Box", Tone = "Info", Text = "Temporary session-only storage for actual locally owned Tool instances. This is not DataStore or cross-game persistence. Storage reparents the same Tool into a local Folder under LocalPlayer; game/server scripts may override it. Failed storage or restoration keeps the Tool tracked. Removing from Vault restores to Backpack; it never destroys the original Tool." },
                        { Control = "Label", Text = "Vault status", StatePath = "settings.tools.vaultStatus", TextWrapped = true, Height = 42, OnReady = function(handle) vaultStatusHandle = handle end },
                        { Caption = "Store selected owned Tool instances", Control = "Button", Label = "STORE SELECTED", Width = 160, OnClick = storeSelectedTools, Confirm = true, ConfirmLabel = "STORE", Cooldown = 1 },
                        { Caption = "Store all owned Tool instances", Control = "Button", Label = "STORE ALL OWNED", Width = 170, OnClick = storeAllOwnedTools, Confirm = true, ConfirmLabel = "STORE ALL", Cooldown = 2 },
                        { Caption = "Stored Tool instance", Control = "Dropdown", StatePath = "settings.tools.vaultSelectedToolId", Value = "", Options = vaultOptions, Searchable = true, Width = 190, OnReady = function(handle) vaultListHandle = handle end },
                        { Caption = "Restore selected Tool", Control = "Button", Label = "RESTORE SELECTED", Width = 160, OnClick = restoreSelectedVaultTool, Cooldown = 1 },
                        { Caption = "Restore all stored Tools", Control = "Button", Label = "RESTORE ALL", Width = 140, OnClick = restoreAllVaultTools, Confirm = true, ConfirmLabel = "RESTORE ALL", Cooldown = 2 },
                        { Caption = "Remove selected from Vault (restore to Backpack)", Control = "Button", Label = "REMOVE FROM VAULT", Variant = "Danger", Width = 190, OnClick = removeSelectedVaultTool, Confirm = true, ConfirmLabel = "RESTORE TO BACKPACK" },
                        { Caption = "Clear records for destroyed/unparented Tools only", Control = "Button", Label = "CLEAR UNAVAILABLE RECORDS", Variant = "Ghost", Width = 190, OnClick = clearUnavailableVaultRecords, Confirm = true, ConfirmLabel = "CLEAR RECORDS" },
                    },
                },
                {
                    Control = "Group", Title = "Drop & Find Tools", Key = "ToolUtilitiesDropFind", Collapsible = true, Collapsed = true, Gap = 5,
                    Controls = {
                        { Control = "Box", Tone = "Info", Text = "Drop requests reparent eligible CanBeDropped Tools to Workspace locally after normal Humanoid unequip. This is a local presentation request, not server-confirmed dropping. Find scans the bounded Tool Registry Workspace results. Retrieval only uses enabled ProximityPrompt interactions; no private remotes or direct pickup reparenting are used." },
                        { Caption = "Drop selected Tool instance", Control = "Button", Label = "DROP SELECTED", Width = 150, OnClick = dropSelectedTool, Confirm = true, ConfirmLabel = "LOCAL DROP", Cooldown = 1 },
                        { Caption = "Drop selected Tool instances", Control = "Button", Label = "DROP SELECTED TOOLS", Width = 175, OnClick = dropSelectedTools, Confirm = true, ConfirmLabel = "LOCAL DROP", Cooldown = 2 },
                        { Caption = "Drop all eligible owned Tools", Control = "Button", Label = "DROP ALL OWNED", Width = 170, OnClick = dropAllOwnedTools, Confirm = true, ConfirmLabel = "DROP ALL LOCALLY", Cooldown = 2 },
                        { Caption = "Activate then drop selected Tools", Control = "Button", Label = "ACTIVATE + DROP SELECTED", Width = 190, OnClick = activateAndDropSelectedTools, Confirm = true, ConfirmLabel = "ACTIVATE + DROP", Cooldown = 2 },
                        { Caption = "Activate then drop all owned Tools", Control = "Button", Label = "ACTIVATE + DROP ALL", Width = 190, OnClick = activateAndDropAllOwnedTools, Confirm = true, ConfirmLabel = "ACTIVATE + DROP ALL", Cooldown = 2 },
                        { Caption = "Find / refresh Workspace Tools", Control = "Button", Label = "FIND TOOLS", Width = 145, OnClick = refreshDropFind },
                        { Caption = "Found Workspace Tool", Control = "Dropdown", StatePath = "settings.tools.dropFindSelectedId", Value = "", Options = dropFindOptions, Searchable = true, Width = 190, OnReady = function(handle) dropFindDropdownHandle = handle end },
                        { Control = "Label", Text = "Find status", StatePath = "settings.tools.dropFindStatus", TextWrapped = true, Height = 58, OnReady = function(handle) dropFindStatusHandle = handle end },
                        { Caption = "Locate selected Tool", Control = "Button", Label = "LOCATE SELECTED", Width = 155, OnClick = locateSelectedFoundTool },
                        { Caption = "Retrieve selected via ProximityPrompt", Control = "Button", Label = "RETRIEVE SELECTED", Width = 175, OnClick = retrieveSelectedFoundTool, Confirm = true, ConfirmLabel = "INTERACT", Cooldown = 2 },
                        { Caption = "Retrieve all prompted Workspace Tools", Control = "Button", Label = "RETRIEVE ALL PROMPTED", Width = 190, OnClick = retrieveAllPromptedTools, Confirm = true, ConfirmLabel = "INTERACT WITH PROMPTS", Cooldown = 2 },
                        { Caption = "Loop drop / retrieve selected Tools", Control = "Button", Label = "LOOP DROP / RETRIEVE", Width = 190, OnClick = function() startDropRetrieveLoop(false) end, Confirm = true, ConfirmLabel = "START LOOP", Cooldown = 2 },
                        { Caption = "Loop activate / drop / retrieve selected Tools", Control = "Button", Label = "LOOP ACTIVATE / DROP / RETRIEVE", Width = 200, OnClick = function() startDropRetrieveLoop(true) end, Confirm = true, ConfirmLabel = "START LOOP", Cooldown = 2 },
                        { Caption = "Stop Drop & Find loop", Control = "Button", Label = "STOP DROP / FIND LOOP", Width = 180, Variant = "Danger", OnClick = stopDropFindLoop },
                    },
                },
                {
                    Control = "Group", Title = "Grip Position Customization", Key = "ToolUtilitiesGrip", Collapsible = true, Collapsed = true, Gap = 5,
                    Controls = {
                        { Control = "Box", Tone = "Info", Text = "Grip presets only change the Tool Grip transform; Hat/Shoulder are visual arrangements, not real accessory attachments. Each live Tool instance keeps its own original baseline. Persistent Apply keeps that instance's Grip through unequip, but does not survive replacement, destruction, rejoin, or server reset." },
                        { Caption = "Grip template", Control = "Dropdown", StatePath = "settings.tools.selectedGripPreset", Value = "builtin:Classic", Options = gripPresetOptions, Searchable = true, Width = 190 },
                        { Caption = "Load template to editor", Control = "Button", Label = "LOAD TEMPLATE", Width = 150, OnClick = loadGripTemplate },
                        { Caption = "Grip X", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.gripX", Value = 0, Minimum = -3, Maximum = 3, Step = 0.05, Width = 190 },
                        { Caption = "Grip Y", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.gripY", Value = -0.1, Minimum = -3, Maximum = 3, Step = 0.05, Width = 190 },
                        { Caption = "Grip Z", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.gripZ", Value = 0, Minimum = -3, Maximum = 3, Step = 0.05, Width = 190 },
                        { Caption = "Rotation X", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.gripRX", Value = 0, Minimum = -180, Maximum = 180, Step = 5, Suffix = "°", Width = 190 },
                        { Caption = "Rotation Y", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.gripRY", Value = 0, Minimum = -180, Maximum = 180, Step = 5, Suffix = "°", Width = 190 },
                        { Caption = "Rotation Z", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.gripRZ", Value = 0, Minimum = -180, Maximum = 180, Step = 5, Suffix = "°", Width = 190 },
                        { Caption = "Apply editor values to selected Tool", Control = "Button", Label = "APPLY CUSTOM GRIP", Width = 170, OnClick = applyGripEditor, Cooldown = 1 },
                        { Caption = "Apply editor values persistently to selected Tool", Control = "Button", Label = "APPLY PERSISTENTLY", Width = 170, OnClick = applyGripEditorPersistent, Cooldown = 1 },
                        { Caption = "Apply Grip to selected Tool instances", Control = "Button", Label = "APPLY TO SELECTED TOOLS", Width = 190, OnClick = function() applyGripToSelectedTools(false) end, Confirm = true, ConfirmLabel = "APPLY", Cooldown = 1 },
                        { Caption = "Apply Grip to all owned tracked Tools", Control = "Button", Label = "APPLY TO ALL OWNED TOOLS", Width = 190, OnClick = applyGripToAllOwned, Confirm = true, ConfirmLabel = "APPLY", Cooldown = 1 },
                        { Caption = "Apply selected template to current Tool", Control = "Button", Label = "APPLY TEMPLATE", Width = 150, OnClick = applySelectedGripTemplate, Cooldown = 1 },
                        { Caption = "Restore selected Tool original Grip", Control = "Button", Label = "RESTORE ORIGINAL GRIP", Variant = "Ghost", Width = 170, OnClick = resetGrip },
                        { Caption = "Restore all modified Tool Grips", Control = "Button", Label = "RESTORE ALL MODIFIED GRIPS", Variant = "Ghost", Width = 190, OnClick = resetAllGrips, Confirm = true, ConfirmLabel = "RESTORE" },
                        { Caption = "Custom template name", Control = "TextInput", StatePath = "settings.tools.gripPresetName", Value = "MyGrip", Placeholder = "e.g. MyGrip", MaxLength = 24, Width = 190 },
                        { Caption = "Save custom template", Control = "Button", Label = "SAVE GRIP TEMPLATE", Width = 170, OnClick = saveGripTemplate, Cooldown = 1 },
                        { Caption = "Rename selected custom template to", Control = "TextInput", StatePath = "settings.tools.gripPresetRename", Value = "MyGrip", Placeholder = "New template name", MaxLength = 24, Width = 190 },
                        { Caption = "Rename selected custom template", Control = "Button", Label = "RENAME TEMPLATE", Width = 150, OnClick = renameGripTemplate, Cooldown = 1 },
                        { Caption = "Delete selected custom template", Control = "Button", Label = "DELETE TEMPLATE", Variant = "Danger", Width = 150, OnClick = deleteGripTemplate, Confirm = true, ConfirmLabel = "DELETE" },
                    },
                },
                {
                    Control = "Group", Title = "Multi-Tool Grip Templates & Recorder", Key = "ToolUtilitiesMultiGrip", Collapsible = true, Collapsed = true, Gap = 5,
                    Controls = {
                        { Control = "Box", Tone = "Info", Text = "Ordered per-Tool Grip configurations. Roblox Tool.Grip is relative to the hand and the Humanoid normally equips one Tool at a time; these templates do not create simultaneous world-space towers, sticks, or floating formations. Recorded Tool IDs are exact within this session; after rejoin, unmatched steps map by selected Tool order." },
                        { Caption = "Multi-Tool template", Control = "Dropdown", StatePath = "settings.tools.selectedMultiGripTemplate", Value = "builtin:Head Tower", Options = multiGripTemplateOptions, Searchable = true, Width = 190 },
                        { Caption = "Apply ordered template to selected Tools", Control = "Button", Label = "APPLY MULTI-TOOL TEMPLATE", Width = 190, OnClick = applyMultiGripTemplate, Confirm = true, ConfirmLabel = "APPLY", Cooldown = 1 },
                        { Caption = "Recorder template name", Control = "TextInput", StatePath = "settings.tools.multiGripName", Value = "MyArrangement", Placeholder = "Arrangement name", MaxLength = 24, Width = 190 },
                        { Control = "Label", Text = "Recorder status", StatePath = "settings.tools.multiGripRecorderStatus", TextWrapped = true, Height = 42 },
                        { Caption = "Start recording", Control = "Button", Label = "START RECORDING", Width = 145, OnClick = startMultiGripRecording, Cooldown = 1 },
                        { Caption = "Record selected Tool's current Grip", Control = "Button", Label = "RECORD CURRENT GRIP", Width = 175, OnClick = recordMultiGripCurrent, Cooldown = 1 },
                        { Caption = "Record selected Tool using editor values", Control = "Button", Label = "RECORD EDITOR GRIP", Width = 175, OnClick = recordMultiGripEditor, Cooldown = 1 },
                        { Caption = "Finish recording", Control = "Button", Label = "FINISH RECORDING", Width = 150, OnClick = finishMultiGripRecording, Cooldown = 1 },
                        { Caption = "Cancel recording", Control = "Button", Label = "CANCEL RECORDING", Variant = "Ghost", Width = 150, OnClick = cancelMultiGripRecording },
                        { Caption = "Save finished recording", Control = "Button", Label = "SAVE RECORDED TEMPLATE", Width = 190, OnClick = saveMultiGripDraft, Cooldown = 1 },
                        { Caption = "Duplicate selected template as", Control = "TextInput", StatePath = "settings.tools.multiGripDuplicateName", Value = "MyCopy", MaxLength = 24, Width = 190 },
                        { Caption = "Duplicate selected template", Control = "Button", Label = "DUPLICATE TEMPLATE", Width = 170, OnClick = duplicateMultiGripTemplate, Cooldown = 1 },
                        { Caption = "Rename selected custom template to", Control = "TextInput", StatePath = "settings.tools.multiGripRename", Value = "MyArrangement", MaxLength = 24, Width = 190 },
                        { Caption = "Rename selected template", Control = "Button", Label = "RENAME TEMPLATE", Width = 150, OnClick = renameMultiGripTemplate, Cooldown = 1 },
                        { Caption = "Delete selected custom template", Control = "Button", Label = "DELETE TEMPLATE", Variant = "Danger", Width = 150, OnClick = deleteMultiGripTemplate, Confirm = true, ConfirmLabel = "DELETE" },
                    },
                },
                {
                    Control = "Group", Title = "Tool Mesh Removal (Block Tool)", Key = "ToolUtilitiesMeshRemoval", Collapsible = true, Collapsed = true, Gap = 5,
                    Controls = {
                        { Control = "Box", Tone = "Warning", Text = "Based on Infinite Yield's blocktool command: destroys descendant SpecialMesh instances from local Tool instances. The equipped action follows Infinite Yield's Character-child scan; selected action also supports locally owned Backpack Tools. This is destructive for the live instance and has no built-in undo. MeshPart geometry, BlockMesh, CylinderMesh, Decals, textures, and the Handle itself are not removed. Client-side visual changes are not server-authoritative." },
                        { Caption = "Remove SpecialMesh from selected Tool instances", Control = "Button", Label = "BLOCK SELECTED TOOLS", Width = 190, OnClick = blockSelectedToolMeshes, Confirm = true, ConfirmLabel = "REMOVE SPECIALMESH", Cooldown = 1 },
                        { Caption = "Remove SpecialMesh from equipped Tools (Infinite Yield behavior)", Control = "Button", Label = "BLOCK EQUIPPED TOOLS (IY)", Width = 200, OnClick = blockEquippedToolMeshes, Confirm = true, ConfirmLabel = "REMOVE EQUIPPED MESHES", Cooldown = 1 },
                        { Control = "Label", Text = "Mesh removal status", StatePath = "settings.tools.meshStatus", TextWrapped = true, Height = 58, OnReady = function(handle) toolMeshStatusHandle = handle end },
                    },
                },
                {
                    Control = "Group", Title = "Fun Tool Works", Key = "ToolUtilitiesFunWorks", Collapsible = true, Collapsed = true, Gap = 5,
                    Controls = {
                        { Control = "Box", Tone = "Info", Text = "Uses existing Tool instances, not cloned Handles. Backpack Tools are temporarily moved into Workspace for the local effect and restored on Stop when possible. Equipped/Character Tools and multi-part Tools are rejected. This is local presentation; server/game scripts may override or undo client changes. Stop All restores original transforms, physics flags, and parent when still safe." },
                        { Caption = "Fun effect mode", Control = "Dropdown", StatePath = "settings.tools.funMode", Value = "Tool Orbit", Options = { { Label = "Tool Orbit", Value = "Tool Orbit" }, { Label = "Following Trail", Value = "Following Trail" }, { Label = "Tool Pets", Value = "Tool Pets" } }, Width = 190 },
                        { Caption = "Select actual Tool instances", Control = "Checklist", Name = "FunSelectedToolInstances", StatePath = "settings.tools.funSelectedTools", Items = funToolOptions, SelectAll = true, Columns = 1, Width = 190, RowHeight = 26, OnReady = function(handle) funToolChecklistHandle = handle end },
                        { Caption = "Orbit radius", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.orbitRadius", Value = 3.25, Minimum = 2, Maximum = 8, Step = 0.25, Width = 190 },
                        { Caption = "Motion speed", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.orbitSpeed", Value = 0.85, Minimum = 0.1, Maximum = 3, Step = 0.05, Width = 190 },
                        { Caption = "Height", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.funHeight", Value = 1.6, Minimum = 0.5, Maximum = 5, Step = 0.1, Width = 190 },
                        { Caption = "Spacing", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.funSpacing", Value = 2, Minimum = 1, Maximum = 5, Step = 0.25, Width = 190 },
                        { Caption = "Following distance", Control = "Slider", Layout = "Stack", StatePath = "settings.tools.funFollowDistance", Value = 5, Minimum = 2, Maximum = 12, Step = 0.5, Width = 190 },
                        { Caption = "Start selected Fun Tool effect", Control = "Button", Label = "START EFFECT", Width = 145, OnClick = startFunToolEffect, Cooldown = 2 },
                        { Caption = "Stop all Fun Tool effects and restore", Control = "Button", Label = "STOP ALL / RESTORE", Variant = "Danger", Width = 180, OnClick = stopFunToolWorks, Confirm = true, ConfirmLabel = "STOP & RESTORE" },
                    },
                },
            },
        },
        Init = function(env)
            jkRef = env.Jkrouzt
            local state = jkRef.State
            -- Instance IDs are session-local. Migrate old name-keyed selections once,
            -- then clear all persisted instance IDs on later launches to avoid ID reuse.
            local previousSelection = state:Get("settings.tools.selectedTools")
            local legacySelection = {}
            legacySelectionPending = state:Get("settings.tools.selectionSchema") ~= 2 and type(previousSelection) == "table"
            if legacySelectionPending then
                for key, checked in pairs(previousSelection) do
                    if checked == true then legacySelection[key] = true end
                end
            end
            state:Set("settings.tools.selectionSchema", 2)
            state:Set("settings.tools.selectedTools", legacySelection)
            -- Fun Tool selections contain session-local IDs and must never survive rejoin.
            state:Set("settings.tools.funSelectedTools", {})
            state:Set("settings.tools.selectedToolId", nil)
            state:Set("settings.tools.vaultSelectedToolId", nil)
            state:Set("settings.tools.dropFindSelectedId", nil)
            for key, value in pairs({
                intervalMs = 250, loopCycles = 3, maxDurationSeconds = 180, checkpointKey = "E", checkpointTimeoutMs = 10000,
                selectedTools = {}, savedSetups = {}, gripPresets = {}, selectedGripPreset = "builtin:Classic",
                gripPresetName = "MyGrip", gripPresetRename = "MyGrip", gripX = 0, gripY = -0.1, gripZ = 0,
                gripRX = 0, gripRY = 0, gripRZ = 0, orbitRadius = 3.25, orbitSpeed = 0.85,
                funMode = "Tool Orbit", funSelectedTools = {}, funHeight = 1.6, funSpacing = 2, funFollowDistance = 5,
                multiGripTemplates = {}, selectedMultiGripTemplate = "builtin:Head Tower", multiGripName = "MyArrangement",
                multiGripRename = "MyArrangement", multiGripDuplicateName = "MyCopy", multiGripRecorderStatus = "Recorder idle", multiGripDraft = nil,
                inventorySummary = "Scanning inventory…", operationStatus = "Ready", vaultStatus = "Vault initializing…", vaultSelectedToolId = nil,
                dropFindStatus = "Find Tools to inspect Workspace.", dropFindSelectedId = nil,
                meshStatus = "No Tool mesh removal action has run yet.",
            }) do
                local path = "settings.tools." .. key
                if state:Get(path) == nil then state:Set(path, value) end
            end
            if state:Get("settings.tools.selectedTools") == nil then state:Set("settings.tools.selectedTools", {}) end
            if state:Get("settings.tools.setupName") == nil then state:Set("settings.tools.setupName", "Default") end
            local workspaceService = jkRef.Services and jkRef.Services:Get("Workspace")
            registry = ToolRegistry.new(player(), workspaceService, { MaxWorkspaceNodes = 2500, MaxWorkspaceDepth = 10 })
            operationEngine = ToolOperationEngine.new(registry, player())
            registry:Start()
            vault, vaultInitError = ToolVault.new(player(), registry, { MaxStore = 20 })
            if not vault then notify("Tool Vault", tostring(vaultInitError or "Vault initialization failed."), "Warning") end
            dropFind = ToolDropFind.new(player(), registry, workspaceService, { MaxBatch = 20, MaxCycles = 10 })
            dropFindings = {}
            registryDisconnect = registry:Subscribe(function()
                syncLiveSelection()
                syncDropFindUI()
            end)
            refreshInventory()
            syncVaultUI()
        end,
        Start = function(env)
            if registry then registry:Start(); registry:Refresh() end
            local input = jkRef and jkRef.Services and jkRef.Services.UserInputService
            if input and env.Scope then
                env.Scope:Connect(input.InputBegan, function(inputObject, gameProcessed)
                    if gameProcessed or not operationEngine or not operationEngine:IsRunning() then return end
                    local selectedKey = jkRef.State:Get("settings.tools.checkpointKey") or "E"
                    if inputObject and inputObject.KeyCode and inputObject.KeyCode.Name == selectedKey then
                        operationEngine:ContinueCheckpoint()
                    end
                end)
            end
        end,
        Stop = function()
            sequenceToken += 1
            sequenceRunning = false
            dropLoopToken += 1
            dropLoopRunning = false
            multiGripRecorder = nil
            if operationEngine then operationEngine:Cancel("Feature stopped") end
            if registry then registry:Stop() end
            Orbit.Stop()
            Grip.ResetAll()
        end,
        Destroy = function()
            sequenceToken += 1
            sequenceRunning = false
            dropLoopToken += 1
            dropLoopRunning = false
            multiGripRecorder = nil
            if operationEngine then operationEngine:Destroy() end
            if vault then
                local restored, message, stats = vault:Destroy()
                if not restored and jkRef and jkRef.Log then jkRef.Log:Warn("ToolVault", "%s", tostring(message)) end
                vault = nil
                vaultInitError = nil
            end
            if registryDisconnect then pcall(registryDisconnect); registryDisconnect = nil end
            if registry then registry:Destroy(); registry = nil end
            operationEngine = nil
            if dropFind then dropFind:Destroy(); dropFind = nil end
            dropFindings = {}
            dropFindDropdownHandle = nil
            dropFindStatusHandle = nil
            toolMeshStatusHandle = nil
            Orbit.Stop()
            Grip.ResetAll()
            inventoryChecklistHandle = nil
            inventorySummaryHandle = nil
            operationStatusHandle = nil
            selectedToolDropdownHandle = nil
            funToolChecklistHandle = nil
            vaultListHandle = nil
            vaultStatusHandle = nil
            legacySelectionPending = false
            jkRef = nil
        end,
    },
}
