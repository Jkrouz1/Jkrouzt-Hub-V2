from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
module = (ROOT / "Core/ToolOrbit.luau").read_text()
feature = (ROOT / "Features/Universal/ToolUtilities.luau").read_text()
checks = [
    ("actual Tool instances are used; no Handle cloning", ":Clone()" not in module and "item.Handle.CFrame = frame" in module),
    ("three motion modes exist", all(name in module for name in ("Tool Orbit", "Following Trail", "Tool Pets"))),
    ("bounded selection size", "MAX_TOOLS = 6" in module and "#tools > MAX_TOOLS" in module),
    ("Backpack and Workspace ownership validation", "parent ~= workspaceService and parent ~= backpack" in module),
    ("Character/equipped Tool exclusion", "equipped/Character Tools are excluded" in module),
    ("multi-part assemblies rejected", "partCount ~= 1" in module),
    ("Backpack parent is restored on Stop", "tool.Parent = item.OriginalParent" in module),
    ("original transform and physics state captured", all(x in module for x in ("item.CFrame = item.Handle.CFrame", "item.Anchored = item.Handle.Anchored", "item.CanCollide = item.Handle.CanCollide", "item.LinearVelocity = item.Handle.AssemblyLinearVelocity"))),
    ("original transform and physics state restored", all(x in module for x in ("handle.CFrame = item.CFrame", "handle.Anchored = item.Anchored", "handle.CanCollide = item.CanCollide", "handle.AssemblyLinearVelocity = item.LinearVelocity"))),
    ("unexpected external parent changes are not overwritten", "Tool was moved externally; original parent was left untouched." in module),
    ("ancestry changes trigger cleanup", "AncestryChanged:Connect" in module),
    ("death and respawn trigger cleanup", "humanoid.Died:Connect" in module and "player.CharacterAdded:Connect" in module),
    ("Stop All is available", "function ToolOrbit.StopAll" in module),
    ("cleanup disconnects all listeners", "disconnectAll(session.Connections)" in module and "session.Connection:Disconnect()" in module),
    ("legacy ComputeCFrame signature remains supported", "Backward-compatible signature" in module),
    ("UI exposes separate selected Fun Tool instances", "funSelectedTools" in feature and "funToolOptions" in feature),
    ("Fun Tool UI filters to direct Backpack and Workspace children", feature.count('entry.ParentName == "Backpack" or entry.ParentName == "Workspace"') >= 2),
    ("UI exposes Orbit, Trail, and Pets", all(name in feature for name in ("Tool Orbit", "Following Trail", "Tool Pets"))),
    ("UI exposes bounded motion controls", all(name in feature for name in ("funHeight", "funSpacing", "funFollowDistance"))),
    ("UI exposes Start and Stop All/Restore", "OnClick = startFunToolEffect" in feature and "OnClick = stopFunToolWorks" in feature),
    ("lifecycle Stop and Destroy stop effects", feature.count("Orbit.Stop()") >= 2),
    ("local/server limitation disclosed", "server/game scripts may override or undo client changes" in feature),
]
failed=[]
for label, ok in checks:
    print(("PASS" if ok else "FAIL") + " " + label)
    if not ok: failed.append(label)
if failed: raise SystemExit(f"{len(failed)} M4 static checks failed")
print(f"M4 static checks: {len(checks)}/{len(checks)} passed")
