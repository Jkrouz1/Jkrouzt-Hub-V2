# M1 Validation Report

## Static assertions

| Suite | Result |
|---|---:|
| M1 Tool Registry / Operation Engine | 42/42 PASS |
| Phase 2.20.3 lifecycle regression | 22/22 PASS |
| Phase 2.20.4 SharedReach regression | 15/15 PASS |
| Phase 2.20.5 Tool Utilities regression | 23/23 PASS |
| Phase 2.20.6 client protection regression | 21/21 PASS |
| Phase 2.20.7 advanced navigation regression | 22/22 PASS |
| Phase 2.20.8 Grip / Orbit regression | 28/28 PASS |
| Phase 2.20.9 cross-phase integration regression | 34/34 PASS |
| Patch 1 corrected game icons | 6/6 PASS |
| Patch 2 corrected command bar | 17/17 PASS |
| Patch 3 instance-aware multi-select | 17/17 PASS |
| Patch 4 notification suppression | 15/15 PASS |
| **Total** | **262/262 PASS** |

The Patch 3 static test was updated to reflect the new instance-ID checklist and sequential Equip All behavior while retaining its regression coverage for the existing checklist and compatibility APIs.

## Build and packaging

- `bash build.sh`: PASS.
- `bash build.sh --check`: PASS; generated `Jkrouzt.bundle.luau` matches the modular source tree.
- Runtime version read from `Config/Defaults.luau`: `2.23.4`.
- New modules are included automatically by the existing deterministic source builder.
- ZIP integrity: PASS.
- SHA-256 sidecar generated for the final ZIP.

## Runtime tests — not executed

`tests/m1_tool_registry_engine_runtime.spec.luau` contains mock-based checks for:

- Backpack discovery and duplicate-name instance identity.
- Nested Workspace Tool discovery.
- Registered Vault container discovery.
- ChildAdded and reparent updates.
- Removed/unparented Tool cleanup.
- Equip → Activate → Unequip over duplicate-name instances.
- Bounded loop cycles.
- Previous equipment restoration.
- Character replacement.
- Workspace scan budget reporting.
- Checkpoint continuation.
- Cancellation.
- Operation timeout.
- Missing Tool and removal during an operation.
- Pause and resume.
- Registry count summaries.

The specification currently contains 27 assertions. It has **not** been executed. No Luau CLI/compiler or Roblox Studio runtime was available in the implementation environment. Static assertions do not establish Luau parse correctness or live Roblox behavior.

## Live environment checks — not executed

- Roblox Studio UI rendering.
- Delta/Android executor integration.
- PC keyboard checkpoint input.
- Mobile touch checkpoint control.
- Backpack/Character event timing under real respawn.
- Workspace scan performance in a large live place.
- Server replication and Tool activation results.

## Release status

WIP only. M1 source implementation is complete, but runtime verification is outstanding. Do not treat this package as production-ready until the supplied runtime specification and manual in-game checks have been performed.
