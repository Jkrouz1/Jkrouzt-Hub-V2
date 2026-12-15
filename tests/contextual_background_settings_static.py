#!/usr/bin/env python3
"""Static regression checks for the V2.24.5 applied-background settings layout."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
read = lambda rel: (ROOT / rel).read_text(encoding="utf-8")
panel = read("UI/EffectsPanel.luau")
policy = read("Core/EffectPolicy.luau")
theme_store = read("Core/ThemeStore.luau")
defaults = read("Config/Defaults.luau")

expected = {
    "Constellations": "ConstellationSettings",
    "Image": "ImageBackgroundSettings",
    "Space Dust": "SpaceDustSettings",
    "Star Fall": "StarFallSettings",
    "Wireframe": "WireframeSettings",
    "Topography": "TopographySettings",
    "Mosaic": "MosaicSettings",
    "Gloss": "GlossSettingsInfo",
}
checks = {}
checks["runtime release identity is 2.24.5"] = 'Version = "2.24.5"' in defaults
checks["ThemeStore default background is Constellations"] = 'Style = "Constellations"' in theme_store
checks["Policy fallback is Constellations"] = 'return "Constellations", "default"' in policy
checks["one shared resolver reads explicit selection and active theme"] = (
    'local function resolveActiveBackground(state, log)' in panel
    and 'ThemeStore.Resolve(state, log)' in panel
    and 'return Policy.ResolveBackgroundStyle(state, themeStyle)' in panel
)
checks["selector uses the same applied-background resolver"] = (
    'local function savedChoice()\n\t\treturn resolveActiveBackground(state, jk.Log)\n\tend' in panel
)
checks["settings heading identifies the applied background"] = (
    'Name = "ActiveBackgroundSettingsHeading"' in panel
    and 'tostring(activeLabel)' in panel
)
checks["all eight background styles have a dedicated builder"] = all(
    re.search(rf'settingsBuilders(?:\.{re.escape(style)}|\["{re.escape(style)}"\])\s*=\s*function\(\)', panel)
    for style in expected
)
checks["each style builder owns its matching single card"] = all(
    card in panel and panel.count(f'addCard("{card}"') == (0 if card == "GlossSettingsInfo" else 1)
    for card in expected.values()
)
checks["Gloss builder creates one guidance card"] = (
    'Name = "GlossSettingsInfo"' in panel
    and 'Theme Editor → Background Animation' in panel
)
checks["only the builder matching the applied style is invoked"] = (
    'local buildActiveSettings = settingsBuilders[activeBackground]' in panel
    and 'if buildActiveSettings then\n\t\tbuildActiveSettings()' in panel
    and panel.count('buildActiveSettings()') == 1
)
checks["unrelated card instances are not created through Visible toggles"] = (
    'card.Visible' not in panel and 'backgroundCard.Visible' not in panel
    and 'ConstellationSettings"' in panel and 'TopographySettings"' in panel
)
checks["pending preview stays separate from applied style"] = (
    'local pending = savedChoice()' in panel
    and 'pending = choice[1]' in panel
    and 'state:Set(Policy.Paths.background, pending)' in panel
)
checks["applying background regenerates the UI so the new card is rebuilt"] = (
    'state:Set(Policy.Paths.background, pending)\n\t\trefreshInterface()' in panel
)
checks["active label uses normalized policy labels"] = (
    'local activeLabel = Policy.BackgroundLabels[activeBackground] or activeBackground' in panel
)

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(("PASS" if ok else "FAIL") + "  " + name)
print(f"Contextual background settings checks: {len(checks)-len(failed)}/{len(checks)} passed")
raise SystemExit(1 if failed else 0)
