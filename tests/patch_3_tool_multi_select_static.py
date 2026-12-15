#!/usr/bin/env python3
"""Patch 3 regression checks updated for M1's instance-identity selection model."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
feature = (ROOT / "Features/Universal/ToolUtilities.luau").read_text(encoding="utf-8")
core = (ROOT / "Core/ToolUtilities.luau").read_text(encoding="utf-8")
controls = (ROOT / "UI/Controls.luau").read_text(encoding="utf-8")
components = (ROOT / "UI/Components.luau").read_text(encoding="utf-8")
checks = {
    "Tool selection remains a persistent Checklist": 'Control = "Checklist"' in feature and 'StatePath = "settings.tools.selectedTools"' in feature,
    "Checklist retains built-in Select All and None": 'SelectAll = true' in feature and 'chip("ALL"' in components and 'chip("NONE"' in components,
    "selection values use unique session Tool instance IDs": 'Value = entry.Id' in feature and 'entry.Name, entry.Location, entry.Id' in feature,
    "legacy name-keyed selection migration remains available": 'selected[tool.Name] == true' in feature and 'byName[name]' in feature,
    "selected Tool instances are resolved from the live registry": 'selectedToolEntries()' in feature and 'registry:GetToolById' in feature,
    "selected Tools run through the shared operation engine": 'operationEngine:Run(entries, actions, runOptions)' in feature and 'sequence(names, "Selected Tool activation")' in feature,
    "selected setups can be saved separately": 'saveSelectedSetup' in feature and 'SAVE SELECTED' in feature and 'saveSetup(names)' in feature,
    "loading a setup restores instance-ID checklist selection": 'selected[entry.Id] = true' in feature and 'State:Set("settings.tools.selectedTools", selected)' in feature,
    "refresh prunes selections for missing Tool instances": 'if checked == true and byId[key] then cleaned[key] = true end' in feature,
    "refresh updates the live checklist through its SetItems handle": 'OnReady = function(handle) inventoryChecklistHandle = handle end' in feature and 'inventoryChecklistHandle.SetItems(toolOptions())' in feature,
    "Equip All is implemented as sequential, bounded equipment": 'EQUIP ALL SEQUENTIALLY' in feature and 'local function equipAllSequential()' in feature,
    "old one-equipped-Tool warning is not displayed": 'one equipped Tool per Humanoid' not in feature and 'One Tool can be equipped at a time' not in feature,
    "single Tool selector uses unique identity with legacy fallback": 'StatePath = "settings.tools.selectedToolId"' in feature and 'settings.tools.selectedTool' in feature,
    "existing best-effort inventory activation remains available": 'ACTIVATE ALL (BEST EFFORT)' in feature and 'Tools.ActivateAll(player())' in feature,
    "selection state is initialized safely": 'state:Get("settings.tools.selectedTools") == nil' in feature and 'state:Set("settings.tools.selectedTools", {})' in feature,
    "Checklist control writes table values into State": 'Controls.Register("Checklist"' in controls and 'c.Write(values)' in controls,
    "Core retains bounded legacy helpers": 'MAX_BATCH = 20' in core and 'function ToolUtilities.EquipAll(player)' in core,
}
for name, passed in checks.items(): print(("PASS" if passed else "FAIL") + "  " + name)
print(f"{sum(checks.values())}/{len(checks)} Patch 3 assertions passed")
raise SystemExit(0 if all(checks.values()) else 1)
