# Script Center — Phase 1

Base: Jkrouzt Hub V2.24.5 M7 Supported Games Dev11 Runtime Verified.

## Delivered
- First-class `core.script_center` navigation entry.
- Shared `UI/ScriptCenterPanel.luau` rendered by Modern, Classic and Mobile.
- Three internal views: Gallery, Library, Search Scripts.
- Initial Library categories: Admin, GUI, Hub, FE, FD.
- Initial known examples: Infinite Yield, Dex Explorer, Redz Hub.
- External discovery source placeholders: rscripts.net and scriptblox.com.
- Explicit trust boundary: external listings are untrusted metadata and are not compiled or executed by the panel.

## Deferred to Phase 2
- Owner-supplied Gallery inventory and script package manifests.
- Curated Library package manifests and source review.
- RScripts / ScriptBlox API client, request validation, result normalization, pagination, rate limiting and failure states.
- Any controlled install/import workflow; no direct execution of arbitrary search results.

## Validation
- Source build and bundle consistency: see build output.
- Static regression checks: see tests/script_center_phase1_static.py.
- Roblox/Delta visual runtime test: pending.
