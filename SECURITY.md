# Jkrouzt Security

**Verification boundary:** security behavior received logic tests with controlled mocks during development. No Roblox/Delta runtime validation of the gateway is recorded. Heuristic scanning is **not a sandbox** and cannot guarantee that anything is safe.

## What exists, and what does not
Jkrouzt currently has **no** URL loader, no script list and no "execute" command. The audit found exactly these ways source text becomes code:

| Route | Status |
| --- | --- |
| `plugin load` / `plugin install` (interactive) | **Reviewed** by the gateway, then compiled by it |
| Startup plugin autoload (silent) | **Reviewed**; a plugin that needs a decision is skipped and reported, never auto-approved |
| `jk.Security:Execute / Review / Run` (url, scriptlist, source) | The gateway's own entry points; any future loader must use them |
| Plugin API `api.RunSource` | Routed through the gateway |
| Nested `loadstring` inside reviewed code | **Partial**: reviewed through a wrapped `loadstring` where `setfenv` works; code can bypass it (for example `getgenv().loadstring`) |
| Plugin code calling the executor's `loadstring` directly | **Unprotected** (cannot be prevented from inside Luau) |
| `loader.luau` bootstrap (loads Jkrouzt itself from `BaseUrl`) | **Unprotected** (runs before the hub exists); use only a `BaseUrl` you control |
| `require(<asset id>)`, `GetObjects` inside reviewed code | **Unprotected**; flagged as indicators |
| `queue_on_teleport` inside reviewed code | **Unprotected**; flagged as high severity |
| A script editing `settings.json` to weaken security | **Unprotected**; flagged (`FS_SELF`), takes effect next start, surfaced by the startup reminder |

The development security audit checked that source compilation and HTTP capability use remain limited to the documented allow-list. The gateway design was reviewed against common script-hub execution paths; external projects were not copied or ported.

## The gateway (`Core/Security/*`)
`request -> address rules -> fetch once -> SHA-256 -> inspect -> Policy.Decide -> confirm -> compile -> run`

* **Same bytes.** The string that is hashed, inspected and approved is the string handed to the compiler. There is no second fetch, so it cannot change in between. `Gateway:Run` (review now, run later) re-fetches and refuses changed content; a held source is re-hashed before compile; one approval compiles once.
* **Single compile point.** `Runtime` supplies the only adapter that reaches the executor's compile primitive; `PluginManager` no longer has one and fails closed if the gateway is missing.
* **Fail safe.** Hash, scan, fetch, prompt, policy errors, telemetry and history failures never approve anything. A closed, crashed or missing prompt is Cancel. There is no timeout that approves.

### Modes
| Mode | Behaviour |
| --- | --- |
| **Full Protection** (default) | Inspects; asks about suspicious, odd-address and unknown-host sources; **blocks** sources it could not review; optional "block high risk". Block rules enforced. |
| **Warn Only** | Inspects; asks about suspicious or unreviewable sources; never blocks on its own. Block rules enforced. |
| **Disabled (reduced protection)** | No inspection, no questions. Address rules and **block rules still apply**. The status says protection is reduced; it is never called safe. |

An unrecognised saved mode recovers to **Full Protection**, never to a weaker one.

### Rule precedence (first match wins; tested)
1. Address rules: https only, no credentials, parseable (always).
2. Block rules: blocked exact hash, then blocked host (always, even Disabled). An unusable fingerprint also blocks.
3. Disabled mode: allow without inspection.
4. Trusted exact hash, or approved earlier in the same run.
5. Inspection could not run or failed: Full blocks, Warn Only asks.
6. Suspicious findings: ask (Full may block high risk if enabled).
7. Clean: ask about odd addresses (raw IP, punycode, odd port, ambiguous path) and, in Full, unknown hosts.
A trusted host never hides findings and never overrides a block rule. Hosts are matched on whole DNS labels of a parsed URL (`example.com.evil.com`, `evilexample.com`, `example.com@evil.com` do not match `example.com`).

