-- M7 Tool Mesh Removal runtime specification.
-- Run from a Roblox Studio client or isolated test place. Uses disposable local Tool instances only.
-- Mirrors Infinite Yield's blocktool target class: descendant SpecialMesh instances.
local ToolMeshController = require(script.Parent.Parent.Core.ToolMeshController)
local passed = 0
local function expect(condition, message)
    assert(condition, message)
    passed += 1
end

local backpack = Instance.new("Folder")
backpack.Name = "Backpack"
backpack.Parent = workspace
local character = Instance.new("Model")
character.Name = "M7MeshCharacter"
character.Parent = workspace
local fakePlayer = { Character = character }
function fakePlayer:FindFirstChildOfClass(className)
    if className == "Backpack" then return backpack end
    return nil
end

local function makeTool(name, parent, withSpecialMesh)
    local tool = Instance.new("Tool")
    tool.Name = name
    tool.RequiresHandle = false
    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Parent = tool
    if withSpecialMesh then
        local mesh = Instance.new("SpecialMesh")
        mesh.Parent = handle
    end
    tool.Parent = parent
    return tool, handle
end

local selected, selectedHandle = makeTool("M7_SelectedBackpack", backpack, true)
local specialMesh = selectedHandle:FindFirstChildOfClass("SpecialMesh")
local blockMesh = Instance.new("BlockMesh")
blockMesh.Parent = selectedHandle
local inspected, inspectMessage, inspectStats = ToolMeshController.Inspect(selected, fakePlayer)
expect(inspected == true and inspectStats.Meshes == 1, "Inspect counts SpecialMesh only")
expect(specialMesh ~= nil and specialMesh.Parent == selectedHandle, "inspection does not mutate Tool")

local removeOk, removeMessage, removeStats = ToolMeshController.Remove(selected, fakePlayer)
expect(removeOk == true and removeStats.MeshesRemoved == 1, "selected Backpack Tool SpecialMesh is removed")
expect(selected.Parent == backpack, "mesh removal preserves the original Tool instance and parent")
expect(selectedHandle:FindFirstChildOfClass("SpecialMesh") == nil, "SpecialMesh descendant is destroyed")
expect(blockMesh.Parent == selectedHandle, "BlockMesh is not removed")
local meshPart = Instance.new("MeshPart")
meshPart.Name = "MeshPartGeometry"
meshPart.Parent = selected
local secondRemoveOk, secondRemoveMessage, secondRemoveStats = ToolMeshController.Remove(selected, fakePlayer)
expect(secondRemoveOk == true and secondRemoveStats.MeshesRemoved == 0, "MeshPart geometry is not treated as SpecialMesh")
expect(meshPart.Parent == selected, "MeshPart remains intact")

local equipped, equippedHandle = makeTool("M7_Equipped", character, true)
local equippedMesh = equippedHandle:FindFirstChildOfClass("SpecialMesh")
local equippedOk, equippedMessage, equippedStats = ToolMeshController.RemoveEquipped(fakePlayer)
expect(equippedOk == true and equippedStats.ToolsProcessed == 1, "equipped action scans direct Character Tool children")
expect(equippedMesh.Parent == nil, "equipped Tool SpecialMesh is removed")
expect(equipped.Parent == character, "equipped Tool remains in Character")

local noMesh = makeTool("M7_NoSpecialMesh", backpack, false)
local noMeshOk, noMeshMessage, noMeshStats = ToolMeshController.Remove(noMesh, fakePlayer)
expect(noMeshOk == true and noMeshStats.MeshesFound == 0, "Tool without SpecialMesh reports no-op success")

local workspaceTool = makeTool("M7_NotOwned", workspace, true)
local rejected, rejectedMessage = ToolMeshController.Remove(workspaceTool, fakePlayer)
expect(rejected == false, "Workspace Tool is rejected as not locally owned")
expect(workspaceTool:FindFirstChild("Handle"):FindFirstChildOfClass("SpecialMesh") ~= nil, "rejected Workspace Tool is unchanged")

local batchA = makeTool("M7_BatchA", backpack, true)
local batchB = makeTool("M7_BatchB", backpack, true)
local batchOk, batchMessage, batchStats = ToolMeshController.RemoveMany({ batchA, batchA, batchB }, fakePlayer)
expect(batchOk == true and batchStats.ToolsProcessed == 2, "batch removes meshes from unique Tool instances")
expect(batchStats.Duplicates == 1, "batch ignores duplicate instance references")
expect(batchStats.MeshesRemoved == 2, "batch reports exact removed SpecialMesh count")

local batchLimit = ToolMeshController.Limits.MaxBatch
expect(batchLimit == 20, "batch limit is bounded to 20 Tools")
expect(ToolMeshController.RemoveMany({}, fakePlayer) == true, "empty batch is a safe no-op")
local oversized = {}
for index = 1, 21 do
    oversized[index] = makeTool("M7_Bounded_" .. tostring(index), backpack, false)
end
local boundedOk, boundedMessage, boundedStats = ToolMeshController.RemoveMany(oversized, fakePlayer)
expect(boundedOk == false and boundedStats.Requested == 20 and boundedStats.Skipped == 1, "batch processing is capped at 20 Tools")
expect(oversized[21].Parent == backpack, "Tool beyond batch cap remains unchanged")
for _, tool in ipairs(oversized) do tool:Destroy() end

selected:Destroy()
equipped:Destroy()
noMesh:Destroy()
workspaceTool:Destroy()
batchA:Destroy()
batchB:Destroy()
backpack:Destroy()
character:Destroy()
print(string.format("M7 Tool Mesh runtime tests: %d passed", passed))
return passed
