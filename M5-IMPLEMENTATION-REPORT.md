# M5 Implementation Report — Temporary Tool Vault

## Scope

M5 adds a temporary in-game Vault for actual locally owned Tool instances. It is intentionally not a DataStore, cross-game save system, or server-authoritative inventory feature.

## Architecture

- New module: `Core/ToolVault.luau`.
- The module creates or reuses `Jkrouzt_ToolVault`, a Folder parented under LocalPlayer.
- The shared `Core/ToolRegistry` registers the Folder as `Vault` / `Stored`, so the live inventory summary can account for vaulted Tools.
- Vault records are keyed by actual Tool instance identity. Each record stores the Tool reference, registry session ID, original parent, original location, stored time, status, and last error.
- The Folder and records are session-local. Nothing is written to settings persistence or DataStore.

## Operations

1. Store one selected Tool, selected Tool instances, or all currently owned Tools.
2. Restore one selected Tool or all stored Tools; clear records only for destroyed/unparented instances.
3. Remove a Tool from the Vault by restoring it to Backpack. The operation never destroys the original Tool.
4. Inspect live stored/missing counts and per-entry status.

## Safety and limits

- Only direct children of the local Backpack or current Character are eligible for storage.
- Workspace Tools, other-player Tools, and arbitrary foreign containers are rejected.
- Total Vault records are capped at 20, including unavailable records. Unavailable records can be cleared without touching surviving Tool instances.
- Batch operations are duplicate-safe and report failures and items skipped due to capacity.
- Every parent change is verified after assignment.
- Restore refuses to overwrite a Tool that the game moved outside the Vault.
- If the original parent is gone, Backpack is used as a fallback. A Tool whose original parent was an old Character is not returned to a stale character after respawn.
- Failed restoration keeps the record and Vault Folder available for retry.
- Teardown never destroys stored Tools. The Folder is destroyed only after all tracked Tools are restored and the Folder is empty; unknown children cause the Folder to be preserved.

## UI integration

Misc → Tool Utilities now includes **Tools Save Management / Vault** with Store Selected, Store All Owned, a session-ID Vault selector, Restore Selected, Restore All, and Remove from Vault (restore to Backpack). The inventory summary includes Vault count. Ordinary registry refreshes do not create notifications.

## Known Roblox limitations

Reparenting is performed by the local client and can be rejected or reversed by the game/server. The Vault cannot guarantee that a Tool remains stored if the server destroys or replaces it. It does not bypass ownership checks, invoke private remotes, or claim cross-session persistence. A destroyed/unparented Tool cannot be restored; its failure remains visible rather than being reported as success.

## Validation

See `M5-VALIDATION.md` and `tests/m5_tool_vault_runtime.spec.luau`. Static tests and source/build checks are available. The runtime specification requires Roblox Studio client execution and has not been run in this environment.
