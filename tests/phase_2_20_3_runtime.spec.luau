-- Phase 2.20.3 runtime checks.
-- Place this Script under the source tree's tests folder in a Roblox Studio test copy,
-- with Core/UniverseLifecycle represented as a ModuleScript at the project root.
local UniverseLifecycle = require(script.Parent.Parent.Core.UniverseLifecycle)

local function expect(actual, expected, label)
	assert(actual == expected, string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)))
end

local previous = { GameId = 100, PlaceId = 101, JobId = "old-server" }
local samePlace = { GameId = 100, PlaceId = 101, JobId = "new-server" }
local sameUniverseOtherPlace = { GameId = 100, PlaceId = 102, JobId = "destination-server" }
local otherUniverse = { GameId = 200, PlaceId = 201, JobId = "other-game" }

expect(UniverseLifecycle.Classify(nil, samePlace), "FirstSession", "first session")
expect(UniverseLifecycle.Classify(previous, samePlace), "SamePlaceReexecution", "same-place re-execution")
expect(UniverseLifecycle.Classify(previous, sameUniverseOtherPlace), "SameUniversePlaceTransition", "same-universe place transition")
expect(UniverseLifecycle.Classify(previous, otherUniverse), "DifferentUniverse", "different-universe transition")
expect(UniverseLifecycle.Classify(previous, { GameId = 0, PlaceId = 201 }), "Unknown", "invalid identity")

local validPending = {
	GameId = 100,
	FromPlaceId = 101,
	TargetPlaceId = 102,
	State = "inprogress",
	StartedAt = 1000,
}
expect(UniverseLifecycle.ValidatePendingTeleport(validPending, previous, 1120), true, "fresh matching teleport")
expect(UniverseLifecycle.ValidatePendingTeleport(validPending, previous, 1181), false, "expired teleport")
expect(UniverseLifecycle.ValidatePendingTeleport(validPending, previous, 999), false, "future timestamp")
expect(UniverseLifecycle.ValidatePendingTeleport({
	GameId = 999, FromPlaceId = 101, TargetPlaceId = 102, StartedAt = 1000
}, previous, 1001), false, "wrong source universe")
expect(UniverseLifecycle.ValidatePendingTeleport({
	GameId = 100, FromPlaceId = 999, TargetPlaceId = 102, StartedAt = 1000
}, previous, 1001), false, "wrong source place")
expect(UniverseLifecycle.ValidatePendingTeleport({
	GameId = 100, FromPlaceId = 101, TargetPlaceId = 0, StartedAt = 1000
}, previous, 1001), false, "invalid target place")
expect(UniverseLifecycle.ValidatePendingTeleport(validPending, nil, 1001), false, "missing previous session")

print("Phase 2.20.3 runtime classifier tests passed (13 assertions).")
