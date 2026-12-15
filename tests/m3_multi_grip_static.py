from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
module = (ROOT / "Core/MultiToolGripTemplates.luau").read_text()
feature = (ROOT / "Features/Universal/ToolUtilities.luau").read_text()
checks = [
    ("three named built-ins", all(name in module for name in ("Head Tower", "Long Stick", "Floating Aura"))),
    ("bounded ordered steps", "MAX_STEPS, MAX_NAME = 20, 24" in module),
    ("recorder uses actual Tool identity", "Seen[entry.Tool]" in module and "SourceToolId = entry.Id" in module),
    ("duplicate instance rejection", "This exact Tool instance is already recorded" in module),
    ("exact session ID resolution is session-guarded", "template.SessionToken == registry.SessionToken" in module and "registry:GetToolById(step.SourceToolId)" in module),
    ("persistence-safe string-keyed serialization", 'stored["step_" .. tostring(index)]' in module and "Deserialize" in module),
    ("registry has a unique runtime session token", "SessionToken = sessionToken" in (ROOT / "Core/ToolRegistry.luau").read_text()),
    ("explicit ordered fallback", "steps map by explicit selected-instance order" in module),
    ("batch applies through GripController", "grip.Apply(item.Entry.Tool, item.Config, options)" in module),
    ("custom template validation matches persistence-safe key rules", '"^[%w_]+$"' in module and "MultiGrip.Validate" in feature),
    ("custom template persistence", 'settings.tools.multiGripTemplates' in feature),
    ("record current and editor Grip", "recordMultiGripCurrent" in feature and "recordMultiGripEditor" in feature),
    ("finish save rename delete duplicate", all(x in feature for x in ("finishMultiGripRecording", "saveMultiGripDraft", "renameMultiGripTemplate", "deleteMultiGripTemplate", "duplicateMultiGripTemplate"))),
    ("UI documents hand-relative limitation", "do not create simultaneous world-space" in feature),
    ("recording canceled on lifecycle stop", feature.count("multiGripRecorder = nil") >= 3),
]
failed=[]
for label, ok in checks:
    print(("PASS" if ok else "FAIL") + " " + label)
    if not ok: failed.append(label)
if failed: raise SystemExit(f"{len(failed)} M3 static checks failed")
print(f"M3 static checks: {len(checks)}/{len(checks)} passed")
