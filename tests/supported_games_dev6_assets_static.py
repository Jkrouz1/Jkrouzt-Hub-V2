"""Dev6 (repaired in Dev13): the artwork pipeline resolves packaged PNGs locally; nothing is downloaded."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
panel = (ROOT / "UI/SupportedGamesPanel.luau").read_text()
resolver = (ROOT / "UI/AssetResolver.luau").read_text()
assert "local function artwork(" in panel and "COVER_PALETTES" in panel
assert 'local AssetResolver = ctx.Require("UI/AssetResolver")' in panel
assert "AssetResolver.Resolve(" in panel
assert "ResolveGameThumbnail" not in panel and "rbxthumb://" not in panel
# Resolver: custom-asset bridge over local files, with an existence check and a negative cache; remote URLs rejected.
assert "getcustomasset/getsynasset" in resolver
assert "function Resolver.Resolve(relativePath)" in resolver
assert '"Jkrouzt/Assets/" .. relativePath' in resolver
assert "cache[relativePath] = false" in resolver
assert "Remote URLs are intentionally rejected" in resolver
assert "HttpGet" not in resolver and "rbxthumb" not in resolver
# Native decoration remains as the fallback layer.
assert "UIGradient" in panel and "DiagonalAccent" in panel and "GlowLarge" in panel and "AccentOrb" in panel
print("Supported Games local-asset pipeline checks passed")
