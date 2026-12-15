# Jkrouzt Hub V2.24.5 M7 — Pending Additions Patch

## Baseline
- Based on the user-confirmed Script Center Reimagine package.
- Preserves the reimagined Script Center architecture and page layout.
- Does not implement or modify the future standalone Style Selector.

## 1. Modern maximum sizing unlock
- Added persistent setting `settings.ui.modernMaxSizing`.
- Default remains OFF; the existing Modern sizing limits are unchanged unless enabled.
- Default scale range remains 82%–108%.
- When enabled, the scale range expands to 82%–135%.
- Expanded maximum logical dimensions:
  - Main surface width: 660 -> 900
  - Command dock width: 620 -> 840
  - Main surface height cap: 418 -> 560
- Actual dimensions remain constrained by the current viewport and responsive layout.
- Turning the option OFF clamps an extended scale back to 108% before rebuilding the Home view.
- Toggle state and scale persist through the existing State persistence layer.

## 2. Script Center artwork recovery
Added the three user-supplied assets:
- `spectrum_glitcher.png` — TAKE IT! artwork
- `uai.png` — dark interface screenshot
- `yarhm.png` — YARHM promotional artwork

Mapped all three paths in `UI/ScriptCenterData.luau`. Existing `Widgets.Thumb` and `CustomAssets` handling remain the image-rendering path.

Also corrected the previously confirmed creator attribution metadata:
- Grab Knife — mustardfoot & Tollonis
- Sin Dragon Head — CKBackup (Sugarie Saffron)

Existing thumbnail assets and fallback behavior remain unchanged.

## Validation
- `bash build.sh`: passed.
- `bash build.sh --check`: passed.
- `tests/modern_sizing_and_script_assets_static.py`: 12/12 passed.
- `tests/script_center_redesign_static.py`: 88/88 passed.
- M7 integration static test: 31/31 passed.
- Full Python static test sweep: 29 passed, 4 failed.
- The same 4 failures were reproduced on the unmodified Reimagine baseline, so they are pre-existing stale test expectations:
  - `supported_games_dev12_release_status_static.py`
  - `supported_games_dev5_static.py`
  - `supported_games_dev6_assets_static.py`
  - `supported_games_dev9_native_artwork_static.py`
- No timeout occurred in the test sweep.
- Roblox/Delta runtime acceptance remains pending user device testing.

## Scope boundary
The new animated two-panel Style Selector remains a separate future standalone script. No changes to `Core/StyleChooser.luau` were made in this patch.
