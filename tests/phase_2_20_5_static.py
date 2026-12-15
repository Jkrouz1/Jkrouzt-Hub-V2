#!/usr/bin/env python3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
core = (ROOT / "Core/ToolUtilities.luau").read_text()
feature = (ROOT / "Features/Universal/ToolUtilities.luau").read_text()
universal = (ROOT / "Games/Universal.luau").read_text()
checks = [
    ("shared ToolUtilities core exists", (ROOT / "Core/ToolUtilities.luau").is_file()),
    ("universal ToolUtilities feature exists", (ROOT / "Features/Universal/ToolUtilities.luau").is_file()),
    ("universal pack registers ToolUtilities", '"Features/Universal/ToolUtilities"' in universal),
    ("inventory enumerates Backpack and Character", "getBackpack(player)" in core and "player.Character" in core),
    ("manual equip uses Humanoid EquipTool", "humanoid:EquipTool(tool)" in core),
    ("activation uses standard Tool Activate", "tool:Activate()" in core),
    ("bulk activation is capped", "MAX_BATCH = 20" in core and "if index > MAX_BATCH then break end" in core),
    ("sequence has a 100ms minimum", "MIN_INTERVAL_MS = 100" in core),
    ("sequence has a 5000ms maximum", "MAX_INTERVAL_MS = 5000" in core),
    ("sequence supports cancellation", "shouldContinue()" in core and "sequenceToken" in feature),
    ("sequence equips each selected Tool", "ToolUtilities.Equip(player, name)" in core),
    ("previous equipped Tool is restored", "local previous = ToolUtilities.GetEquipped(player)" in core and "EquipTool(previous)" in core),
    ("Equip All limitation is disclosed", "one equipped Tool per Humanoid" in core),
    ("saved setups use persistence-safe keyed records", '"tool_" .. tostring(index)' in feature and 'settings.tools.activeSetup' in feature),
    ("saved setups persist in settings state", 'settings.tools.savedSetups' in feature),
    ("UI exposes selected equip and activate", "equipSelected" in feature and "activateSelected" in feature),
    ("UI exposes best-effort bulk activation", "ACTIVATE ALL" in feature and "ActivateAll" in feature),
    ("UI exposes inventory sequence and cancel", "RUN INVENTORY SEQUENCE" in feature and "CANCEL SEQUENCE" in feature),
    ("UI exposes save/load setup", "SAVE INVENTORY" in feature and "SAVE SELECTED" in feature and "LOAD SETUP" in feature and "RUN SAVED SETUP" in feature),
    ("UI interval is bounded to 100–5000ms", "Minimum = 100, Maximum = 5000" in feature),
    ("feature documents authoritative cooldown and validation", "cooldowns and server validation remain authoritative" in feature),
    ("no direct remote invocation added", "FireServer" not in core and "FireServer" not in feature),
    ("runtime test harness exists", (ROOT / "tests/phase_2_20_5_runtime.spec.luau").is_file()),
]
failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("PASS" if ok else "FAIL") + "  " + name)
print(f"{len(checks) - len(failed)}/{len(checks)} checks passed")
raise SystemExit(1 if failed else 0)
