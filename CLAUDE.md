# CLAUDE.md

GDExtension terminal emulator for Godot 4.3+ (C++/GDScript, built on libtsm,
libuv, node-pty).

## Testing

- `just test [unit|integration|visual]` runs the GUT suites. GUT is installed
  via gd-plug, pinned in `plug.gd` (not vendored); `just install` fetches it.
- GUT 9.7+ requires a project import pass before headless test runs:
  `godot --headless --import` once, or tests report missing GUT class_names.

## Releases

1. CHANGELOG.md entry under `## [vX.Y.Z](compare link) - YYYY-MM-DD`, and
   update the Unreleased compare link. Match the existing entry format
   exactly — reference-style issue links and contributor credits:
   `- [#NN][iNN] Fixed thing. Thanks to [@user](https://github.com/user) for reporting.`
   with `[iNN]: https://github.com/lihop/godot-xterm/issues/NN` definitions
   collected at the end of the section, and `**BREAKING**:` prefixes under
   `### Changed` where applicable. Not every entry needs an issue link.
2. Bump `version` in `addons/godot_xterm/plugin.cfg` (no leading `v`).
   Commit both files: `chore: bump version from vX.Y.Z to vX.Y.Z+1`.
3. Push, wait for green CI on the release commit, then tag `vX.Y.Z` — CI
   packages the addon and drafts the GitHub release with notes extracted
   from the CHANGELOG. Publish the draft after checking it.
