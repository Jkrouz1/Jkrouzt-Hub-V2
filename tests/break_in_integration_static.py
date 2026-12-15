"""Break In (Story) integration, TheIntruder universe detection, MM2 persistent coin farm and the status filter."""
from pathlib import Path
import re
ROOT = Path(__file__).resolve().parents[1]
def read(path): return (ROOT / path).read_text()

# --- Break In: shared/lobby/gameplay/world split, lobby + story places, retained features
pack = read("Games/1318971886.luau")
assert "3851622790" in pack and "4620170611" in pack
for path in ["Features/BreakIn/Lobby", "Features/BreakIn/Gameplay", "Features/BreakIn/World"]:
    assert path in pack, path
gameplay, world, lobby, shared = (read(f"Features/BreakIn/{n}.luau") for n in ["Gameplay", "World", "Lobby", "Shared"])
assert 'Name = "BreakInStoryDialogueBurst"' in gameplay and "for _ = 1, 20 do" in gameplay and "task.wait(0.8)" in gameplay
assert 'Name = "BreakInStoryInfinitePlanks"' in gameplay and '"RefreshPlanks"' in gameplay
for gone in ["BreakInStoryGameplay", "REQUEST MED KIT", "TRAIN STRENGTH", "RainbowWhatStat", "HealPlayer"]:
    assert gone not in gameplay + world + lobby, f"legacy Break In feature remains: {gone}"
for remote in ["MakeRole", "OutsideRole"]: assert remote in lobby
for remote in ["GiveTool", "BasementWeapon", "BuyItem", "Energy", "CurePlayer", "ToxicDrown", "HitBadguy", "HitEggBoss", "BedTime"]:
    assert remote in gameplay + shared, remote
for remote in ["UnlockDoor", "Safe", "Ladder", "BasementMission", "AddCrazy", "EggHuntEvent", "MakeStay", "CatJumped", "Cattery", "Sounds"]:
    assert remote in world, remote
data = read("UI/SupportedGamesData.luau")
source = lobby + gameplay + world
names = set(re.findall(r'Name = "(BreakIn\w+)"', source)) | set(re.findall(r'loopFeature\("(BreakIn\w+)"', source))
listed = set(re.findall(r'Name = "(BreakIn\w+)", Title', data[data.index("Id = 1318971886"):data.index("Id = 4807308814")]))
assert names == listed, (names ^ listed)

# --- The Intruder: universe based, no place gate
ti = read("Games/3109731140.luau")
assert "game.GameId" in ti and "game.PlaceId" not in ti
assert "8073154099" not in ti
ti_mod = read("Features/TheIntruder/Gameplay.luau")
assert "awaitValue" in ti_mod and "deferred(" in ti_mod

# --- MM2: tween-based coin farm restored at a fixed speed of 20; Working (Complete)
mm2 = read("Features/MM2/ExpandedFeatures.luau")
farm = mm2[mm2.index("-- 6. COINS SAFE FARM"):mm2.index("-- 7. KILL AURA")]
assert "local COIN_FARM_SPEED = 20" in farm and "local speed = COIN_FARM_SPEED" in farm
assert "math.clamp(remaining*1.4" not in farm
assert "tweenService:Create(" in farm and "parkAtOrigin" in farm and "farm.lastSafeCFrame" in farm
assert "runService.Stepped" not in farm and "COIN_UNDER_OFFSET" not in farm
assert 'Status = "Working", StatusDetail = "Complete"' in data[data.index("Id = 66654135"):data.index("Id = 3109731140")]

# --- Status filter
panel = read("UI/SupportedGamesPanel.luau")
for status in ["Working", "Testing", "Upcoming", "Patched", "Outdated"]:
    assert f'"{status}"' in panel, status
for token in ["visibleEntries", "normalizeStatus", "statusLabel", 'Name = "Filter_" .. name', "session.Filter"]:
    assert token in panel, token
print("Break In / TheIntruder / MM2 / status-filter static checks passed")
