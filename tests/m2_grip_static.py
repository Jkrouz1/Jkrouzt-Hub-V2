#!/usr/bin/env python3
"""Static contract checks for M2 per-instance Grip customization."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
grip = (ROOT / "Core/GripController.luau").read_text(encoding="utf-8")
feature = (ROOT / "Features/Universal/ToolUtilities.luau").read_text(encoding="utf-8")
runtime = (ROOT / "tests/phase_2_20_8_runtime.spec.luau").read_text(encoding="utf-8")
checks = {
    "Grip baselines use weak Tool-instance identity": 'setmetatable({}, { __mode = "k" })' in grip and 'saved[tool] = { Original = original' in grip,
    "first captured baseline is not overwritten by later apply": 'local entry = saved[tool]' in grip and 'entry = { Original = original' in grip,
    "Grip config remains bounded and finite": 'MIN_POSITION, MAX_POSITION = -3, 3' in grip and 'MIN_ROTATION, MAX_ROTATION = -180, 180' in grip and 'number ~= number' in grip,
    "individual Apply remains backward compatible": 'function GripController.Apply(tool, config, options)' in grip,
    "persistent Apply is explicitly tracked per instance": 'function GripController.ApplyPersistent(tool, config)' in grip and 'Persistent = entry ~= nil and entry.Persistent == true' in grip,
    "persistent application is scoped to live instance and does not claim server persistence": 'Persistent for this live Tool instance.' in grip,
    "built-in Hat and shoulder Grip arrangements exist": all(f'{name} = {{' in grip for name in ('Hat', 'Shoulder', 'ShoulderLeft', 'ShoulderRight')),
    "built-in templates are copied rather than exposing mutable internal tables": 'function GripController.GetBuiltins()' in grip and 'copyConfig(config)' in grip,
    "multi-Tool application is bounded and duplicate-safe": 'MAX_BATCH = 20' in grip and 'function GripController.ApplyAll(tools, config, options)' in grip and 'stats.Duplicates += 1' in grip,
    "original Grip restoration retains failed baselines for retry": 'function GripController.RestoreOriginal(tool)' in grip and 'baseline retained for retry' in grip,
    "restore-all also retains a failed baseline for retry": 'if ok then\n                stats.Restored += 1\n                saved[tool] = nil\n            else\n                stats.Failed += 1 -- keep the original baseline' in grip,
    "legacy Reset API remains compatible": 'function GripController.Reset(tool)' in grip and 'return GripController.RestoreOriginal(tool)' in grip,
    "all tracked modified Tool instances can be restored": 'function GripController.ResetAll()' in grip and 'for tool, entry in pairs(saved) do' in grip,
    "tracked live Tool instances can be enumerated": 'function GripController.GetTrackedTools()' in grip,
    "status reports per-instance adjustment and persistence": 'function GripController.GetStatus(tool)' in grip and 'OriginalCaptured = entry ~= nil' in grip,
    "UI exposes single and persistent apply": 'OnClick = applyGripEditor' in feature and 'OnClick = applyGripEditorPersistent' in feature and 'APPLY PERSISTENTLY' in feature,
    "UI exposes selected Tool batch apply": 'applyGripToSelectedTools(false)' in feature and 'APPLY TO SELECTED TOOLS' in feature,
    "UI exposes all owned tracked Tool apply": 'applyGripToAllOwned' in feature and 'APPLY TO ALL OWNED TOOLS' in feature,
    "UI exposes selected and all-original restoration": 'OnClick = resetGrip' in feature and 'OnClick = resetAllGrips' in feature,
    "UI exposes template rename and delete": 'OnClick = renameGripTemplate' in feature and 'OnClick = deleteGripTemplate' in feature,
    "custom template rename validates names and collisions": 'New name must be 1–24 letters' in feature and 'saved[newName] ~= nil' in feature,
    "custom template delete falls back to Classic": 'jkRef.State:Set("settings.tools.selectedGripPreset", "builtin:Classic")' in feature,
    "existing custom template storage cap remains 12": 'count >= 12' in feature,
    "dedicated M2 runtime specification exists": (ROOT / "tests/m2_grip_runtime.spec.luau").is_file(),
    "runtime test covers persistent state, per-instance baselines and batch apply": 'persistent apply is tracked per Tool instance' in runtime and 'independent baseline' in runtime and 'batch Grip apply handles multiple instances' in runtime,
}
failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(("PASS" if passed else "FAIL") + "  " + name)
print(f"{len(checks) - len(failed)}/{len(checks)} M2 static assertions passed")
raise SystemExit(1 if failed else 0)
