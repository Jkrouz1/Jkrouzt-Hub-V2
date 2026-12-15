# M5 Validation Report

## Static regression

- M5 Tool Vault static assertions: **28/28 passed**.
- Full M1–M5, Patch 1–4, and Phase 2.20.3–2.20.9 static suite: **354/354 assertions passed across 16 suites**.
- Existing M1–M4 and historical regression suites were rerun against the M5 source tree.

## Build checks

- `bash build.sh`: passed.
- `bash build.sh --check`: passed after bundle regeneration.
- Deterministic rebuild: two independently generated bundles compared byte-for-byte.
- ZIP integrity: `unzip -t` passed.
- ZIP SHA-256: recomputed and compared with the generated sidecar.
- Runtime version: 2.23.4.

## Runtime specification

`tests/m5_tool_vault_runtime.spec.luau` contains 26 assertions covering:
- Store an actual owned Backpack Tool and verify the same instance is parented to Vault.
- Registry registration and Vault counts.
- Duplicate-safe batch behavior.
- Restore to original parent.
- Refusal to overwrite unexpected external parent changes and retry after the Tool returns.
- Non-destructive Remove to Backpack.
- Restore All.
- Destroyed Tool detection.
- Teardown preserving the Vault Folder when restoration fails.

This specification has not been executed. No Luau compiler/parser or Roblox Studio runtime was available in this environment. Static assertions do not prove Roblox runtime behavior.

## Explicitly unverified

- Whether a specific game/server accepts or preserves local Tool reparenting.
- Whether a game destroys, replaces, or relocates Tools while stored.
- Character/Humanoid re-equip behavior in a live experience.
- Persistence after rejoin, server reset, or teleport (not a feature of this Vault).
