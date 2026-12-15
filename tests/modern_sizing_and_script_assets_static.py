from pathlib import Path

root = Path(__file__).resolve().parents[1]
modern = (root / "UI/Styles/Modern.luau").read_text()
catalog = (root / "UI/ScriptCenterData.luau").read_text()

checks = [
    ("Modern max-sizing setting persists", 'settings.ui.modernMaxSizing' in modern),
    ("default sizing cap remains 108%", 'self._maxSizingUnlocked and 1.35 or 1.08' in modern),
    ("extended scale reaches 135%", 'self._maxSizingUnlocked and 135 or 108' in modern),
    ("extended surface width cap is 900", 'self._maxSizingUnlocked and 900 or 660' in modern),
    ("extended dock width cap is 840", 'self._maxSizingUnlocked and 840 or 620' in modern),
    ("extended surface height cap is 560", 'self._maxSizingUnlocked and 560 or 418' in modern),
    ("unlock control is present", 'Name = "ModernMaxSizingToggle"' in modern),
    ("YARHM thumbnail mapped", 'Title = "YARHM"' in catalog and 'ScriptCenterThumbnails/yarhm.png' in catalog),
    ("UAI thumbnail mapped", 'Title = "UAI"' in catalog and 'ScriptCenterThumbnails/uai.png' in catalog),
    ("Spectrum Glitcher thumbnail mapped", 'Title = "Spectrum Glitcher (Modified)"' in catalog and 'ScriptCenterThumbnails/spectrum_glitcher.png' in catalog),
    ("Grab Knife creator corrected", 'Creator = "mustardfoot & Tollonis"' in catalog),
    ("Sin Dragon Head creator corrected", 'Creator = "CKBackup (Sugarie Saffron)"' in catalog),
]
failed = 0
for label, ok in checks:
    print(("PASS" if ok else "FAIL"), label)
    failed += not ok
print(f"Modern sizing + thumbnail patch: {len(checks)-failed}/{len(checks)} passed")
raise SystemExit(1 if failed else 0)
