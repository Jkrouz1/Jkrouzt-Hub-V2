# Supported Games Dev6 — Artwork Pipeline Completion

Base: Claude-upgraded Supported Games Dev5 Polish archive.

## Diagnosis
The PNGs were present in the ZIP, but the generated Luau bundle embeds source modules only. It does not extract `Assets/Games/*.png` into the executor's local filesystem. `AssetResolver.Resolve` can therefore return a custom-asset URI for a path that is not actually installed when `isfile` is unavailable or inconclusive. The UI then waits on an image that never becomes loaded.

## Changes
- Kept the existing Dev5 layout, navigation, card, and teleport refinements.
- Added `AssetResolver.ResolveGameThumbnail(universeId)`.
- It queries Roblox's official `thumbnails.roblox.com` game-icon endpoint, reads the returned image URL, downloads the PNG bytes, writes them under `Jkrouzt/Assets/Games/<UniverseId>-gameicon.png`, and converts that local file to a custom asset URI.
- Added safe checks for executor `writefile`, `makefolder`, `getcustomasset`/`getsynasset`, HTTP, JSON decode, and file output. All failures are protected and return nil.
- Artwork fallback chain is now: packaged local PNG if actually loadable -> `rbxthumb` Universe GameIcon -> downloaded official thumbnail cached as local PNG -> existing visible placeholder.
- The asynchronous download does not replace an image if the `rbxthumb` already loaded or the card was removed.
- Kept all 10 bundled PNG covers; they remain useful when the source folder is installed with its Assets directory.

## Validation
- `bash build.sh`: passed.
- `bash build.sh --check`: passed.
- `tests/supported_games_static.py`: passed.
- `tests/supported_games_dev3_static.py`: passed.
- `tests/supported_games_dev6_assets_static.py`: passed.
- `tests/patch_1_supported_game_icons_static.py`: passed.
- ZIP integrity: passed.

## Runtime limitations
No Roblox/Delta runtime was available in this build environment. The thumbnail API download path requires executor HTTP access, `writefile`, `makefolder`, and a custom-asset API. If those are unavailable, the UI deliberately retains its placeholder rather than showing a broken or empty image.