### Inspection (`Scanner`)
Heuristic text patterns on comment-stripped source (string literals kept): dynamic execution, remote load-and-run, asset `require`, string-built function names, network requests, webhook endpoints, raw-IP URLs, IP loggers, file writes/deletes (and writes into Jkrouzt's own folder), session-cookie references, device ids, `queue_on_teleport`, and obfuscation signals (escapes, `string.char` chains, long lines, encoded blobs, look-alike names, obfuscator markers). Results: `clean` (no medium/high indicator), `suspicious`, or no verdict (`unavailable` / `failed`). **A clean result is not proof of safety.** Binary/bytecode, empty and over-512 KiB sources cannot be reviewed.

### Approvals
"Continue once" runs that source once. "Trust this exact source" stores only its SHA-256 (never the URL), so the same URL serving different content is reviewed again. Sources that could not be reviewed cannot be trusted persistently.

### History
Outcome, time, kind, mode, status, policy action/code, bounded reason, rule id, known plugin name, SHA-256 when available and (optionally) host. It never stores source text, full URLs, path or query. Plugin attribution is stored only when the gateway knows the request kind is a plugin; other caller-supplied labels are excluded. Per-plugin permissions are additive settings bound to exact plugin name and source SHA-256: explicit allow may satisfy a confirmation, deny blocks that exact version and unloads it, edited content returns to review, and the preference can be revoked. Mandatory security blocks always win. Retention by count and days; Clear at any time; history can be turned off. Existing entries remain readable.

### Telemetry (optional, separate opt-in, off by default)
Discord webhook only (exact host and path, validated by the strict parser). Sends: event/outcome, mode, highest severity and rule ids, source hash, UTC time, version. Host only with a second opt-in. Never source, URLs, player/place/server ids, IP, executor or the webhook URL. Fire-and-forget on its own task after the decision, rate limited (2 s, 30 per session); failure is recorded and ignored. The Settings screen shows exactly what would be sent.

### Existing webhook sender
The older Settings webhook sender accepted any URL containing `discord.com/api/webhooks/`. It now uses the strict parser (a plain `?wait=` / `?thread_id=` query is tolerated).

## Settings and separation
Security lives under `settings.security.*` in the existing persistence. **Reset theme customization and Reset All never touch it** (tested and audited). The Settings page has a SECURITY section: mode (Disabled needs a second confirmation), options, block/trust lists with the precedence stated, history, telemetry with preview.

## Known limitations
* No Roblox/Delta run. `bit32`, `setfenv`, `getcustomasset`, real prompt layout and real network behaviour are unverified.
* Heuristics produce false positives (many legitimate scripts use `loadstring(HttpGet)`) and false negatives (obfuscated code).
* The bundle's `Hash` uses `bit32` on Roblox; only a shim of that API was tested.
* The webhook URL is stored in plain text in `settings.json` (as the older webhook already was); do not share that file.
* Persistence caps stored strings at 200 characters; Discord webhook URLs are shorter, but a longer value would be dropped on reload.

## Game Risk Check and client diagnostics (Phase 2.20.6)

The Game Risk Check is an on-demand, read-only snapshot of the current universe/place identity, available Hub feature counts, the Jkrouzt source-review mode, and up to 500 entries from the client LogService history. It reports keyword matches for kick-, ban-, anti-cheat-, and enforcement-related wording as **heuristic signals only**. A match may be unrelated; no match is not a safety clearance. Log text is analyzed locally and is not uploaded by this check.

The check cannot observe calls to `LocalPlayer:Kick()`, determine whether a RemoteEvent caused a LocalScript to run, inspect server anti-cheat logic, or know whether the server will kick or ban a player. It does not intercept functions, suppress kicks, bypass anti-cheat, or change game behavior. The existing Security Gateway reviews only source text fetched or compiled through Jkrouzt's own gateway; it is not a sandbox and does not inspect every script in an experience.
