from pathlib import Path
import hashlib
import zipfile
import re

ROOT = Path(__file__).resolve().parents[1]
MODULE = (ROOT / "Core" / "StyleChooser.luau").read_text(encoding="utf-8")
BUNDLE = (ROOT / "Jkrouzt.bundle.luau").read_text(encoding="utf-8")

# Hub module contract
assert MODULE.startswith("local ctx = ...")
assert "function StyleChooser.Run(config, state, capabilities, log, alive)" in MODULE
assert "API.Open({})" not in MODULE
assert "guiParent = parent" in MODULE
assert "force = true" in MODULE
assert "waitForHubIntro()" in MODULE

# Hub asset resolver integration and exact style/image mapping
for style, filename in (
    ("Modern", "style-modern.png"),
    ("Classic", "style-classic.png"),
    ("Mobile", "style-mobile.png"),
):
    assert f'{style} = "Previews/{filename}"' in MODULE
    asset = ROOT / "Assets" / "Previews" / filename
    assert asset.is_file() and asset.stat().st_size > 1000

# Hub state adapter keys and remember semantics
for key in (
    "settings.ui.style",
    "settings.ui.skipChooser",
    "settings.ui.selector.remember",
    "settings.ui.selector.anim",
):
    assert key in MODULE
assert 'state:Set("settings.ui.style", nil)' in MODULE

# Lifecycle and watchdog guards
assert "choiceDeadline = os.clock() + 45" in MODULE
assert "local outroDeadline = os.clock() + 6.5" in MODULE
assert "if not alive() then" in MODULE

# Bundled module must be the current source, not stale pre-integration code.
assert MODULE.strip() in BUNDLE
assert '["Core/StyleChooser"] = function(...)' in BUNDLE

# Rollback source must remain available.
assert (ROOT / "rollback" / "Core.StyleChooser.pre-selector-integration.luau").is_file()

print("OK  StyleChooser module contract and startup wiring")
print("OK  all three preview assets packaged and mapped")
print("OK  Hub state persistence + remember semantics")
print("OK  intro, 45s chooser timeout, 6.5s outro fallback")
print("OK  generated bundle contains current StyleChooser source")
print("OK  original chooser rollback retained")
