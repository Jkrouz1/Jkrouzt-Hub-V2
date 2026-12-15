from pathlib import Path
import re
ROOT = Path(__file__).resolve().parents[1]
data = (ROOT / "UI/UpcomingGamesData.luau").read_text()
panel = (ROOT / "UI/SupportedGamesPanel.luau").read_text()
generator = (ROOT / "tools/generate_game_covers.py").read_text()
entries = re.findall(r'\{ Slug = "([^"]+)", Title = "(.*?)", Status = "Upcoming" \}', data)
assert len(entries) == 24, len(entries)
assert len({slug for slug, _ in entries}) == 24
for slug, title in entries:
    assert (ROOT / "Assets/Games" / f"{slug}.png").is_file(), (title, slug)
    assert f'"{slug}"' in generator, slug
for title in ["Barry's Prison", "Escape The Carnival of Terror Obby!", "Great School Breakout!", "Naval Warfare", "Camper Van"]:
    assert title in data
assert 'local UpcomingData = ctx.Require("UI/UpcomingGamesData")' in panel
assert 'Name = "Filter_" .. name' in panel
assert 'filter == "All" or filter == "Upcoming"' in panel
assert 'string.upper(normalizeStatus(def.Status))' in panel
assert 'function Panel.UpcomingCatalog() return UpcomingData.Games end' in panel
print("Upcoming Games catalog static checks passed (24 entries, 24 artwork files)")
