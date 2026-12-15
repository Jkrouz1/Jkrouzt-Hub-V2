#!/usr/bin/env python3
"""Static contract checks for M1's shared Tool Registry and operation engine."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
registry = (ROOT / "Core/ToolRegistry.luau").read_text(encoding="utf-8")
engine = (ROOT / "Core/ToolOperationEngine.luau").read_text(encoding="utf-8")
feature = (ROOT / "Features/Universal/ToolUtilities.luau").read_text(encoding="utf-8")
build = (ROOT / "build.sh").read_text(encoding="utf-8")
checks = {
    "shared Tool Registry module exists": (ROOT / "Core/ToolRegistry.luau").is_file(),
    "shared operation engine module exists": (ROOT / "Core/ToolOperationEngine.luau").is_file(),
    "registry tracks actual Tool instances by weak-key identity": 'setmetatable({}, { __mode = "k" })' in registry and 'Tool = tool' in registry,
    "registry assigns unique session IDs for duplicate names": '_nextId += 1' in registry and 'tool-" .. tostring(self._nextId)' in registry,
    "registry identifies Backpack": 'return "Backpack", "Owned", parent' in registry,
    "registry identifies Character": 'return "Character", "Owned", parent' in registry,
    "registry identifies Workspace descendants": 'return "Workspace", "World", parent' in registry,
    "registry supports registered temporary containers": 'function ToolRegistry:RegisterContainer' in registry and 'function ToolRegistry:UnregisterContainer' in registry,
    "registry listens to ChildAdded and ChildRemoved": 'container.ChildAdded' in registry and 'container.ChildRemoved' in registry,
    "registry listens to Workspace DescendantAdded and Removing": 'Workspace.DescendantAdded' in registry and 'Workspace.DescendantRemoving' in registry,
    "registered storage listeners are rebound after character replacement": 'for _, record in pairs(self._registered) do' in registry and registry.count('self:_bindContainer(record.Container, self._containerConnections)') >= 2,
    "registry listens for character replacement": 'Player.CharacterAdded' in registry and 'Player.CharacterRemoving' in registry,
    "workspace discovery is node-bounded": 'MaxWorkspaceNodes' in registry and 'visited > self.MaxWorkspaceNodes' in registry,
    "workspace discovery is depth-bounded": 'MaxWorkspaceDepth' in registry and 'item.Depth < self.MaxWorkspaceDepth' in registry,
    "registry exposes explicit refresh and entry lookup": 'function ToolRegistry:Refresh()' in registry and 'function ToolRegistry:GetEntry(tool)' in registry,
    "registry exposes owned Tool filtering and live counts": 'function ToolRegistry:GetOwnedTools()' in registry and 'function ToolRegistry:GetStats()' in registry,
    "registry provides subscriber cleanup": 'function ToolRegistry:Subscribe(callback)' in registry and 'return function()' in registry,
    "registry disconnects all event connections on stop": 'function ToolRegistry:Stop()' in registry and 'disconnectAll(self._workspaceConnections)' in registry,
    "engine supports bounded 20 Tool selections": 'MAX_TOOLS = 20' in engine,
    "engine enforces a maximum operation duration": 'MAX_OPERATION_SECONDS = 300' in engine and 'MaxDurationSeconds' in engine and 'stats.TimedOut' in engine,
    "engine supports bounded 10-cycle loops": 'MAX_CYCLES = 10' in engine,
    "engine only unequips the Tool targeted by the step": 'Selected Tool is not currently equipped; no other Tool was unequipped.' in engine,
    "engine supports Equip Activate and Unequip": 'humanoid:EquipTool(tool)' in engine and 'tool:Activate()' in engine and 'humanoid:UnequipTools()' in engine,
    "activation requires the Tool to be equipped": 'Tool is not equipped; activation was not requested.' in engine,
    "engine supports cancellation": 'function ToolOperationEngine:Cancel' in engine and 'self._cancelled' in engine,
    "engine supports pause and resume": 'function ToolOperationEngine:Pause' in engine and 'function ToolOperationEngine:Resume' in engine,
    "engine supports finite checkpoint timeout": 'CheckpointTimeoutMs' in engine and 'checkpoint timed out; continued safely' in engine,
    "engine supports optional previous Tool restoration": 'RestorePrevious' in engine and 'humanoid:EquipTool(previous)' in engine,
    "engine isolates per-step callback failures": 'pcall(options.OnStep' in engine,
    "engine rejects conflicting concurrent operations": 'if self._running then return false' in engine,
    "persisted session IDs are cleared between launches": 'settings.tools.selectionSchema' in feature and 'state:Set("settings.tools.selectedToolId", nil)' in feature,
    "UI selection is instance-ID based": 'Value = entry.Id' in feature and 'selected[entry.Id] == true' in feature,
    "UI exposes sequential Equip All": 'EQUIP ALL SEQUENTIALLY' in feature,
    "UI exposes sequential selected activation": 'ACTIVATE SELECTED SEQUENCE' in feature,
    "UI exposes equip-activate-unequip sequence": 'EQUIP → ACTIVATE → UNEQUIP' in feature,
    "UI exposes bounded loop controls": 'LOOP EQUIP / UNEQUIP ALL' in feature and 'LOOP ACTIVATE ALL' in feature and 'MaxCycles = settings:Get("settings.tools.loopCycles")' in feature,
    "UI exposes built-in key dropdown": 'Checkpoint key' in feature and 'LeftShift' in feature and 'RightShift' in feature,
    "PC and touch controls continue the same logical checkpoint": 'InputBegan' in feature and 'operationEngine:ContinueCheckpoint()' in feature and 'CONTINUE SEQUENCE' in feature,
    "inventory UI reports Backpack, Character, Workspace and Vault counts": 'Backpack: %d' in feature and 'Workspace: %d' in feature and 'Vault: %d' in feature,
    "existing Grip UI and replacement Fun Tool Works UI are present": 'APPLY CUSTOM GRIP' in feature and 'START EFFECT' in feature and 'STOP ALL / RESTORE' in feature,
    "source builder automatically includes new Core modules": 'find $DIRS -type f -name' in build,
    "new runtime test specification exists": (ROOT / "tests/m1_tool_registry_engine_runtime.spec.luau").is_file(),
}
failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items(): print(("PASS" if passed else "FAIL") + "  " + name)
print(f"{len(checks) - len(failed)}/{len(checks)} M1 static assertions passed")
raise SystemExit(1 if failed else 0)
