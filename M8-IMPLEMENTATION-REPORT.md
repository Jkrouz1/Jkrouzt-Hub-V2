# M8 — Desktop UI style and device-aware style selector

Base: `Jkrouzt-Hub-V2.24.5-M7-StyleSelector-Integrated`. Runtime version string is unchanged (2.24.5).

## What was added
| Area | File | Change |
|---|---|---|
| Renderer | `UI/Styles/Desktop.luau` (new) | Browser-style window, see below |
| Device logic | `Core/DeviceProfile.luau` (new) | `Classify`, `Detect`, `ShouldWarn`; shared by selector, Settings and Desktop |
| Selector | `Core/StyleChooser.luau` | 4th tile, icon, meta, preview, recommendation line + green dot, modal device notice, hub adapter accepts `Desktop` |
| Preview | `Assets/Previews/style-desktop.png` (new) | **Illustrative render**, not an in-game screenshot; `tools/generate_desktop_preview.py` regenerates it |
| Wiring | `UI/Interface.luau`, `Core/Sections.luau`, `Core/Navigation.luau` | style list, exit time, `Sections.STYLES`, plugin fallback |
| Settings | `UI/SettingsPanel.luau`, `UI/ThemeEditor.luau` | Desktop in the style list with a two-tap guard on touch-only devices; reset list includes `settings.ui.desktopScale`; wording no longer lists styles |
| Tests/tools | `tests/desktop_style_static.py`, `tools/luau_static_check.py` | see Validation |

## Desktop style behavior
- **Tabs** along the top like a browser. Opening a section from Home, the "+" menu, or the address bar creates (or focuses) its tab. Each tab has an X; middle-click also closes; drag reorders; Ctrl+W closes, Ctrl+T opens the menu, Ctrl+Tab / Ctrl+Shift+Tab cycles, Ctrl+L focuses search. Closing the active tab selects its neighbour; closing the last tab returns to Home.
- **Home** is the empty state (no tab open). There is no Home tab or Home button, as requested. Pages use the same shared panels as the other styles (Home dashboard, features, Supported Games, Script Center, Keybinds, plugin pages, Admin).
- **Settings** is a right-hand drawer (gear in the toolbar, Esc or scrim click closes). It renders the shared `SettingsPanel`; a theme change rebuilds the renderer and the drawer reopens by itself. The drawer header also holds window size (Auto/90/100/115/130 %) and a reset-window button.
- **Window**: drag by the empty strip, double-click to maximize, resize from the right/bottom/corner, minimize to a launcher pill, close hides it (a toast names the toggle key; on touch-only devices the launcher stays visible so the hub can never be lost). Window geometry, open tabs and the drawer state survive theme refreshes and style switches (runtime only).
- **Larger UI**: default window ~62 % x 74 % of the screen (880–1320 x 520–840), 12–14 px text, auto UI scale 0.85–1.5 from the screen size.

## Device detection (selector)
`keyboard AND mouse` -> Desktop; no touch -> Desktop; otherwise Mobile. The result only recommends: first run preselects it, the matching tile gets a green dot, and the left panel says "Recommended for this device" or names the better fit. Choosing Desktop when the device is Mobile shows a notice on Continue with **Use Mobile** (switches the selection) and **Continue anyway**. Esc closes the notice. Nothing is blocked or saved until the person decides. If `Core/DeviceProfile` fails to load, the selector uses an inline copy of the same rule.

## Not changed
Modern, Classic and Mobile renderers, Registry, Lifecycle, State, Persistence, Security and all panels. Desktop writes only `settings.ui.desktopScale` (new) plus runtime-only keys; it does not touch `settings.ui.scale`.

## Validation — and its limits
- Pristine upload: 30 of 34 Python tests pass; 4 `supported_games_*` tests already fail before this change.
- After M8: the same 4 fail, all others pass, plus the new `desktop_style_static.py`. `build.sh --check` passes with the rebuilt bundle.
- There is **no Luau interpreter** in this environment, so none of this code has been run, and nothing was tested in Roblox/Delta. `tools/luau_static_check.py` (balance of blocks/brackets, undefined names) passes for every new and edited file, and was first confirmed to pass the existing, untouched renderers.
- Please test in-game before release: window drag/resize at your screen size, tab drag-reorder, the "+" menu, Settings drawer (including a theme change), minimize/launcher, Script Center page height inside the Desktop window, and the selector notice on a phone. The preview image should be replaced by a real 1600 x 940 screenshot.

## Known limits / decisions
- Tab drag-reorder uses mouse or touch drag; with more tabs than fit, the strip scrolls (mouse wheel works).
- Desktop assumes screens of roughly 800 px or wider; on smaller viewports the window shrinks to fit but the controls stay small.
- Browser-style tabs open one tab per section (opening an open section focuses it).
