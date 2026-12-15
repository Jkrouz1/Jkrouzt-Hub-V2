from pathlib import Path
root = Path(__file__).resolve().parents[1]
panel = (root / "UI" / "ScriptCenterPanel.luau").read_text(encoding="utf-8")
checks = {
    "library presentation state defaults to grid": 'LibraryView = "Grid"' in panel,
    "three presentation modes are present": all(x in panel for x in ['"Grid"','"Scroll"','"Switcher"']),
    "grid folder presentation exists": "LibraryFolderGrid" in panel,
    "responsive folder grid exists": "local cols=width<360 and 1" in panel,
    "vertical scroll presentation exists": 'session.LibraryView=="Scroll"' in panel,
    "horizontal switcher presentation exists": 'session.LibraryView=="Switcher"' in panel,
    "switcher has previous and next controls": 'session.LibrarySlide' in panel and 'OPEN SELECTED FOLDER' in panel,
    "folders derive counts from saved entries": "countFor(id)" in panel and "item.Category" in panel,
    "nested folder route is pushed": 'Panel.PushRoute("LibraryFolder:"..id)' in panel,
    "folder route is rendered": 'string.sub(session.Route,1,14)=="LibraryFolder:"' in panel,
    "saved entries show provenance": '"BUILT-IN" or "USER-ADDED"' in panel,
    "saved script categories remain data driven": "Data.Library" in panel,
}
failed=[name for name,ok in checks.items() if not ok]
for name,ok in checks.items(): print(("PASS " if ok else "FAIL ")+name)
if failed: raise SystemExit(1)
print(f"Script Center Stage 3 Library checks passed ({len(checks)}/{len(checks)}).")
