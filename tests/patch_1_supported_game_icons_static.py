#!/usr/bin/env python3
"""Patch 1 corrective contract: gamepad on supported-game navigation only."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
read = lambda path: (ROOT / path).read_text(encoding="utf-8")
registry = read("UI/IconRegistry.luau")
home = read("UI/HomeDashboard.luau")
checks = {
    "all supported game navigation categories use gamepad": all(f'{name} = "gamepad"' in registry for name in (
        'Brookhaven', 'MM2', 'SATKIA')) and all(f'["{name}"] = "gamepad"' in registry for name in (
        'The Intruder', 'Break In', 'Break In 2', "Blocks n' Props", 'Build A Boat For Treasure',
        'Hide and Seek Extreme', 'Survive and Kill the Killers in Area 51')),
    "game navigation category resolver uses the shared category map": 'function Registry.ForCategory(category) return CATEGORY[category] or "grid" end' in registry,
    "Home image remains the original Roblox GameIcon thumbnail": 'Image = (game.GameId and game.GameId > 0) and ("rbxthumb://type=GameIcon&id=" .. game.GameId .. "&w=150&h=150") or ""' in home,
    "Home dashboard restores the stable thumbnail-only game image": 'Image = (game.GameId and game.GameId > 0) and ("rbxthumb://type=GameIcon&id=" .. game.GameId .. "&w=150&h=150") or ""' in home and 'iconFallback' not in home and 'gameIdentity.Symbol' not in home,
    "Home dashboard does not substitute any symbolic game icon": 'iconFallback' not in home and 'gameIdentity' not in home and 'Icons/PNG/gamepad.png' not in home,
    "feature-level semantic icons remain independent": 'BrookhavenHouseNavigation = "home"' in registry and 'BrookhavenHouseInteractions = "home"' in registry,
    "Admin keeps its own verified shield icon": 'Admin = "shield-check"' in registry,
}
for name, passed in checks.items(): print(("PASS" if passed else "FAIL") + "  " + name)
print(f"{sum(checks.values())}/{len(checks)} Patch 1 corrective assertions passed")
raise SystemExit(0 if all(checks.values()) else 1)
