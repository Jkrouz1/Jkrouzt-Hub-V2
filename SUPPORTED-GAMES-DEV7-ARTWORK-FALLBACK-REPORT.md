# Supported Games Dev7 — Artwork Fallback Correction

Base: Claude-upgraded V2.24.5 M7 Supported Games Dev5 Polish archive, as carried forward into Dev6.

## Runtime evidence
The user's Delta screenshot showed the placeholder path still visible and no artwork-related console message. The Dev6 panel had a conditional gap: when `AssetResolver.Resolve` returned nil, it began with `rbxthumb`; after that URI timed out, there was no next fallback. The download/cache stage was only invoked after a non-empty packaged image URI failed. Since the package ZIP is not automatically extracted by bundle mode, this skipped the download stage in the common no-local-assets case.

## Changes
- Corrected state machine: local packaged PNG (when resolved) -> `rbxthumb` -> downloaded/cached Roblox Universe GameIcon -> visible placeholder.
- AssetResolver native API discovery now checks `getgenv()` before the module environment, matching `Core/Capabilities`.
- HTTP helper supports `game:HttpGet`, `request`, `http_request`, and `syn.request`.
- Official icon bytes are cached using `writefile` + `getcustomasset`/`getsynasset`. If nested folder creation is unavailable or fails, cache retries at workspace root.
- Failure reason is returned from each stage and logged once per game via Jkrouzt's SupportedGames warning logger; placeholder hint changes to `Artwork unavailable`.
- Updated Dev6 artwork regression test and Dev3 timeout expectation.

## Validation
- `bash build.sh`: passed.
- `bash build.sh --check`: passed.
- `tests/supported_games_static.py`: passed.
- `tests/supported_games_dev3_static.py`: passed.
- `tests/supported_games_dev6_assets_static.py`: passed with Dev7 path assertions.
- `tests/patch_1_supported_game_icons_static.py`: passed.
- ZIP integrity: passed.

## Runtime boundary
Not tested in Roblox/Delta by the build environment. Dev7 now attempts the fallback stage previously skipped and logs actionable failure reasons. Successful rendering still depends on Delta's HTTP, `writefile`, custom-asset, Roblox thumbnail endpoint, and content-loader behavior.
