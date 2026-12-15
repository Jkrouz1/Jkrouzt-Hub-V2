# Jkrouzt Hub V2.23.4 — Corrective Patches 1–2

Date: 2026-11-15  
Baseline: Phase 2.20.9 integration/regression source  
Runtime: 2.23.4

## User clarification applied

### Supported-game navigation icons
- All supported-game navigation sections use the shared `gamepad` icon.
- The mapping includes Brookhaven, MM2, The Intruder, Break In, Break In 2, Blocks n' Props, Build A Boat For Treasure, Escape Running Head, Hide and Seek Extreme, and SATKIA.
- The Home dashboard's game image is restored to the original behavior: Roblox GameIcon thumbnail using the current `game.GameId`, with the original per-game text-symbol fallback.
- Individual feature icons remain semantic (for example, Brookhaven house actions retain their house icon).

### Command bar activation
- Full and lite command bars are both hidden on initial mount.
- The floating mobile `CMD` launcher has been removed completely; no overlay remains in the mobile jump-control area.
- `cmdbar` opens the full bar; `cmdbar2` opens the compact draggable bar.
- The X button closes the corresponding bar. It does not minimize the bar and does not reveal a launcher.
- The separate minimize/restore controls remain unchanged.
- Escape closes an open bar. F4 is no longer an alternate opener; activation is command-driven.
- Both presentations continue to share the same CommandBarModel, history, and Admin execution engine.

## Validation

- Patch 1 corrective static assertions: 6/6 passed.
- Patch 2 corrective static assertions: 17/17 passed.
- Phase 2.20.3–2.20.9 regression assertions: 165/165 passed.
- Patch 3 static assertions: 16/16 passed.
- Patch 4 static assertions: 15/15 passed.
- **Total static assertions: 219/219 passed.**
- `bash build.sh`: passed.
- `bash build.sh --check`: passed; bundle matches source tree.
- ZIP integrity: verified after packaging.

## Not tested

- Luau parser/runtime execution (no Luau CLI available in this environment).
- Roblox Studio rendering or live executor behavior.
- Physical Android touch layout / jump-button overlap. The offending CMD launcher object is absent in source, but device-level verification remains necessary.
