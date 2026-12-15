# M7 Validation Report

## Static suites

**18/18 suites passed — 417/417 assertions.**

| Suite | Assertions |
|---|---:|
| M1 Registry / Operation Engine | 42 |
| M2 Individual Grip | 25 |
| M3 Multi-Tool Grip | 15 |
| M4 Fun Tool Works | 22 |
| M5 Tool Vault | 28 |
| M6 Drop & Find | 32 |
| M7 Integration + Block Tool | 31 |
| Patch 1 | 6 |
| Patch 2 | 17 |
| Patch 3 | 17 |
| Patch 4 | 15 |
| Phase 2.20.3 | 22 |
| Phase 2.20.4 | 15 |
| Phase 2.20.5 | 23 |
| Phase 2.20.6 | 21 |
| Phase 2.20.7 | 22 |
| Phase 2.20.8 | 30 |
| Phase 2.20.9 | 34 |
| **Total** | **417** |

## Build and packaging

| Check | Result |
|---|---|
| `bash build.sh` | PASS |
| Two consecutive bundle builds | PASS — identical SHA-256 |
| `bash build.sh --check` | PASS |
| Runtime version | `2.23.4` |
| Bundle SHA-256 | `d81f104893c238450e8468debbe9089519cf7ffcf1d84661363e22f973c8b0d5` |
| ZIP integrity | See release packaging check |
| ZIP SHA-256 | See release sidecar |

## M7 Block Tool checks

- Targets descendant `SpecialMesh` instances only.
- Validates direct local Backpack/Character ownership.
- Rejects Workspace Tools.
- Rechecks mesh ancestry and Tool ownership before destruction.
- Does not destroy Tool instances, clone or reparent Tools, or invoke remotes.
- Deduplicates actual Tool references and caps batches at 20.
- Equipped action scans direct Character Tool children.
- MeshPart geometry, BlockMesh, CylinderMesh, Decals, textures, and Handle remain untouched.

## Runtime verification — NOT RUN

No Luau compiler/analyzer or Roblox Studio runtime was available. The following specifications are included but unexecuted:

- `tests/m1_tool_registry_engine_runtime.spec.luau`
- `tests/m2_grip_runtime.spec.luau`
- `tests/m3_multi_grip_runtime.spec.luau`
- `tests/m4_fun_tool_works_runtime.spec.luau`
- `tests/m5_tool_vault_runtime.spec.luau`
- `tests/m6_tool_drop_find_runtime.spec.luau`
- `tests/m7_tool_mesh_runtime.spec.luau`
- Existing Phase 2.20.3–2.20.9 runtime specifications

Static checks do not prove Luau compilation, actual in-game behavior, or server replication. This package remains WIP.
