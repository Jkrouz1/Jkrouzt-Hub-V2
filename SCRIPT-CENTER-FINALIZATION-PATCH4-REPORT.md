# Script Center Curated Defaults — Finalization Patch 4

## Catalog and attribution
- Visible provenance is `DEFAULT FROM JKROUZT`; no personal-name provenance label is used.
- Jkrouzt Hub V1 remains the single Script Gallery entry.
- Library defaults remain in Admin, Hub, GUI, FE, and FD.
- YARHM uses the user-selected ScriptBlox raw endpoint and is attributed to Aetherion.
- Grab Knife creator attribution: mustardfoot & Tollonis.
- Sin Dragon Head creator attribution: CKBackup (Sugarie Saffron).
- FE Star Glitcher source is switched from the earlier repository URL to the supplied ScriptBlox source reference; uploader/creator attribution is White_hat.
- Spectrum Glitcher attribution: original Spectrum Glitcher by Lvnaware; original Star Glitcher concept credited to Birdmaid; modified by Jkrouzt.
- Obunga Jumpscare remains excluded.
- Existing seeded defaults receive metadata and thumbnail-path updates without overwriting user-edited title, folder, or source. The known old Star Glitcher source is migrated to the selected ScriptBlox endpoint.

## Thumbnail integration
- Added local thumbnails for Jkrouzt Hub V1, Infinite Yield, Sirius, Owl Hub, Delta Keyboard, Dex++, Cobalt, Dropkick, Emote GUI, Star Glitcher, Sin Dragon Head, and Grab Knife.
- Dropkick and Grab Knife thumbnails are cropped from the first generated contact sheet exactly as requested.
- Gallery card and Library saved-script rows/details resolve local thumbnails through the existing CustomAssets capability.
- Missing files or unsupported executor asset APIs fall back to existing geometric/code artwork.
- YARHM, UAI, and Spectrum Glitcher have no dedicated source image in the supplied asset set and remain on fallback artwork.

## Asset installation
Copy `Assets/ScriptCenterThumbnails/` into the executor asset location:
`Jkrouzt/Assets/ScriptCenterThumbnails/`
The path is documented in `Assets/ScriptCenterThumbnails/README.md`.

## Validation
- `bash build.sh`: passed.
- `bash build.sh --check`: passed; generated bundle matches source tree.
- `python3 tests/script_center_redesign_static.py`: 86/86 passed.
- Roblox/Delta runtime acceptance has not been executed in this environment. Local image rendering still depends on Delta exposing CustomAssets and the files being installed at the documented path.
