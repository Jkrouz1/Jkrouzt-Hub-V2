-- Phase 2.20.9 cross-phase runtime checks.
-- Run in Roblox Studio with Core modules mapped as ModuleScripts under the project root.
local UniverseLifecycle = require(script.Parent.Parent.Core.UniverseLifecycle)
local SharedReach = require(script.Parent.Parent.Core.SharedReach)
local Grip = require(script.Parent.Parent.Core.GripController)
local ClientProtection = require(script.Parent.Parent.Core.ClientProtection)

local passed = 0
local function expect(condition, label)
    assert(condition, label)
    passed += 1
end

-- Lifecycle classification must preserve the same-universe / different-place distinction.
expect(UniverseLifecycle.Classify({ GameId = 10, PlaceId = 20 }, { GameId = 10, PlaceId = 21 }) == "SameUniversePlaceTransition", "same-universe place transition remains classified")
expect(UniverseLifecycle.Classify({ GameId = 10, PlaceId = 20 }, { GameId = 11, PlaceId = 21 }) == "DifferentUniverse", "different universe remains classified")

-- The two shared Tool controllers must retain independent baselines and reset cleanly.
local originalSize = Vector3.new(1, 2, 3)
local originalGrip = CFrame.new(0.1, -0.2, 0.3)
local handle = { Size = originalSize, Parent = true }
function handle:IsA(className) return className == "BasePart" end
local tool = { Name = "IntegrationTool", Grip = originalGrip, Handle = handle }
function tool:IsA(className) return className == "Tool" end
function tool:FindFirstChild(name) return name == "Handle" and handle or nil end
handle.Parent = tool
local character = { tool }
function character:GetChildren() return self end
local player = { Character = character }

local reachOk = SharedReach.Apply(player, 3)
expect(reachOk == true and handle.Size == originalSize * 3, "SharedReach applies its local visual scale")
local reachAgain = SharedReach.Apply(player, 2)
expect(reachAgain == true and handle.Size == originalSize * 2, "SharedReach reuses original baseline instead of compounding")
local gripOk = Grip.Apply(tool, { X = 0.5, Y = 0.25, Z = -0.5, RX = 0, RY = 90, RZ = 0 })
expect(gripOk == true, "Grip controller applies independently of SharedReach")
expect((tool.Grip.Position - Vector3.new(0.5, 0.25, -0.5)).Magnitude < 0.001, "Grip transform contains requested position")
expect(SharedReach.ResetAll() == 1 and handle.Size == originalSize, "SharedReach reset restores original Handle size")
expect(Grip.ResetAll() == 1 and tool.Grip == originalGrip, "Grip reset restores original Tool Grip")

-- Client diagnostics must not turn a lack of signals into a safety guarantee.
local noSignals = ClientProtection.Summarize({ Available = true, Logs = { Available = true, Entries = {}, Scanned = 0, Warnings = 0, Errors = 0, SignalCount = 0 } })
expect(type(noSignals) == "table", "risk summary returns a report")
local formatted = ClientProtection.Format(noSignals)
expect(type(formatted) == "string" and formatted:lower():find("not a safety", 1, true) ~= nil, "no-signal report does not claim the game is safe")

print(string.format("Phase 2.20.9 cross-phase runtime tests: %d assertions passed", passed))
return passed
