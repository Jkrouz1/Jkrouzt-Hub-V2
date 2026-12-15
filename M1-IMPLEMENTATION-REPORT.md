# M1 — Shared Tool Registry and Equipment / Activation

**Project:** Jkrouzt Hub V2.23.4  
**Package:** `Jkrouzt-Hub-V2.23.4-Misc-Tool-System-WIP`  
**Status:** Source implementation complete; Roblox runtime verification pending.

## Architecture

### `Core/ToolRegistry.luau`

A session-scoped registry keyed by actual Tool instances. Each discovered Tool receives a monotonically assigned session ID (`tool-N`), so duplicate display names do not collide.

The registry classifies instances as:

- `Backpack` / `Owned`
- `Character` / `Owned`
- `Workspace` / `World`
- Registered storage locations such as `Vault` / `Stored`
- `Other` / `Unknown`
- `Unavailable` when the instance no longer has a Parent

It binds to local Backpack and Character child events, Player character/backpack lifecycle events, Workspace descendant events, and registered-container child events. `Refresh()` performs a bounded breadth-first Workspace scan; the default budget is 2,500 nodes and depth 10. There is no per-frame full Workspace scan.

Public operations include `Start`, `Stop`, `Destroy`, `Refresh`, `Subscribe`, `RegisterContainer`, `UnregisterContainer`, `GetEntries`, `GetEntry`, `GetById`, `GetToolById`, `GetOwnedTools`, and `GetStats`.

### `Core/ToolOperationEngine.luau`

A shared synchronous sequence runner intended to be invoked in a task by the feature layer. Only one operation may run on an engine instance at a time. It supports:

- `Equip`, `Activate`, `Unequip`, `Delay`, and `Checkpoint` actions.
- Ordered Tool-instance lists.
- Optional bounded looping.
- Configurable action intervals.
- Optional restoration of the previously equipped Tool.
- Cancellation, pause, resume, per-action callbacks, and status snapshots.
- Missing/destroyed Tool handling and per-callback error isolation.
- Finite checkpoint timeouts and an overall operation time cap.

Limits: 20 unique Tools, 10 cycles, 8 actions per Tool, 100–5,000 ms interval, 5–300 second engine duration cap. The UI defaults the duration cap to 180 seconds and the loop count to 3.

## UI integration

The Misc Tool Utilities UI now uses Registry session IDs as checklist values and dropdown values. The checklist supports Select All / None and updates when the registry changes. A live summary reports Backpack, equipped Character, Workspace, Vault, and Other counts.

Implemented actions:

- Equip selected instance; unequip current Tool.
- Equip selected Tools sequentially; Equip All sequentially.
- Equip a loaded saved setup sequentially.
- Equip and activate one selected Tool.
- Activate selected Tools sequentially; activate inventory sequentially.
- Activate a loaded saved setup.
- Equip → Activate → Unequip selected sequence.
- Loop selected equipment; loop equip/unequip selected or all owned Tools.
- Loop activation of selected or all owned Tools with equip/unequip.
- Pause, resume, cancel, progress/status, and checkpoint continuation.

The existing best-effort `Activate All` control remains available for backward compatibility. It is clearly separated from the sequential equip-and-activate actions.

## Cross-platform checkpoints

The key dropdown contains E, F, Q, R, T, G, Z, X, C, V, B, Space, LeftShift, and RightShift. PC `UserInputService.InputBegan` and the on-screen Continue button both call the same `ContinueCheckpoint()` logical action. The checkpoint expires after a finite timeout. No synthetic physical keypress is generated.

## Compatibility and preservation

- Runtime version remains `2.23.4`.
- Patches 1–4 are retained.
- Existing `Core/ToolUtilities` methods and their legacy static contract remain intact.
- Saved setups remain name-based persistence-safe records, not serialized Instances. Duplicate names are mapped to distinct currently available instances in saved order.
- Persisted legacy name-keyed selections are migrated once. Session IDs are cleared at startup to avoid stale ID reuse.
- Grip customization and the old clone-based Orbit preview are retained unchanged for later milestones. Orbit is explicitly identified as existing preview mode, not the new live-instance Fun Tool implementation.
- SharedReach and unrelated game integrations were not modified.

## Known limitations

1. Standard Humanoid equipment is one Tool at a time. Equip All is sequential, not simultaneous.
2. Tool activation is only a local API request. Tool scripts, cooldowns, remotes, and server validation determine actual gameplay effects.
3. Workspace discovery is bounded. Existing Tools beyond the scan budget may require a later refresh; descendant events observe newly added Tools after the registry starts.
4. The Registry supports registered temporary containers, but M1 does not create the M5 vault container.
5. No server-authoritative behavior is claimed. No arbitrary remotes or exploit-only key injection are used.
6. The old Orbit implementation still clones Handles. Replacing it with actual-instance behavior belongs to M4.

## Testing status

See `M1-VALIDATION.md` and `tests/m1_tool_registry_engine_runtime.spec.luau`. Static source contracts and deterministic build checks passed. The runtime test file was authored but not executed because this environment has no Luau compiler/CLI or live Roblox Studio runtime.
