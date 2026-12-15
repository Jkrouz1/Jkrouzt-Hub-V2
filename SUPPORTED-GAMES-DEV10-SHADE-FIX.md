# Supported Games Dev10 — Native Cover Rendering Fix

Base: Dev9 Native Artwork.

## Runtime issue
Delta reported `UI/SupportedGamesPanel:224: attempt to call a nil value` from `buildCard`. Line 224 called `shade(...)`, but the Dev9 module had no `shade` function definition. The same missing helper was also called by the detail hero renderer.

## Fix
- Added a local `shade(parent, transparency, z)` helper.
- It creates a full-size, non-interactive native Frame overlay with clamped BackgroundTransparency and the requested ZIndex.
- Existing native artwork, layouts, navigation, and data are preserved.
- No image loader or executor capability is reintroduced.

## Validation
- `bash build.sh`: passed.
- `bash build.sh --check`: passed.
- Static regression assertions: passed.
- Runtime test in Delta: pending.
