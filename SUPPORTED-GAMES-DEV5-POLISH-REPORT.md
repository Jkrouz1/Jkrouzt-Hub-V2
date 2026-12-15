# Supported Games Dev5 - Polish Report

Base: Dev4 Navigation and Artwork Fix

## Changes
- Replaced packaged covers with the supplied PNG set (matched to games by content), resized to 640x360 PNG.
- Removed the unused JPG duplicates; AssetResolver only loads PNG.
- SupportedGamesPanel: IsLoaded listener cleanup, PNG-only placeholder hint, clearer footer text.
- Docs/tests updated; bundle rebuilt.

## Validation
- `bash build.sh` and `bash build.sh --check`: see run output.
- All `tests/*_static.py` pass.

## Not verified
Roblox/Delta runtime: image loading depends on executor filesystem access; the Roblox thumbnail fallback and placeholder remain in place.
