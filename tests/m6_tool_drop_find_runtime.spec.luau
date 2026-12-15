-- M6 Drop & Find runtime specification. Run from a Roblox Studio client.
-- Creates disposable test Tools only; no remotes, synthetic input, or server spoofing.
local Players = game:GetService("Players")
local ToolRegistry = require(script.Parent.Parent.Core.ToolRegistry)
local ToolDropFind = require(script.Parent.Parent.Core.ToolDropFind)
local player = Players.LocalPlayer
assert(player, "Run from a Roblox Studio client")
local backpack = player:FindFirstChildOfClass("Backpack") or player:WaitForChild("Backpack")
local workspaceService = game:GetService("Workspace")
local registry = ToolRegistry.new(player, workspaceService, { MaxWorkspaceNodes = 2500, MaxWorkspaceDepth = 10 })
registry:Start()
local dropFind = ToolDropFind.new(player, registry, workspaceService, { MaxBatch = 20, MaxCycles = 10 })

local passed = 0
local created = {}
local function expect(condition, message)
    assert(condition, message)
    passed += 1
end
local function makeTool(name, canDrop, withPrompt)
    local tool = Instance.new("Tool")
    tool.Name = name
    tool.RequiresHandle = true
    tool.CanBeDropped = canDrop
    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Size = Vector3.new(1, 1, 1)
    handle.Anchored = true
    handle.CanCollide = false
    local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    handle.CFrame = root and (root.CFrame * CFrame.new(0, 0, -2)) or CFrame.new(0, 5, 0)
    handle.Parent = tool
    if withPrompt then
        local prompt = Instance.new("ProximityPrompt")
        prompt.Name = "PickupPrompt"
        prompt.ActionText = "Pick up"
        prompt.ObjectText = name
        prompt.Enabled = true
        prompt.RequiresLineOfSight = false
        prompt.MaxActivationDistance = 20
        prompt.HoldDuration = 0.05
        prompt.Parent = handle
    end
    tool.Parent = backpack
    created[#created + 1] = tool
    return tool
end

local blocked = makeTool("M6_Blocked", false, false)
local blockedParent = blocked.Parent
local blockedOk = dropFind:Drop(blocked)
expect(blockedOk == false, "CanBeDropped=false is respected")
expect(blocked.Parent == blockedParent, "blocked Tool parent remains unchanged")

local dropped = makeTool("M6_LocalDrop", true, false)
local dropOk, dropMessage, dropDetail = dropFind:Drop(dropped)
expect(dropOk == true, "eligible owned Tool receives a local drop request")
expect(dropped.Parent == workspaceService, "same Tool instance moves to Workspace locally")
expect(dropDetail and dropDetail.LocalDrop == true and dropDetail.ServerConfirmed == false, "drop result explicitly distinguishes local from server confirmation")

local findings, findStats = dropFind:Find()
local foundDropped = false
for _, finding in ipairs(findings) do if finding.Tool == dropped then foundDropped = true end end
expect(foundDropped, "Workspace discovery finds the dropped Tool instance")
expect(findStats.Count >= 1, "Find reports discovered Tool count")
local locatedOk, locatedMessage = dropFind:Locate(dropped)
expect(locatedOk == true and string.find(locatedMessage, "Located", 1, true) ~= nil, "Locate reports a found Tool")

local noPromptOk, noPromptMessage = dropFind:Retrieve(dropped)
expect(noPromptOk == false, "Tool without pickup prompt is not automatically retrieved")
expect(dropped.Parent == workspaceService, "unsupported retrieval does not reparent Tool")

local promptTool = makeTool("M6_PromptPickup", true, true)
local promptDropOk = dropFind:Drop(promptTool)
expect(promptDropOk == true, "prompt pickup test Tool can be locally dropped")
local promptFinding = dropFind:GetFinding(promptTool)
expect(promptFinding ~= nil and promptFinding.Prompt ~= nil, "Find detects ProximityPrompt under dropped Tool")
expect(promptFinding.Status == "Found · Pickup prompt detected", "enabled in-range prompt receives correct classification")
local prompt = promptFinding.Prompt
local triggerConnection = prompt.Triggered:Connect(function(triggeringPlayer)
    if triggeringPlayer == player then promptTool.Parent = backpack end
end)
local retrieveOk, retrieveMessage = dropFind:Retrieve(promptTool)
expect(retrieveOk == true, "supported ProximityPrompt interaction can confirm pickup when game handler restores Tool")
expect(promptTool.Parent == backpack, "retrieval confirmation requires local Backpack or Character parent")
triggerConnection:Disconnect()

local external = makeTool("M6_External", true, false)
external.Parent = workspaceService
local externalDropOk = dropFind:Drop(external)
expect(externalDropOk == false, "Workspace/foreign Tool cannot be treated as locally owned drop target")
expect(external.Parent == workspaceService, "foreign Tool remains unchanged")

local batchA = makeTool("M6_BatchA", true, false)
local batchB = makeTool("M6_BatchB", true, false)
local batchOk, batchMessage, batchStats = dropFind:DropMany({ batchA, batchA, batchB }, false, 0.1)
expect(batchStats.Duplicates == 1, "DropMany ignores duplicate instance references")
expect(batchStats.Dropped == 2, "DropMany processes distinct eligible Tool instances")
expect(batchA.Parent == workspaceService and batchB.Parent == workspaceService, "batch drop operates on actual Tool instances")

local cancelTool = makeTool("M6_Cancel", true, false)
local cancelOk, cancelMessage, cancelStats = dropFind:DropMany({ cancelTool }, false, 0.1, function() return false end)
expect(cancelStats.Cancelled == true, "batch sequence supports cancellation before operation")
expect(cancelTool.Parent == backpack, "cancelled sequence does not change Tool parent")

local loopTool = makeTool("M6_Loop", true, true)
local loopPrompt = loopTool.Handle.PickupPrompt
local loopConnection = loopPrompt.Triggered:Connect(function(triggeringPlayer)
    if triggeringPlayer == player then loopTool.Parent = backpack end
end)
local loopOk, loopMessage, loopStats = dropFind:LoopDropRetrieve({ loopTool }, 2, 0.1, false, function() return true end)
expect(loopStats.Cycles == 2, "drop/retrieve loop obeys bounded cycle count")
expect(loopStats.Dropped >= 1 and loopStats.Retrieved >= 1, "loop attempts both local drop and supported retrieval")
loopConnection:Disconnect()

local capTools = {}
for index = 1, 22 do capTools[index] = makeTool("M6_Cap_" .. index, false, false) end
local capOk, capMessage, capStats = dropFind:DropMany(capTools, false, 0.1)
expect(capStats.Attempted <= 20, "batch operation is capped at 20 Tools")
expect(capStats.Skipped >= 2, "over-capacity Tools are explicitly reported as skipped")

-- Clean up only the disposable test instances created by this specification.
for _, tool in ipairs(created) do if tool.Parent then tool:Destroy() end end
registry:Destroy()
dropFind:Destroy()
print(string.format("M6 Tool Drop & Find runtime tests: %d passed", passed))
return passed
