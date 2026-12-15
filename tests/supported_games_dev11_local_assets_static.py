from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
cap = (ROOT / "Core/Capabilities.luau").read_text()
resolver = (ROOT / "UI/AssetResolver.luau").read_text()
panel = (ROOT / "UI/SupportedGamesPanel.luau").read_text()
bootstrap = (ROOT / "Core/Bootstrap.luau").read_text()
data = (ROOT / "UI/SupportedGamesData.luau").read_text()
assert "SPECS.CustomAssets" in cap
assert '"CustomAssets"' in cap
assert 'f("getcustomasset") or f("getsynasset")' in cap
assert 'AssetResolver.Configure(capabilities)' in bootstrap
assert "function Resolver.Configure(capabilities)" in resolver
assert 'customAssetCapability:Invoke("Resolve", path)' in resolver
assert 'AssetResolver.Resolve("Games/" .. tostring(def.Slug) .. ".png")' in panel
assert 'Name = "GameCover"' in panel and 'ScaleType = Enum.ScaleType.Crop' in panel
assert "Roblox GameIcon" not in data
for p in (ROOT / "Assets/Games").glob("*.png"):
    assert p.stat().st_size > 1000, p.name
assert len(list((ROOT / "Assets/Games").glob("*.png"))) == 33
upcoming = (ROOT / "UI/UpcomingGamesData.luau").read_text()
assert upcoming.count('Status = "Upcoming"') == 24
assert "upcoming-naval-warfare" in upcoming
assert 'AssetResolver.Resolve("Games/" .. tostring(def.Slug) .. ".png")' in panel
print("Supported Games local custom-asset checks passed (9 supported + 24 upcoming covers)")
