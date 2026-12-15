from pathlib import Path

root = Path(__file__).resolve().parents[1]
panel = (root / "UI" / "ScriptCenterPanel.luau").read_text(encoding="utf-8")

checks = {
    "entrance is default route": 'Route = nil' in panel,
    "three destinations exist": all(x in panel for x in ['"Script Gallery"', '"Script Library"', '"Script Search"']),
    "old tab strip removed": 'ScriptCenterTabs' not in panel and 'local tabs=' not in panel,
    "section back header exists": 'ScriptCenterBackHeader' in panel,
    "navigation stack exists": 'Navigation = {}' in panel and 'table.insert(session.Navigation' in panel,
    "back pops nested route": 'table.remove(session.Navigation)' in panel,
    "gallery route preserved": 'renderGallery(body,T)' in panel,
    "library route preserved": 'renderLibrary(body,T,jk,opts)' in panel,
    "search route preserved": 'renderSearch(body,T,jk,opts)' in panel,
    "geometric native artwork": 'Name="Artwork"' in panel and 'Rotation=45' in panel,
    "responsive entrance layout": 'local compact=width<680' in panel,
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(("PASS" if ok else "FAIL") + " " + name)
if failed:
    raise SystemExit(1)
print(f"Script Center Stage 1 navigation checks passed ({len(checks)}/{len(checks)}).")
