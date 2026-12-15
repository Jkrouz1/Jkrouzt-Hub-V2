from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
bootstrap = (ROOT / "Core/Bootstrap.luau").read_text()
module = (ROOT / "Core/UniverseLifecycle.luau").read_text()
persistence = (ROOT / "Core/Persistence.luau").read_text()
command_engine = (ROOT / "Admin/CommandEngine.luau").read_text()
command_routes = (ROOT / "Admin/Commands/Core.luau").read_text()

run = bootstrap[bootstrap.index("function Bootstrap.Run()") :]
checks = {
    "Bootstrap requires UniverseLifecycle": 'local UniverseLifecycle = Require("Core/UniverseLifecycle")' in bootstrap,
    "Lifecycle starts after persistence and before game packs": run.index("Persistence.attach(root, log)") < run.index("UniverseLifecycle.Start(root, shared, log)") < run.index("if config.Games.Enabled then"),
    "GameId and PlaceId captured separately": "game.GameId" in module and "game.PlaceId" in module,
    "Same-universe place transition classified": '"SameUniversePlaceTransition"' in module,
    "Different universe classified": '"DifferentUniverse"' in module,
    "Same-place re-execution classified": '"SamePlaceReexecution"' in module,
    "First and unknown sessions classified": '"FirstSession"' in module and '"Unknown"' in module,
    "Player teleport observed": "player.OnTeleport" in module,
    "TeleportInitFailed observed": "TeleportInitFailed" in module,
    "Lifecycle scope cleans connections": "scope:OnCleanup(function() connection:Disconnect() end)" in module,
    "Runtime snapshot exposes destination limitation": "RequiresLoaderInDestination" in module and "AutomaticContinuation = false" in module,
    "Teleport state updates public snapshot": "session.TeleportState = normalized" in module,
    "Pending teleport is validated against previous universe and place": "ValidatePendingTeleport" in module and "tonumber(pending.GameId) ~= previous.GameId" in module and "tonumber(pending.FromPlaceId) ~= previous.PlaceId" in module,
    "Pending teleport target is validated and correlated with current place": "validId(tonumber(pending.TargetPlaceId))" in module and "TargetMatchesCurrentPlace" in module,
    "Pending teleport TTL rejects future and expired timestamps": "age >= 0 and age <= PENDING_TTL" in module,
    "Session identity has persisted fallback": 'settings.lifecycle.lastSession' in module,
    "Known game-specific settings cleared across universes": all(f'"{name}"' in module for name in ("babft", "breakin", "breakin2", "brookhaven", "satkia")),
    "Persistence remains settings-only": 'local ROOT = "settings"' in persistence,
    "No executor auto-queue API added": "queue_on_teleport" not in module and "queueonteleport" not in module.lower(),
    "Phase 2.20.2 command prefix engine remains": "SetPrefix" in command_engine,
    "Phase 2.20.2 cmdbar route remains": "cmdbar" in command_routes.lower(),
    "Luau runtime test harness covers classifier and pending metadata": (ROOT / "tests/phase_2_20_3_runtime.spec.luau").exists(),
}

for label, passed in checks.items():
    print(("PASS" if passed else "FAIL") + " " + label)

if not all(checks.values()):
    raise SystemExit(1)
print(f"{len(checks)} static assertions passed")
