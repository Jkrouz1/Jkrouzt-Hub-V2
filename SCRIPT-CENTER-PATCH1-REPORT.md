# Script Center Runtime Patch 1

Status: source changes implemented; static/build checks completed. Delta/Roblox runtime acceptance remains pending.

## Library folder taxonomy

The default Library seed set remains unchanged:
- Admin — administrative utilities and command interfaces.
- GUI — inspection and interface utilities.
- Hub — curated multi-feature hubs.
- FE — server-replicated features only where legitimately supported.
- FD — client-only visual or filtered utilities.

Uncategorized is a system folder shown when it contains saved scripts. Example script names in the data file are taxonomy examples, not preloaded entries. User-created folders remain supported.

## Run handling

- The single execution call site remains `jk.Security:Execute`.
- The gateway call now runs in a spawned task so a yielding source does not hold the Search button's UI callback open.
- The UI reports that a run has not returned after 20 seconds, without claiming it has been stopped. Jkrouzt does not attempt to kill arbitrary third-party code.
- Completion/error notifications distinguish a gateway review rejection from code that began running and then errored.
- This change does not bypass review, disable scanning, add a raw compilation path, or guarantee that a source with an infinite loop will complete.

## Thumbnail cache

- Cache files are now stored in the dedicated executor-managed `JkrouztThumbCache/` directory, outside the `Jkrouzt/` project/config tree.
- This is not Roblox's internal ContentProvider cache. It uses executor file storage and `getcustomasset`/`getsynasset`, where available.
- A persistent `index.json` tracks cached thumbnails so they can be re-adopted after restart even when `listfiles` is unavailable.
- Existing `listfiles` support remains as a fallback for discovering earlier files in the configured cache directory.
- Cache status now exposes the most recent failure, blocked host and index-write state.
- Folder creation supports executors that expose `makefolder` but not `isfolder`, with a write/read probe when a folder may already exist.
- The cache remains bounded by configured file-count and byte limits. Eviction is only counted when deletion is verified; without working `delfile`, the cache stops growing at its limit.

## Validation

- `python3 tests/script_center_redesign_static.py`: 83/83 checks passed.
- `bash build.sh`: completed; generated bundle from source tree.
- `bash build.sh --check`: generated bundle matches source tree.
- `tests/script_center_redesign_runtime.spec.luau` was extended to cover manifest-based restart recovery without `listfiles`, but was not executed here because a Luau/Roblox runtime is unavailable.
- No Delta device behavior is claimed as verified. On-device acceptance is still required for `task.spawn` execution behavior, actual executor timeout behavior, folder access, HTTP image download, custom asset resolution and persistence across hub re-execution.

## Known runtime dependency

If thumbnails still show placeholders, the Search filter status line should now show a reason such as missing HTTP/file/custom-asset capability, cache-folder failure, unsupported image format, blocked image host, write/read failure, or custom-asset resolution failure. The actual ScriptBlox image CDN host must be added to the allow-list only after it is observed from a real API response and validated.
