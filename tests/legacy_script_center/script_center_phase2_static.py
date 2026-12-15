from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
def read(p): return (ROOT / p).read_text()
nav = read('Core/Navigation.luau')
data = read('UI/ScriptCenterData.luau')
panel = read('UI/ScriptCenterPanel.luau')
assert 'core.script_center' in nav and 'Name = "Script Center"' in nav
assert all(name in panel for name in ['"Gallery"', '"Library"', '"Search Scripts"'])
assert all(name in data for name in ['"Admin"', '"GUI"', '"Hub"', '"FE"', '"FD"'])
assert 'scriptblox.com' in data and 'rscripts.net' not in data
assert 'https://scriptblox.com/api/script/search' in panel
assert 'Powered by ScriptBlox.com' in panel
assert 'SAFETY NOTICE' in panel and 'may contain unsafe, malicious, outdated, or incompatible code' in panel
assert 'Key={"key"' in panel
for field in ['verified', 'universal', 'patched', 'mode', 'sortBy', 'totalPages']:
    assert field in panel, field
for action in ['VIEW CODE', 'COPY', 'SAVE', 'RUN']:
    assert action in panel, action
assert 'scriptCenter.saved' in panel and 'SaveTarget' in panel and 'Save to:' in panel
assert 'jk.Security:Execute' in panel
assert 'Kind="source"' in panel
assert '  ·  Type: ' in panel  # guards the Luau metadata label
assert '  ·  "Type: "..price' not in panel  # malformed quote regression from Phase 2 build
assert 'No automatic execution' not in panel
for style in ['Modern', 'Classic', 'Mobile']:
    src = read(f'UI/Styles/{style}.luau')
    assert 'local ScriptCenterPanel = ctx.Require("UI/ScriptCenterPanel")' in src
    assert 'ScriptCenterPanel.Render' in src
print('Script Center Phase 2 static checks passed')
