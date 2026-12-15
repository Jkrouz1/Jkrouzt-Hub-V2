# Script Center complete redesign (Stage 7) — report

Status: implemented and statically checked. **Not executed in Roblox or Delta.** Nothing below claims runtime behavior that was not observed.

## 1. Audit findings (Phase 1)
- The previous Script Center was one 605-line `ScriptCenterPanel.luau` built from absolute-positioned frames, shared by the Modern, Classic and Mobile hosts through `Panel.Render(parent, jk, theme, opts)`.
- Navigation: a session table with a route and a Back stack. Search, filters, pagination, saving, source view, clipboard and the `jk.Security:Execute` run path worked.
- **Library persistence did not exist.** Saved scripts lived only in `jk.State "scriptCenter.saved"`. `Core/Persistence` saves only the `settings` branch (short string leaves, no arrays), so saved scripts were lost whenever the hub was re-executed. The earlier reports said "persistence via jk.State" without verifying a restart.
- Library folders were a fixed five-category list; there was no way to create, rename or delete folders.
- Search results had no thumbnails and no Overview mode. Result creator/likes may be absent from ScriptBlox list responses (API typings show no `owner` or `likeCount` in list items), so the UI leaves missing fields out.

## 2. Architecture (Phase 2)
| File | Role |
|---|---|
| `UI/ScriptCenterPanel.luau` | Controller: session, routes, Back, store/resolver lifetime, error containment |
| `UI/ScriptCenter/Theme.luau` | Palette, stage canvas, surfaces, buttons, pills, breakpoints |
| `UI/ScriptCenter/Glyphs.luau`, `Art.luau` | Frame-drawn icons and geometric artwork (no remote/bundled images) |
| `UI/ScriptCenter/Widgets.luau` | Header + breadcrumbs + mode switcher, title block, pager, source viewer, the single `Widgets.Run` |
| `Landing`, `Gallery`, `Library`, `Search` | The destinations |
| `Store.luau` | Folder collection + saved scripts + persistence + migration |
| `Thumbnails.luau` | Thumbnail pipeline |
| `UI/ScriptCenterData.luau` | Gallery catalog (empty), seed folders, thumbnail limits |

Data flow: Library Grid/Switcher/List all call `store:Folders(false)`. Search Grid/List/Overview all render `session.Results`. Presentation changes only set `session.LibraryView` / `session.SearchView` and re-render.

## 3. Behavior summary
- **Landing:** three large cards (blue/purple/cyan) with artwork, description and an Open button; row on wide screens, stacked on compact.
- **Gallery:** grid only; cards start upper-left; Run/Code only for entries that include real `Source`. Ships empty with an honest empty state. Add scripts to `Data.Gallery` as `{ Id, Title, Description, Category, Source }`.
- **Library:** folders (name + script count), Grid / Switcher (prev/next, side arrows on wide screens, position dots) / List; opening a folder shows its real scripts; script details keep source view, copy, edit, move, confirmed remove, and Run through the gateway.
- **Search:** Grid (thumbnail protrudes above an info case), List (square thumbnail row), Overview (full card in the specified order: thumbnail, title, game/creator, divider, "Quick description", paragraph, badges, Run / View Code / Save, next card directly below; whole page scrolls). Only metadata ScriptBlox actually sent is shown.
- **Security:** one `jk.Security:Execute` call site (`Widgets.Run`), triggered only by button presses; no `loadstring`, no auto-run. The scanner remains a heuristic, and the permanent notice says so. Provider verification is labelled "ScriptBlox verified", not a Jkrouzt review.

## 4. Thumbnail pipeline
Order: ScriptBlox `image`, `game.imageUrl`, Roblox game icon (`game.gameId`, unverified assumption that it is a place ID), then a cyan geometric placeholder.
- Capabilities are used only if present. Missing HTTP, file access or custom assets leaves placeholders; results are never blocked.
- Hosts: allow-list (`scriptblox.com` and subdomains; `roblox.com`/`rbxcdn.com` for the icon fallback). Other hosts are refused and counted. **Extend `Data.Thumbnails.ScriptBloxHosts` only from hosts observed on Delta.** The first diagnostic report was cut off before the network tests, so the real image host is not yet known.
- Limits: https only, no IP literals, PNG/JPEG signature required, 512 KB cap, 2 concurrent downloads, 20 s timeout per image.
- Cache: one folder `Jkrouzt/ScriptCenter/cache`, at most 40 files / 6 MB. Space is freed only by `delfile`, and a file counts as evicted only after `isfile` reports it gone. If deletion is unavailable or ineffective, the cache stops accepting new images at its limit. Files are re-adopted next session via `listfiles`. "Clear thumbnail cache" is in Search Filters.

## 5. Tests (Phase 5)
Actually run in the build environment:
- `python3 tests/script_center_redesign_static.py` — 79 source-structure checks (modes, order of the Overview card, single execution site, attribution/notice, thumbnail rules, capability ops).
- Full existing static suite compared with the original package: only the 8 superseded Stage 1-6 Script Center string tests changed (archived in `tests/legacy_script_center/`). Four failures already present in the original (`supported_games_dev5/6/9/12`) are unchanged and unrelated.
- Lexer-based block/bracket balance check on every changed Luau file; `bash build.sh` and `bash build.sh --check`; archive integrity.

**Not run (no Luau interpreter or Roblox here):** `tests/script_center_redesign_runtime.spec.luau` (written, in-memory fakes, Studio-style), any rendering, layout, touch, or Delta behavior. A Luau syntax or API mistake is therefore still possible.

## 6. Known limitations
- Artwork is built from native frames and gradients. It approximates the references; it is not true 3D art. The Switcher omits the partially visible neighbour cards.
- ScriptBlox does not tell us a total result count, so the pager shows "Showing N results on page p of T".
- Search Overview does not auto-scroll to the selected result.
- Hosts for real thumbnails are unobserved; until confirmed some images may show the placeholder with a "blocked" count in the status line.
- The Roblox game-icon fallback response shape is unverified.
- `tests/legacy_script_center` is no longer run.

## 7. Device-side acceptance checklist (Delta)
1. Open Script Center: three cards render, Open buttons work, Back/breadcrumbs return correctly (also on a phone-width window).
2. Gallery: empty-state card at the upper-left, no mode switcher.
3. Library: create, rename, delete a folder; switch Switcher/Grid/List with the same folder selected; open a folder; open a saved script.
4. Save a script from Search, re-execute the hub, confirm the folder and script are still there (file `Jkrouzt/ScriptCenter/library.json`).
5. Search: run a query; check Grid, List, Overview show the same results; pagination; filters; "Powered by ScriptBlox.com" and the safety notice stay visible.
6. Thumbnails: note how many show; open Filters and read the status line (shown / failed / blocked / cache files). Send the blocked-host count and any host name.
7. Run a known harmless script from Overview: the security gateway confirmation must appear first; nothing runs without a button press.
8. Touch: every button is tappable on a phone; text is readable; lists scroll.
9. Re-run `tools/Jkrouzt_Thumbnail_Diagnostic.lua` and send the complete report (including the download section).
