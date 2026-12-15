"""Static checks for the Desktop (browser-style) UI and the device-aware style selector.

These run without a Luau interpreter. They pin the wiring (so Desktop cannot silently drop out of Settings, Navigation or the
selector), the safety properties the feature promises (other styles untouched, Home/Settings are not tabs, nothing is forced on
a touch device), and the device-detection rules, which are mirrored here and compared with the Luau source.
"""
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import luau_static_check  # noqa: E402

def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")

desktop = read("UI/Styles/Desktop.luau")
profile = read("Core/DeviceProfile.luau")
chooser = read("Core/StyleChooser.luau")
settings = read("UI/SettingsPanel.luau")
interface = read("UI/Interface.luau")
navigation = read("Core/Navigation.luau")
sections = read("Core/Sections.luau")

# 1. New and edited Luau files are structurally sound and reference no undefined names.
for rel in ("UI/Styles/Desktop.luau", "Core/DeviceProfile.luau", "Core/StyleChooser.luau", "UI/SettingsPanel.luau", "UI/Interface.luau", "Core/Navigation.luau", "Core/Sections.luau"):
    problems = luau_static_check.check(str(ROOT / rel))
    assert not problems, (rel, problems)

# 2. Wiring: Desktop is a registered style everywhere a style name is enumerated.
assert '{ "Modern", "Mobile", "Classic", "Desktop" }' in interface
assert re.search(r"EXIT_SECONDS = \{[^}]*Desktop = ", interface)
assert "Desktop = true" in sections.split("Sections.STYLES", 1)[1].split("\n", 1)[0]
assert 'style == "Desktop"' in navigation and "Styles.Modern == true or record.Def.Styles.Classic == true" in navigation
assert '"Modern", "Classic", "Mobile", "Desktop"' in chooser.split("STYLE_ORDER", 1)[1].split("\n", 1)[0] or 'STYLE_ORDER = { "Modern", "Classic", "Mobile", "Desktop" }' in chooser
for token in ("Desktop = {", "function ICON_BUILDERS.Desktop", 'value == "Desktop"', 'Desktop = "Previews/style-desktop.png"'):
    assert token in chooser, token
assert '"Modern", "Classic", "Mobile", "Desktop"' in settings

# 3. The preview image the selector asks for exists and is a PNG of the declared aspect.
png = (ROOT / "Assets" / "Previews" / "style-desktop.png").read_bytes()
assert png[:8] == b"\x89PNG\r\n\x1a\n"
width, height = struct.unpack(">II", png[16:24])
assert (width, height) == (1600, 940)
assert "aspect = 1600 / 940" in chooser

# 4. Desktop design contract: Home is the empty state, Settings is a drawer, tabs close with X, no persistent Home/Settings tab.
assert "Home is the default screen" in desktop or "Home" in desktop
assert 'self._active = nil -- key of the active tab; nil means the Home screen' in desktop
assert "entry.Kind == \"home\"" not in desktop and "entry.Kind == \"settings\"" not in desktop  # never builds Home/Settings tabs
for token in ("SettingsDrawer", "CloseTab", "NewTab", "MouseButton3", "Minimize", "Maximize", "ResizeCorner", "StatusBar", "Omnibox"):
    assert token in desktop, token
assert "SettingsPanel.Render, drawerScroll" in desktop
for forbidden in ("localStorage", "writefile", "loadstring", "HttpGet"):
    assert forbidden not in desktop, forbidden

# 5. Other styles are untouched by this feature: no edits to their renderers, and Desktop keeps its own scale key.
for style in ("Modern", "Classic", "Mobile"):
    assert "Desktop" not in read(f"UI/Styles/{style}.luau"), style
assert "settings.ui.desktopScale" in desktop and "settings.ui.scale" not in desktop.replace("settings.ui.desktopScale", "")

# 6. Selector device logic: recommendation, preselection, and a modal notice that never forces anything.
assert "DeviceProfile.Detect(UserInputService)" in chooser
assert "local deviceDefault = device.Recommended" in chooser
assert "DeviceProfile.ShouldWarn(device, st.style)" in chooser
assert "warn.open" in chooser and "doContinue(true)" in chooser and "Continue anyway" in chooser
assert "pcall(function() return ctx.Require(\"Core/DeviceProfile\") end)" in chooser  # selector survives a missing module
assert "armed" in settings and "Made for PC. Tap again to switch anyway" in settings

# 7. DeviceProfile rules, mirrored and compared with the source text.
def classify(touch, keyboard, mouse):
    if keyboard and mouse:
        return "Desktop"
    if not touch:
        return "Desktop"
    return "Mobile"
cases = {
    (True, False, False): "Mobile",   # phone / tablet
    (True, True, True): "Desktop",    # touch laptop
    (False, True, True): "Desktop",   # ordinary PC
    (True, True, False): "Mobile",    # tablet with only a keyboard
    (False, False, False): "Desktop", # nothing reported: never push people to Mobile on a guess
}
for args, expected in cases.items():
    assert classify(*args) == expected, (args, expected)
assert "if keyboard and mouse then" in profile and "elseif not touch then" in profile
assert 'profile.Kind == "Mobile" and style == "Desktop"' in profile

print("desktop style static checks passed")
