from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
mesh_path = ROOT / "Core/ToolMeshController.luau"
feature_path = ROOT / "Features/Universal/ToolUtilities.luau"
readme_path = ROOT / "README.md"
changelog_path = ROOT / "CHANGELOG.md"
module = mesh_path.read_text()
feature = feature_path.read_text()
readme = readme_path.read_text()
changelog = changelog_path.read_text()
checks = {
    "dedicated Tool mesh controller exists": mesh_path.exists(),
    "controller targets SpecialMesh exactly": 'descendant:IsA("SpecialMesh")' in module,
    "controller does not destroy MeshParts": 'descendant:IsA("MeshPart")' not in module and 'mesh:IsA("MeshPart")' not in module,
    "controller does not destroy BlockMesh": 'descendant:IsA("BlockMesh")' not in module,
    "controller does not destroy CylinderMesh": 'descendant:IsA("CylinderMesh")' not in module,
    "controller only accepts actual Tool instances": 'function isTool(instance)' in module and 'instance:IsA("Tool")' in module,
    "controller restricts to direct local Backpack or Character ownership": 'parent == backpack' in module and 'parent == character' in module,
    "controller rejects Workspace Tools": 'Tool must be a direct child of the local Backpack or Character.' in module,
    "controller has non-mutating mesh inspection": 'function ToolMeshController.Inspect(tool, player)' in module,
    "controller removes selected SpecialMesh descendants": 'function ToolMeshController.Remove(tool, player)' in module and 'mesh:Destroy()' in module,
    "controller verifies mesh destruction": 'safeGet(mesh, "Parent") == nil' in module,
    "controller rechecks mesh remains under selected Tool before destroy": 'mesh:IsDescendantOf(tool)' in module,
    "controller does not clone or reparent Tool instances": ':Clone()' not in module and 'tool.Parent =' not in module,
    "controller does not invoke remotes": 'FireServer' not in module and 'InvokeServer' not in module,
    "controller does not destroy Tool instances": 'tool:Destroy()' not in module,
    "controller has bounded batch size": 'MAX_BATCH = 20' in module and 'stats.Requested >= MAX_BATCH' in module,
    "controller deduplicates actual Tool instances": 'seen[tool]' in module and 'stats.Duplicates += 1' in module,
    "equipped action scans Character direct children": 'function ToolMeshController.RemoveEquipped(player)' in module and 'character:GetChildren()' in module,
    "equipped action only includes Tool instances": 'if isTool(child) then tools[#tools + 1] = child end' in module,
    "feature requires the mesh controller": 'ctx.Require("Core/ToolMeshController")' in feature,
    "feature provides selected Tool removal": 'function blockSelectedToolMeshes()' in feature and 'ToolMeshController.RemoveMany(tools, player())' in feature,
    "feature provides Infinite Yield-style equipped action": 'function blockEquippedToolMeshes()' in feature and 'ToolMeshController.RemoveEquipped(player())' in feature,
    "UI has selected and equipped buttons": 'BLOCK SELECTED TOOLS' in feature and 'BLOCK EQUIPPED TOOLS (IY)' in feature,
    "UI discloses destructive no-undo behavior": 'has no built-in undo' in feature,
    "UI discloses MeshPart and other class exclusions": 'MeshPart geometry, BlockMesh, CylinderMesh' in feature,
    "UI discloses local-only behavior": 'not server-authoritative' in feature,
    "mesh status handle is cleaned up": 'toolMeshStatusHandle = nil' in feature,
    "ordinary inventory refresh no longer emits informational toast": 'Inventory refreshed:' not in feature,
    "runtime test specification exists": (ROOT / "tests/m7_tool_mesh_runtime.spec.luau").exists(),
    "README documents M1-M7 and Block Tool": 'Misc Tool Utilities (M1–M7)' in readme and 'Block Tool' in readme,
    "changelog documents M7 mesh behavior": 'M7 Final Integration' in changelog and 'SpecialMesh' in changelog,
}
failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(("PASS " if ok else "FAIL ") + name)
print(f"M7 integration static checks: {len(checks)-len(failed)}/{len(checks)} passed")
if failed:
    raise SystemExit(1)
