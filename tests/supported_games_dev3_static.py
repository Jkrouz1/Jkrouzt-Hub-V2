from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def read(p): return (ROOT/p).read_text()
panel=read("UI/SupportedGamesPanel.luau")
for style in ("Classic","Modern"):
    src=read(f"UI/Styles/{style}.luau")
    assert "local renderCurrent" in src and "renderCurrent = function()" in src
    assert "search.Text = \"\"" in src and "renderCurrent(); updateNav()" in src
assert "local function artwork(" in panel
assert 'local AssetResolver = ctx.Require("UI/AssetResolver")' in panel
assert 'Name = "GameCover"' in panel and "ImageLabel" in panel
assert "COVER_PALETTES" in panel and "UIGradient" in panel
assert 'AssetResolver.Resolve("Games/" .. tostring(def.Slug) .. ".png")' in panel
assert "local function shade(" in panel
print("Supported Games navigation and local-image renderer checks passed")
