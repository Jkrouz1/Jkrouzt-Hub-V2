from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
module_path = ROOT / "Core/ToolDropFind.luau"
feature_path = ROOT / "Features/Universal/ToolUtilities.luau"
module = module_path.read_text()
feature = feature_path.read_text()
registry = (ROOT / "Core/ToolRegistry.luau").read_text()
checks = {
    "dedicated Drop & Find module exists": module_path.exists(),
    "drop accepts only actual Tool instances": "function ToolDropFind:Drop(tool)" in module and "isTool(tool)" in module,
    "drop requires direct local Backpack or Character ownership": "isOwnedParent(self.Player, originalParent)" in module,
    "drop respects CanBeDropped restriction": 'safeGet(tool, "CanBeDropped") ~= true' in module,
    "equipped Tool is normally unequipped through Humanoid": "humanoid:UnequipTools()" in module,
    "drop uses local Workspace parent request": "tool.Parent = self.Workspace" in module,
    "local drop explicitly not server-confirmed": "ServerConfirmed = false" in module and "Server confirmation is unavailable" in module,
    "drop parent change is verified": "safeGet(tool, \"Parent\") ~= self.Workspace" in module,
    "activate then drop uses standard APIs and checks drop eligibility before activation": "humanoid:EquipTool(tool)" in module and "tool:Activate()" in module and 'if safeGet(tool, "CanBeDropped") ~= true then return false, "This Tool has CanBeDropped disabled; activation was not requested."' in module,
    "batch drop is bounded and duplicate-safe": "MAX_BATCH = 20" in module and "seen[tool]" in module and "stats.Duplicates += 1" in module,
    "loop cycles are bounded": "MAX_CYCLES = 10" in module and "math.clamp(math.floor(tonumber(cycles) or 1), 1, self.MaxCycles)" in module,
    "loop supports cancellation checks": "shouldContinue()" in module and "stats.Cancelled = true" in module,
    "Workspace discovery reuses shared Tool Registry": 'self.Registry:GetEntries({ AvailableOnly = true, Location = "Workspace" })' in module,
    "find returns actual instance identity, hierarchy location, and distance": "Tool = tool" in module and "Location = getWorkspacePath(tool, workspaceService)" in module and "Distance = distance" in module,
    "pickup prompt discovery is explicit": "FindFirstChildWhichIsA(\"ProximityPrompt\", true)" in module,
    "disabled and out-of-range prompts are classified": "Pickup prompt disabled; not currently retrievable" in module and "not currently retrievable (out of range)" in module,
    "no prompt reports interaction required or unknown": "Interaction required; retrieval unknown" in module and "Retrieval unknown" in module,
    "retrieval only uses ProximityPrompt hold APIs": "prompt:InputHoldBegin()" in module and "prompt:InputHoldEnd()" in module,
    "retrieval enforces prompt distance": "finding.Distance > maxDistance" in module,
    "retrieval is confirmed only by local owned parent readback": "isOwnedParent(self.Player, parent)" in module and "Pickup confirmed locally" in module,
    "retrieval never directly reparents Tool": "tool.Parent = self.Player" not in module and "tool.Parent = getBackpack" not in module,
    "new subsystem does not invoke arbitrary remotes or executor-only prompt helpers": "FireServer" not in module and "fireproximityprompt" not in module and "firetouchinterest" not in module,
    "retrieve batch is bounded": "function ToolDropFind:RetrieveMany" in module and "if index > self.MaxBatch then break end" in module,
    "loop supports Workspace descendant drop/retrieve and activate/drop/retrieve": "function ToolDropFind:LoopDropRetrieve" in module and "self:ActivateAndDrop(tool)" in module and "self:Retrieve(tool)" in module and "tool:IsDescendantOf(self.Workspace)" in module,
    "UI includes selected/all drop and activate/drop": "DROP SELECTED" in feature and "DROP ALL OWNED" in feature and "ACTIVATE + DROP SELECTED" in feature and "ACTIVATE + DROP ALL" in feature,
    "UI includes find, locate, retrieve selected and all prompted": "FIND TOOLS" in feature and "LOCATE SELECTED" in feature and "RETRIEVE SELECTED" in feature and "RETRIEVE ALL PROMPTED" in feature,
    "UI accepts nested Workspace descendant Tools from registry discovery": "finding.Tool:IsDescendantOf(workspaceService)" in feature and "tool:IsDescendantOf(workspaceService)" in feature,
    "UI includes both bounded loop modes and cancellation": "LOOP DROP / RETRIEVE" in feature and "LOOP ACTIVATE / DROP / RETRIEVE" in feature and "STOP DROP / FIND LOOP" in feature,
    "UI clearly distinguishes local drop from server authority": "not server-confirmed dropping" in feature and "no private remotes or direct pickup reparenting" in feature,
    "session-local finding selection is cleared on launch": 'state:Set("settings.tools.dropFindSelectedId", nil)' in feature,
    "feature creates and destroys Drop & Find service": "ToolDropFind.new(player(), registry, workspaceService" in feature and "dropFind:Destroy()" in feature,
    "runtime specification exists": (ROOT / "tests/m6_tool_drop_find_runtime.spec.luau").exists(),
}
failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(("PASS " if ok else "FAIL ") + name)
print(f"M6 Tool Drop & Find static checks: {len(checks)-len(failed)}/{len(checks)} passed")
if failed:
    raise SystemExit(1)
