"""Dev5 (repaired in Dev13): game covers = packaged local PNG on top of a native geometric fallback."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
panel = (ROOT / "UI/SupportedGamesPanel.luau").read_text()
slugs = ["mm2", "the-intruder", "break-in", "break-in-2", "brookhaven", "blocks-n-props", "build-a-boat", "hide-and-seek-extreme", "satkia"]
for slug in slugs:
    assert f'["{slug}"]' in panel or slug in panel, slug
    assert (ROOT / "Assets/Games" / f"{slug}.png").is_file(), f"packaged cover missing for {slug}"
assert "COVER_PALETTES" in panel and "BackgroundTransparency" in panel
# Current architecture: a local PNG ImageLabel over the native cover; it hides itself when the asset cannot be resolved.
assert 'create("ImageLabel", {' in panel and 'Name = "GameCover"' in panel
assert 'AssetResolver.Resolve("Games/" .. tostring(def.Slug) .. ".png")' in panel
assert "cover.Visible = false" in panel
# Still no remote artwork.
assert "rbxthumb" not in panel and "HttpGet" not in panel
print("Supported Games cover regression passed (local PNG over native fallback)")
