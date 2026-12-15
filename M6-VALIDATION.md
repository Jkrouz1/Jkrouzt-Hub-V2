# M6 Validation Report

## Static regression

- M6 Drop & Find static assertions: **32/32 passed**.
- Full M1–M6, Patch 1–4, and Phase 2.20.3–2.20.9 static suite: **386/386 assertions passed across 17 suites**.
- All existing M1–M5 and historical regression scripts were rerun against the M6 source tree.

## Build checks

- `bash build.sh`: passed.
- `bash build.sh --check`: passed.
- Deterministic rebuild: two independently generated bundles compared byte-for-byte.
- Generated bundle: `Jkrouzt.bundle.luau`.
- Runtime version: 2.23.4.

## Runtime specification

`tests/m6_tool_drop_find_runtime.spec.luau` contains **27 runtime assertions** covering:
- Respect for `CanBeDropped = false`.
- Local drop request for an eligible owned Tool and same-instance Workspace parent readback.
- Explicit distinction between local drop and server confirmation.
- Workspace discovery, Locate, distance/status reporting, and prompt detection.
- No-prompt retrieval refusal without direct reparenting.
- ProximityPrompt interaction and local Backpack readback when a test interaction handler returns the Tool.
- Rejection of a foreign Workspace Tool as a locally owned drop target.
- Duplicate-safe batches, cancellation, bounded cycles, and the 20-Tool cap.

This specification has **not** been executed. No Luau compiler/parser or Roblox Studio runtime was available in this environment. Static assertions do not prove Luau syntax/runtime or live Roblox behavior.

## Explicitly unverified

- Whether a specific experience/server accepts or preserves local `Tool.Parent = Workspace` requests.
- Whether a game's ProximityPrompt pickup handler accepts client-initiated `InputHoldBegin`/`InputHoldEnd` and whether its own validation permits pickup.
- Server-authoritative drop and ownership state.
- Tool-specific activation side effects.
- Workspace Tools beyond the registry's bounded scan cap/depth.
