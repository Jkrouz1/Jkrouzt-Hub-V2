# Supported Games Dev8

Base: Dev7 Artwork Fallback Fix.

## Why the placeholder stayed
1. `rbxthumb://type=GameIcon` was requested at 420x420; Roblox serves GameIcon only at 150/256/512, so the image never loaded (Home uses a valid size, which is why it worked there).
2. The bundle ships source only, so the packaged PNGs are normally not on the executor.

## Changes
- Thumbnail size corrected to 512x512.
- Embedded base64 covers + `AssetResolver.ResolveEmbedded` (writefile + getcustomasset).
- Teleport/GO/Destinations removed from `UI/SupportedGamesPanel.luau`.
- `SupportedGamesData` still lists `Destinations`; nothing reads them now.

## Runtime boundary
Not run in Roblox/Delta. If covers still fail, the console prints one `artwork failed ... reason` line per game.
