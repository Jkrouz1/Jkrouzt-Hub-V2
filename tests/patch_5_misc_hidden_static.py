#!/usr/bin/env python3
"""Patch 5 contract: Misc section is hidden by default, but remains user-recoverable."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
nav = (ROOT / "Core/Navigation.luau").read_text(encoding="utf-8")
checks = {
    "Misc is hidden by default": '["core.misc"] = true' in nav,
    "Misc is not pinned or made permanently inaccessible": 'Navigation.PINNED = Sections.PINNED' in nav and 'core.misc' not in nav.split('Navigation.ADVANCED_ONLY = {', 1)[1].split('}', 1)[0],
    "default visibility still permits explicit user choice": 'function Navigation.DefaultVisible(id)' in nav and 'Navigation.DEFAULT_HIDDEN[id] ~= true' in nav,
}
for name, passed in checks.items(): print(("PASS" if passed else "FAIL") + "  " + name)
print(f"{sum(checks.values())}/{len(checks)} Misc default-hidden assertions passed")
raise SystemExit(0 if all(checks.values()) else 1)
