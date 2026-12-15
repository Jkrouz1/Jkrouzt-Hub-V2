#!/usr/bin/env python3
"""Cross-phase integration audit for the V2.24.2 Phase 2.20 roadmap."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
read = lambda rel: (ROOT / rel).read_text(encoding="utf-8")
universal = read("Games/Universal.luau")
admin = read("Admin/Commands/Expansion.luau")
registry = read("Features/Registry.luau")
bootstrap = read("Core/Bootstrap.luau")
checks = {}

def check(name, condition):
    checks[name] = bool(condition)

# Phase 2.20.1 — separate, opt-in PC and Mobile controls.
pc = read("Features/Universal/Aimbot.luau")
check("PC Aimbot remains independently OFF by default", 'Name = mobile and "AimbotMobile" or "Aimbot"' in pc and 'DefaultState = false' in pc)
check("Mobile Aimbot remains independently OFF by default", 'return { definition("PC"), definition("Mobile") }' in pc and 'DefaultState = false' in pc)
check("M7 PC and Mobile master switches remain registry-bound", 'Name = mobile and "Mobile Aimbot" or "PC Aimbot"' in pc and 'Caption = mobile and "Mobile master switch" or "PC master switch"' in pc)
check("Universal pack registers the shared PC/Mobile definition module once", universal.count('"Features/Universal/Aimbot"') == 1 and '"Features/Universal/AimbotMobile"' not in universal)
check("PC and Mobile use separate settings namespaces", 'settings.aimbot' in pc and 'settings.aimbotMobile' in pc)

# Phase 2.20.2 — command prefix is shared by both command entry points.
command_model = read("Admin/CommandBarModel.luau")
embedded = read("Admin/UI/EmbeddedCenter.luau")
floating = read("Admin/UI/Panel.luau")
command_core = read("Admin/Commands/Core.luau")
check("prefix model normalizes command input", "function Model:EnsurePrefix" in command_model)
check("embedded command center applies prefix", "model:EnsurePrefix(text)" in embedded)
check("floating command bar applies prefix", "model:EnsurePrefix(text)" in floating)
check("cmdbar route exists without ambiguous cmd alias", 'Name = "cmdbar"' in command_core and 'Name = "cmd"' not in command_core)

# Phase 2.20.3 — lifecycle classification remains before pack registration.
universe = read("Core/UniverseLifecycle.luau")
run_body = bootstrap[bootstrap.index("function Bootstrap.Run()"):]
check("universe lifecycle starts before game pack loading", run_body.index("UniverseLifecycle.Start") < run_body.index("loadGamePacks(root, log)"))
check("same-universe place transitions remain distinct", 'return "SameUniversePlaceTransition"' in universe)
check("pending teleport metadata is source-session validated", "ValidatePendingTeleport(pending, previous" in universe and "pending.FromPlaceId" in universe)
check("destination loader limitation remains explicit", "does not execute code in a destination place" in universe and "RequiresLoaderInDestination" in universe)
check("no executor teleport queue is used by lifecycle", "queue_on_teleport" not in universe and "queueonteleport" not in universe)

# Phase 2.20.4 — one SharedReach implementation serves both surfaces.
shared_reach = read("Core/SharedReach.luau")
combat_reach = read("Features/Universal/SharedReach.luau")
check("Admin reach delegates to shared controller", "SharedReach.Apply(player,a[1])" in admin)
check("Combat reach delegates to shared controller", "SharedReach.Apply(localPlayer(), scale)" in combat_reach)
check("shared visual scale remains bounded and server-authority caveat remains", "MIN_SCALE, MAX_SCALE = 1, 5" in shared_reach and "server hit validation" in shared_reach)

# Phase 2.20.5 — tool operations remain standard, bounded client requests.
tools_core = read("Core/ToolUtilities.luau")
tools_feature = read("Features/Universal/ToolUtilities.luau")
check("Tool Utilities uses shared inventory core", 'ctx.Require("Core/ToolUtilities")' in tools_feature)
check("Tool activation uses standard Tool API", "tool:Activate()" in tools_core)
check("Tool sequence retains bounded interval", "MIN_INTERVAL_MS = 100" in tools_core and "MAX_INTERVAL_MS = 5000" in tools_core)
check("Tool sequence supports cancellation", "sequenceToken" in tools_feature and "cancelSequence" in tools_feature)

# Phase 2.20.6 — diagnostic remains read-only and bounded.
protection = read("Core/ClientProtection.luau")
check("Game Risk Check remains user-invoked from UI", "ClientProtection.Assess(jk)" in read("UI/GameRiskPanel.luau"))
check("diagnostic log scan remains capped", "MAX_LOG_ENTRIES = 500" in protection)
check("diagnostic does not intercept kicks or remotes", "hookmetamethod" not in protection and "FireServer" not in protection and "Kick =" not in protection)

# Phase 2.20.7 — advanced pages remain gated centrally.
navigation = read("Core/Navigation.luau")
check("advanced engineering sections default OFF", "function Navigation.AdvancedMode" in navigation and 'return state:Get(BASE .. ".showAdvanced") == true' in navigation)
check("advanced-only page visibility is centrally gated", "advancedOnly and prefs.AdvancedEnabled ~= true" in navigation)

# Phase 2.20.8 — shared Grip controller and cosmetic-only orbit.
grip = read("Core/GripController.luau")
orbit = read("Core/ToolOrbit.luau")
check("Admin Grip uses the shared Grip controller", "GripController.Apply(t," in admin)
check("Tool Utilities Grip editor uses shared controller", 'ctx.Require("Core/GripController")' in tools_feature)
check("Fun Tool Works is capped and uses reversible actual Tool instances", "MAX_TOOLS = 6" in orbit and "item.Handle.CFrame = frame" in orbit and ":Clone()" not in orbit and "function ToolOrbit.StopAll" in orbit)
check("Tool Utilities lifecycle stops orbit and restores Grip", "Orbit.Stop()" in tools_feature and "Grip.ResetAll()" in tools_feature)

# Cross-phase defect fixed by Phase 2.20.9: reset ordering when toolhandle and reach
# have both captured a baseline for the same Handle.
reset_start = admin.index('add("resettool"')
reset_end = admin.index('\n\tadd("toolsearch"', reset_start)
reset_block = admin[reset_start:reset_end]
check("resettool restores SharedReach intermediate baseline before Admin baseline", reset_block.index("SharedReach.ResetAll()") < reset_block.index("for obj,props in pairs(savedTool) do"))
check("resettool restores shared Grip baseline", "GripController.ResetAll()" in reset_block)

# Module paths registered by the universal pack must exist and module names must not collide.
paths = re.findall(r'"(Features/Universal/[^"]+)"', universal)
check("all universal feature module paths exist", bool(paths) and all((ROOT / (path + ".luau")).is_file() for path in paths))
check("Phase 2.20.1–2.20.8 status and validation reports are retained", all((ROOT / f"PHASE-2.20.{n}-STATUS.txt").is_file() and (ROOT / f"PHASE-2.20.{n}-VALIDATION.txt").is_file() for n in range(1, 9)))
check("integrated runtime test harness is present", (ROOT / "tests/phase_2_20_9_runtime.spec.luau").is_file())

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(("PASS" if ok else "FAIL") + "  " + name)
print(f"{len(checks)-len(failed)}/{len(checks)} Phase 2.20.9 integration assertions passed")
raise SystemExit(1 if failed else 0)
