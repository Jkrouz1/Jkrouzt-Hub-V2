from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
src = (ROOT / "UI/SupportedGamesPanel.luau").read_text()
assert "local function shade(parent, transparency, z)" in src
assert 'Name = "ArtworkShade"' in src
assert "BackgroundTransparency = math.clamp" in src
assert "shade(card, kind ==" in src
assert "shade(hero, 0.8" in src
print("Supported Games native artwork shade regression passed")
