#!/usr/bin/env python3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
grip = (ROOT / "Core/GripController.luau").read_text()
orbit = (ROOT / "Core/ToolOrbit.luau").read_text()
feature = (ROOT / "Features/Universal/ToolUtilities.luau").read_text()
admin = (ROOT / "Admin/Commands/Expansion.luau").read_text()
checks = {
    "shared Grip controller exists": (ROOT / "Core/GripController.luau").is_file(),
    "shared Tool orbit controller exists": (ROOT / "Core/ToolOrbit.luau").is_file(),
    "Grip controller captures original Grip in weak-key storage": 'local saved = setmetatable({}, { __mode = "k" })' in grip and 'saved[tool] = { Original = original' in grip,
    "Grip positions and rotations are bounded": "MIN_POSITION, MAX_POSITION = -3, 3" in grip and "MIN_ROTATION, MAX_ROTATION = -180, 180" in grip and "math.clamp" in grip,
    "non-finite Grip values are rejected to safe fallbacks": "number ~= number" in grip and "number == math.huge" in grip,
    "six built-in Grip templates are available": all(f"{name} = {{" in grip for name in ("Classic", "Forward", "Side", "Back", "High", "Low")),
    "Grip application composes a CFrame from position and rotation": "CFrame.new(normalized.X, normalized.Y, normalized.Z)" in grip and "CFrame.Angles(math.rad(normalized.RX)" in grip,
    "Grip reset restores the captured baseline": "function GripController.Reset(tool)" in grip and "return GripController.RestoreOriginal(tool)" in grip and "tool.Grip = entry.Original" in grip,
    "Grip reset-all restores all live Tool baselines": "function GripController.ResetAll()" in grip and "for tool, entry in pairs(saved) do" in grip and "tool.Grip = entry.Original" in grip,
    "custom Grip templates are persisted in settings state": 'settings.tools.gripPresets' in feature and 'jkRef.State:Set("settings.tools.gripPresets", copy)' in feature,
    "custom Grip template count is capped at 12": 'count >= 12' in feature,
    "custom Grip template names are validated": 'name:match("^[%w_]+$")' in feature,
    "editor exposes six position and rotation axes": all(f'"settings.tools.grip{k}"' in feature for k in ("X", "Y", "Z", "RX", "RY", "RZ")),
    "built-in and custom Grip templates share a selector": 'Value = "builtin:" .. name' in feature and 'Value = "custom:" .. name' in feature,
    "Grip editor has apply, template, and reset actions": "applyGripEditor" in feature and "applySelectedGripTemplate" in feature and "resetGrip" in feature,
    "Fun Tool Works is capped at six actual Tool instances": "MAX_TOOLS = 6" in orbit and "#tools > MAX_TOOLS" in orbit,
    "Fun Tool Works manipulates actual Tool Handles without cloning": 'tool:FindFirstChild("Handle")' in orbit and "item.Handle.CFrame = frame" in orbit and ":Clone()" not in orbit,
    "only Workspace or Backpack Tools are eligible": "parent ~= workspaceService and parent ~= backpack" in orbit,
    "equipped and multi-part Tools are explicitly rejected": "equipped/Character Tools are excluded" in orbit and "partCount ~= 1" in orbit,
    "Backpack Tools are temporarily parented and restored": "item.Tool.Parent = workspaceService" in orbit and "tool.Parent = item.OriginalParent" in orbit,
    "original transforms and physics flags are captured and restored": all(x in orbit for x in ("item.CFrame = item.Handle.CFrame", "item.Anchored = item.Handle.Anchored", "item.CanCollide = item.Handle.CanCollide", "handle.CFrame = item.CFrame", "handle.Anchored = item.Anchored", "handle.AssemblyLinearVelocity = item.LinearVelocity")),
    "three Fun Tool Works motion modes are implemented": all(x in orbit for x in ("Tool Orbit", "Following Trail", "Tool Pets")),
    "all modes update actual Handle CFrames on RenderStepped": "runService.RenderStepped:Connect" in orbit and "item.Handle.CFrame = frame" in orbit,
    "lifecycle cleanup handles ancestry, death, and respawn": all(x in orbit for x in ("AncestryChanged", "humanoid.Died", "player.CharacterAdded")),
    "Stop All disconnects and restores rather than destroying Tools": "function ToolOrbit.StopAll" in orbit and "disconnectAll(session.Connections)" in orbit and "restoreItem(item" in orbit and ":Destroy()" not in orbit,
    "Tool Utilities exposes selected-instance mode controls": "OnClick = startFunToolEffect" in feature and "OnClick = stopFunToolWorks" in feature and "funSelectedTools" in feature,
    "Tool Utilities lifecycle stops Fun Tool Works and restores Grip": "Orbit.Stop()" in feature and "Grip.ResetAll()" in feature,
    "Admin toolgrip delegates to the shared controller": 'GripController.Apply(t,' in admin,
    "Admin resettool restores the shared Grip controller": "GripController.ResetAll()" in admin,
    "runtime test harness exists": (ROOT / "tests/phase_2_20_8_runtime.spec.luau").is_file(),
}
failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(("PASS" if passed else "FAIL") + "  " + name)
print(f"{len(checks) - len(failed)}/{len(checks)} static assertions passed")
raise SystemExit(1 if failed else 0)
