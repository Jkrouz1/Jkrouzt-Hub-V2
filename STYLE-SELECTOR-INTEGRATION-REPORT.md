# Style Selector Integration — V2.24.5 M7

## Status

Integrated the standalone Jkrouzt Style Selector v0.4.3 into the Hub startup path by replacing `Core/StyleChooser.luau`. The old chooser implementation is preserved at:

`rollback/Core.StyleChooser.pre-selector-integration.luau`

The selector remains a presentation/configuration component. It does not initialize the Hub. `Core/Bootstrap.luau` continues to call `StyleChooser.Run(...)` before `registry:Activate()`.

## What changed

- Replaced the old centered text-row chooser with the v0.4.3 separator-led selector.
- Kept the existing Bootstrap entry point and return contract.
- Added a Hub adapter that waits for the existing intro lifecycle, uses the Rendering capability for the GUI parent, and hands the confirmed style back to Bootstrap.
- Added the three verified screenshot assets under `Assets/Previews/`.
- Resolved preview and brand images through the Hub's `UI/AssetResolver` and `Core/Capabilities` pipeline.
- Reused the Hub State adapter for `settings.ui.style`, `settings.ui.skipChooser`, `settings.ui.selector.remember`, and `settings.ui.selector.anim`.
- Preserved the prior 45-second chooser failsafe and added a 6.5-second outro fallback wait during shutdown/replacement.
- Honored the Remember preference: when both Remember and Do not show again are off, stale persisted style is cleared so the current selection applies only to this run.
- Regenerated `Jkrouzt.bundle.luau` from source with `build.sh`.

## Preview asset mapping

| Style | Hub asset |
|---|---|
| Modern | `Assets/Previews/style-modern.png` |
| Classic | `Assets/Previews/style-classic.png` |
| Mobile | `Assets/Previews/style-mobile.png` |

The PNGs are copied unchanged from the approved v0.4.3 standalone package.

## Verification performed

- `bash build.sh` — passed.
- `bash build.sh --check` — passed; bundle matches source tree.
- `tests/style_selector_integration_static.py` — passed:
  - module entry contract and startup wiring
  - all three preview asset paths and files
  - state keys and remember semantics
  - intro wait, 45-second chooser timeout, 6.5-second outro fallback
  - generated bundle contains the current StyleChooser module
  - rollback file exists
- Existing standalone preview loader and animation code were carried over from the user-confirmed working v0.4.3.

## Not verified

No Roblox client, executor, or Luau compiler/analyzer is available in this environment. Therefore:
- actual GUI rendering in Roblox is not verified here
- executor custom-asset URI loading is not verified in the integrated Hub context
- touch, keyboard, dragging, focus transitions, and animation timing require an in-game test
- runtime integration with the Hub's Intro and Rendering capabilities must be confirmed in the target executor

## First in-game acceptance test

1. Extract the package so the `Assets/` folder remains alongside the Hub loader/bundle.
2. Launch the Hub with no saved style/skip preference to force the selector to appear.
3. Confirm the three real screenshots load.
4. Select each style and verify the correct preview.
5. Confirm each selection and verify the Hub starts in that style.
6. Test Remember off + Do not show again off; relaunch and verify the selector appears again.
7. Test Remember on; relaunch and verify the previous style is preselected.
8. Test Do not show again on; relaunch and verify the chooser is skipped.
9. Dismiss with the close button and verify the prior style remains active.
10. Wait through the intro and outro; verify no boot hang or duplicate Hub UI.
