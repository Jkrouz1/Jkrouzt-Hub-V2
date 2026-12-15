# Jkrouzt Admin V0.4

Jkrouzt Admin uses one command registry and one execution engine for chat input, the external command bar, and the in-Hub Admin Command Center.

## Entry points

- **Inside Jkrouzt Hub:** open the `Admin` category; the full command directory, input, results, and history-backed execution surface are embedded directly in that menu page.
- **Outside the Hub menu:** use `;cmdbar` to open the full floating command bar, or `;cmdbar2` for the smaller draggable lite bar. Both are completely hidden on startup; no mobile CMD launcher is created. The X button closes the active bar without leaving a launcher behind. Use the separate minimize control to collapse it temporarily. Reopen either bar by executing its command again.
- **Chat:** use the configured prefix (default `;`) followed by a command.

The full center is not a separate floating window and has no launcher toggle. Command history and results are owned by the shared engine, not by any particular UI.

## Command Center, command bar and history (V0.4)

- **Command Center (Hub → Admin):** *Run* pane with input, usage hint, suggestions/recent chips and a scrollable result; *Directory* pane with search (name, alias, description, category), category chips, usage and aliases per command.
- **Full `cmdbar`:** suggestions, argument hints, result panel, Up/Down recall, Tab completion, minimize and close controls.
- **Lite `cmdbar2`:** draggable compact input with Run, minimize/restore and close controls. It uses the same command model, history and execution engine.
- The current prefix is inserted automatically when either command input opens. Typed text in the Hub or the bar can still omit it; **chat still requires it**, so ordinary chat is never treated as a command. Change it in Settings → General.
- Argument errors end with `Usage: ;command <argument range>`; unknown commands suggest close matches.
- History is session-only and shared by every interface (`admin.history` in State, never written to settings). Arguments marked `Sensitive = true` in a command definition are masked in history and never offered for recall.
- Reduced motion: set `settings.ui.reduceMotion` to `true`/`false` to override the client setting.

## Documented command reference

### Core (5)

| Command | Purpose |
|---|---|
| `help [command]` | List commands or inspect one command |
| `cmdbar` | Open the full floating command bar |
| `cmdbar2` | Open the draggable lite command bar |
| `status` | Show runtime status and command count |
| `history [count]` | Show recent command results |
| `clear` | Clear command-result history |

### Modules (5)

| Command | Purpose |
|---|---|
| `features [filter]` | List modules |
| `module <name>` | Inspect module state |
| `enable <name>` | Enable a module |
| `disable <name>` | Disable a module |
| `toggle <name>` | Toggle a module |

### Players (3)

| Command | Purpose |
|---|---|
| `players` | List players in the current server |
| `whoami` | Show local player and place identity |
| `goto <player>` | Move the local character near a matching player |

### Character (15)

`position`, `velocity`, `health`, `respawn`, `sit`, `stand`, `walkspeed <16-200>`, `jumppower <50-250>`, `jump`, `hipheight <0-20>`, `noclip`, `clip`, `flight`, `unflight`, and `flyspeed <10-300>`.

### World (5)

`gravity <0-500>`, `time <0-24>`, `day`, `night`, and `brightness <0-10>`.

### Camera (6)

`fov <40-120>`, `resetfov`, `zoom <0.5-100>`, `unzoom`, `spectate <player>`, and `unspectate`.

### Visual (6)

`fullbright`, `nofog`, `fog <start> <end>`, `ambient <r> <g> <b>`, `esp`, and `unesp`.

### Server (3)

`rejoin`, `serverhop`, and `copyjobid`.

### Utility (3)

`antidle`, `fpscap <Off|30|60|120|240>`, and `notify <message>`.

This table documents the core command surface and selected command groups; `;help` and the runtime registry remain authoritative for the complete registered command set.

## Scope and safety

Commands operate on the local client/session. They do not evaluate arbitrary Luau or send arbitrary remote calls. Teleporting, camera changes, visual changes, movement, and client-side Workspace/Lighting changes may be overridden by the experience's server. `serverhop`, `copyjobid`, `fpscap`, and `antidle` require the corresponding capabilities or module availability; when unavailable they should return an error instead of silently claiming success.
