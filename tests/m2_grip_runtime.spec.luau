-- M2 Grip runtime specification. Run in Roblox Studio/Luau with Core/GripController available.
local Grip = require(script.Parent.Parent.Core.GripController)
local passed = 0
local function expect(condition, label)
    assert(condition, label)
    passed += 1
end
local function fakeTool(initial)
    local tool = { Grip = initial, Parent = {} }
    function tool:IsA(className) return className == "Tool" end
    return tool
end

local normalized = Grip.Normalize({ X = 99, Y = -99, Z = 0.25, RX = 270, RY = -270, RZ = 45 })
expect(normalized.X == 3 and normalized.Y == -3, "position is clamped")
expect(normalized.RX == 180 and normalized.RY == -180, "rotation is clamped")
expect(normalized.Z == 0.25 and normalized.RZ == 45, "valid axes are preserved")

for _, name in ipairs({ "Classic", "Forward", "Side", "Back", "High", "Low", "Hat", "Shoulder", "ShoulderLeft", "ShoulderRight" }) do
    expect(Grip.GetBuiltin(name) ~= nil, "built-in template exists: " .. name)
end
expect(Grip.GetBuiltin("Missing") == nil, "unknown built-in template is rejected")

local first = fakeTool(CFrame.new(1, 2, 3))
local firstOriginal = first.Grip
expect(Grip.CaptureOriginal(first) == true, "original baseline can be explicitly captured")
expect(Grip.Apply(first, Grip.GetBuiltin("Forward")) == true, "custom/built-in Grip can be applied")
expect(Grip.ApplyPersistent(first, Grip.GetBuiltin("Hat")) == true, "persistent Grip can be applied")
expect(Grip.GetStatus(first).Adjusted == true, "adjusted state is tracked")
expect(Grip.GetStatus(first).Persistent == true, "persistent state is tracked")
expect(Grip.GetStatus(first).Config.Y == 1.15, "current config is exposed as a copy")
expect(Grip.RestoreOriginal(first) == true and first.Grip == firstOriginal, "restore uses first baseline, not latest apply")
expect(Grip.GetStatus(first).Adjusted == false, "restore clears per-instance status")
expect(Grip.RestoreOriginal(first) == false, "restore without baseline is safely rejected")

local second = fakeTool(CFrame.new(4, 5, 6))
local third = fakeTool(CFrame.new(7, 8, 9))
local secondOriginal, thirdOriginal = second.Grip, third.Grip
local batchOk, _, batchStats = Grip.ApplyAll({ second, third, second }, Grip.GetBuiltin("Shoulder"))
expect(batchOk == true, "batch application succeeds")
expect(batchStats.Applied == 2 and batchStats.Duplicates == 1 and batchStats.Skipped == 0, "batch application deduplicates instances without failing")
expect(Grip.RestoreOriginal(second) == true and second.Grip == secondOriginal, "second Tool restores its own baseline")
expect(Grip.RestoreOriginal(third) == true and third.Grip == thirdOriginal, "third Tool restores its own baseline")

local writeState = { Grip = CFrame.new(13, 14, 15), FailWrites = true }
local flaky = setmetatable({ Parent = {} }, {
    __index = function(_, key)
        if key == "Grip" then return writeState.Grip end
    end,
    __newindex = function(target, key, value)
        if key == "Grip" then
            if writeState.FailWrites then error("simulated Grip write failure") end
            writeState.Grip = value
        else
            rawset(target, key, value)
        end
    end,
})
function flaky:IsA(className) return className == "Tool" end
expect(Grip.Apply(flaky, Grip.GetBuiltin("Low")) == false, "failed Grip write is reported")
expect(Grip.RestoreOriginal(flaky) == false, "failed restore is reported")
expect(Grip.GetStatus(flaky).OriginalCaptured == true, "failed restore retains original baseline for retry")
writeState.FailWrites = false
expect(Grip.RestoreOriginal(flaky) == true and writeState.Grip == CFrame.new(13, 14, 15), "retained baseline can be restored after failure clears")

local fourth = fakeTool(CFrame.new(10, 11, 12))
local fourthOriginal = fourth.Grip
expect(Grip.Apply(fourth, Grip.GetBuiltin("High")) == true, "tracked Tool can be adjusted")
local tracked = Grip.GetTrackedTools()
local found = false
for _, tool in ipairs(tracked) do if tool == fourth then found = true end end
expect(found, "tracked Tool enumeration returns adjusted live instance")
local restored, stats = Grip.ResetAll()
expect(restored >= 1 and fourth.Grip == fourthOriginal, "ResetAll restores all remaining live baselines")
expect(type(stats) == "table" and stats.Failed == 0, "ResetAll reports restore failures")

print(string.format("M2 Grip runtime tests: %d passed", passed))
return passed
