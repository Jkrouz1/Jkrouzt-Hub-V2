# M4 Implementation Report — Fun Tool Works

## Summary

M4 replaces the old clone-based Orbit preview with a reversible controller that moves actual Tool Handle instances for local presentation. It provides three modes: Tool Orbit, Following Trail, and Tool Pets.

## Architecture

- `Core/ToolOrbit.luau` owns the single active effect session.
- `Features/Universal/ToolUtilities.luau` supplies selected Tool instances from the shared `ToolRegistry`, UI settings, and lifecycle callbacks.
- The feature has a separate `settings.tools.funSelectedTools` checklist keyed by registry session IDs. These IDs are cleared at initialization to prevent persisted IDs from resolving to unrelated Tools after a rejoin.
- The controller accepts at most six unique Tool instances and clamps all motion parameters.

## Instance handling

Eligible Tools must be direct children of the local Backpack or Workspace, have a BasePart named `Handle`, and contain exactly one BasePart. Equipped/Character Tools and multi-part Tools are rejected.

Backpack Tools are temporarily reparented to Workspace for the duration of the effect. Their original parent and Handle state are captured before modification. Stop restores the original CFrame, anchored/collision/touch/query/massless flags, assembly velocities, and original parent when the original parent still exists and the Tool remains under Workspace. Workspace Tools remain in Workspace and have their original transform and physics state restored.

The controller does not clone or destroy Tools, create welds/attachments, call remotes, or synthesize input. If the game/server transfers or destroys a Tool while the effect is active, the controller stops and does not forcibly override the external change.

## Lifecycle

One effect session is active at a time. Starting another mode stops and restores the previous session first. Cleanup disconnects RenderStepped, Tool ancestry listeners, Humanoid.Died, and CharacterAdded listeners. Feature Stop and Destroy call the same cleanup path.

## Roblox/server limitations

This is local presentation, not a server-authoritative feature. Client-side CFrame, physics, and parent changes may be rejected or overwritten by the game/server and are not claimed to replicate. No gameplay advantage or effect on another player's inventory is promised. Other-player targeting is not exposed in the UI.

## Known limitations

- Direct-child Backpack and Workspace Tools only; nested Workspace folders are excluded.
- Single-BasePart Tools only.
- Equipped Tools excluded.
- Destroyed or externally transferred instances cannot be restored by the controller; this is reported rather than silently overwritten.

## Validation

See `M4-VALIDATION.md`. Static source assertions and deterministic build checks do not replace the included Roblox Studio runtime specification.
