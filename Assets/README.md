# Jkrouzt Hub V2 — Runtime Assets

This directory contains the local asset set used by the Jkrouzt runtime. Intro frames are packaged locally and are not downloaded at runtime.

## Structure

- `Branding/` — transparent master logo exports and variants.
- `Icons/SVG/` — editable icon source artwork.
- `Icons/PNG/` — transparent raster icons for ImageLabel use.
- `UI/Backgrounds/` — background textures used by Image Background.
- `UI/Panels/` — panel frames and dividers.
- `UI/Loading/` — loading indicators.
- `UI/Effects/` — glow, fade, panel mesh, slash, vignette, and scanline overlays.
- `IntroFrames/` — all 88 PNG frames used by the intro player.

## Runtime usage

Modern, Classic, and Mobile use the local asset resolver for packaged panel textures, brand marks, and icons. Missing executor asset APIs fall back to text labels and plain panels where supported. The intro player resolves `Jkrouzt/Assets/IntroFrames/frame_001.png` through `frame_088.png` with `getcustomasset()`.

## Script Center thumbnails

`ScriptCenterThumbnails/` contains the owner-supplied local artwork used by curated Script Gallery and Library entries.
The runtime resolves these files through the executor CustomAssets capability using paths under
`Jkrouzt/Assets/ScriptCenterThumbnails/`. Keep the folder name and filenames unchanged when installing the
asset pack. If the executor cannot resolve local assets, the UI falls back to its built-in artwork/icon.
