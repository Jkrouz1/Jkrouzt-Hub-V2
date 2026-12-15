# Bootstrapper 5.6.0

Bootstrapper is the installation and update system for **Jkrouzt Hub V2**. It is not a product rename. The Hub runtime remains independently versioned (initial payload: `2.24.5`).

## Runtime layout

- `Entry.luau` — release check, UI binding, install/update/retry orchestration.
- `GUI.luau` — adapted V4.6 presentation layer; simulated install paths have been removed.
- `Environment.luau` — executor capability detection and filesystem adapters.
- `HttpClient.luau` — normalized HTTPS GET handling for `request` variants and `game:HttpGet`.
- `Manifest.luau` — strict schema, URL, path, product and tag validation.
- `ReleaseManager.luau` — release retrieval, installed-version metadata and version comparison.
- `Downloader.luau` — bounded retries and per-file transfer.
- `Integrity.luau` — exact byte-count and SHA-256 verification.
- `Transaction.luau` — staging, backup, persistent journal, rollback and interrupted-operation recovery.
- `Installer.luau` — full-install/update orchestration.
- `bootstrapper.luau` (repository root) — generated standalone executor entry point containing all modules and GUI code.

## Install behavior

1. Check HTTP, filesystem read/write, folder creation/checking, file deletion, and SHA-256 capabilities.
2. Recover any interrupted transaction before inspecting the release.
3. Retrieve the manifest from the fixed `hub-v2.24.5` tag.
4. Detect fresh install, current install, or a newer runtime release.
5. Download managed files and verify exact byte lengths and SHA-256 values.
6. Stage the verified files under `Jkrouzt.stage`.
7. Back up existing managed files, persist the transaction journal, and commit.
8. Restore backed-up files and remove newly created files if commit fails or a later launch detects an interrupted commit.

Only `Jkrouzt.bundle.luau`, `Assets/**`, and `BootstrapperAssets/**` are accepted from the manifest. User settings, plugins, and the local installation record are outside the managed release payload. The installer does not extract ZIP files and does not rely on executor-specific rename APIs.

## Build and validate

From the project root:

```sh
bash build.sh
bash build.sh --check
bash Bootstrapper/build.sh
python3 Bootstrapper/generate_manifest.py --tag hub-v2.24.5
python3 -m unittest discover -s tests/bootstrapper -v
```

The manifest generator must be run after the runtime bundle and managed assets are frozen. Publish the repository contents under the final repository name, then create both release tags referenced by the launcher. The tag URLs are deliberately pinned; do not switch the manifest to a mutable branch URL.

## Compatibility and verification limits

The static QA checks validate generated artifacts, manifest hashes and source contracts. They do not execute Luau or verify a live executor's HTTP response shape, SHA-256 encoding, filesystem permissions, task scheduling, or Roblox GUI behavior. The current build environment has no Luau compiler and no target Roblox executor. Device-side acceptance testing is still required before calling this a verified production release.
