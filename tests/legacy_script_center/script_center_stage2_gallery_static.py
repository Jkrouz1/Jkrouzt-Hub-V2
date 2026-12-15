from pathlib import Path

root = Path(__file__).resolve().parents[1]
panel = (root / "UI" / "ScriptCenterPanel.luau").read_text(encoding="utf-8")
data = (root / "UI" / "ScriptCenterData.luau").read_text(encoding="utf-8")

checks = {
    "gallery has dedicated grid renderer": "ScriptGalleryGrid" in panel,
    "four columns on wide layouts": "local columns=4" in panel,
    "responsive three-column breakpoint": "width<820 then columns=3" in panel,
    "responsive two-column breakpoint": "width<570 then columns=2" in panel,
    "compact one-column breakpoint": "width<360 then columns=1" in panel,
    "square cell dimensions": "UDim2.fromOffset(cell,cell)" in panel,
    "geometric artwork fallback": "GeometricArtwork" in panel and "Rotation=45" in panel,
    "built-in and user-added distinction": '"BUILT-IN"' in panel and '"USER-ADDED"' in panel,
    "gallery data remains owner-curated": "Owner-curated entries only" in data,
    "gallery remains source-review gated": "reviewed" in data.lower(),
    "empty state does not fabricate scripts": "GalleryEmptyState" in panel and "CURATION IN PROGRESS" in panel,
    "gallery still uses existing route": "renderGallery(body,T)" in panel,
}
failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(("PASS " if ok else "FAIL ") + name)
if failed:
    raise SystemExit(1)
print(f"Script Center Stage 2 Gallery checks passed ({len(checks)}/{len(checks)}).")
