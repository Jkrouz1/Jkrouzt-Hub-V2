-- Run in Roblox Studio with this repository's folder structure available as ModuleScripts.
local Tools = require(script.Parent.Parent.Core.ToolUtilities)
local passed = 0
local function expect(condition, message)
    assert(condition, message)
    passed += 1
end

local function container()
    local object = { children = {} }
    function object:GetChildren() return self.children end
    function object:FindFirstChildOfClass(className)
        for _, child in ipairs(self.children) do if child:IsA(className) then return child end end
        return nil
    end
    function object:FindFirstChild(name)
        for _, child in ipairs(self.children) do if child.Name == name then return child end end
        return nil
    end
    return object
end

local character, backpack = container(), container()
local humanoid = { ClassName = "Humanoid" }
function humanoid:IsA(className) return className == "Humanoid" end
function humanoid:EquipTool(tool)
    for index = #character.children, 1, -1 do
        local child = character.children[index]
        if child:IsA("Tool") then table.remove(character.children, index); backpack.children[#backpack.children + 1] = child; child.Parent = backpack end
    end
    for index = #backpack.children, 1, -1 do if backpack.children[index] == tool then table.remove(backpack.children, index) end end
    character.children[#character.children + 1] = tool
    tool.Parent = character
end
character.children[#character.children + 1] = humanoid
function character:FindFirstChildOfClass(className)
    for _, child in ipairs(self.children) do if child:IsA(className) then return child end end
    return nil
end

local player = { Character = character }
function player:FindFirstChildOfClass(className) if className == "Backpack" then return backpack end end
function player:FindFirstChild(name) if name == "Backpack" then return backpack end end

local function makeTool(name)
    local tool = { Name = name, ClassName = "Tool", Parent = backpack, ActivatedCount = 0 }
    function tool:IsA(className) return className == "Tool" end
    function tool:Activate() self.ActivatedCount += 1 end
    backpack.children[#backpack.children + 1] = tool
    return tool
end
local alpha, beta = makeTool("Alpha"), makeTool("Beta")

local inventory = Tools.GetTools(player)
expect(#inventory == 2, "GetTools should return Backpack Tools")
expect(Tools.GetTool(player, "Alpha") == alpha, "GetTool should find exact Tool name")

local equipped, equipMessage = Tools.Equip(player, "Alpha")
expect(equipped and alpha.Parent == character, "Equip should move selected Tool to Character")
expect(Tools.GetEquipped(player) == alpha, "GetEquipped should return the equipped Tool")

local bulkOk, bulkMessage, bulk = Tools.ActivateAll(player)
expect(bulk.Attempted == 2 and alpha.ActivatedCount == 1 and beta.ActivatedCount == 1, "ActivateAll should request activation for both Tools")
expect(bulk.Total == 2, "ActivateAll should report inventory total")

local equipAllOk, equipAllMessage = Tools.EquipAll(player)
expect(not equipAllOk and string.find(equipAllMessage, "one equipped Tool", 1, true) ~= nil, "EquipAll should disclose Roblox one-Tool limit")

local waits, steps = {}, 0
local sequenceOk, sequenceMessage, sequence = Tools.RunSequence(player, { "Alpha", "Beta" }, 100,
    function() return true end,
    function(seconds) waits[#waits + 1] = seconds end,
    function() steps += 1 end)
expect(sequenceOk and sequence.Attempted == 2, "RunSequence should activate each named Tool")
expect(#waits == 1 and waits[1] == 0.1, "RunSequence should honor the minimum 100ms interval")
expect(steps == 2, "RunSequence should report each step")
expect(Tools.GetEquipped(player) == alpha, "RunSequence should restore the previously equipped Tool")

local cancelledSteps = 0
local _, _, cancelled = Tools.RunSequence(player, { "Alpha", "Beta" }, 250,
    function() return cancelledSteps == 0 end,
    function() end,
    function() cancelledSteps += 1 end)
expect(cancelledSteps == 1 and cancelled.Processed == 1, "RunSequence should stop when cancellation callback returns false")

local missingOk, missingMessage = Tools.Equip(player, "NotThere")
expect(not missingOk and string.find(missingMessage, "not in your Backpack", 1, true) ~= nil, "Equip should reject missing Tools")

print(string.format("Phase 2.20.5 runtime tests: %d assertions passed", passed))
