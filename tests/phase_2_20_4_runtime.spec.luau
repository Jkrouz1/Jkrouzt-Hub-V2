-- Phase 2.20.4 runtime checks.
-- Place this Script under the source tree's tests folder in a Roblox Studio test copy,
-- with Core/SharedReach represented as a ModuleScript at the project root.
local SharedReach = require(script.Parent.Parent.Core.SharedReach)

local original = Vector3.new(1, 2, 3)
local handle = { Size = original, Parent = true }
function handle:IsA(className) return className == "BasePart" end

local tool = { Name = "TestTool", Handle = handle }
function tool:IsA(className) return className == "Tool" end
function tool:FindFirstChild(name) return name == "Handle" and self.Handle or nil end
handle.Parent = tool

local character = { tool }
function character:GetChildren() return self end
local player = { Character = character }

local function expect(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)))
end

local ok, message = SharedReach.Apply(player, 2)
expect(ok, true, "apply 2x")
expect(handle.Size, original * 2, "2x uses original size")

ok = SharedReach.Apply(player, 3)
expect(ok, true, "apply 3x")
expect(handle.Size, original * 3, "reapply does not compound")

ok = SharedReach.Apply(player, 6)
expect(ok, false, "reject scale above maximum")
expect(handle.Size, original * 3, "invalid scale leaves size unchanged")

ok = SharedReach.Reset(player)
expect(ok, true, "reset equipped Tool")
expect(handle.Size, original, "restore original size")

ok = SharedReach.Apply(player, 1.5)
expect(ok, true, "apply fractional scale")
expect(SharedReach.ResetAll(), 1, "reset all adjusted handles")
expect(handle.Size, original, "reset all restores original size")

print("Phase 2.20.4 shared controller runtime tests passed (11 assertions).")
