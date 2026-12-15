# Supported Games Dev11 — Local Custom Asset Artwork

Base: Dev10 Shade Fix.

## Intended loading mechanism
Supported Games now uses the PNG files already packaged under `Assets/Games/<Slug>.png` and resolves them with the executor's `getcustomasset(path)` or `getsynasset(path)` API. It does not request Roblox thumbnails or download artwork.

## Architecture
- Added a dedicated `CustomAssets` capability in `Core/Capabilities.luau`.
- Capability probes `getcustomasset` first and `getsynasset` as an alias; `isfile` is optional.
- `Core/Bootstrap.luau` injects the capability into `UI/AssetResolver`.
- `AssetResolver.Resolve("Games/<slug>.png")` tries `Jkrouzt/Assets/<relative>`, `Assets/<relative>`, then the direct relative path.
- `SupportedGamesPanel` creates a native `ImageLabel` using the returned custom-asset URI.
- Existing native geometric artwork remains underneath and serves as the fallback if the file or API is unavailable.
- Removed the previous Roblox thumbnail download/embedded-cover route from the resolver.

## Installation requirement
The ZIP must be extracted as a workspace folder named `Jkrouzt`, preserving `Jkrouzt/Assets/Games/*.png`. Loading only `Jkrouzt.bundle.luau` does not install image files; the generated Luau bundle contains source modules, not binary assets.

## Validation
Source build and static regression checks are run for Dev11. Actual rendering still requires Delta runtime verification.


## Delta runtime verification (user-provided evidence)

The user tested this build in Delta and supplied a screenshot plus startup log.

Observed:
- Actual local game-cover PNGs rendered in the Supported Games page (Escape Running Head, Murder Mystery 2, and additional visible catalog covers).
- Startup capability list included `CustomAssets`.
- No thumbnail-fetch warnings appeared in the supplied startup log.
- No `SupportedGamesPanel` render errors or startup errors appeared in the supplied log.

Conclusion: the local custom-asset artwork path is verified in the user's Delta environment for the tested catalog view. This does not validate every game-pack feature or justify changing their `Testing` compatibility statuses. Those remain unchanged pending gameplay validation.
