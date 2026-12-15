"""Build A Boat (Gold Autofarm only; Quests removed) and Brookhaven (Vehicle Speed and Targeting removed,
Seat Catch retained/repaired)."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
def read(path): return (ROOT / path).read_text()

# --- Build A Boat: Quests removed, only Gameplay (Gold Autofarm, Boat Inspector, Progress Tracker) remains
babft_pack = read("Games/210851291.luau")
assert not (ROOT / "Features/BABFT/Quests.luau").exists()
assert '"Features/BABFT/Quests"' not in babft_pack and "BABFTQuests" not in babft_pack
gameplay = read("Features/BABFT/Gameplay.luau")
for name in ["BABFTGoldFarm", "BABFTBoatInspector", "BABFTProgressTracker"]:
    assert f'Name = "{name}"' in gameplay, name
# The Gold Autofarm group needs its own inline master toggle, or there is no way to turn it on.
farm = gameplay[gameplay.index('Name = "BABFTGoldFarm"'):gameplay.index("Start = farmGold")]
assert 'Control = "Group", Title = "Gold Autofarm"' in farm
assert '{ Caption = "Gold Autofarm", Control = "Toggle", Width = 62 },' in farm

# --- Brookhaven: Vehicle (speed) and Targeting (local-only illusions) removed entirely
assert not (ROOT / "Features/Brookhaven/Vehicle.luau").exists()
assert not (ROOT / "Features/Brookhaven/Targeting.luau").exists()
bh_pack = read("Games/1686885941.luau")
for gone in ["Features/Brookhaven/Vehicle", "Features/Brookhaven/Targeting", "BrookhavenVehicleSpeed"]:
    assert gone not in bh_pack, gone
data = read("UI/SupportedGamesData.luau")
for gone in ["BrookhavenVehicleSpeed", "BrookhavenTargeting", "BrookhavenTargetFreeFall", "BrookhavenTargetFling", "BrookhavenTargetVoid"]:
    assert gone not in data, gone
icons = read("UI/IconRegistry.luau")
assert "BrookhavenVehicleSpeed" not in icons
assert not (ROOT / "Features/Brookhaven/Effects.luau").exists()  # removed in an earlier patch; still gone
assert "Features/Brookhaven/Effects" not in bh_pack and "BrookhavenEffects" not in data and "BrookhavenEffects" not in icons

# --- Seat Catch: the real (server-replicated) mechanic — repaired for reliable seating and verified movement
assert '"Features/Brookhaven/SeatCatch"' in bh_pack
seatcatch = read("Features/Brookhaven/SeatCatch.luau")
assert 'Name = "BrookhavenSeatCatch"' in seatcatch and 'Name = "BrookhavenSeatCatch"' in data
for token in ["heldSeatTool", 'FindFirstChildWhichIsA("Seat"', 'FindFirstChildWhichIsA("VehicleSeat"', "isSeatedOn", "SeatPart ==",
              "delta:Inverse()", "Bring To Me", "Teleport To Landmark", "Send To Sky (Free Fall)", "Fling Away", "Send To Void",
              "releaseTool", "restoreSelf"]:
    assert token in seatcatch, token
# Jog-to-seat: a single overlap is not trusted; the seat is nudged on two axes until a fresh touch actually seats them.
assert "local function jogUntilSeated(" in seatcatch
for token in ["local vertical = (tick % 2 == 0) and 1.6 or -1.6", "local forwardBack = (math.floor(tick / 2) % 2 == 0) and 1.0 or -1.0"]:
    assert token in seatcatch, token
# Replication waits: every move is followed by RunService.Heartbeat waits before the next step.
assert "local function waitTicks(" in seatcatch and "RunService.Heartbeat" in seatcatch
assert seatcatch.count("waitTicks(") >= 5
# Release: proper unequip first, then a forced drop in case unequip only sent it back to your own backpack.
assert "hum:UnequipTools()" in seatcatch and "tool.Parent = workspace" in seatcatch
# Verified movement: the target's real position is checked against where it started, not just assumed from the steps.
assert "beforePosition" in seatcatch and "CAUGHT_THRESHOLD" in seatcatch
assert "(targetRoot.Position - beforePosition).Magnitude >= CAUGHT_THRESHOLD" in seatcatch
print("Build A Boat / Brookhaven static checks passed (Quests, Vehicle Speed and Targeting removed; Seat Catch repaired)")
