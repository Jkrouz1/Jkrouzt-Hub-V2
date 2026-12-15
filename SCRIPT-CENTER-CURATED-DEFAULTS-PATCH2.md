# Script Center Curated Defaults — Patch 2

## Added

### Script Gallery
- Jkrouzt Hub V1
- Marked `DEFAULT · DHIKA` and attributed to Dhika.

### Script Library — default entries
All entries are marked `DEFAULT · DHIKA` in the Library and carry an unverified-source warning. The defaults are seeded once; the seed markers are persisted so deleting a default entry does not cause it to reappear on every launch.

- Admin: Infinite Yield (1)
- Hub: Sirius, Owl Hub (2)
- GUI: Delta Keyboard, Dex++, Cobalt, UAI (4)
- FE: Dropkick, Emote GUI, Star Glitcher (3)
- FD: Spectrum Glitcher (Modified), Sin Dragon Head, Grab Knife (3)

Total Library defaults: 13.

## Deferred

- YARHM: the message supplied only a truncated source dump (it ends mid-property assignment). No complete loader/source URL was supplied, so it was not inserted as a runnable entry. Supply the complete `.lua`/`.luau` file to add it accurately.
- Obunga Jumpscare: the supplied source includes a loop attempting to kick every player. It was not added as a runnable default. A harmless visual-only variant can be added if supplied/approved without the kick behavior.

## Safety / provenance

- `DEFAULT · DHIKA` means this entry was supplied/selected by Dhika; it does not certify the external source as safe, maintained, compatible, or functional.
- External sources remain unverified. Review source and host before running.
- FE/FD are organizational labels, not guarantees that an effect replicates to the server or works in every experience.
- All Run actions continue through the existing `jk.Security:Execute` gateway. No new execution path was introduced.

## Validation

- `bash build.sh`: passed
- `bash build.sh --check`: passed
- `python tests/script_center_redesign_static.py`: 86/86 passed
- Roblox/Delta runtime verification: not performed in this build environment.
