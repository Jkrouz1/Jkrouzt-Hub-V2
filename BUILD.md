# Building Jkrouzt Hub V2

The source tree is the source of truth. `Jkrouzt.bundle.luau` is generated compatibility output.

## Requirements

- Bash
- `find`, `sort`, `sha256sum`, `sed`, `grep`, and `cmp`

These are available in common Linux and Termux environments.

## Commands

```bash
bash build.sh
bash build.sh --check
```

`build.sh` performs a small release lint, builds the bundle deterministically, and prints the runtime version and bundle checksum. `--check` regenerates the bundle into a temporary file and compares it with the committed bundle without modifying the project.

The distributable source tree contains runtime source, build tooling, and user/developer-facing documentation only. Temporary reports, local logs, audit outputs, and generated checksum sidecars are kept outside the release archive.
