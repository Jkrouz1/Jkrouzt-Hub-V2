from pathlib import Path
import re
ROOT = Path(__file__).resolve().parents[1]
def read(path): return (ROOT / path).read_text()
IDS = [66654135, 3109731140, 1318971886, 4807308814, 1686885941, 905198065, 210851291, 93740418, 73754455]
nav = read("Core/Navigation.luau")
assert 'core.supported_games' in nav and 'Name = "Supported Games"' in nav
assert 'GROUP_RANK.home + 1' in nav
data = read("UI/SupportedGamesData.luau")
panel = read("UI/SupportedGamesPanel.luau")
for game_id in IDS: assert f"Id = {game_id}," in data
# Working: MM2, Brookhaven, Build A Boat, SATKIA, The Intruder, Break In, Break In 2, Hide and Seek Extreme, Blocks n' Props.
assert data.count('Status = "Working"') == len(IDS)
assert data.count('Status = "Testing"') == 0
assert 'Status = "Working", StatusDetail = "Complete"' in data
for place in [8073154099,4620170611,13864667823,13864661000,14775231477,2537430692,155382109]:
    assert str(place) in data
for gone in ["TeleportAsync","QuickTeleport","TAP AGAIN","rbxthumb://"]:
    assert gone not in panel, f"obsolete/unsupported mechanism remains: {gone}"
for token in ['"Grid"','"Showcase"','"List"',"UIGridLayout","buildDetail","COVER_PALETTES","DiagonalAccent","GlowLarge","Media","pcall(mount"]:
    assert token in panel, f"panel missing {token}"
slugs=re.findall(r'Slug = "([^"]+)"',data)
assert len(slugs)==len(IDS)
for style in ["Modern","Classic","Mobile"]:
    assert 'SupportedGamesPanel.Render(content, jk, T, {' in read(f"UI/Styles/{style}.luau")
assert 'opts.Navigate("Supported Games")' in read("UI/HomeDashboard.luau")
assert 'local renderCurrent' in read("UI/Styles/Modern.luau")
assert 'local renderCurrent' in read("UI/Styles/Classic.luau")
print("Supported Games static checks passed")
