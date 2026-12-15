-- Core/ToolVault: temporary, session-only storage for actual locally owned Tool instances.
-- No DataStore, cross-game persistence, cloning, remotes, or Tool destruction.
local ToolVault = {}
ToolVault.__index = ToolVault

local sessions = setmetatable({}, { __mode = "k" })
local MAX_STORE = 20

local function safeGet(instance, property)
    local ok, value = pcall(function() return instance[property] end)
    if ok then return value end
    return nil
end

local function getBackpack(player)
    local backpack = safeGet(player, "Backpack")
    if backpack then return backpack end
    local ok, found = pcall(function()
        return player:FindFirstChildOfClass("Backpack") or player:FindFirstChild("Backpack")
    end)
    return ok and found or nil
end

local function isAlive(instance)
    return instance ~= nil and safeGet(instance, "Parent") ~= nil
end

local function isTool(instance)
    local ok, result = pcall(function() return instance:IsA("Tool") end)
    return ok and result == true
end

local function safeSetParent(instance, parent)
    if not instance or not parent then return false, "Tool or destination parent is unavailable." end
    local ok, err = pcall(function() instance.Parent = parent end)
    if not ok then return false, tostring(err) end
    if safeGet(instance, "Parent") ~= parent then
        return false, "The game or engine rejected the parent change."
    end
    return true
end

local function copyRecord(record)
    return {
        Id = record.Id,
        Tool = record.Tool,
        Name = record.Name,
        OriginalParent = record.OriginalParent,
        OriginalLocation = record.OriginalLocation,
        StoredAt = record.StoredAt,
        Status = record.Status,
        LastError = record.LastError,
    }
end

function ToolVault.new(player, registry, options)
    options = options or {}
    if not player then return nil, "LocalPlayer is unavailable." end
    local existing = sessions[player]
    if existing and not existing.Destroyed then
        existing.Registry = registry or existing.Registry
        if existing.Registry and existing.Folder then
            existing.Registry:RegisterContainer("JkrouztToolVault", existing.Folder, "Vault", "Stored")
        end
        return existing
    end

    local folder
    local findOk, found = pcall(function() return player:FindFirstChild("Jkrouzt_ToolVault") end)
    if findOk and found and safeGet(found, "ClassName") == "Folder" then
        folder = found
    else
        local createOk, created = pcall(function()
            local instance = Instance.new("Folder")
            instance.Name = "Jkrouzt_ToolVault"
            instance.Parent = player
            return instance
        end)
        if not createOk or not created then
            return nil, "Could not create the temporary Vault folder under LocalPlayer."
        end
        folder = created
    end

    local self = setmetatable({
        Player = player,
        Registry = registry,
        Folder = folder,
        Records = {},
        Destroyed = false,
        MaxStore = math.clamp(math.floor(tonumber(options.MaxStore) or MAX_STORE), 1, MAX_STORE),
        _nextLocalId = 0,
        LastStatus = "Vault ready. Contents are temporary and session-only.",
    }, ToolVault)
    sessions[player] = self
    if registry then registry:RegisterContainer("JkrouztToolVault", folder, "Vault", "Stored") end

    -- Recover Tools already in the session folder. Their original parent cannot be
    -- inferred safely after metadata loss, so restoration defaults to Backpack.
    local okChildren, children = pcall(function() return folder:GetChildren() end)
    if okChildren then
        for _, child in ipairs(children) do
            if isTool(child) and self:GetStats().Total < self.MaxStore then
                local entry = registry and registry:GetEntry(child)
                local id = entry and entry.Id or ("vault-recovered-" .. tostring(self:GetStats().Total + 1))
                self.Records[child] = {
                    Id = id, Tool = child, Name = tostring(safeGet(child, "Name") or "Tool"),
                    OriginalParent = nil, OriginalLocation = "Unknown", StoredAt = os.clock(),
                    Status = "Recovered; original parent unknown; restore to Backpack", LastError = false,
                }
            end
        end
    end
    return self
end

function ToolVault:_ownedParent(tool)
    local backpack = getBackpack(self.Player)
    local character = safeGet(self.Player, "Character")
    local parent = safeGet(tool, "Parent")
    if parent == backpack then return "Backpack", parent end
    if parent == character then return "Character", parent end
    return nil, parent
end

