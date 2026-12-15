-- M5 Tool Vault runtime specification. Run from a Roblox Studio client session.
-- Uses disposable Tools in the local Backpack; does not invoke remotes or DataStores.
local ToolVault = require(script.Parent.Parent.Core.ToolVault)
local Players = game:GetService("Players")
local player = Players.LocalPlayer
assert(player, "Run this specification from a client context")
local backpack = player:FindFirstChildOfClass("Backpack") or player:WaitForChild("Backpack")

local passed = 0
local function expect(condition, message)
    assert(condition, message)
    passed += 1
end

local registry = { Registered = false }
function registry:RegisterContainer(key, folder, location, context)
    self.Registered = key == "JkrouztToolVault" and folder ~= nil and location == "Vault" and context == "Stored"
    return self.Registered
end
function registry:UnregisterContainer(key) self.Registered = false end
function registry:GetEntry(tool) return { Id = "runtime-" .. tool.Name, Tool = tool } end
function registry:Refresh() end

local vault, reason = ToolVault.new(player, registry, { MaxStore = 20 })
assert(vault, reason)
local tool = Instance.new("Tool")
tool.Name = "M5_Runtime_Store_Restore"
tool.RequiresHandle = false
tool.Parent = backpack
local originalParent = tool.Parent

local stored, storeMessage = vault:Store(tool)
expect(stored == true, "owned Backpack Tool stores successfully")
expect(tool.Parent == vault.Folder, "Vault contains the same Tool instance")
expect(registry.Registered == true, "Vault is registered with Tool Registry")
expect(vault:GetStats().Stored == 1, "Vault reports stored count")

local duplicateOk, duplicateMessage, duplicateStats = vault:StoreMany({ tool, tool })
expect(duplicateStats.Duplicates == 1, "StoreMany ignores duplicate instance references")
expect(duplicateStats.Failed == 1, "already stored duplicate does not silently succeed")

local restored, restoreMessage = vault:Restore("runtime-" .. tool.Name)
expect(restored == true, "single Tool restore succeeds")
expect(tool.Parent == originalParent, "restore returns same Tool to original parent")
expect(vault:GetStats().Total == 0, "successful restore removes Vault record")

local second = Instance.new("Tool")
second.Name = "M5_Runtime_ExternalMove"
second.RequiresHandle = false
second.Parent = backpack
expect(vault:Store(second) == true, "second Tool stores")
second.Parent = workspace
local externalRestore = vault:Restore(second)
expect(externalRestore == false, "restore refuses to overwrite an unexpected external parent")
expect(second.Parent == workspace, "unexpected external parent remains unchanged")
second.Parent = vault.Folder
expect(vault:Restore(second) == true and second.Parent == backpack, "Tool can be restored after returning to Vault")

local removable = Instance.new("Tool")
removable.Name = "M5_Runtime_Remove"
removable.RequiresHandle = false
removable.Parent = backpack
expect(vault:Store(removable) == true, "removable Tool stores")
expect(vault:Remove(removable) == true, "Remove action succeeds")
expect(removable.Parent == backpack, "Remove returns same Tool to Backpack without destroying it")

local restoreAllTool = Instance.new("Tool")
restoreAllTool.Name = "M5_Runtime_RestoreAll"
restoreAllTool.RequiresHandle = false
restoreAllTool.Parent = backpack
expect(vault:Store(restoreAllTool) == true, "Restore All test Tool stores")
local restoreAllOk = vault:RestoreAll()
expect(restoreAllOk == true and restoreAllTool.Parent == backpack, "Restore All returns stored Tool")

local forgetMe = Instance.new("Tool")
forgetMe.Name = "M5_Runtime_ForgetUnavailable"
forgetMe.RequiresHandle = false
forgetMe.Parent = backpack
expect(vault:Store(forgetMe) == true, "unavailable-record test Tool stores")
forgetMe:Destroy()
local forgetOk, forgetMessage, forgottenCount = vault:ForgetUnavailableAll()
expect(forgetOk == true and forgottenCount == 1, "unavailable records can be cleared")
expect(vault:GetStats().Total == 0, "clearing unavailable records frees bounded Vault capacity")

local third = Instance.new("Tool")
third.Name = "M5_Runtime_Destroyed"
third.RequiresHandle = false
third.Parent = backpack
expect(vault:Store(third) == true, "third Tool stores")
third:Destroy()
local destroyedRestore = vault:Restore(third)
expect(destroyedRestore == false, "destroyed Tool is not reported as restored")
expect(vault:GetStats().Missing == 1, "destroyed Tool remains visible as unavailable")

-- Teardown must not destroy a Vault folder while a failed restore remains tracked.
local folder = vault.Folder
local destroyOk = vault:Destroy()
expect(destroyOk == false, "teardown reports incomplete restore")
expect(folder.Parent == player, "Vault folder remains recoverable after failed restore")

-- Test cleanup only removes the disposable test Vault folder and any surviving test Tools.
if tool.Parent then tool:Destroy() end
if second.Parent then second:Destroy() end
if removable.Parent then removable:Destroy() end
if forgetMe.Parent then forgetMe:Destroy() end
if restoreAllTool.Parent then restoreAllTool:Destroy() end
if third.Parent then third:Destroy() end
if folder.Parent then folder:Destroy() end
print(string.format("M5 Tool Vault runtime tests: %d passed", passed))
return passed
