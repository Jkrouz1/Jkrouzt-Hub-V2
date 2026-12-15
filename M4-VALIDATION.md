# M4 Validation Report

## Static assertions

| Suite | Result |
|---|---:|
| M1 Registry / Operation Engine | 42/42 |
| M2 Individual Grip | 25/25 |
| M3 Multi-Tool Grip | 15/15 |
| M4 Fun Tool Works | 22/22 |
| Patch 1–4 | 55/55 |
| Phase 2.20.3–2.20.9 | 167/167 |
| **Total** | **326/326** |

## Runtime specification

`tests/m4_fun_tool_works_runtime.spec.luau` is supplied for execution in a Roblox Studio **client** test context. It covers mode CFrame calculations, actual Backpack Tool instance movement, temporary physics state, Stop All restoration of parent/transform/flags, and session cleanup.

The runtime specification has not been executed in this environment. No Luau compiler or Roblox Studio runtime was available. Do not interpret static assertions as runtime verification.

## Build/package

Build and deterministic bundle validation are recorded after the final source build. ZIP integrity and SHA-256 are recorded after package creation.

## Build results

- `bash build.sh`: passed.
- `bash build.sh --check`: passed; generated bundle matches the source tree.
- Second `bash build.sh`: passed with identical bundle SHA-256.
- Runtime version: `2.23.4`.
- Bundle size: `1,941,238` bytes.
- Bundle SHA-256: `a25709acba2bdd26a4371d38a03ca17894c65068f66b4e0585e63380128ccf04`.
