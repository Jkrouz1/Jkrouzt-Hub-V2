# Supported Games implementation report — V2.24.5 M7

## Scope
- Dedicated `Supported Games` navigation destination (`core.supported_games`).
- Home quick action directly beside `Game Risk Check`, opening the same destination.
- Shared catalog page across Modern, Classic, and Mobile renderers.
- Catalog derived from the ten game-specific source packs under `Games/*.luau`.

## Catalog behavior
- Shows game name, integration version, registered feature count, available feature count, current-experience match, and compatibility status.
- Every game is labelled `Testing` until validated in its target Roblox experience. Source presence alone is not treated as proof of stability.
- Teleport is enabled only for PlaceIds explicitly mapped in the corresponding source pack: The Intruder `8073154099`; Break In (Story) `4620170611`; Break In 2 `13864667823`; Blocks n' Props `2537430692`; SATKIA lobby `155382109`.
- No destination is invented for other packs; those entries display `Destination not verified`.

## Validation
- Supported Games static checks: 15 passed.
- All 23 Python `*_static.py` test scripts passed.
- Deterministic bundle check passed.
- Roblox Studio/Delta runtime, actual navigation visuals, and teleport behavior were not executed in this environment.


## Dev3 refinement pass (2026-11-19)
- Fixed Home quick-action routing for Classic and Modern by clearing stale search state and rendering the destination before updating navigation indicators; Modern's same-selection early return no longer blocks a Supported Games refresh.
- Corrected bundled artwork lookup to match the actual packaged `.jpg` assets, retaining `.png` as a fallback and Roblox thumbnail as the final fallback.
- Prevented card strokes from being clipped by the card's own `ClipsDescendants` setting.
- Expanded the two-step confirmation button to fit `TAP AGAIN`, then restores its original dimensions after confirmation/timeout.
- Added an explicit current-universe guard to teleport: cross-experience teleport attempts now show an actionable explanation rather than failing silently/ambiguously. Same-experience place-to-place teleport remains available.
- Runtime validation is still required before changing any game from Testing to Stable.
