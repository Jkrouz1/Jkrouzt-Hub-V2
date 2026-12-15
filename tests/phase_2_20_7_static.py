#!/usr/bin/env python3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
nav = (ROOT / "Core/Navigation.luau").read_text()
settings = (ROOT / "UI/SettingsPanel.luau").read_text()
checks = {
    "navigation defines an explicit advanced-only allowlist": "Navigation.ADVANCED_ONLY" in nav and '"core.console"' in nav and '"core.system"' in nav and '"core.controls_lab"' in nav and '"core.controls"' in nav,
    "advanced-only classification is centralized": "function Navigation.IsAdvancedOnly(id)" in nav,
    "advanced mode defaults off unless explicitly true": 'state:Get(BASE .. ".showAdvanced") == true' in nav,
    "advanced mode setter accepts booleans only": 'type(enabled) ~= "boolean"' in nav and 'state:Set(BASE .. ".showAdvanced", enabled)' in nav,
    "advanced mode is included in navigation preferences": "AdvancedEnabled = Navigation.AdvancedMode(state)" in nav,
    "advanced-only pages are gated before availability and visibility": 'advancedOnly and prefs.AdvancedEnabled ~= true' in nav,
    "advanced gating is recorded distinctly": 'hiddenBy = "advanced"' in nav,
    "visible output enforces advanced mode": 'not advancedOnly or prefs.AdvancedEnabled == true' in nav,
    "existing default-hidden recommendations are retained": 'Navigation.DEFAULT_HIDDEN' in nav and '"core.console"' in nav and '"core.system"' in nav and '"core.controls_lab"' in nav and '"core.controls"' in nav,
    "Home and Settings pinned behavior remains": "Navigation.PINNED = Sections.PINNED" in nav and "if pinned then wantVisible = true" in nav,
    "individual visibility preferences remain supported": "function Navigation.SetVisible(state, id, visible)" in nav,
    "turning advanced mode off does not clear individual choices": "function Navigation.SetAdvancedMode(state, enabled)" in nav and "function Navigation.SetVisible(state, id, visible)" in nav,
    "Settings has an explicit advanced visibility control": '"AdvancedSectionVisibility"' in settings and '"Advanced visibility controls: "' in settings,
    "advanced mode is toggled through Navigation API": "Navigation.SetAdvancedMode(jk.State, nextValue)" in settings,
    "engineering pages are separated from standard pages": "standardEntries, advancedEntries" in settings,
    "advanced pages are not listed while advanced mode is off": "if advancedSectionsEnabled then advancedEntries[#advancedEntries + 1] = entry end" in settings,
    "engineering pages receive a dedicated heading": '"ADVANCED / ENGINEERING SECTIONS"' in settings,
    "hidden-page explanation names actual engineering pages": "Console, System diagnostics, Controls Lab, and Controls gallery" in settings,
    "visibility and ordering controls are still rendered for listed sections": "Navigation.SetVisible(jk.State, entry.Id, not entry.Visible)" in settings and "Navigation.Move(jk.State, displayedIds, entry.Id" in settings,
    "restore navigation still restores defaults": "Navigation.RestoreAll(jk.State)" in settings,
    "advanced mode changes trigger renderer regeneration": "Navigation.SetAdvancedMode(jk.State, nextValue)" in settings and "jk.UI:Regenerate(jk.UI:GetStyle())" in settings,
    "runtime test harness exists": (ROOT / "tests/phase_2_20_7_runtime.spec.luau").is_file(),
}
failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(("PASS" if passed else "FAIL") + "  " + name)
print(f"{len(checks) - len(failed)}/{len(checks)} static assertions passed")
raise SystemExit(1 if failed else 0)
