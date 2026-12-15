# Changelog

## Bootstrapper 5.6.0 — implementation baseline
- Replaced the V4.6 preview-only progress path with live manifest-driven install/update callbacks.
- Added executor HTTP/filesystem/hash adapters, strict release-manifest validation, SHA-256 and byte-size verification, staged writes, backups, persistent transaction journaling, rollback, and interrupted-commit recovery.
- Kept the product identity **Jkrouzt Hub V2** and runtime version **2.24.5**; Bootstrapper is separately versioned as **5.6.0**.
- Restricted managed payload paths to the runtime bundle and packaged asset directories so user settings and plugins remain outside update writes.
- Added a standalone generated `bootstrapper.luau`, a 790-file release manifest, and static bootstrapper QA.
- Live executor / Roblox runtime verification remains pending.

## V2.24.5 M15 — public source preparation
- Added a hosted `bootstrap.luau` entry point for `Jkrouz1/Jkrouzt-Hub-V2` and documented the download command.
- Removed Escape Running Head from the supported-games catalog and project sources.
- Marked Brookhaven, Build A Boat For Treasure and SATKIA as Working · Complete in the catalog.
- Improved Build A Boat autofarm position holding so stage traversal clears velocity instead of pushing the character off-route.
- Removed the Discord community invite and described the GitHub repository as the project's static home.
- Brookhaven Seat Catch now sends the source event `1Clea1rTool1s` with `ClearAllTools` after unequipping and dropping its seat tool. The server controls the effect of this request.
- Added ignore rules for local settings files, Python caches, logs and temporary files. `settings.json` and its backup contain local user preferences and must not be included in a public upload.
- Public repository uploads, release tags, and Roblox/executor runtime behavior have not been verified from this workspace.

## V2.24.5 M14 — field-test fixes: Brookhaven Seat Catch, BABFT, MM2
- **Brookhaven Targeting removed** (the local-only illusion duplicate of real-target movement) — superseded by the
  repaired Seat Catch below. **Vehicle Speed removed** entirely (`Features/Brookhaven/Vehicle.luau` deleted).
- **Seat Catch repaired**, based on your test feedback:
  - Resting the seat exactly on the target no longer relies on a single overlap. The seat is now jogged up/down and
    forward/back around the target's live position (`jogUntilSeated`) until a fresh Touched event actually seats them,
    instead of assuming contact alone triggers it.
  - Every move (seat, destination, drop) is followed by several `RunService.Heartbeat` waits (`waitTicks`) so your own
    character's replication tick has time to reach the server before the next step — fixing the "transition was too
    fast, target followed me back" case, where the teleport-there-then-back happened faster than you replicate.
  - Release now calls `Humanoid:UnequipTools()` first (the real unequip), then force-drops to `workspace` only if that
    sent the tool back to your own Backpack (which would hide the target instead of leaving them at the destination).
  - The whole sequence now verifies the target's real position moved at least 8 studs from where it started
    (`beforePosition` / `CAUGHT_THRESHOLD`) before reporting success — a silent failure is reported as one, not as "done".
- **Build A Boat Quests removed** (did not work reliably) — `Features/BABFT/Quests.luau` deleted; Gold Autofarm, Boat
  Inspector and Progress Tracker are untouched.
- **Gold Autofarm's missing on/off switch fixed.** Its UI was a `Group` with no master `Toggle` control of its own, so
  there was no way to enable it — added `{ Caption = "Gold Autofarm", Control = "Toggle", Width = 62 }` as the group's
  first control (the same inline-toggle pattern several Universal features already use).
- **MM2 Round Timer**: now checks that `workspace.RoundTimerPart`'s SurfaceGui actually exists and has content first,
  and displays that content verbatim, rather than guessing a label out of several.
- **MM2 Toys**: a `nil` (or `false`) reply from `ReplicateToy:InvokeServer` is now treated as a failed request instead
  of a silent success.
- `tests/babft_brookhaven_static.py` rewritten for the current state; `tests/mm2_combat_static.py` extended.
- Not run in Roblox/Delta beyond your own field test of the previous Seat Catch build.

## V2.24.5 M13 — Brookhaven Seat Catch (real target movement)
- New `Features/Brookhaven/SeatCatch.luau`: holds any equipped seat-bearing tool (Couch by default, or a Bed/Cart/other
  furniture you already hold), uses the engine's own seat auto-sit to seat the picked target on it, then genuinely moves
  them — since while a tool is equipped you are its physics owner, so moving your own character for real drags the tool,
  its seat, and whoever is welded to that seat along with it. Effects: Bring To Me, Teleport To Landmark, Send To Sky
  (Free Fall), Fling Away (a short run of rising offsets to build real velocity before release), Send To Void. Releases
  by dropping the tool (`tool.Parent = workspace`) and returns you to your starting spot; every step is wrapped so a
  failed attempt (target not seated, no held seat tool) still restores your own position.
- This is distinct from the local-only illusions in `Features/Brookhaven/Targeting.luau` (unchanged): Seat Catch is a
  real, server-replicated move that depends on holding a seat item and a target actually sitting on it; Targeting's
  Bring/Teleport/Free Fall/Fling/Void remain purely cosmetic on your own screen.
- `tests/babft_brookhaven_static.py` extended to cover Seat Catch.
- Not run in Roblox/Delta; the seat auto-sit touch, the physics-ownership drag, and the drop-on-unequip behaviour are
  all standard engine mechanics, but none of this has been confirmed inside Brookhaven itself.