function ToolVault:GetEntries()
    local result = {}
    for tool, record in pairs(self.Records) do
        if safeGet(tool, "Parent") == self.Folder then
            record.Status = record.LastError and "Stored with warning" or "Stored"
            result[#result + 1] = copyRecord(record)
        else
            record.Status = safeGet(tool, "Parent") and "Moved outside Vault" or "Destroyed or unparented"
            record.LastError = record.Status
            result[#result + 1] = copyRecord(record)
        end
    end
    table.sort(result, function(a, b)
        if a.Name == b.Name then return a.Id < b.Id end
        return a.Name:lower() < b.Name:lower()
    end)
    return result
end

function ToolVault:GetStats()
    local stats = { Stored = 0, Missing = 0, Total = 0, Capacity = self.MaxStore }
    for tool in pairs(self.Records) do
        stats.Total += 1
        if safeGet(tool, "Parent") == self.Folder then stats.Stored += 1 else stats.Missing += 1 end
    end
    return stats
end

function ToolVault:Store(tool)
    if self.Destroyed then return false, "Vault is unavailable." end
    if not isTool(tool) then return false, "Selected instance is not a Tool." end
    if self.Records[tool] then return false, "This Tool is already in the Vault." end
    if self:GetStats().Total >= self.MaxStore then return false, "Vault record capacity reached. Restore stored Tools or clear unavailable records first." end
    local location, originalParent = self:_ownedParent(tool)
    if not location or not isAlive(originalParent) then
        return false, "Only Tools directly owned by the local Backpack or Character can be stored. Workspace and other-player Tools are not eligible."
    end
    local registryEntry = self.Registry and self.Registry:GetEntry(tool)
    self._nextLocalId += 1
    local id = registryEntry and registryEntry.Id or ("vault-local-" .. tostring(self._nextLocalId))
    local ok, err = safeSetParent(tool, self.Folder)
    if not ok then
        return false, "Storage failed; the original Tool was not removed: " .. tostring(err)
    end
    self.Records[tool] = {
        Id = id, Tool = tool, Name = tostring(safeGet(tool, "Name") or "Tool"),
        OriginalParent = originalParent, OriginalLocation = location,
        StoredAt = os.clock(), Status = "Stored", LastError = false,
    }
    if self.Registry then self.Registry:Refresh() end
    self.LastStatus = "Stored " .. tostring(safeGet(tool, "Name") or "Tool") .. " in the temporary Vault."
    return true, self.LastStatus
end

function ToolVault:StoreMany(tools)
    local stats = { Requested = 0, Stored = 0, Failed = 0, Duplicates = 0, Skipped = 0, Errors = {} }
    if type(tools) ~= "table" then return false, "Tool list is invalid.", stats end
    local seen = {}
    for _, tool in ipairs(tools) do
        if stats.Requested >= self.MaxStore or self:GetStats().Total >= self.MaxStore then break end
        stats.Requested += 1
        if seen[tool] then
            stats.Duplicates += 1
        else
            seen[tool] = true
            local ok, message = self:Store(tool)
            if ok then stats.Stored += 1 else
                stats.Failed += 1
                stats.Errors[#stats.Errors + 1] = tostring(message)
            end
        end
    end
    stats.Skipped = math.max(0, #tools - stats.Requested)
    return stats.Failed == 0 and stats.Stored > 0, string.format("Vault stored %d Tool(s); %d failed; %d duplicate reference(s) skipped; %d over-capacity Tool(s) not attempted.", stats.Stored, stats.Failed, stats.Duplicates, stats.Skipped), stats
end

function ToolVault:_resolve(value)
    if type(value) == "table" and value.Tool then value = value.Tool end
    if type(value) == "string" then
        for tool, record in pairs(self.Records) do if record.Id == value then return tool, record end end
        return nil, nil
    end
    return value, self.Records[value]
end

function ToolVault:Restore(value)
    if self.Destroyed then return false, "Vault is unavailable." end
    local tool, record = self:_resolve(value)
    if not record or not tool then return false, "Tool is not registered in this Vault." end
    if not isAlive(tool) then
        record.Status = "Destroyed or unparented; cannot restore"
        record.LastError = record.Status
        return false, record.Status
    end
    if safeGet(tool, "Parent") ~= self.Folder then
        record.Status = "Tool was moved outside the Vault; refusing to overwrite its current parent."
        record.LastError = record.Status
        return false, record.Status
    end
    local currentCharacter = safeGet(self.Player, "Character")
    local originalParentValid = isAlive(record.OriginalParent)
    if record.OriginalLocation == "Character" and record.OriginalParent ~= currentCharacter then
        originalParentValid = false
    end
    local destination = originalParentValid and record.OriginalParent or getBackpack(self.Player)
    if not destination then
        record.Status = "Original parent and Backpack are unavailable; Tool remains in Vault."
        record.LastError = record.Status
        return false, record.Status
    end
    local ok, err = safeSetParent(tool, destination)
    if not ok then
        record.Status = "Restore failed; Tool remains tracked: " .. tostring(err)
        record.LastError = record.Status
        return false, record.Status
    end
    if record.OriginalLocation == "Character" and destination == record.OriginalParent then
        local character = safeGet(self.Player, "Character")
        local humanoid
        if character then pcall(function() humanoid = character:FindFirstChildOfClass("Humanoid") end) end
        if humanoid then
            local equipOk = pcall(function() humanoid:EquipTool(tool) end)
            if not equipOk then
                record.Status = "Restored to Character parent, but Humanoid re-equip was not confirmed."
            end
        end
    end
    self.Records[tool] = nil
    if self.Registry then self.Registry:Refresh() end
    self.LastStatus = "Restored " .. record.Name .. " from the temporary Vault."
    return true, self.LastStatus
end

function ToolVault:RestoreAll()
    local tools = {}
    for tool in pairs(self.Records) do tools[#tools + 1] = tool end
    table.sort(tools, function(a, b)
        local ar, br = self.Records[a], self.Records[b]
        return tostring(ar and ar.Name or "") < tostring(br and br.Name or "")
    end)
    local stats = { Requested = #tools, Restored = 0, Failed = 0, Errors = {} }
    for _, tool in ipairs(tools) do
        local ok, message = self:Restore(tool)
        if ok then stats.Restored += 1 else stats.Failed += 1; stats.Errors[#stats.Errors + 1] = tostring(message) end
    end
    return stats.Failed == 0, string.format("Restored %d of %d Vault Tool(s); %d failed.", stats.Restored, stats.Requested, stats.Failed), stats
end

-- Removing a Tool from the Vault is deliberately a restore-to-Backpack operation;
-- the original Tool instance is never destroyed by this API.
function ToolVault:Remove(value)
    local tool, record = self:_resolve(value)
    if not tool or not record then return false, "Tool is not registered in this Vault." end
    local backpack = getBackpack(self.Player)
    if not backpack then return false, "Backpack is unavailable; Tool remains in Vault." end
    if safeGet(tool, "Parent") ~= self.Folder then return false, "Tool was moved outside the Vault; refusing to overwrite its current parent." end
    local ok, err = safeSetParent(tool, backpack)
    if not ok then return false, "Could not remove Tool from Vault: " .. tostring(err) end
    self.Records[tool] = nil
    if self.Registry then self.Registry:Refresh() end
    return true, "Removed " .. record.Name .. " from Vault and restored it to Backpack."
end

function ToolVault:ForgetUnavailable(value)
    local tool, record = self:_resolve(value)
    if not tool or not record then return false, "Tool is not registered in this Vault." end
    if safeGet(tool, "Parent") ~= nil then
        return false, "This Tool still exists or was moved elsewhere; it will not be forgotten automatically."
    end
    self.Records[tool] = nil
    return true, "Forgot the unavailable record for " .. record.Name .. ". No Tool instance was destroyed."
end

function ToolVault:ForgetUnavailableAll()
    local forgotten = 0
    for tool in pairs(self.Records) do
        if safeGet(tool, "Parent") == nil then
            self.Records[tool] = nil
            forgotten += 1
        end
    end
    return true, string.format("Cleared %d unavailable Vault record(s). No surviving Tool instances were changed.", forgotten), forgotten
end

function ToolVault:Destroy()
    -- Never destroy the Folder or stored Tools on teardown. A failed restore must
    -- remain recoverable for the rest of the client session.
    local ok, message, stats = self:RestoreAll()
    if stats and stats.Failed == 0 then
        local childrenOk, children = pcall(function() return self.Folder:GetChildren() end)
        if not childrenOk or #children > 0 then
            return false, "All tracked Tools were restored, but the Vault Folder contains untracked children; it was preserved to avoid deleting unknown instances.", stats
        end
        self.Destroyed = true
        if self.Registry then self.Registry:UnregisterContainer("JkrouztToolVault") end
        if safeGet(self.Folder, "Parent") then pcall(function() self.Folder:Destroy() end) end
        sessions[self.Player] = nil
    end
    return ok, message, stats
end

return ToolVault
