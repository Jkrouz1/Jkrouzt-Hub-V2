-- Run in Roblox Studio/Luau with Core/GripController and Core/ToolOrbit available.
local Grip = require(script.Parent.Parent.Core.GripController)
local Orbit = require(script.Parent.Parent.Core.ToolOrbit)

local passed = 0
local function expect(condition, label)
    assert(condition, label)
    passed += 1
end

local normalized = Grip.Normalize({ X = 9, Y = -9, Z = 0.5, RX = 270, RY = -270, RZ = 45 })
expect(normalized.X == 3 and normalized.Y == -3, "Grip position is clamped")
expect(normalized.RX == 180 and normalized.RY == -180, "Grip rotation is clamped")
expect(normalized.Z == 0.5 and normalized.RZ == 45, "in-range Grip values are preserved")

local classic = Grip.GetBuiltin("Classic")
local forward = Grip.GetBuiltin("Forward")
local side = Grip.GetBuiltin("Side")
expect(classic ~= nil and forward ~= nil and side ~= nil, "built-in templates are available")
expect(Grip.GetBuiltin("Missing") == nil, "unknown built-in template is rejected")
expect(Grip.GetBuiltin("Hat") ~= nil and Grip.GetBuiltin("Shoulder") ~= nil, "Hat and Shoulder Grip arrangements are available")
expect(Grip.GetBuiltin("ShoulderLeft") ~= nil and Grip.GetBuiltin("ShoulderRight") ~= nil, "left and right shoulder Grip arrangements are available")

local fakeTool = { Grip = CFrame.new(1, 2, 3), Parent = {} }
function fakeTool:IsA(className) return className == "Tool" end
local original = fakeTool.Grip
local applied, message = Grip.Apply(fakeTool, { X = 0.25, Y = 1, Z = -0.5, RX = 0, RY = 90, RZ = 0 })
expect(applied == true, "custom Grip can be applied")
expect((fakeTool.Grip.Position - Vector3.new(0.25, 1, -0.5)).Magnitude < 0.001, "Grip position is written")
local reapplied = Grip.Apply(fakeTool, { X = 2, Y = 0, Z = 0, RX = 0, RY = 0, RZ = 0 })
expect(reapplied == true and fakeTool.Grip.Position.X == 2, "reapplying does not fail")
local reset = Grip.Reset(fakeTool)
expect(reset == true and fakeTool.Grip == original, "Grip reset restores original CFrame")
expect(Grip.Reset(fakeTool) == false, "Grip reset without a baseline is safely rejected")

local fakeTool3 = { Grip = CFrame.new(7, 8, 9), Parent = {} }
function fakeTool3:IsA(className) return className == "Tool" end
local original3 = fakeTool3.Grip
expect(Grip.ApplyPersistent(fakeTool3, Grip.GetBuiltin("Hat")) == true, "persistent Grip apply succeeds")
expect(Grip.GetStatus(fakeTool3).Persistent == true, "persistent apply is tracked per Tool instance")
expect(Grip.GetStatus(fakeTool3).Adjusted == true, "adjusted state is tracked per Tool instance")
expect(Grip.Apply(fakeTool3, Grip.GetBuiltin("Side")) == true, "subsequent apply updates the same Tool")
expect(Grip.GetStatus(fakeTool3).Persistent == true, "subsequent apply does not clear persistent status")
expect(Grip.RestoreOriginal(fakeTool3) == true and fakeTool3.Grip == original3, "restore original returns the instance to its first captured baseline")

local batchA = { Grip = CFrame.new(1, 0, 0), Parent = {} }
local batchB = { Grip = CFrame.new(2, 0, 0), Parent = {} }
function batchA:IsA(className) return className == "Tool" end
function batchB:IsA(className) return className == "Tool" end
local batchOk, batchMessage, batchStats = Grip.ApplyAll({ batchA, batchB, batchA }, Grip.GetBuiltin("Forward"))
expect(batchOk == true and batchStats.Applied == 2 and batchStats.Duplicates == 1 and batchStats.Skipped == 0, "batch Grip apply handles multiple instances and ignores duplicates")
expect(Grip.RestoreOriginal(batchA) == true and batchA.Grip == CFrame.new(1, 0, 0), "first batch Tool restores its own baseline")
expect(Grip.RestoreOriginal(batchB) == true and batchB.Grip == CFrame.new(2, 0, 0), "second batch Tool restores its independent baseline")

local fakeTool2 = { Grip = CFrame.new(4, 0, 0), Parent = {} }
function fakeTool2:IsA(className) return className == "Tool" end
expect(Grip.Apply(fakeTool2, Grip.GetBuiltin("High")) == true, "built-in template applies")
expect(Grip.ResetAll() >= 1 and fakeTool2.Grip == CFrame.new(4, 0, 0), "ResetAll restores remaining Grip baselines")

local root = CFrame.new(10, 20, 30)
local orbitFrame = Orbit.ComputeCFrame(root, 1, 1, 0, { Radius = 3.25, Speed = 0.85, Height = 1.6 })
expect(math.abs(orbitFrame.Position.X - 13.25) < 0.001, "orbit frame respects radius at initial angle")
expect(math.abs(orbitFrame.Position.Y - 21.6) < 0.001, "orbit frame respects vertical offset")
expect(math.abs(orbitFrame.Position.Z - 30) < 0.001, "orbit frame is centered on root position")
local clampedFrame = Orbit.ComputeCFrame(root, 1, 1, 0, { Radius = 99, Speed = 99, Height = 99 })
expect(math.abs(clampedFrame.Position.X - 18) < 0.001, "orbit radius is clamped to maximum")
expect(Orbit.GetStatus().Running == false, "Fun Tool Works is stopped by default")
local trailFrame = Orbit.ComputeCFrame(root, "Following Trail", 1, 2, 0, { FollowDistance = 5, Spacing = 2, Height = 1.6 })
local petsFrame = Orbit.ComputeCFrame(root, "Tool Pets", 2, 3, 0, { FollowDistance = 5, Spacing = 2, Height = 1.6 })
expect(trailFrame.Position.Y > root.Position.Y, "Following Trail computes a raised position behind the target")
expect(petsFrame.Position.Y > root.Position.Y, "Tool Pets computes a raised formation position")

print(string.format("Phase 2.20.8 runtime tests: %d passed", passed))
return passed
