-- Run in Roblox Studio/Luau with Core/ToolOrbit available.
-- Tests actual instance handling, Backpack parent restoration, and cleanup.
local Orbit = require(script.Parent.Parent.Core.ToolOrbit)
local passed = 0
local function expect(condition, label)
    assert(condition, label)
    passed += 1
end

local root = CFrame.new(10, 20, 30)
local orbit = Orbit.ComputeCFrame(root, "Tool Orbit", 1, 1, 0, { Radius = 3, Height = 2 })
local trail = Orbit.ComputeCFrame(root, "Following Trail", 1, 2, 0, { FollowDistance = 5, Spacing = 2, Height = 2 })
local pets = Orbit.ComputeCFrame(root, "Tool Pets", 2, 3, 0, { FollowDistance = 5, Spacing = 2, Height = 2 })
expect(math.abs(orbit.Position.X - 13) < 0.01, "Orbit computes expected initial radial position")
expect(trail.Position.Y > root.Position.Y and pets.Position.Y > root.Position.Y, "Trail and Pets compute elevated positions")
expect(Orbit.GetStatus().Running == false, "controller starts idle")

local workspaceService = workspace
local runService = game:GetService("RunService")
local container = Instance.new("Folder")
container.Name = "M4RuntimeTest"
container.Parent = workspaceService
local backpack = Instance.new("Folder")
backpack.Name = "Backpack"
backpack.Parent = container
local character = Instance.new("Model")
character.Parent = container
local rootPart = Instance.new("Part")
rootPart.Name = "HumanoidRootPart"
rootPart.Anchored = true
rootPart.Parent = character
character.PrimaryPart = rootPart
local humanoid = Instance.new("Humanoid")
humanoid.Parent = character
local characterAdded = Instance.new("BindableEvent")
local fakePlayer = {
    Character = character,
    CharacterAdded = characterAdded.Event,
}
function fakePlayer:FindFirstChildOfClass(className)
    if className == "Backpack" then return backpack end
    return nil
end

local tool = Instance.new("Tool")
tool.Name = "M4_BackpackTool"
tool.RequiresHandle = true
local handle = Instance.new("Part")
handle.Name = "Handle"
handle.Anchored = false
handle.CanCollide = true
handle.Parent = tool
tool.Parent = backpack
local originalCFrame = handle.CFrame
local originalAnchored = handle.Anchored

local started, startMessage = Orbit.Start("Tool Orbit", fakePlayer, { tool }, workspaceService, runService, { Radius = 3, Height = 2 })
expect(started == true and tool.Parent == workspaceService, "Backpack Tool is temporarily presented as the same Workspace instance")
expect(handle.Anchored == true and handle.CanCollide == false, "effect applies temporary non-interactive physics state")
task.wait(0.05)
local stopped, stopMessage = Orbit.StopAll("runtime test")
expect(stopped == true and tool.Parent == backpack, "Stop All restores the original Backpack parent")
expect(handle.Anchored == originalAnchored and handle.CanCollide == true, "Stop All restores original physics flags")
expect(handle.CFrame == originalCFrame, "Stop All restores original Handle transform")
expect(Orbit.GetStatus().Running == false, "Stop All clears active session")

tool:Destroy()
character:Destroy()
backpack:Destroy()
container:Destroy()
characterAdded:Destroy()
print(string.format("M4 Fun Tool Works runtime tests: %d passed", passed))
return passed
