"""Dev9 (repaired in Dev13): native geometric artwork stays complete as the fallback beneath the packaged PNG."""
from pathlib import Path
import re
ROOT = Path(__file__).resolve().parents[1]
panel = (ROOT / "UI/SupportedGamesPanel.luau").read_text()
data = (ROOT / "UI/SupportedGamesData.luau").read_text()
slugs = ["mm2", "the-intruder", "break-in", "break-in-2", "brookhaven", "blocks-n-props", "build-a-boat", "hide-and-seek-extreme", "satkia"]
assert "COVER_PALETTES" in panel and "local function artwork(" in panel
assert "UIGradient" in panel and "DiagonalAccent" in panel
assert "GlowLarge" in panel and "GlowSmall" in panel and "AccentOrb" in panel
for slug in slugs: assert f'["{slug}"]' in panel, f"no native palette for {slug}"
# Native layers are drawn after the cover frame is created but the PNG sits above them (ZIndex z + 5) and can be hidden.
assert "ZIndex = z + 5" in panel and "cover.Visible = false" in panel
# Never any remote or streamed image sources.
assert "rbxthumb://" not in panel and "HttpGet" not in panel and "Image.IsLoaded" not in panel and "ResolveEmbedded" not in panel
# Every pack has exactly one status from the shared vocabulary.
statuses = re.findall(r'Status = "(\w+)"', data)
assert len(statuses) == 9, statuses
assert set(statuses) <= {"Working", "Testing", "Patched", "Outdated", "Upcoming"}, statuses
print("Dev9 native fallback artwork checks passed for all 9 games")
