# Script Center — Phase 2

Base: Jkrouzt Hub V2.24.5 M7 Script Center Phase 1.

## Delivered
- Replaced the placeholder multi-provider search source with ScriptBlox only.
- Implemented direct ScriptBlox `/api/script/search` requests through the existing HTTP capability.
- Added query search, page navigation, 20-result pages, and request/error/loading states.
- Added filters for key system, provider verification, universal/game-specific, patched status, free/paid, and sorting.
- Added result metadata for game, key requirement, provider verification, patch status, views, likes when supplied, and update date.
- Added View Code, Copy, Save, and Run actions.
- Save can create a new Uncategorized entry or attach the saved script to one of the existing Admin, GUI, Hub, FE, or FD categories. It stores source and provenance metadata under `scriptCenter.saved` in local application state; the persistence layer serializes the state tree when available.
- Run routes inline source through the existing `jk.Security:Execute` gateway; no new compile/execute primitive was introduced.
- Added the static safety notice requested by the project owner and visible ScriptBlox attribution.
- Updated all three shared UI styles through the existing ScriptCenterPanel route.

## Trust and compatibility notes
- ScriptBlox metadata is provider-supplied and is not a Jkrouzt review.
- `isPatched` is displayed as provider-reported status only; it is not treated as proof that a script works.
- Missing fields remain unknown/unavailable rather than being inferred.
- Search results are not automatically executed. The Run action uses the existing security gateway and its review/confirmation policy.
- Save is a local catalog record, not a safety endorsement.

## Known limitations
- ScriptBlox API availability, CORS/executor transport behavior, and live response compatibility have not been tested inside Roblox/Delta in this environment.
- The Save target selector supports creating a new Uncategorized entry or attaching a result to an existing named category. A full Library detail/editor workflow remains follow-up work.
- Search endpoint source availability is provider-dependent; results without inline source can still be listed but cannot be previewed, copied, saved, or run from the inline actions.
- UI layout and asynchronous rerender behavior still require Roblox/Delta visual runtime validation.