## V2.24.5 M12 — MM2 removals/additions, Build A Boat quests, Brookhaven targeting
- **MM2 Wall Bang removed.** It could not reliably work client-side (the server's own collision/physics still apply), so it has been taken out of `Features/MM2/Combat.luau` and the catalog rather than shipped broken.
- **MM2 additions:** Auto Grab Gun (range touch, then a hop-and-return when that is not enough), Auto Kill Murderer (gun holder, auto-shoots the murderer), Auto Kill Sheriff (murderer, auto-stabs the sheriff/hero), Notify Role (instant notification on receiving Knife/Gun, polled fallback for Innocent/Hero), Round Timer (reads `workspace.RoundTimerPart`'s SurfaceGui, on-screen overlay, 30s/10s alerts), Toys (`ReplicatedStorage.Remotes.Extras.ReplicateToy:InvokeServer(key)`, keys read live from `ReplicatedStorage.Database.Sync.Toys` with a 62-entry fallback table from the supplied source file).
- **MM2 Dodge Bullet rewritten** around the actual bullet signal: `ReplicatedStorage.ClientServices.WeaponService.GunFired` (`OnClientEvent` with origin/target vectors and the hit part); a shot aimed at or through the local character triggers an immediate sidestep.
- **Build A Boat For Treasure**: new `Features/BABFT/Quests.luau` — Quests group (pick Cloud/Target/Find Me, start, run, cancel; team-leader gated), Auto Quests (runs all three in turn), Claim River Results (auto-claims the results-frame gold). Existing Gold Autofarm, Boat Inspector and Progress Tracker are untouched; skipped movement/speed features already covered by Universal (WalkSpeed, JumpPower, etc.) — see the delivery message for the full skip list.
- **Brookhaven**: `Features/Brookhaven/Effects.luau` (YARHM-derived Fire/Smoke/Avatar-Effects/appearance) removed — those visuals are patched. New `Features/Brookhaven/Targeting.luau`: pick a player, then Bring and Teleport-to-landmark (one-shot) plus Free Fall, Fling and Void (toggled). All of these move only the target's locally-rendered position — Roblox gives each client ownership of its own character, so none of it reaches the target, other players or the server.
- New `tests/babft_brookhaven_static.py`; `tests/mm2_combat_static.py` extended to 18 features.
- Not run in Roblox/Delta; static checks only.

## V2.24.5 M11 — MM2 combat patch, restored tween coin farm, Working statuses, Dev13 test repair
- **MM2 Coins Safe Farm**: the previous tween-based farm is back (fall recovery, 75%-distance fallback, parks when the bag is full) with a fixed travel speed of **20 studs per second** (`COIN_FARM_SPEED`); the persistent-hold variant from M10 is removed.
- **MM2 combat module** (`Features/MM2/Combat.luau`, 12 features): Combat Targets (single target for sheriff shot / murderer kill / knife throw, always-targets A and B, chat prefix, hooking consent), Kill Innocents, Always Kill, Always Shoot, Wall Bang (client-only wall removal with non-colliding visual copies, restored on disable, floors and fall guard), Anti Trap, Trap ESP, Dodge Knife, Dodge Bullet, Auto Get Safe (5-stud trigger, relocates while followed, returns when the murderer leaves, moves to a map spot away from it if it camps), Knife Silent Aim (hook-based, consent gated), Admin Commands (`kill sheriff|murderer|<player>`, `fling murderer|sheriff`, `give gun`, `reveal murderer|sheriff`, configurable prefix, your own chat messages only).
- **Supported Games**: Break In (Story), Break In 2, The Intruder, Hide and Seek Extreme and Blocks n' Props are now **Working**; MM2 stays Working (Complete).
- **Dev13 test repair**: `supported_games_dev5/dev6/dev9/dev12` rewritten for the current architecture (packaged PNG covers over the native fallback, local AssetResolver, per-game status vocabulary instead of a blanket Stable claim). New `tests/mm2_combat_static.py`. README status wording updated.
- Not run in Roblox/Delta; static checks only.

## V2.24.5 M10 — Break In rebuild, TheIntruder universe detection, MM2 persistent coin farm, status filter
- **Break In (Story)** rebuilt from the Break In Production GUI reference: lobby role registration (PlaceId 3851622790) and, in the story place (4620170611), Tools & Items, Teleport, Player (heal, Cure, combat, Toxic Drown), Progress, Utilities & Cat, Auto Money / Items, Visual Money and the cat/sound loops (intervals set with sliders). **Dialogue Burst** and **Infinite Planks** (`BreakInStoryInfinitePlanks`) are kept unchanged; every other previous Break In feature was replaced. New files: `Features/BreakIn/{Shared,Lobby,World}.luau`; `Gameplay.luau` rewritten.
- **The Intruder** is matched by UniverseId only (`Games/3109731140`): no PlaceId gate, so the pack and its features stay available in every place of the experience. Monitors wait for their workspace values instead of failing immediately.
- **MM2 Coins Safe Farm**: no tween. The body is held at an explicit CFrame on every Stepped/Heartbeat (velocity cleared, noclip while collecting) just below the coin, under the floor it floats above. Coins within range are collected through the touch transmitter (`firetouchinterest`, with a `firetransmitter` fallback) without moving. In the lobby, or with a full bag, the body is held persistently at a safe position (lobby spawn, else last standing spot). MM2 is now marked **Working (Complete)**.
- **Supported Games** gains a status filter: All, Working, Testing, Upcoming, Patched, Outdated, each with a count; Upcoming includes the planned catalog (`Status = "Upcoming"`, formerly "Planned").
- Tests: `tests/break_in_integration_static.py` (new); supported-games, upcoming-catalog and dev11 tests updated. Not run in Roblox: see notes in the delivery message.

## V2.24.5 M8 — Desktop UI style (browser-style, for PC) and device-aware style selector
- New fourth style, **Desktop**: one resizable, draggable window with a Chrome-like tab strip. Sections open as tabs (X to close, middle-click closes, drag to reorder, "+" menu, Ctrl+T/W/L/Tab shortcuts); Home is the default screen when no tab is open and is not a tab; Settings is a slide-in drawer opened from the toolbar and is not a section; an address-bar style search box; status bar; minimize / maximize / close; auto UI scale for large screens with a manual override (`settings.ui.desktopScale`).
- Style selector: a fourth tile and preview; detects the device (`Core/DeviceProfile`) and marks the matching style as recommended (touch-only -> Mobile, keyboard and mouse -> Desktop, preselected on first run); choosing Desktop on a touch-only device shows a notice before continuing (Use Mobile / Continue anyway). Settings > style switch asks for a second tap in the same case.
- Existing Modern, Classic and Mobile renderers are not edited. Plugin sections that list `Styles` without `"Desktop"` still appear in Desktop when they support Modern or Classic.
- Tests: `tests/desktop_style_static.py` (new); `tools/luau_static_check.py` (new). Not run in Roblox/Delta: see `M8-IMPLEMENTATION-REPORT.md`.

# Patch 3 — Curated Defaults and Creator Attribution

- Replaced personal-name provenance with `DEFAULT FROM JKROUZT`.
- Added YARHM using the supplied ScriptBlox endpoint.
- Added creator and creator-profile metadata; added copyable creator-profile reference in saved-script details.
- Marked unknown authorship accurately for modified Spectrum Glitcher, Star Glitcher source, Sin Dragon Head and Grab Knife.
- Excluded Obunga Jumpscare.
- Added in-place metadata migration for already-installed defaults without overwriting edited source/title/folder.

## V2.24.5 M7 — Script Center reimagined in the hub's own style
- The Script Center now uses the hub theme (`Theme.Bind` copies Surface/Border/Accent tokens), so it follows every built-in and custom theme. Removed the separate navy/neon palette, gradients, glow streaks and illustration art (`UI/ScriptCenter/Art` deleted); cards, buttons, inputs, pills and section labels match the rest of the hub.
- Every destination is one fixed page sized to the hub viewport; lists scroll inside it and the hub page itself never needs to scroll.
- Landing: compact three-column layout (Gallery left, Library middle, Search right) with live previews, a quick-search box and one Open action per column.
- Gallery, Library and Search share one detail layout (info column + Source/Edit tabs; tabs on narrow pages). Gallery items now have a details page.
- Script Search: the Overview view mode is removed. Selecting a result opens a working Overview (Run, Save, Copy, source, Save-to folder, previous/next result); modes are Grid and List.
- Fixes: source viewer wraps long lines instead of clipping them; search errors are shortened and offer Try again; saved-folder card menu replaced by Rename/Delete inside the folder page (no clipped popups).
- Execution unchanged: `Widgets.Run` is still the single call site of `jk.Security:Execute`. Store, Thumbnails and Data are untouched.
- Tests: `tests/script_center_redesign_static.py` updated (88/88). Not run in Roblox/Delta.

## V2.24.5 M7 — Script Center complete redesign (Stage 7)
- Rebuilt the Script Center as modular `UI/ScriptCenter/*` (Theme, Glyphs, Art, Widgets, Landing, Gallery, Library, Search, Store, Thumbnails) behind the unchanged `UI/ScriptCenterPanel` entry points (`Render`, `PushRoute`, `Back`; added `GoHome`).
- New navy/neon visual identity: three-destination landing dashboard (blue Gallery, purple Library, cyan Search), breadcrumb headers, segmented mode switchers, native geometric artwork.
- Script Gallery: grid only, upper-left start, no invented content (catalog ships empty until scripts are added to `UI/ScriptCenterData.luau`).
- Script Library: one folder collection drives Grid, Switcher and List; New Folder, rename and delete (scripts move to Uncategorized); folder contents and saved-script details keep source view, copy, edit, move and confirmed removal; saved scripts can be run through the gateway.
- **Fixed:** saved scripts were only kept in memory and vanished when the hub was re-executed. The Library now persists to `Jkrouzt/ScriptCenter/library.json` (with `.bak`, read-back verification and honest "session only" status without file access). Old in-memory entries are imported once.
- Script Search: Grid (protruding thumbnails), List, and full-card Overview over the same results; numbered pagination; filters; permanent safety notice and "Powered by ScriptBlox.com".
- Thumbnails: asynchronous resolver (`image`, then `game.imageUrl`, then Roblox game icon), allow-listed hosts, PNG/JPEG signature and size checks, two concurrent downloads, one bounded cache folder with real deletion accounting; placeholder fallback for every failure.
- `Core/Capabilities`: Filesystem gained optional `Delete` and `List` ops (`delfile`, `listfiles`).
- Execution is unchanged: every Run is a button that calls `jk.Security:Execute`; no new execution path.
- Tests: Stage 1-6 string tests archived under `tests/legacy_script_center/`; added `tests/script_center_redesign_static.py` and `tests/script_center_redesign_runtime.spec.luau`. Not executed in Roblox/Delta.

## V2.24.5 M7 — Script Center Stage 5: Library Management
- Added saved-entry management from Script Library folders: inspect stored source, copy source, edit the title, move entries between existing folders, and remove entries with a second-step confirmation.
- Prevented duplicate ScriptBlox saves when a provider listing ID is already present; new saves receive distinct local IDs.
- Kept saved source inspection read-only and separate from execution. Script Search continues to use the existing Security Gateway.
- Added Stage 5 static regression coverage. Stage 1–5 Script Center tests, M7 integration, aimbot lifecycle/integration, and deterministic bundle checks passed. Roblox/Delta UI, clipboard, persistence, and runtime behavior remain unverified.

## 2.24.5 — Supported Games Dev11 artwork verification\n- Verified local packaged PNG artwork rendering in Delta via `getcustomasset`/`getsynasset`; native geometric artwork remains the fallback.\n- Supported game-pack compatibility statuses remain Testing pending per-game feature validation.\n\n## V2.24.5 — Supported Games Dev8

- Removed all teleport UI from Supported Games: the card **GO** button, the detail **Destinations** section (TELEPORT/CLEAR/PlaceId entry), the two-tap confirmation and the TeleportService code. The page is now a read-only catalog.
- Fixed cards stuck on the placeholder: the `rbxthumb` GameIcon request used an invalid 420x420 size (valid: 150, 256, 512), so it never loaded. Now 512x512.
- Covers are embedded in the bundle (`UI/SupportedGamesCovers`, 320x180 palette PNG, regenerated by `tools/generate_game_covers.py`) and written to the executor workspace on demand, so artwork no longer depends on the Assets folder being installed.
- Artwork chain: installed PNG -> embedded cover -> rbxthumb 512 -> downloaded GameIcon -> placeholder.
- Tests updated for the removal; embedded-cover checks added. Not executed in Roblox/Delta.

## V2.24.5 — Supported Games Dev7 artwork fallback correction

- Fixed the fallback state machine: when a packaged PNG is absent, the `rbxthumb` attempt now proceeds to downloaded Roblox GameIcon caching if the thumbnail URI also fails. The previous Dev6 chain only invoked the download after a packaged PNG had failed, so the most common path (no locally extracted package assets) never reached it.
- Aligned executor-global discovery with `Core/Capabilities`: checks `getgenv()` first, then the module environment; supports `request`, `http_request`, and `syn.request` before relying on `game:HttpGet` alone.
- Downloads official Roblox Universe GameIcon PNGs through the thumbnails API, writes them via `writefile`, converts them through `getcustomasset`/`getsynasset`, and retries workspace-root caching if nested folders cannot be created.
- Added one-per-game `SupportedGames` warning diagnostics when every artwork source fails; the visible placeholder remains and changes its hint to “Artwork unavailable”.
- Updated regression tests for the corrected no-packaged-PNG -> rbxthumb -> downloaded-PNG path. Source build and deterministic bundle checks pass; Roblox/Delta artwork rendering still requires runtime confirmation.

## V2.24.5 — Supported Games Dev5 polish

- Packaged cover art is now the supplied PNG set, normalised to 640x360 (16:9). Square covers (MM2, Brookhaven, Build A Boat) are letterboxed over a blurred copy so nothing is cropped; stale JPG duplicates removed.
- Artwork loader disconnects its `IsLoaded` listener once an attempt settles, so no listeners linger on cards.
- Placeholder hint, page footer, README and data comments now describe the PNG-only contract.
- Added `tests/supported_games_dev5_static.py` (PNG signature, 640x360, no JPGs, listener cleanup).
- Runtime (Roblox/Delta) behavior not tested here.

## Supported Games v2 (Dev2)
- Cards instead of rows: a 2-column grid with artwork, a soft bottom shade carrying name, status and feature count; Showcase (one large card, no scrolling) and List layouts selectable from the page (remembered).
- Pressing a card expands it into a detail view: overview, facts, destinations and every feature of the pack (live availability for the current experience).
- Artwork: Assets/Games/<slug>.png, then the Roblox game icon of the UniverseId, then a drawn placeholder that prints the expected file name (see Assets/Games/README.md).
- Teleport: tap-twice confirmation, TeleportInitFailed feedback, fallback call form, and an optional user-entered PlaceId for games whose packs map none.
- Supported Games now ranks right after Home in every style, and the page renders inside an error guard with a visible message instead of going blank.

# Changelog

## V2.24.5 — Gloss refinement and contextual background settings

- Reworked the Gloss background toward glass-light references: translucent glass bubbles with a bright rim and inner arc, faceted hexagons, rounded dot-matrix tiles, rain beads, soft bokeh orbs and drifting light dust over an ambient haze.
- New **Shape** setting: Mixed (default), Orb, Ring, Hexagon, Rounded, Droplet, Speck. Mixed draws from the glass shapes only; Speck is selectable on its own.
- New **Mood** setting (colour set): Theme (default, follows the accent), Ocean, Neon, Nebula, Mint, Night, Rain.
- New **Haze** (ambient glow strength, 0-1) and **Dust** (0-40 tiny drifting specks) settings.
- Shape and Mood are persisted as whole-number indexes by ThemeStore and shown as dropdown pickers at the top of the Gloss block in the Theme Editor; the other settings remain sliders. Legacy string names are still accepted by the renderer.
- Added textures `bokeh-ring`, `bokeh-hex`, `bokeh-tile`, `bokeh-drop` and `bokeh-haze` (generated by `tools/generate_gloss_textures.py`). Missing textures fall back to native rounded Frames with a rim and glint.
- Larger, brighter shapes (size range and opacity raised) so the look reads closer to the references.
- Performance bounds preserved: pooled instances only (32 shapes, 40 dust, 6 haze), static items untouched on ticks, shared EffectManager scheduling, quality governor also thins dust. Roblox/executor rendering has not been run here; only static checks and a rough off-engine mock were.
- Reworked Effects Panel background settings to construct only the settings card belonging to the applied background. The background selector and preview remain available; settings switch after Apply Background triggers the existing interface regeneration. The default theme resolves to Constellations.
- Added explicit Active Background Settings heading and a Gloss guidance card linking to Theme Editor background controls.

## V2.24.5 — Supported Games catalog

- Added a dedicated **Supported Games** navigation destination, separate from Script Center and feature categories.
- Added a Home quick action immediately beside Game Risk Check; it opens the same Supported Games page.
- Added a catalog for the ten game-specific packs present in `Games/*.luau`, with integration version, feature availability counts, current-experience indication, and compatibility status.
- All entries remain **Testing** until validated in their target Roblox experiences; the UI does not infer Stable from source-file presence.
- Teleport actions are enabled only for PlaceIds explicitly mapped by the corresponding game-pack source. Other destinations are labelled unverified and are not actionable.
- Integrated the page into Modern, Classic, and Mobile renderers.
- Static tests and deterministic bundle checks passed. Roblox/Delta visual and teleport runtime validation remains pending.

## V2.24.2 — Stable Aimbot Integration on M7

- Used the V2.23.4 M7 UI-corrected package as the integration base; retained the M7 Misc Tool Utilities, Home artwork restoration, supported-game gamepad section icons, Admin shield-check icon, and default-hidden Misc navigation section.
- Integrated the complete stable V5.1.0 aimbot implementation: `Core/AimEngine`, `Core/AimDetect`, and the hardened `Core/EntityTracker`, plus the PC/Mobile settings and targeting UI.
- Preserved the M7 **PC master switch** (`PC Aimbot`) and **Mobile master switch** (`Mobile Aimbot`) as registry-bound controls in the respective feature panels. Both platform modules remain independent and OFF by default.
- Consolidated PC and Mobile definitions into `Features/Universal/Aimbot.luau`; removed the duplicate legacy `AimbotMobile` source registration while retaining the public `AimbotMobile` feature name and admin command compatibility.
- Added the V5.1.0 lifecycle/hook static regression suite and an M7 integration contract test. Static validation and deterministic bundle checks are recorded in the accompanying integration report. Roblox/executor runtime behavior was not executed in this environment.

## V2.23.4 — Home Artwork and Navigation Correction
- Restored the Home dashboard's stable Roblox GameIcon thumbnail implementation (`rbxthumb://type=GameIcon`) from V2.1.8; removed the symbolic overlay that could leave a gamepad/emoji in place of the actual game artwork when the thumbnail did not load.
- Kept supported-game section/navigation icons on the shared `gamepad` asset across Modern, Classic, and Mobile renderers. Home remains `home`, and feature-level semantic icons remain independent (including Admin's `shield-check`).
- Added `core.misc` to the default-hidden navigation set. Misc remains available through Settings → Tabs & Sections and is not pinned or advanced-mode-only.
- Updated corrective static checks for the exact Home-thumbnail, supported-game section-icon, Admin-icon, and Misc visibility contracts. Static suites and deterministic bundle verification passed; Roblox runtime/UI rendering was not executed here.

## Misc Tool Utilities — M2 Individual Grip Customization (WIP; not a release)
- Extended `Core/GripController` while preserving its existing public `Apply`, `ApplyBuiltin`, `Reset`, and `ResetAll` behavior.
- Kept each Tool instance's first captured original `Grip` in weak-key storage; subsequent applications update the active Grip without replacing that instance's baseline.
- Added explicit original-baseline capture, restore-original, per-instance status, tracked live Tool enumeration, persistent-apply marking, bounded batch application, and retry-safe handling when restoring a Grip fails.
- Added Hat, Shoulder, ShoulderLeft, and ShoulderRight Grip arrangements. These are held-Tool Grip transforms only, not actual accessory attachments.
- Expanded the Misc UI with persistent apply, selected multi-Tool apply, all-owned-Tool apply, restore selected, restore all adjusted Tools, and custom template rename/delete controls.
- Custom templates remain limited to 12 entries with 1–24 character alphanumeric/underscore names; rename collisions and missing templates are rejected. Existing custom template persistence and selection remain compatible.
- Persistent means the same live Tool instance retains its Grip through unequip; it does not survive Tool replacement/destruction, rejoin, or server reset. No remote calls, synthetic input, Handle resizing, or hit-range changes were added.
- M2 static assertions and all existing static regression suites passed; bundle rebuild and deterministic check passed. Luau runtime and in-game Grip behavior remain unexecuted in this environment.

## Phase 2.20.1 — Aimbot Activation Controls (user-confirmed; not a release)
- Added a registry-bound PC Aimbot master switch while preserving the existing V2 PC runtime implementation.
- Added a separate `AimbotMobile` feature with its own registry-bound master switch, independent settings namespace, and OFF-by-default state.
- Integrated the reference Mobile module with its `Core/AimEngine` and `Core/AimDetect` dependencies; the reference engine and detector source files are preserved verbatim.
- Registered Mobile immediately after PC in the Universal feature pack.
- The V2 capability registry does not currently provide the optional `Hooking` capability; hook-dependent Silent mode therefore remains unavailable and reports that limitation. No new hook capability was added in this phase.
- Build and static integration checks passed. User confirmed the PC/Mobile activation work functions; exact device/game test matrix was not recorded.

## Phase 2.20.2 — Admin Prefix Automation and Command Consistency (WIP; not a release)
- Added automatic prefix insertion and cursor placement when opening the floating command bar and entering the embedded Command Center Run pane.
- Reinserted the prompt after command submission while preserving suggestion selection, Tab completion, and Up/Down history recall.
- Normalized recalled commands against the current prefix and collapsed repeated leading punctuation to prevent duplicate prefixes.
- Added a configurable 1–3 punctuation-character prefix in Settings → General; updates the shared Admin engine and persists in settings state.
- Added the explicit `cmdbar` command for opening the floating bar; retained `cmd` for the command browser and routed `cmds`/`commands` to their existing `help` aliases.
- Added the `cmdbar` command to the built-in command registry and updated its startup count invariant.
- `bash build.sh` and `bash build.sh --check` passed; static integration assertions passed. Luau CLI and live Roblox UI/runtime tests remain outstanding.


## Phase 2.20.3 — Universal Lifecycle Foundation (WIP; not a release)
- Added `Core/UniverseLifecycle` to capture `GameId` (universe), `PlaceId` (place), and `JobId` independently and classify new sessions.
- Observed `LocalPlayer.OnTeleport` and `TeleportService.TeleportInitFailed` when available; recorded pending destination metadata in the shared runtime environment.
- Persisted the last universe/place identity in `settings.lifecycle.lastSession` as a fallback when executor shared state does not survive.
- Bound teleport event cleanup to the existing lifecycle Scope and runtime shutdown sequence.
- Retained GameId-based game-pack loading and the existing PlaceId checks inside place-specific packs.
- Cleared known game-specific settings namespaces on a different-universe transition while retaining universal preferences.
- Did not add executor auto-queue or destination auto-execution. The loader must run in the destination; this phase classifies the new session after it starts.
- Build and 19 static lifecycle and regression assertions passed. Luau runtime and live teleport tests remain outstanding.

## Phase 2.20.5 — Misc and Tool Utilities (WIP; not a release)
- Added `Core/ToolUtilities` as a shared inventory controller and registered `Features/Universal/ToolUtilities` in the universal `Misc` category.
- Added inventory refresh, manual Tool selection, equip-selected, and standard `Tool:Activate()` controls.
- Added confirmed best-effort bulk activation capped at 20 Tool calls; unequipped Tools may ignore activation and game/server logic remains authoritative.
- Added cancellable sequential activation with per-Tool equip/activate, configurable 100–5000 ms spacing, and restoration of the previously equipped Tool when it remains available.
- Added persistence-safe named Tool setups (up to 20 Tool names each) with save, load, and sequential execution.
- Explicitly documented Roblox's one-equipped-Tool-per-Humanoid limitation; Equip All reports the platform limitation instead of pretending to equip every Tool.
- No direct remote calls, cooldown edits, input spoofing, or server-validation bypasses were added. Existing Admin `toolinfo`, `toolhandle`, `toolgrip`, and `resettool` commands remain untouched.
- Phase 2.20.5 static assertions and prior Phase 2.20.3/2.20.4 regression assertions passed; bundle build and deterministic build check passed. Luau runtime and live Roblox tests remain outstanding.

## V2.23.2 — Story Game Feature Completion
- Expanded Break In NPC combat coverage to standard, boss, front, Pizza miniboss, and Brute targets with one bounded hit request per living NPC.
- Added Break In Apple, Cat, and bedtime healing actions plus a paced TV dialogue-skip sequence.
- Expanded Break In 2 with auto cash collection, auto Uncle Pete quest interaction, kitchen food spawning and configurable placement, private lobby teleport, self-damage/slip controls, full preparation routes, and additional dynamic destinations.
- Added rate-limited Break In 2 self-heal, heal-all, and NPC combat loops.
- Added Break In 2 hidden-item ESP, Full Bright, local hostile-NPC gathering, and reversible local scene/house/prop/NPC/other-player visibility controls.
- Registered the new Break In 2 WorldTools and Advanced modules.
- Kept Universal movement features shared; no duplicate Noclip or Infinite Jump registrations were reintroduced.
- Arbitrary player deletion/limb deletion/freezing/killing and server-disruption loops remain replaced by local-only visual equivalents where applicable; no other-player or server-wide destructive operation is invoked.

## V2.23.1 — Story Game Feature Parity
- Restored Break In 2 lobby Hacker/Nerd Kid role request controls using the source `OutsideRole` remote; server entitlement checks remain authoritative.
- Restored The Intruder's source-backed `changeValue` behavior for electricity restoration and awareness, plus both Anxiety and AnxietyAmount handling.
- Removed game-specific Noclip and Infinite Jump duplicates from The Intruder and Break In 2; Universal movement controls remain available.
- Restored Blocks n' Props Auto-finish behavior for both roles: Tower objective routing and Destroyer self-reset without deleting character parts.
- Preserved all V2.23.0 game packs and existing Universal features.


## 2.23.0
- Added Break In (Story), Break In 2, The Intruder, and Blocks n' Props game packs.
- Added game-specific inventory, training, healing, NPC interaction, navigation, threat monitoring, role/objective, and local movement helpers based on the supplied references.
- Added UniverseId and PlaceId gating so lobby/unsupported places do not expose incompatible gameplay controls.
- Replaced destructive player/server disruption operations with local or role-aware alternatives.
- Preserved existing game packs and shared navigation.

## 2.22.1
- Fixed SATKIA category registration and Modern/Classic navigation identity.
- Cleaned release-only metadata and diagnostic artifacts from the distributable.

## V2.23.3 — Universal Aimbot RC1

- Added the standalone Universal Aimbot module.
- Added target selection, aim-part selection, FOV radius, smoothing, team check, wall check, and configurable hold activation.
- Reused the existing module lifecycle and settings controls.
- Kept the existing ESP implementation unchanged; no ESP, tracers, player overlays, or remote calls were added.


## V2.23.4 — Admin Expansion, Game Identity & Asset Reliability RC1

- Expanded the Admin registry to 99 built-in commands plus the `plugin` manager command (100 total).
- Added bounded local workspace/part inspection and property tools, Tool inspection and reversible local adjustments, camera controls, CFrame flight, vehicle utilities, and client diagnostics.
- Retained the existing F4 command bar, shared command engine, suggestions, history, argument hints, and Tab completion.
- Added game-specific Home card symbols and explicit game names as a fallback when Roblox game thumbnails fail to load.
- Replaced several broken semantic icon mappings with PNG assets that are actually packaged.
- Local-client changes are not represented as server-authoritative; Roblox replication and game validation may override them.

## Phase 2.20.6 — Client Protection Diagnostics (WIP; not a release)
- Added a user-initiated, read-only Game Risk Check to Settings → Security and the Home Dashboard quick actions near Open Console.
- Added bounded analysis of up to 500 existing client LogService history entries, including warning/error counts and weak keyword signals for kick-, ban-, anti-cheat-, and enforcement-related wording.
- Reports current universe/place identity, Hub feature availability counts, and the Jkrouzt source-review mode with its actual scope.
- Distinguishes caution, review-output, limited-visibility, and no-matching-signals states; unavailable logs are not treated as clean, and a clean scan is not a safety clearance.
- Explicitly documents that local Player:Kick calls, RemoteEvent-to-LocalScript causality, server anti-cheat, and server kick/ban decisions are not observable through this client check.
- No hooks, metamethod interception, kick suppression, anti-cheat bypass, remote invocation, background polling, report upload, or game-state mutation added.
- Phase 2.20.6 static assertions (21) and Phase 2.20.3–2.20.5 regression assertions (60) passed; bundle build and deterministic build check passed. Luau runtime and live Roblox tests remain outstanding.
## Phase 2.20.7 — Hidden engineering sections and visibility controls

- Added an explicit, persistent Advanced visibility controls switch under Settings > Tabs & Sections.
- Gated Console, System diagnostics, Controls Lab, and Controls gallery behind advanced mode; all remain hidden by default.
- Kept per-section Show/Hide and ordering controls available only after advanced mode is enabled.
- Disabling advanced mode hides engineering pages without deleting individual visibility preferences.
- Home and Settings remain pinned for navigation and recovery.



## Phase 2.20.8 — GripPos Customization Foundation (WIP)
- Added shared local Grip controller with six built-in templates and bounded XYZ position/rotation editing.
- Added up to 12 persisted custom Grip templates in Misc > Tool Utilities.
- Routed Admin `toolgrip` and `resettool` through the shared Grip controller.
- Added a cosmetic local-only Tool orbit preview using sanitized, anchored, non-interactive Handle clones (maximum six).
- No hitbox/reach extension, remote invocation, cooldown bypass, or server-validation bypass.
- Static validation and runtime verification status is recorded in `PHASE-2.20.8-VALIDATION.txt`.

## V2.23.4 — Phase 2.20.9 Integration and Regression
- Audited Phase 2.20.1–2.20.8 integrations and preserved the V2.23.4 product identity.
- Fixed `resettool` restoration order so the Admin baseline wins after combined legacy `toolhandle` and SharedReach adjustments.
- Added 34 cross-phase static integration assertions and an 11-assertion runtime integration harness.
- Static suite and deterministic build pass; Roblox runtime verification remains pending.

## Patch 1 — Supported Game Icons (2026-11-15)
- Added explicit supported-game identity metadata in `UI/IconRegistry.luau`, including Roblox GameIcon thumbnail URIs keyed by UniverseId.
- Updated the Home dashboard to display the supported game's Roblox thumbnail, with the packaged `Assets/Icons/PNG/gamepad.png` as the graceful fallback.
- Standardized game-specific navigation category icons to the gamepad icon.
- Kept unsupported experiences labeled as Universal and left game-pack detection/registration unchanged.
- Added `tests/patch_1_supported_game_icons_static.py` (6/6 assertions).

## Patch 2 — Admin Command Bar Overhaul (2026-11-15)
- Added a separate `cmdbar2` command that opens a compact draggable lite command bar.
- Added minimize/restore and close controls to both the full and lite bars.
- Kept both presentations hidden on startup; the touch launcher is visible only when neither bar is open.
- Reused one `CommandBarModel` and the same Admin execution engine for both presentations, including shared history, prefix normalization, and result publication.
- Closing/minimizing a bar only changes presentation visibility; it does not disable the Admin runtime.
- Preserved F4/Escape behavior and updated the built-in command-count invariant from 100 to 101.
- Added `tests/patch_2_command_bar_static.py` (16/16 assertions).

## Patch 3 — Tool Utilities Multi-Select (2026-11-15)
- Replaced the single-selection-only inventory action flow with a persistent multi-select Checklist using the built-in ALL/NONE controls.
- Added a selected-Tool sequential activation action, using the existing bounded equip/activate sequence and cancellation path.
- Added save-selected setup support; loading a saved setup now restores the checklist selection.
- Refresh now rebuilds the live checklist and prunes selections for Tools no longer in the inventory.
- Removed the Equip All UI button, its notification handler, and the one-equipped-Tool warning panel from the Tool Utilities page. The legacy Core EquipAll guard remains unused by the UI for compatibility.
- Preserved the single-Tool selector for individual equip and Grip operations, plus inventory-wide best-effort activation.
- Added `tests/patch_3_tool_multi_select_static.py` (16/16 assertions).

## Patch 4 — Notification Suppression and Restore (2026-11-15)
- Added a category-scoped `Never show again` action to Info/Success toasts, using a stable sanitized `NotificationKey` (defaults to the notification title/category).
- Suppressed categories persist under `settings.notifications.suppressed` through the existing settings persistence system.
- Warning/Error notifications and notifications explicitly marked `Critical` are never suppressible; callers can also opt out with `CanSuppress = false`.
- Preserved existing custom toast actions; the suppression action is placed alongside them.
- Added a dedicated Notifications category in Settings with a live suppressed-category summary and a Restore Suppressed action.
- Reset saved preferences now also clears notification suppression.
- Added `tests/patch_4_notification_suppression_static.py` (15/15 assertions).


## Corrective clarification — navigation icons and command-bar activation

- Clarified Patch 1: the gamepad icon applies to supported-game navigation sections only. The Home dashboard retains its original Roblox GameIcon thumbnail and original fallback symbol; no Home thumbnail presentation change is intended.
- Completed the supported category map for Build A Boat For Treasure, Escape Running Head, and Hide and Seek Extreme, in addition to the previously mapped supported packs.
- Clarified Patch 2: removed the persistent mobile `CMD` launcher completely so it cannot occupy the mobile jump-control area.
- Floating command bars remain hidden on startup and can be opened only by executing `cmdbar` or `cmdbar2`. The X control closes the bar; the separate minimize control remains the only minimization behavior. Escape closes an open bar; F4 no longer opens one.


## Misc Tool System — M1 (WIP)
- Added `Core/ToolRegistry.luau`, a session-scoped registry keyed by actual Tool instances, with unique session IDs, Backpack/Character/Workspace classification, registered storage containers, event-driven updates, explicit refresh, and bounded Workspace discovery (2,500 nodes / depth 10 by default).
- Added `Core/ToolOperationEngine.luau`, a shared bounded sequence runner with Equip, Activate, Unequip, Delay, and Checkpoint actions; cancellation, pause/resume, previous-equipment restoration, loop limits, finite checkpoints, and a 300-second engine time cap.
- Integrated instance-ID checklist selection and live inventory counts into Misc → Tool Utilities. Legacy name-keyed selections are migrated once; session IDs are cleared on later launches. Saved setups remain persistence-safe name records and resolve duplicate names to distinct current instances in order.
- Added single/selected/all sequential equipment, saved-setup equipment, single and sequential activation, equip/activate/unequip sequences, bounded equipment and activation loops, pause/resume/cancel, and PC-key / mobile-touch logical checkpoints.
- Preserved the legacy best-effort Activate All API and existing Grip / Orbit controls. The old clone-based Orbit remains explicitly marked as preview mode for the later M4 redesign.
- Added M1 static and runtime test specifications plus implementation and validation reports. Static checks pass; runtime specification and live Roblox behavior remain untested. Runtime version remains 2.23.4; this is WIP, not a release.


## Misc Tool System — M2 (WIP)
- Extended `Core/GripController.luau` with per-instance original Grip baselines, bounded six-axis editing, persistent application scoped to the same live Tool instance, safe batch application, status reporting, and retryable restoration.
- Added Classic, Forward, Side, Back, High, Low, Hat, Shoulder, ShoulderLeft, and ShoulderRight Grip presets plus up to 12 custom individual templates. Hat/Shoulder remain Grip arrangements, not actual accessory attachments.
- Preserved the shared controller used by Admin and Misc; Grip changes remain local presentation changes and do not modify hit range, Handle size, remotes, or server validation.
- Added M2 static and runtime specifications. Static checks and deterministic bundle build pass; Roblox runtime verification remains pending.

## Misc Tool System — M3 (WIP)
- Added `Core/MultiToolGripTemplates.luau` with ordered multi-Tool Grip templates, built-ins Head Tower / Long Stick / Floating Aura, bounded 20-step validation, persistence-safe names, duplicate-instance rejection, exact same-session Tool ID matching, and explicit selected-instance-order remapping after a session change.
- Added a recorder that captures each selected Tool's actual instance ID and either its current Grip or the editor Grip values; supports finish, save, apply, rename, delete, and duplicate for up to 12 custom templates.
- Encoded persisted steps as string-keyed `step_1`…`step_N` records to remain compatible with the existing settings sanitizer, which discards numeric array keys.
- Added a registry session token so a persisted `tool-1` ID from an older session cannot accidentally resolve to a different current Tool that reuses that numeric ID.
- Clarified that Tool.Grip is hand-relative and cannot create simultaneous world-space formations; Roblox's normal one-equipped-Tool behavior remains unchanged. The three named built-ins are ordered per-Tool Grip arrangements, not actual towers/sticks/auras around the character.
- Added M3 static and runtime specifications. Static checks and source build pass; Luau/Roblox runtime execution remains pending. Runtime version remains 2.23.4; this is WIP, not a production release.

## Misc Tool System — M4 (WIP)
- Replaced the clone-based Orbit preview with `Core/ToolOrbit.luau`, which operates on actual Tool instances for Tool Orbit, Following Trail, and Tool Pets.
- Added a separate session-ID based Fun Tool selection checklist and bounded controls for radius, speed, height, spacing, and following distance.
- Supports direct-child Backpack and Workspace Tools with one BasePart Handle. Backpack Tools are temporarily parented to Workspace and restored on Stop if the original parent still exists and the game has not externally moved the Tool.
- Captures and restores Handle transform, physics flags, assembly velocities, and original parent. Stop All disconnects frame and lifecycle listeners and restores eligible instances.
- Automatically stops on Tool transfer/destruction detection, Humanoid death, character respawn, and feature Stop/Destroy. Only one effect can control a Tool set at a time.
- Equipped/Character Tools, multi-part Tool assemblies, and nested Workspace-folder Tools are rejected. No Tool clones, new joints, remotes, synthetic input, or Tool destruction are used.
- Explicitly documented that all movement/reparenting is local presentation and can be overridden by server/game scripts; no replication or gameplay result is claimed.
- Added M4 static and Roblox Studio client runtime specifications. Static assertions pass; Roblox runtime execution remains pending. Runtime version remains 2.23.4; WIP only.


## Misc Tool System — M5 Temporary Tool Vault (WIP)
- Added `Core/ToolVault.luau`, a session-only container for actual locally owned Tool instances, registered with the shared Tool Registry as `Vault`.
- Added Store Selected / Store All Owned, Restore Selected / Restore All, and non-destructive Remove from Vault (restore to Backpack) controls in Misc → Tool Utilities.
- Captures original parent/location per instance, verifies parent changes, caps total Vault records at 20, and reports duplicates, capacity skips, destroyed instances, external moves, and restore failures. Unavailable records can be cleared without changing surviving Tools.
- Restore uses the original parent when still valid, falls back to the current Backpack when needed, and avoids reparenting into a stale Character after respawn.
- Feature teardown attempts restoration and preserves the Vault Folder if restoration fails or unknown children remain; it never destroys original Tools.
- Vault is temporary and client-local only. No DataStore, cross-game persistence, arbitrary remotes, or server-authoritative ownership claim was added. Game/server scripts may override or undo local reparenting.
- Added M5 static and Roblox Studio client runtime specifications plus implementation/validation reports. Static tests pass; runtime execution remains pending. Runtime version remains 2.23.4; WIP only.


## Misc Tool System — M6 Drop & Find Tools (WIP)
- Added `Core/ToolDropFind.luau` for actual-instance local drop requests, Workspace Tool discovery, ProximityPrompt-based retrieval attempts, and bounded drop/retrieve sequences.
- Drop accepts only direct local Backpack/Character Tools with `CanBeDropped == true`; equipped Tools are unequipped through the standard Humanoid API before a local Workspace parent request. The result explicitly states that server confirmation is unavailable.
- Find reuses the Tool Registry's bounded Workspace scan and reports instance ID, name, hierarchy path, distance, enabled/disabled pickup prompt state, and retrieval classification.
- Retrieval uses only enabled in-range `ProximityPrompt:InputHoldBegin()` / `InputHoldEnd()` interactions and confirms only local parent readback to Backpack/Character. It does not call arbitrary remotes or directly reparent a found Tool into inventory.
- Added selected/all drop, activate+drop, Find/Refresh, Locate, Retrieve Selected/All Prompted, bounded loop drop/retrieve and activate/drop/retrieve, and cancellation controls. Limits: 20 Tools per batch and 10 cycles.
- Added M6 static and Roblox Studio client runtime specifications plus implementation/validation reports. Static checks and deterministic bundle checks pass; Roblox runtime execution remains pending. Runtime version remains 2.23.4; WIP only.


## Misc Tool System — M7 Final Integration + Block Tool Mesh Removal (WIP)
- Added `Core/ToolMeshController.luau`, modeled on Infinite Yield's `blocktool` implementation in `EdgeIY/infiniteyield` `source`: enumerate Tool descendants and destroy only instances where `IsA("SpecialMesh")` is true.
- Added Block Selected Tools and Block Equipped Tools (Infinite Yield-style Character child scan) to Misc → Tool Utilities. Both actions operate only on actual locally owned Tool instances directly parented to the local Backpack or Character; Workspace and Vault Tools are rejected.
- Deliberately does not remove `MeshPart` geometry, `BlockMesh`, `CylinderMesh`, Decals, textures, or the Handle. This mirrors the reference's `SpecialMesh` target rather than broadening mesh deletion.
- The operation is destructive for the live instance and has no built-in undo. It is client-local and does not claim server replication. Legacy HopperBin is not included because the shared registry tracks Tool instances only. No remotes or executor-only APIs are used.
- Completed M7 integration audit for M1–M6 module wiring, UI lifecycle cleanup, status updates, and historical regression suite. Ordinary inventory refresh no longer emits an informational toast.
- Added M7 static integration checks and a Roblox Studio runtime specification. Static/build/package validation is reported separately from unexecuted in-game runtime verification. Runtime version remains 2.23.4; WIP pending Roblox runtime testing.

## V2.25 development — Gloss / Bokeh background
- Added Gloss as a new selectable background effect without replacing Constellations, Space Dust, Star Fall, Wireframe, Topography, Mosaic, or Image.
- Added a pooled, hybrid bokeh renderer: animated drifting/pulsing lights plus static lights, a high-alpha feathered soft-focus texture, varied orb sizes, and a blue/cyan/teal/warm-white palette.
- Refined Gloss after target-client screenshots: removed the weak ring-like appearance, increased usable texture alpha, added smaller light specks, and improved density/brightness defaults.
- Gloss is registered through the shared EffectManager and respects hidden-window gating, reduced-motion static mode, performance degradation, and lifecycle cleanup.
- Added bounded per-style Gloss settings to ThemeStore and exposed Gloss in the custom Theme Editor.
- Runtime validation in Roblox/executor is still required; static integration checks do not prove visual output or device performance.


## V2.24.5 — Script Center Phase 1
- Added Script Center as a first-class navigation destination across Modern, Classic and Mobile.
- Added the three-page shell: Script Gallery, Script Library and Search Scripts.
- Added the initial Library taxonomy: Admin, GUI, Hub, FE and FD.
- Reserved Gallery for curated owner-approved scripts; inventory will be populated after source review.
- Added RScripts and ScriptBlox source placeholders. API-backed discovery is not yet enabled.
- Search results are treated as untrusted metadata; this phase does not compile or execute discovered code.

## Script Center Stage 1 — Navigation Foundation
- Replaced the initial tab strip with a three-destination entrance and section-level Back navigation.
- Added responsive rounded destination cards with native geometric artwork.
- Added a navigation stack foundation for future nested Library routes.

## Script Center Stage 2 — Gallery Grid
- Added a responsive four-column square Gallery grid with native geometric artwork and compact curated cards.
- Added Built-in/User-added origin labels and an explicit owner-curated empty state.

## Script Center Stage 3 — Library
- Added Grid, Scroll, and Switcher Library presentation modes backed by one shared saved-script collection.
- Added folder counts, nested folder navigation, and saved-entry provenance display.

## Script Center Stage 4 — Script Search service UI (2026-11-20)
- Reworked Script Search into a dedicated ScriptBlox discovery surface, visually distinct from the curated Gallery and personal Library.
- Added a discovery hero, larger query field, grouped provider filters, sort and save-destination controls, richer result cards, and explicit loading/error/empty states.
- Preserved ScriptBlox attribution and a static third-party safety notice. Clarified that provider verification is not a Jkrouzt safety review.
- Retained View Code, Copy, Save, pagination, and the existing `jk.Security:Execute` gateway. No automatic execution or raw `loadstring` path was added.
- Used native geometric result artwork as a safe fallback; arbitrary external provider image URLs are not treated as Roblox image assets.

## Script Center Runtime Patch 1
- Moved thumbnail downloads to the dedicated executor-managed `JkrouztThumbCache/` folder, separate from the Jkrouzt source/config workspace.
- Added a persistent thumbnail manifest so cached files can be recovered on restart without relying on optional `listfiles` support.
- Improved folder-creation compatibility when an executor exposes `makefolder` but not `isfolder`.
- Expanded thumbnail diagnostics to show the last failure, blocked host and cache-index persistence state.
- Moved Script Center Run work into a spawned task so yielding third-party source does not hold the UI callback open; all execution still goes through `jk.Security:Execute`.
- Added honest long-running status reporting; no forced cancellation or execution-timeout bypass was introduced.
- Added runtime-spec coverage for manifest-based cache recovery. Luau/Roblox/Delta runtime validation remains pending.


## V2.24.5 M7 — Script Center Finalization Patch 4

- Finalized curated creator attribution and default provenance.
- Updated FE Star Glitcher source reference and Spectrum Glitcher provenance.
- Added local Script Center thumbnail assets and CustomAssets rendering for Gallery/Library.
- Added migration for metadata and thumbnail paths on existing seeded defaults.
- Kept YARHM, UAI, and Spectrum Glitcher on fallback artwork pending dedicated supplied images.


## V2.24.5 M7 — Pending Additions Patch
- Added persistent Modern maximum-sizing unlock (82–135% scale, expanded surface/dock caps).
- Added Spectrum Glitcher, UAI, and YARHM user-supplied Script Center thumbnails.
- Corrected Grab Knife and Sin Dragon Head creator attribution.
- Kept the future animated Style Selector out of this patch.


## V2.24.5 M7 — Style Selector Replacement

- Replaced the legacy centered text-row startup chooser with the separator-led Jkrouzt Style Selector v0.4.3.
- Integrated the selector with the existing Bootstrap lifecycle and Hub State persistence.
- Bundled the approved Modern, Classic, and Mobile preview screenshots under `Assets/Previews/`.
- Routed preview and brand assets through the Hub AssetResolver.
- Preserved a rollback copy of the previous `Core/StyleChooser.luau`.
- Added Remember/Do not show again persistence handling and retained startup/outro safety timeouts.
