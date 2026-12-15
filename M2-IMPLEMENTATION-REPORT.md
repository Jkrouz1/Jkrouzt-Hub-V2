# M2 Implementation Report — Individual Grip Customization

**Project:** Jkrouzt Hub V2.23.4 — Misc Tool Utilities WIP  
**Milestone:** M2  
**Status:** Source implementation complete; Roblox runtime verification pending.

## Scope delivered

M2 extends the existing shared `Core/GripController.luau`; it does not create a parallel Grip system. Existing callers of `Apply`, `ApplyBuiltin`, `Reset`, `ResetAll`, `Normalize`, `Capture`, `GetBuiltin`, and `GetBuiltins` remain supported.

### Per-instance baseline model

- The first captured original `Tool.Grip` is stored against the actual Tool instance in a weak-key table.
- Reapplying a different configuration updates the active Grip but does not overwrite that Tool's original baseline.
- Two Tools with the same `Name` retain independent baselines.
- Weak keys avoid indefinite retention of Tools that are no longer referenced.
- `CaptureOriginal` can explicitly capture a baseline before applying a template.
- `RestoreOriginal` restores the original CFrame and clears the baseline only after a successful write. A failed restore retains the baseline for retry.
- `GetStatus` exposes adjusted/original-captured/persistent state and a copy of the latest normalized config.
- `GetTrackedTools` enumerates adjusted live Tool instances.

### Apply and restore operations

- Single Tool apply from the six-axis editor.
- Explicit persistent apply for the selected Tool.
- Multi-select application using the same current editor configuration.
- Apply to all currently owned Tool instances in the shared registry.
- Restore the selected Tool's original Grip.
- Restore all adjusted live Tool instances.
- Batch operations are capped at 20 and deduplicate repeated references.
- Position remains clamped to -3..3; rotation remains clamped to -180..180. Non-finite values fall back safely.

### Built-in templates

Existing presets remain unchanged: `Classic`, `Forward`, `Side`, `Back`, `High`, and `Low`.

Added `Hat`, `Shoulder`, `ShoulderLeft`, and `ShoulderRight`. These are only Grip CFrame arrangements for a held Tool. They do not create Accessory instances, attachment points, shoulder pets, or real wearable accessories.

### Custom templates

- Save, select, load into editor, apply, rename, and delete.
- Maximum 12 custom templates.
- Names must contain 1–24 letters, digits, or underscores.
- Rename rejects collisions and missing templates.
- Delete falls back to the built-in Classic selection.
- Existing `settings.tools.gripPresets` persistence path is retained.

### UI integration

The existing Misc → Tool Utilities → Grip Position Customization group now exposes:

- Six position/rotation axes.
- Apply custom Grip.
- Apply persistently to selected Tool.
- Apply to selected Tool instances.
- Apply to all owned Tools.
- Apply selected built-in/custom template.
- Restore selected original Grip.
- Restore all adjusted Tool Grips.
- Save, rename, and delete custom templates.

## Behavior and safety boundaries

- Grip changes affect the Tool's local `Grip` property/presentation only.
- They do not resize Handles, extend hit range, invoke remotes, or bypass server validation.
- Unequipping a Tool does not automatically reset its Grip.
- “Persistent” means the same live Tool instance retains the applied Grip through unequip. It is not durable storage and does not survive Tool replacement/destruction, rejoin, or server reset.
- The “apply all” action is restricted to currently owned Tool instances, not arbitrary Workspace Tools.
- Hat/Shoulder names describe visual positioning only.

## Files changed

- `Core/GripController.luau`
- `Features/Universal/ToolUtilities.luau`
- `tests/phase_2_20_8_runtime.spec.luau` (extended)
- `tests/phase_2_20_8_static.py` (updated for the extended internal record while retaining behavior checks)
- `tests/m2_grip_runtime.spec.luau` (new)
- `tests/m2_grip_static.py` (new)
- `README.md`
- `CHANGELOG.md`
- `M2-STATUS.txt`
- Generated `Jkrouzt.bundle.luau`

No game-specific integrations, SharedReach, or unrelated Admin modules were intentionally changed.

## Validation summary

- M2 static contract assertions: 25/25 passed.
- M1 static assertions: 42/42 passed.
- Patch 1–4 and Phase 2.20.3–2.20.9 static regression suites: passed.
- `bash build.sh`: passed.
- `bash build.sh --check`: passed.
- Deterministic rebuild comparison: recorded in `M2-VALIDATION.md`.
- ZIP integrity and SHA-256: recorded in `M2-VALIDATION.md`.
- Roblox Studio / Luau runtime execution: not performed in this environment.

Static checks establish source-level contracts only; they do not prove that Roblox applies the property as expected in a particular experience or that an executor environment supports every API.
