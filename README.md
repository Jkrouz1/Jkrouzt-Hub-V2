# Jkrouzt Hub V2

**Current version:** 2.24.5  
**Project:** [Jkrouzt-Hub-V2](https://github.com/Jkrouz1/Jkrouzt-Hub-V2)  
**Distribution:** GitHub Releases — manual workspace installation

Jkrouzt Hub V2 is a static, flexible Roblox client-side project and the continuation of Version 1. Its source modules, generated bundle, and release archives are maintained in this repository. There is no community Discord server.

## Download and launch

The official distribution method is downloading the complete runtime archive from GitHub Releases and extracting it into the executor workspace.

### Manual installation

1. Open the [GitHub Releases page](https://github.com/Jkrouz1/Jkrouzt-Hub-V2/releases).
2. Download the runtime archive matching the version you want, for example `Jkrouzt-Hub-V2-v2.24.5.zip`.
3. Extract the archive into your Delta Workspace directory.
4. Confirm that the extracted folder is named `Jkrouzt`.
5. Execute the local loader:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Jkrouz1/Jkrouzt-Hub-V2/refs/tags/bootstrapper-v5.6.0/bootstrapper.luau"))()
loadstring(readfile("Jkrouzt/loader.luau"))()
```

The archive contains the modular runtime, its assets, configuration, and plugin directory. The loader reads the modules and packaged assets from the local workspace. No Bootstrapper installation or runtime module download is required.

### Alternative bundle launch

The generated standalone bundle is also included in the runtime archive. It can be launched with:

```lua
loadstring(readfile("Jkrouzt/Jkrouzt.bundle.luau"))()
```

The modular source tree is the primary runtime source of truth. The bundle is a generated compatibility alternative.

### Bootstrapper status

Bootstrapper V5.6.0 is deprecated as the primary distribution and installation method. Its source, historical release, and existing version tag are retained for project history and compatibility. Critical maintenance fixes may still be applied, but new runtime distribution uses GitHub Releases and manual extraction.

The product name remains **Jkrouzt Hub V2**. Bootstrapper is not a replacement product name.

## Release tags

The repository uses separate tags for the Hub runtime and the legacy Bootstrapper:

| Tag | Purpose | Status |
|---|---|---|
| `hub-v2.24.5` | Jkrouzt Hub V2 runtime release | Current runtime baseline |
| `bootstrapper-v5.6.0` | Standalone Bootstrapper V5.6.0 | Deprecated |

The runtime and Bootstrapper versions are independent. The runtime release tag identifies the source corresponding to the downloadable runtime archive. The Bootstrapper tag is retained and should not be moved or deleted as part of the distribution change.

## Aimbot integration (V5.1.0 engine, M7 controls retained)

The PC and Mobile aimbot definitions share the stable V5.1.0 engine and detector. M7's independent registry-bound **PC Aimbot** and **Mobile Aimbot** master switches remain the first controls in their respective settings panels; both modules remain OFF by default. The integration imports the stable target tracking, lifecycle, hook ownership, and compatibility handling without replacing the rest of the M7 hub. PC and Mobile continue to use independent settings namespaces and registry states.

Silent-aim hook installation remains gated by explicit session consent and the separate compatibility-risk acknowledgement when the name-based heuristic reports possible anti-cheat signals. Those signals are not proof. Do not test against other players or live public games. Static tests do not prove Roblox/executor runtime behavior.

## Game packs

- **Break In (Story):** item requests, food and med-kit support, training, plank refresh/automation, safe interaction, bounded TV dialogue-skip sequence, NPC combat requests across standard and boss folders, player healing requests, and Cat/Apple/bedtime healing methods.
- **Break In 2:** item and armor requests, all-equipment workflow, training, self/all-player healing (one-shot and rate-limited loops), NPC/barricade interactions, cash and outside-item collection (one-shot and auto), Uncle Pete quest interaction (one-shot and auto), kitchen food spawning with placement slot, secret-ending requests, NPC interactions, Golden Apple interaction, expanded dynamic location shortcuts, private-lobby teleport, self-damage/slip controls, hidden-item ESP, and Full Bright. Lobby places expose Hacker/Nerd Kid role requests through the source `OutsideRole` remote; the server remains authoritative for access.
- **The Intruder:** intruder/room/power monitoring, automatic hide sequence, source-backed electricity restoration and awareness requests through `changeValue`, Anxiety/AnxietyAmount assistance, prompt hold-time reduction with restoration, and survival status.
- **Blocks n' Props:** role/objective status, opposing-team highlights, Tower objective routing, role-aware Auto-finish (Tower route / Destroyer self-reset), and local KillBrick mitigation.

## Supported Games

The dedicated **Supported Games** page catalogs the nine game-specific packs present in `Games/*.luau`. It is a standalone navigation destination and is also reachable from the Home quick action beside Game Risk Check. Each entry shows the integration version, registered feature availability, whether it matches the current experience, and a conservative compatibility status. Each entry carries a maintainer status: **Working**, **Testing**, **Upcoming**, **Patched** or **Outdated**; the page has a filter for each, and Upcoming also lists the planned catalog. Entries marked **Complete** have been signed off for this project version. These labels are not a guarantee that every feature works in every server, executor or game update. Teleport is enabled only for destinations explicitly mapped by the source pack; unverified destinations are not guessed.

## Universal feature reuse

Movement and convenience capabilities are shared rather than duplicated in game packs. Use Universal **Noclip**, **InfiniteJump**, **WalkSpeed**, **JumpPower**, and **AntiIdle** for all supported experiences. Break In 2 and The Intruder no longer register duplicate movement modules. The game-specific packs retain only their unique gameplay behavior.

## Local alternatives and remote behavior

Where the reference used world-wide deletion or repeated destructive actions, this release provides reversible local equivalents: local hide of the scene/house/selected props/hostile NPCs/other player avatars, with original visibility and touch state restored when disabled; local hostile-NPC gathering; and local hazard mitigation. These do not mutate other players or server state. Source-derived RemoteEvents are called with observed arguments where retained; a successful local `FireServer` call does not prove server acceptance. Lobby role requests are not a promise of free entitlements. Server checks remain authoritative.

The references also contain arbitrary remote deletion of player characters/limbs, player freezing/killing, whole-server destruction, and server-crash loops. Those exact server-wide effects are not reproduced. The local equivalents preserve the user's visual/local scene-control workflow without applying harmful effects to other players or disrupting the server. This distinction is intentional and documented rather than silently omitting the feature family.

## Game registration

Game packs are loaded by Roblox **Universe ID** and gate controls by PlaceId.

| Experience | Universe ID | PlaceId |
|---|---:|---|
| Break In (Story) — gameplay | `1318971886` | `4620170611` |
| Break In 2 — gameplay | `4807308814` | `13864667823` |
| Break In 2 — lobby | `4807308814` | `13864661000`, `14775231477` |
| The Intruder | `3109731140` | `8073154099` |
| Blocks n' Props | `905198065` | `2537430692` |

## Build and validation

### Runtime bundle

Run `bash build.sh` to regenerate `Jkrouzt.bundle.luau`. Run `bash build.sh --check` to verify that it matches the source tree.

### Runtime release archive

The runtime release archive should contain a top-level `Jkrouzt/` directory with:

- `loader.luau`
- `Jkrouzt.bundle.luau`
- `Config/`, `Core/`, `Features/`, `Games/`, `UI/`, and `Admin/`
- `Assets/`
- `Plugins/`

Do not include the Bootstrapper implementation or Bootstrapper-only assets in the runtime archive. Keep the Bootstrapper source in the repository for historical compatibility and critical maintenance.

The release archive should be named using the runtime version, for example:

```text
Jkrouzt-Hub-V2-v2.24.5.zip
```

Validate the archive before publishing:

```bash
unzip -t Jkrouzt-Hub-V2-v2.24.5.zip
```

### Deprecated Bootstrapper build

The following commands are retained for Bootstrapper maintenance only:

```bash
bash Bootstrapper/build.sh
python3 Bootstrapper/generate_manifest.py --tag hub-v2.24.5
```

Do not treat Bootstrapper build or manifest generation as part of the normal runtime release workflow.

## Runtime notes

No Luau compiler/parser or live Roblox/Delta runtime was available for this build. Remote requests, prompt automation, local ValueBase changes, collision/physics changes, and teleportation require in-game verification and may be corrected or ignored by the server. This release's delimiter scan is not a substitute for a Luau parser.

## Misc Tool Utilities (M1–M7)

- M1 provides an instance-aware Tool Registry and bounded equipment/activation sequence engine.
- M2 provides individual per-instance Grip editing, presets, persistent application for the same live Tool instance, and original-Grip restoration.
- M3 provides ordered multi-Tool Grip templates and an actual-instance recorder. Built-ins are Head Tower, Long Stick, and Floating Aura; these are hand-relative Grip configurations applied to selected Tools in order, not simultaneous world-space formations.
- Custom multi-Tool templates use persistence-safe string-keyed step records. Recorded IDs are exact only in the source registry session; after rejoin, unmatched steps map to the current selected Tool order.
- M4 adds actual-instance Tool Orbit, Following Trail, and Tool Pets with reversible local transforms/physics and Stop All cleanup. Backpack/Workspace eligibility and server-authority limitations are explicit.
- M5 adds a temporary session-only Tool Vault for locally owned instances, with selected/all storage, selected/all restoration, failure tracking, and non-destructive removal. It is not DataStore or cross-game persistence.
- M6 adds bounded Drop & Find workflows: local-only drop requests for eligible `CanBeDropped` Tools, Workspace descendant discovery with location/distance/status, and retrieval only through enabled in-range `ProximityPrompt` interactions. No arbitrary remotes or direct pickup reparenting are used; local drop and retrieval readback are not server-authoritative proof.
- M7 adds Infinite Yield-style Block Tool controls: remove descendant `SpecialMesh` instances from selected locally owned Tools or equipped Character Tools. It does not remove `MeshPart` geometry, `BlockMesh`, `CylinderMesh`, textures, Decals, or Handles. The operation is destructive for the live client instance and has no built-in undo; legacy HopperBin instances are not included.
- Local Grip edits do not extend hit range, alter Handle size, invoke remotes, or bypass server validation. Roblox Studio runtime verification remains required.

## Client diagnostics

Settings → Security includes an on-demand Game Risk Check, also available from the Home quick actions. It summarizes current place identity, Hub feature availability, source-review mode, and weak keyword signals from up to 500 existing client log entries. It is read-only and does not upload the report. It cannot observe local kick calls, remote-to-LocalScript causality, server anti-cheat, or server moderation; a clean report is not a safety guarantee. See `SECURITY.md` for scope and limitations.

## Advanced navigation sections

Console, System diagnostics, Controls Lab, and the Controls gallery are engineering-oriented pages. They are hidden from the navigation by default and are only listed in Settings > Tabs & Sections after the user enables **Advanced visibility controls**. Enabling advanced mode does not automatically show those pages: each page remains hidden until explicitly shown. Turning advanced mode off hides the pages again while preserving each page's individual visibility preference. The Misc section is also hidden by default, but remains available directly in Settings > Tabs & Sections without requiring Advanced visibility controls. Home and Settings remain pinned and cannot be hidden.

## M1–M2 implementation details

The M1–M2 foundation provides an instance-aware Tool Registry and shared Equipment / Activation sequence engine, plus per-instance Grip customization. Tool selection uses per-session instance IDs (so duplicate names remain distinct), and the registry monitors the local Backpack, Character, bounded Workspace discovery, and explicitly registered storage containers. The UI includes sequential Equip All, selected and inventory activation sequences, bounded loops, pause/resume/cancel, live inventory counts, and PC/mobile logical checkpoints.

Grip customization includes bounded XYZ and RX/RY/RZ editing, per-instance original-baseline capture, selected and selected-batch application, all-owned-Tool application, persistent application for the current live Tool instance, restore-one/restore-all, six original presets plus Hat/Shoulder visual Grip arrangements, and up to 12 custom templates with rename/delete. Hat/Shoulder presets only position the held Tool; they do not create accessory attachments.

Roblox normally equips one Tool per Humanoid; Equip All is sequential. Tool activation is a local API request, not proof of a server-side gameplay effect. Persistent Grip applies only to the same live Tool instance and does not survive instance replacement, destruction, rejoin, or server reset. The live-instance Fun Tool Works and temporary Tool Vault are implemented as M4 and M5. See `M1-IMPLEMENTATION-REPORT.md`, `M1-VALIDATION.md`, `M1-STATUS.txt`, and `M2-IMPLEMENTATION-REPORT.md` / `M2-VALIDATION.md`. Source implementation is complete; Roblox runtime verification is pending.

## Misc Tool System — M4 Fun Tool Works

- Tool Orbit, Following Trail, and Tool Pets use actual Tool instances rather than cloned Handles.
- Direct-child Backpack and Workspace Tools with a single BasePart Handle are supported. Backpack Tools are temporarily moved into Workspace for the local effect and restored on Stop when safe.
- Equipped Tools, multi-part assemblies, and nested Workspace-folder Tools are excluded. Stop All restores captured transforms, physics flags, velocities, and original parent when possible.
- Effects are local presentation only; server/game scripts may override or undo client-side changes. No replication or gameplay effect is guaranteed.
- See `M4-IMPLEMENTATION-REPORT.md`, `M4-VALIDATION.md`, and `M4-STATUS.txt`. The Roblox Studio client runtime specification is included but has not been executed.

## Misc Tool System — M5 Temporary Tool Vault

- The Vault stores the same locally owned Tool instances in a temporary Folder under LocalPlayer and registers that Folder with the shared Tool Registry.
- Store selected/all owned, restore selected/all, and remove from Vault (restore to Backpack) are available in Misc → Tool Utilities. Capacity is 20 total records; unavailable records can be cleared without touching surviving Tools.
- Original parent/location are tracked per instance. Failed storage/restoration, destroyed Tools, external parent changes, and unknown Folder children are reported; the Vault Folder is preserved if teardown cannot safely empty it.
- This is session-only local storage, not DataStore or cross-game persistence. Server/game scripts may override local reparenting. The Roblox Studio runtime specification is included but has not been executed.
- See `M5-IMPLEMENTATION-REPORT.md`, `M5-VALIDATION.md`, and `M5-STATUS.txt`.

## Misc Tool System — M6 Drop & Find Tools

- Added `Core/ToolDropFind.luau` for selected/all eligible owned Tool drop requests, activate-then-drop, bounded batches, bounded drop/retrieve loops, and cancellation. Drop eligibility respects `Tool.CanBeDropped`; equipped Tools are normally unequipped through `Humanoid:UnequipTools()`.
- A drop is implemented as a verified local parent request to Workspace. Results explicitly report `ServerConfirmed = false`; games/servers may reject, override, or undo the local change. This is not represented as a server-authoritative drop.
- Find reuses the shared Tool Registry's bounded Workspace descendant scan and reports actual Tool instance ID, name, hierarchy path, distance when available, prompt status, and retrieval limitations.
- Retrieval only attempts enabled, in-range Roblox `ProximityPrompt` interactions via `InputHoldBegin` / `InputHoldEnd`. It never invokes arbitrary remotes, directly reparents a found Tool into Backpack, or reports success unless the same instance is observed under the local Backpack/Character. Even that is only local readback, not independent server ownership verification.
- Added selected/all drop, activate+drop, Find/Refresh, Locate, Retrieve Selected, Retrieve All Prompted, loop drop/retrieve, loop activate/drop/retrieve, and Stop controls. Operations are capped at 20 Tools and 10 cycles.
- Tools without supported prompts are classified as interaction-required or retrieval-unknown; disabled/out-of-range prompts are marked not currently retrievable.
- Added M6 static and Roblox Studio client runtime specifications plus implementation/validation reports. Static checks and deterministic source build pass; runtime execution remains pending. Runtime version is 2.24.5; Roblox runtime verification remains pending.

## Gloss background (included in V2.24.5)

Gloss is an additional selectable background style, separate from interface styles and independent of the existing Constellations, Space Dust, Star Fall, Wireframe, Topography, Mosaic, and Image effects. It uses a bounded pool of photographic-style soft-focus light orbs, with broad feathered halos, a range of sizes including small specks, and blue/cyan/teal accents with occasional warm-white highlights. Most lights animate gently while the remaining lights stay static. The shared EffectManager controls updates, visibility, reduced-motion behavior, performance degradation, and cleanup. A bundled transparent bokeh texture is used when local asset loading is available; a lightweight native GUI fallback is provided otherwise. Gloss settings are stored with custom-theme background animation settings and can be adjusted in Theme Editor. Roblox/executor runtime appearance and performance remain unverified until tested in the target client.

## Interface selector replacement (V2.24.5 M7)

The startup chooser is now the separator-led Jkrouzt Style Selector v0.4.3, integrated through `Core/StyleChooser.luau`. The existing `Bootstrap -> StyleChooser.Run -> registry:Activate()` lifecycle remains unchanged. The three approved screenshots are bundled in `Assets/Previews/`. See `STYLE-SELECTOR-INTEGRATION-REPORT.md` for behavior, persistence semantics, rollback location, verification, and the in-game acceptance checklist.
