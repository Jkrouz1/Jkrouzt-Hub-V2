# M6 Implementation Report — Drop & Find Tools

## Scope

M6 adds Drop & Find workflows to Misc → Tool Utilities. It operates on actual Tool instances and reuses the M1 Tool Registry. It does not invoke private remotes, synthesize keyboard/touch input, or fabricate server confirmation.

## Architecture

- New module: `Core/ToolDropFind.luau`.
- The module receives LocalPlayer, the shared Tool Registry, and Workspace.
- Workspace discovery reuses the registry's existing bounded descendant scan (2,500 nodes / depth 10 by default); no per-frame scan was added.
- Findings retain actual Tool instance references and session IDs. Each result includes the Tool name, Workspace hierarchy path, immediate parent, distance when the character root and a BasePart are available, pickup prompt, and retrieval classification.

## Drop operations

- Drop one selected Tool, selected Tools, or all currently owned Tools.
- Activate then drop selected/all Tools.
- Sequential batches and bounded drop/retrieve loops.
- Before drop, the Tool must be a direct child of the local Backpack or Character and `Tool.CanBeDropped` must be true.
- Equipped Tools are unequipped with `Humanoid:UnequipTools()`. The implementation waits up to 0.5 seconds for the same instance to appear in Backpack before proceeding.
- Drop then requests `tool.Parent = Workspace`, verifies the local parent change, and returns `LocalDrop = true` / `ServerConfirmed = false`.
- Batch size is capped at 20 Tools, interval at 100–5,000 ms, and loop count at 10 cycles. Duplicate instance references are ignored. Loops accept cancellation predicates.

## Find and locate

- Find refreshes the shared registry and lists Workspace Tools discovered within the registry's bounded scan.
- The UI shows name, hierarchy path, distance, status, and instance ID.
- Locate reports the current hierarchy path, distance, and status. It does not teleport the character or alter the target.
- Statuses distinguish prompt detected, prompt disabled, prompt out of range, interaction required, and retrieval unknown.

## Retrieval

- Retrieval is attempted only when the Tool contains an enabled `ProximityPrompt` and the character is within `MaxActivationDistance`.
- It uses `ProximityPrompt:InputHoldBegin()` and `InputHoldEnd()` with a maximum hold of five seconds.
- It never directly reparents a Workspace Tool into Backpack/Character and never invokes arbitrary RemoteEvents/RemoteFunctions.
- After interaction, it waits up to two seconds and reports local pickup confirmation only if the same Tool instance is observed under the local Backpack or Character. This is local readback, not independent server ownership verification.
- Tools without supported prompts remain interaction-required / retrieval-unknown; users must use the game's ordinary manual interaction or another explicitly supported game mechanic.

## UI integration

Misc → Tool Utilities → Drop & Find Tools now includes:
- Drop Selected, Drop Selected Tools, Drop All Owned.
- Activate + Drop Selected / All Owned.
- Find Tools, Workspace Tool selector, Locate Selected.
- Retrieve Selected, Retrieve All Prompted.
- Loop Drop / Retrieve and Loop Activate / Drop / Retrieve.
- Stop Drop / Find Loop.

Session-local Workspace selection IDs are cleared on feature initialization. Registry updates prune stale dropdown entries without triggering a Workspace scan on every frame.

## Known limitations and authority boundaries

- Roblox does not expose a general-purpose public `Tool:Drop()` method. M6's drop is explicitly a client-local parent request after respecting `CanBeDropped`; the game/server may reject, override, or undo it. It is not a server-authoritative drop.
- The Tool must be directly parented to the local Backpack or Character to be eligible for drop. Tools in the Vault, Workspace, other-player containers, or arbitrary folders are rejected.
- A successful ProximityPrompt input call is only an interaction attempt. The game may ignore it, require line of sight, apply additional checks, or use a different pickup mechanism.
- A Tool returning locally to Backpack/Character is not independent proof of server ownership or persistence.
- Workspace search is bounded by the shared registry. It may omit Tools beyond the scan cap/depth.
- No other-player inventory mutation, private remote invocation, prompt bypass, synthetic input, or direct pickup reparenting is implemented.

## Validation

See `M6-VALIDATION.md` and `tests/m6_tool_drop_find_runtime.spec.luau`. Static tests and deterministic bundle checks passed. The Roblox Studio runtime specification has not been executed in this environment.
