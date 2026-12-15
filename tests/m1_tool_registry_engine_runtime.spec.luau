-- Run in Roblox Studio with this repository's module tree available as ModuleScripts.
-- Uses lightweight mock containers so instance identity and action sequencing can be checked deterministically.
local ToolRegistry = require(script.Parent.Parent.Core.ToolRegistry)
local ToolOperationEngine = require(script.Parent.Parent.Core.ToolOperationEngine)

local passed = 0
local function expect(condition, message)
    assert(condition, message)
    passed += 1
end

local function signal()
    local object = { _listeners = {} }
    function object:Connect(callback)
        local connection = { Connected = true }
        function connection:Disconnect()
            if not self.Connected then return end
            self.Connected = false
            for index, callbackItem in ipairs(object._listeners) do
                if callbackItem.Connection == self then table.remove(object._listeners, index); break end
            end
        end
        object._listeners[#object._listeners + 1] = { Callback = callback, Connection = connection }
        return connection
    end
    function object:Fire(...)
        for _, item in ipairs(table.clone(object._listeners)) do
            if item.Connection.Connected then item.Callback(...) end
        end
    end
    return object
end

local workspace
local function container(name, className)
    local object = {
        Name = name, ClassName = className or "Folder", Parent = nil, children = {},
        ChildAdded = signal(), ChildRemoved = signal(), DescendantAdded = signal(), DescendantRemoving = signal(),
    }
    function object:IsA(class) return self.ClassName == class end
    function object:GetChildren() return table.clone(self.children) end
    function object:FindFirstChildOfClass(class)
        for _, child in ipairs(self.children) do if child:IsA(class) then return child end end
        return nil
    end
    function object:FindFirstChild(childName)
        for _, child in ipairs(self.children) do if child.Name == childName then return child end end
        return nil
    end
    function object:IsDescendantOf(ancestor)
        local current = self.Parent
        while current do
            if current == ancestor then return true end
            current = current.Parent
        end
        return false
    end
    function object:Add(child)
        if child.Parent then child.Parent:Remove(child) end
        child.Parent = self
        self.children[#self.children + 1] = child
        self.ChildAdded:Fire(child)
        local current = self
        while current do
            if current == workspace then workspace.DescendantAdded:Fire(child) end
            current = current.Parent
        end
    end
    function object:Remove(child)
        for index, existing in ipairs(self.children) do
            if existing == child then table.remove(self.children, index); break end
        end
        self.ChildRemoved:Fire(child)
        local current = self
        while current do
            if current == workspace then workspace.DescendantRemoving:Fire(child) end
            current = current.Parent
        end
        child.Parent = nil
    end
    return object
end

local function makeTool(name)
    local tool = container(name, "Tool")
    tool.ActivatedCount = 0
    function tool:Activate() self.ActivatedCount += 1 end
    return tool
end

workspace = container("Workspace", "Workspace")
local backpack = container("Backpack", "Backpack")
local character = container("Character", "Model")
local vault = container("JkrouztToolVault", "Folder")
local humanoid = { ClassName = "Humanoid" }
function humanoid:IsA(class) return class == "Humanoid" end
function humanoid:EquipTool(tool)
    for index = #character.children, 1, -1 do
        local child = character.children[index]
        if child:IsA("Tool") then character:Remove(child); backpack:Add(child) end
    end
    if tool.Parent then tool.Parent:Remove(tool) end
    character:Add(tool)
end
function humanoid:UnequipTools()
    for index = #character.children, 1, -1 do
        local child = character.children[index]
        if child:IsA("Tool") then character:Remove(child); backpack:Add(child) end
    end
end
character:Add(humanoid)

local player = {
    Name = "LocalPlayer", Character = character,
    ChildAdded = signal(), CharacterAdded = signal(), CharacterRemoving = signal(),
}
function player:FindFirstChildOfClass(class)
    if class == "Backpack" then return backpack end
    return nil
end
function player:FindFirstChild(name)
    if name == "Backpack" then return backpack end
    return nil
end

local alphaA, alphaB, beta = makeTool("Alpha"), makeTool("Alpha"), makeTool("Beta")
backpack:Add(alphaA)
backpack:Add(alphaB)
backpack:Add(beta)
local model = container("DroppedItems", "Model")
workspace:Add(model)
local dropped = makeTool("DroppedCamera")
model:Add(dropped)

local registry = ToolRegistry.new(player, workspace, { MaxWorkspaceNodes = 500, MaxWorkspaceDepth = 8 })
expect(registry:Start(), "Registry should start")
local owned = registry:GetEntries({ AvailableOnly = true, OwnedOnly = true })
expect(#owned == 3, "Registry should discover Backpack Tools")
expect(owned[1].Id ~= owned[2].Id or owned[1].Name ~= owned[2].Name, "Duplicate names must retain separate instance IDs")
expect(registry:GetEntry(dropped).Location == "Workspace", "Registry should discover nested Workspace Tools")

registry:RegisterContainer("Vault", vault, "Vault", "Stored")
local vaulted = makeTool("StoredTool")
vault:Add(vaulted)
expect(registry:GetEntry(vaulted).Location == "Vault", "Registered temporary containers should be tracked")
expect(registry:GetEntry(vaulted).Context == "Stored", "Registered container context should be retained")

local moved = makeTool("MovedTool")
backpack:Add(moved)
expect(registry:GetEntry(moved) ~= nil, "Backpack ChildAdded should be observed")
backpack:Remove(moved)
model:Add(moved)
task.wait()
expect(registry:GetEntry(moved).Location == "Workspace", "Reparented Tools should update their location")

local doomed = makeTool("Doomed")
backpack:Add(doomed)
backpack:Remove(doomed)
task.wait()
registry:Refresh()
expect(registry:GetEntry(doomed) == nil, "Tools with no Parent should be removed from the registry")

local engine = ToolOperationEngine.new(registry, player)
local ok, message, stats = engine:Run({ alphaA, alphaB }, { "Equip", "Activate", "Unequip" }, {
    IntervalMs = 100, RestorePrevious = false,
    Wait = task.wait,
})
expect(ok and stats.Attempted == 6, "Selected duplicate-name Tools should run sequential equip/activate/unequip actions")
expect(alphaA.ActivatedCount == 1 and alphaB.ActivatedCount == 1, "Each actual Tool instance should activate once")
expect(alphaA.Parent == backpack and alphaB.Parent == backpack, "Unequip actions should return Tools to Backpack")

local loopEngine = ToolOperationEngine.new(registry, player)
local loopOk, _, loopStats = loopEngine:Run({ beta }, { "Equip", "Activate", "Unequip" }, {
    IntervalMs = 100, Loop = true, MaxCycles = 2, Wait = task.wait,
})
expect(loopOk and loopStats.Cycles == 2 and beta.ActivatedCount == 2, "Looping should respect its explicit cycle limit")

local previous = alphaA
humanoid:EquipTool(previous)
local restoreEngine = ToolOperationEngine.new(registry, player)
local restoreOk = restoreEngine:Run({ beta }, { "Equip", "Activate" }, {
    IntervalMs = 100, RestorePrevious = true, Wait = task.wait,
})
expect(restoreOk and previous.Parent == character, "Optional previous equipment restoration should work")

local checkpointEngine
checkpointEngine = ToolOperationEngine.new(registry, player, {
    Wait = function(seconds)
        task.wait(seconds)
        checkpointEngine:ContinueCheckpoint()
    end,
})
local checkpointOk, _, checkpointStats = checkpointEngine:Run({ beta }, { "Equip", "Checkpoint", "Unequip" }, {
    IntervalMs = 100, CheckpointTimeoutMs = 1000,
})
expect(checkpointOk and checkpointStats.CheckpointTimeouts == 0, "Checkpoint can continue through the shared logical action")

local cancelEngine
local waitCount = 0
cancelEngine = ToolOperationEngine.new(registry, player, {
    Wait = function()
        waitCount += 1
        if waitCount == 1 then cancelEngine:Cancel("runtime test cancellation") end
    end,
})
local _, _, cancelStats = cancelEngine:Run({ alphaA, alphaB }, { "Equip", "Activate" }, { IntervalMs = 100 })
expect(cancelStats.Cancelled == true, "Long-running operations should support cancellation")

local newCharacter = container("RespawnedCharacter", "Model")
local newHumanoid = { ClassName = "Humanoid" }
function newHumanoid:IsA(class) return class == "Humanoid" end
function newHumanoid:EquipTool(tool)
    for index = #newCharacter.children, 1, -1 do
        local child = newCharacter.children[index]
        if child:IsA("Tool") then newCharacter:Remove(child); backpack:Add(child) end
    end
    if tool.Parent then tool.Parent:Remove(tool) end
    newCharacter:Add(tool)
end
function newHumanoid:UnequipTools()
    for index = #newCharacter.children, 1, -1 do
        local child = newCharacter.children[index]
        if child:IsA("Tool") then newCharacter:Remove(child); backpack:Add(child) end
    end
end
newCharacter:Add(newHumanoid)
local respawnTool = makeTool("RespawnTool")
newCharacter:Add(respawnTool)
player.Character = newCharacter
player.CharacterAdded:Fire(newCharacter)
expect(registry:GetEntry(respawnTool).Location == "Character", "Registry should rebind after character respawn")
local postRespawnVaultTool = container("PostRespawnVaultTool", "Tool")
vault:Add(postRespawnVaultTool)
expect(registry:GetEntry(postRespawnVaultTool).Location == "Vault", "Registered storage event listeners should survive character replacement")

local largeWorkspace = container("LargeWorkspace", "Workspace")
for index = 1, 180 do largeWorkspace:Add(container("Node" .. tostring(index), "Folder")) end
local boundedRegistry = ToolRegistry.new(player, largeWorkspace, { MaxWorkspaceNodes = 100, MaxWorkspaceDepth = 4 })
boundedRegistry:Start()
expect(boundedRegistry:GetStats().WorkspaceTruncated == true, "Workspace discovery should report when its node budget is reached")
boundedRegistry:Destroy()

local simulatedTime = 0
local timeoutEngine = ToolOperationEngine.new(registry, player, {
    Clock = function() return simulatedTime end,
    Wait = function() simulatedTime += 3 end,
})
local _, _, timeoutStats = timeoutEngine:Run({ alphaA, alphaB }, { "Equip", "Activate" }, {
    IntervalMs = 100, MaxDurationSeconds = 5,
})
expect(timeoutStats.TimedOut == true and timeoutStats.Cancelled == false, "Operation duration limit should stop a long sequence without misreporting user cancellation")

local missingOk, _, missingStats = timeoutEngine:Run({ doomed }, { "Equip" }, { IntervalMs = 100 })
expect(not missingOk and missingStats.Missing == 1, "Engine should classify a destroyed or removed Tool as unavailable")

local transient = makeTool("Transient")
local removedDuringRun = makeTool("RemovedDuringRun")
local removedOnce = false
local removalEngine = ToolOperationEngine.new(registry, player, {
    Wait = function(seconds)
        if not removedOnce then
            removedOnce = true
            if removedDuringRun.Parent then removedDuringRun.Parent:Remove(removedDuringRun) end
        end
        task.wait(seconds)
    end,
})
local _, _, removalStats = removalEngine:Run({ transient, removedDuringRun }, { "Equip" }, { IntervalMs = 100 })
expect(removalStats.Missing == 1, "Engine should isolate a Tool removed during a running sequence")

local pauseEngine
local pauseRequested = false
pauseEngine = ToolOperationEngine.new(registry, player, {
    Wait = function(seconds)
        if not pauseRequested then
            pauseRequested = true
            expect(pauseEngine:Pause(), "Running operation should pause")
            task.delay(0.05, function() pauseEngine:Resume() end)
        end
        task.wait(seconds)
    end,
})
local pauseOk = pauseEngine:Run({ beta }, { "Equip", "Activate" }, { IntervalMs = 100 })
expect(pauseOk, "Paused operation should resume and complete")

local statsSnapshot = registry:GetStats()
expect(statsSnapshot.Counts.Workspace >= 2, "Registry statistics should include Workspace Tools")
expect(statsSnapshot.Counts.Vault == 1, "Registry statistics should include registered storage")

engine:Destroy()
loopEngine:Destroy()
restoreEngine:Destroy()
checkpointEngine:Destroy()
cancelEngine:Destroy()
timeoutEngine:Destroy()
removalEngine:Destroy()
pauseEngine:Destroy()
registry:Destroy()
print(string.format("M1 Tool Registry / Operation Engine runtime tests: %d assertions passed", passed))
