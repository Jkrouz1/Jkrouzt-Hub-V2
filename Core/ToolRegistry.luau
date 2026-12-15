-- Core/ToolRegistry: session-scoped identity and bounded discovery for Tool instances.
-- Tracks actual instances across Backpack, Character, Workspace and explicitly registered containers.
-- Workspace discovery is bounded; no per-frame full-tree scans are performed.
local ToolRegistry = {}
ToolRegistry.__index = ToolRegistry

local DEFAULT_MAX_WORKSPACE_NODES = 2500
local DEFAULT_MAX_WORKSPACE_DEPTH = 10

local function safeCall(fn, fallback)
    local ok, value = pcall(fn)
    if ok then return value end
    return fallback
end

local function isTool(instance)
    return instance ~= nil and safeCall(function() return instance:IsA("Tool") end, false) == true
end

local function disconnectAll(list)
    for index = #list, 1, -1 do
        local connection = list[index]
        list[index] = nil
        pcall(function() connection:Disconnect() end)
    end
end

local function connect(list, signal, callback)
    if not signal then return nil end
    local ok, connection = pcall(function() return signal:Connect(callback) end)
    if ok and connection then
        list[#list + 1] = connection
        return connection
    end
    return nil
end

function ToolRegistry.new(player, workspaceService, options)
    options = options or {}
    local sessionToken = safeCall(function()
        return game:GetService("HttpService"):GenerateGUID(false)
    end, nil)
    if type(sessionToken) ~= "string" or sessionToken == "" then
        sessionToken = tostring({}) .. "-" .. tostring(os.clock())
    end
    return setmetatable({
        Player = player,
        SessionToken = sessionToken,
        Workspace = workspaceService,
        MaxWorkspaceNodes = math.clamp(math.floor(tonumber(options.MaxWorkspaceNodes) or DEFAULT_MAX_WORKSPACE_NODES), 100, 10000),
        MaxWorkspaceDepth = math.clamp(math.floor(tonumber(options.MaxWorkspaceDepth) or DEFAULT_MAX_WORKSPACE_DEPTH), 2, 32),
        _records = setmetatable({}, { __mode = "k" }),
        _byId = {},
        _nextId = 0,
        _listeners = {},
        _registered = {},
        _playerConnections = {},
        _containerConnections = {},
        _workspaceConnections = {},
        _started = false,
        _destroyed = false,
        _backpack = nil,
        _character = nil,
        _stats = { WorkspaceVisited = 0, WorkspaceTruncated = false, LastRefreshAt = 0 },
    }, ToolRegistry)
end

function ToolRegistry:_emit(kind, entry)
    for _, callback in ipairs(table.clone(self._listeners)) do
        pcall(callback, kind, entry and self:_copyEntry(entry) or nil)
    end
end

function ToolRegistry:_copyEntry(entry)
    if not entry then return nil end
    return {
        Id = entry.Id,
        Tool = entry.Tool,
        Name = entry.Name,
        Location = entry.Location,
        Context = entry.Context,
        Available = entry.Available,
        ParentName = entry.ParentName,
        LastSeenAt = entry.LastSeenAt,
    }
end

function ToolRegistry:Subscribe(callback)
    if type(callback) ~= "function" then return function() end end
    self._listeners[#self._listeners + 1] = callback
    local active = true
    return function()
        if not active then return end
        active = false
        local index = table.find(self._listeners, callback)
        if index then table.remove(self._listeners, index) end
    end
end

function ToolRegistry:_isDescendantOf(instance, ancestor)
    if not instance or not ancestor then return false end
    return safeCall(function() return instance == ancestor or instance:IsDescendantOf(ancestor) end, false) == true
end

function ToolRegistry:_classify(tool)
    local parent = safeCall(function() return tool.Parent end, nil)
    if not parent then return "Unavailable", "Unknown", nil end
    if parent == self._backpack then return "Backpack", "Owned", parent end
    if parent == self._character then return "Character", "Owned", parent end
    for key, record in pairs(self._registered) do
        if self:_isDescendantOf(tool, record.Container) then
            return record.Location or key, record.Context or "Stored", parent
        end
    end
    if self.Workspace and self:_isDescendantOf(tool, self.Workspace) then
        return "Workspace", "World", parent
    end
    return "Other", "Unknown", parent
end

function ToolRegistry:_upsert(tool)
    if not isTool(tool) then return nil end
    local location, context, parent = self:_classify(tool)
    local entry = self._records[tool]
    local created = false
    if not entry then
        self._nextId += 1
        entry = {
            Id = "tool-" .. tostring(self._nextId),
            Tool = tool,
            Name = tostring(safeCall(function() return tool.Name end, "Tool")),
            Location = location,
            Context = context,
            Available = parent ~= nil,
            ParentName = parent and tostring(safeCall(function() return parent.Name end, "Container")) or nil,
            LastSeenAt = os.clock(),
        }
        self._records[tool] = entry
        self._byId[entry.Id] = entry
        created = true
    else
        local changed = entry.Location ~= location or entry.Context ~= context or entry.Available ~= (parent ~= nil)
        entry.Name = tostring(safeCall(function() return tool.Name end, entry.Name))
        entry.Location = location
        entry.Context = context
        entry.Available = parent ~= nil
        entry.ParentName = parent and tostring(safeCall(function() return parent.Name end, "Container")) or nil
        entry.LastSeenAt = os.clock()
        if changed then self:_emit("Updated", entry) end
    end
    if created then self:_emit("Added", entry) end
    return entry
end

function ToolRegistry:_remove(tool, reason)
    local entry = self._records[tool]
    if not entry then return end
    self._records[tool] = nil
    self._byId[entry.Id] = nil
    entry.Available = false
    entry.Location = "Unavailable"
    entry.Context = "Unknown"
    entry.ParentName = nil
    self:_emit(reason or "Removed", entry)
end

function ToolRegistry:_refreshTool(tool)
    if not isTool(tool) then return end
    local parent = safeCall(function() return tool.Parent end, nil)
    if parent then
        self:_upsert(tool)
    else
        self:_remove(tool, "Removed")
    end
end

function ToolRegistry:_bindContainer(container, connectionList)
    if not container then return end
    connect(connectionList, safeCall(function() return container.ChildAdded end, nil), function(child)
        if isTool(child) then self:_upsert(child) end
    end)
    connect(connectionList, safeCall(function() return container.ChildRemoved end, nil), function(child)
        if isTool(child) then
            -- Reparenting fires ChildRemoved before the new Parent is necessarily observed.
            task.defer(function() self:_refreshTool(child) end)
        end
    end)
end

function ToolRegistry:_bindPlayer()
    disconnectAll(self._playerConnections)
    disconnectAll(self._containerConnections)
    self._backpack = safeCall(function()
        return self.Player and (self.Player:FindFirstChildOfClass("Backpack") or self.Player:FindFirstChild("Backpack"))
    end, nil)
    self._character = safeCall(function() return self.Player and self.Player.Character end, nil)
    self:_bindContainer(self._backpack, self._containerConnections)
    self:_bindContainer(self._character, self._containerConnections)
    for _, record in pairs(self._registered) do
        self:_bindContainer(record.Container, self._containerConnections)
    end

    if self.Player then
        connect(self._playerConnections, safeCall(function() return self.Player.ChildAdded end, nil), function(child)
            if safeCall(function() return child:IsA("Backpack") end, false) then
                self:_bindPlayer()
                self:Refresh()
            end
        end)
        connect(self._playerConnections, safeCall(function() return self.Player.ChildRemoved end, nil), function(child)
            if child == self._backpack then
                self:_bindPlayer()
                self:Refresh()
            end
        end)
        connect(self._playerConnections, safeCall(function() return self.Player.CharacterAdded end, nil), function(character)
            disconnectAll(self._containerConnections)
            self._character = character
            self._backpack = safeCall(function() return self.Player:FindFirstChildOfClass("Backpack") end, self._backpack)
            self:_bindContainer(self._backpack, self._containerConnections)
            self:_bindContainer(character, self._containerConnections)
            for _, record in pairs(self._registered) do
                self:_bindContainer(record.Container, self._containerConnections)
            end
            self:Refresh()
        end)
        connect(self._playerConnections, safeCall(function() return self.Player.CharacterRemoving end, nil), function(character)
            -- CharacterRemoving can fire before Player.Character is cleared. Defer the
            -- comparison so Refresh does not immediately rebind the character being removed.
            task.defer(function()
                if self.Player and self.Player.Character ~= character then
                    self:Refresh()
                end
            end)
        end)
    end
end

function ToolRegistry:_bindWorkspace()
    disconnectAll(self._workspaceConnections)
    if not self.Workspace then return end
    connect(self._workspaceConnections, safeCall(function() return self.Workspace.DescendantAdded end, nil), function(instance)
        if isTool(instance) then self:_upsert(instance) end
    end)
    connect(self._workspaceConnections, safeCall(function() return self.Workspace.DescendantRemoving end, nil), function(instance)
        if isTool(instance) then task.defer(function() self:_refreshTool(instance) end) end
    end)
end

function ToolRegistry:RegisterContainer(key, container, location, context)
    if type(key) ~= "string" or key == "" or not container then return false end
    self._registered[key] = { Container = container, Location = location or key, Context = context or "Stored" }
    self:_bindContainer(container, self._containerConnections)
    self:Refresh()
    return true
end

function ToolRegistry:UnregisterContainer(key)
    self._registered[key] = nil
    self:Refresh()
end

function ToolRegistry:Start()
    if self._destroyed then return false, "Registry has been destroyed." end
    if self._started then return true end
    self._started = true
    self:_bindPlayer()
    self:_bindWorkspace()
    self:Refresh()
    return true
end

function ToolRegistry:Refresh()
    if self._destroyed then return {}, "Registry has been destroyed." end
    self:_bindPlayerIfChanged()
    local seen = {}
    local function scanDirect(container)
        if not container then return end
        local children = safeCall(function() return container:GetChildren() end, {})
        for _, child in ipairs(children) do
            if isTool(child) then seen[child] = true; self:_upsert(child) end
        end
    end
    scanDirect(self._backpack)
    scanDirect(self._character)
    for _, record in pairs(self._registered) do scanDirect(record.Container) end

    local visited, truncated = 0, false
    if self.Workspace then
        local queue = { { Node = self.Workspace, Depth = 0 } }
        local cursor = 1
        while cursor <= #queue do
            local item = queue[cursor]
            cursor += 1
            visited += 1
            if visited > self.MaxWorkspaceNodes then truncated = true; break end
            if item.Depth < self.MaxWorkspaceDepth then
                local children = safeCall(function() return item.Node:GetChildren() end, {})
                local inspected = 0
                for _, child in ipairs(children) do
                    if visited + inspected >= self.MaxWorkspaceNodes then
                        truncated = true
                        break
                    end
                    inspected += 1
                    if isTool(child) then seen[child] = true; self:_upsert(child) end
                    if item.Depth + 1 < self.MaxWorkspaceDepth then
                        queue[#queue + 1] = { Node = child, Depth = item.Depth + 1 }
                    end
                end
            end
        end
    end

    for tool, entry in pairs(self._records) do
        if not seen[tool] then
            local parent = safeCall(function() return tool.Parent end, nil)
            if parent then
                local location, context, actualParent = self:_classify(tool)
                local changed = entry.Location ~= location or entry.Context ~= context
                entry.Location, entry.Context = location, context
                entry.Available = actualParent ~= nil
                entry.ParentName = actualParent and tostring(safeCall(function() return actualParent.Name end, "Container")) or nil
                if changed then self:_emit("Updated", entry) end
            else
                self:_remove(tool, "Removed")
            end
        end
    end
    self._stats.WorkspaceVisited = math.min(visited, self.MaxWorkspaceNodes)
    self._stats.WorkspaceTruncated = truncated
    self._stats.LastRefreshAt = os.clock()
    self:_emit("Refreshed", nil)
    return self:GetEntries(), self:GetStats()
end

function ToolRegistry:_bindPlayerIfChanged()
    local currentCharacter = safeCall(function() return self.Player and self.Player.Character end, nil)
    local currentBackpack = safeCall(function()
        return self.Player and (self.Player:FindFirstChildOfClass("Backpack") or self.Player:FindFirstChild("Backpack"))
    end, nil)
    if currentCharacter ~= self._character or currentBackpack ~= self._backpack then
        self:_bindPlayer()
    end
end

function ToolRegistry:GetEntries(options)
    options = options or {}
    local result = {}
    for _, entry in pairs(self._byId) do
        if (not options.AvailableOnly or entry.Available)
            and (not options.OwnedOnly or entry.Context == "Owned")
            and (not options.Location or entry.Location == options.Location) then
            result[#result + 1] = self:_copyEntry(entry)
        end
    end
    table.sort(result, function(a, b)
        if a.Location ~= b.Location then return a.Location < b.Location end
        local an, bn = a.Name:lower(), b.Name:lower()
        if an == bn then return a.Id < b.Id end
        return an < bn
    end)
    return result
end

function ToolRegistry:GetEntry(tool)
    return self:_copyEntry(self._records[tool])
end

function ToolRegistry:GetById(id)
    return self:_copyEntry(self._byId[id])
end

function ToolRegistry:GetToolById(id)
    local entry = self._byId[id]
    return entry and entry.Tool or nil
end

function ToolRegistry:GetOwnedTools()
    local result = {}
    for _, entry in ipairs(self:GetEntries({ AvailableOnly = true, OwnedOnly = true })) do
        result[#result + 1] = entry.Tool
    end
    return result
end

function ToolRegistry:GetStats()
    local counts = { Backpack = 0, Character = 0, Workspace = 0, Vault = 0, Other = 0, Total = 0 }
    for _, entry in pairs(self._byId) do
        if entry.Available then
            counts.Total += 1
            counts[entry.Location] = (counts[entry.Location] or 0) + 1
        end
    end
    return {
        Counts = counts,
        WorkspaceVisited = self._stats.WorkspaceVisited,
        WorkspaceTruncated = self._stats.WorkspaceTruncated,
        LastRefreshAt = self._stats.LastRefreshAt,
        MaxWorkspaceNodes = self.MaxWorkspaceNodes,
    }
end

function ToolRegistry:Stop()
    disconnectAll(self._playerConnections)
    disconnectAll(self._containerConnections)
    disconnectAll(self._workspaceConnections)
    self._started = false
end

function ToolRegistry:Destroy()
    if self._destroyed then return end
    self:Stop()
    for tool in pairs(self._records) do self:_remove(tool, "Destroyed") end
    self._byId = {}
    self._registered = {}
    self._listeners = {}
    self._destroyed = true
end

ToolRegistry.Limits = {
    MaxWorkspaceNodes = DEFAULT_MAX_WORKSPACE_NODES,
    MaxWorkspaceDepth = DEFAULT_MAX_WORKSPACE_DEPTH,
}
return ToolRegistry
