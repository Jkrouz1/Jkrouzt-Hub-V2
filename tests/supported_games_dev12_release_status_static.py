"""Dev12 (repaired in Dev13): release status. Nothing is blanket-labelled Stable; each game carries its own recorded status."""
from pathlib import Path
import re
ROOT = Path(__file__).resolve().parents[1]
data = (ROOT / "UI/SupportedGamesData.luau").read_text()
panel = (ROOT / "UI/SupportedGamesPanel.luau").read_text()
readme = (ROOT / "README.md").read_text()
# No blanket catalog-wide Stable claim.
assert "CatalogStatus" not in data and "ArtworkStatus" not in data
# Status vocabulary, aliases and the filter that exposes them.
for status in ["Working", "Testing", "Upcoming", "Patched", "Outdated"]:
    assert f'"{status}"' in panel, status
for alias in ['Stable = "Working"', 'Complete = "Working"', 'Planned = "Upcoming"', 'Unsupported = "Outdated"']:
    assert alias in panel, alias
assert "local function normalizeStatus(" in panel and "local function statusLabel(" in panel
assert 'Name = "Filter_" .. name' in panel
# Per-game recorded status: Working only for the packs the maintainer has signed off; the rest stay Testing.
statuses = dict(re.findall(r'Id = (\d+),.*?\n\s+Status = "(\w+)"', data, re.S))
working = {"66654135", "1686885941", "210851291", "73754455", "3109731140", "1318971886", "4807308814", "93740418", "905198065"}
assert {i for i, s in statuses.items() if s == "Working"} == working, statuses
assert all(s == "Testing" for i, s in statuses.items() if i not in working), statuses
for game_id in ["66654135", "1686885941", "210851291", "73754455"]:
    entry = data[data.index(f"Id = {game_id},"): ]
    assert 'Status = "Working", StatusDetail = "Complete"' in entry.split('    },', 1)[0], game_id
# README states the conservative meaning of the labels.
assert "**Testing**" in readme and "**Working**" in readme
assert "not a guarantee that every feature" in readme
print("Supported Games Dev12/Dev13 release-status checks passed")
