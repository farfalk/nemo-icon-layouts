# Changelog

Format based on [Keep a Changelog](https://keepachangelog.com/).
This project follows [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Wayland sessions are managed alongside X11. Nemo still runs through XWayland,
  so both stores and the write path are unchanged; xrandr must name the real
  connectors, and a session showing only XWayland placeholder outputs
  (`XWAYLAND0`, `default`) is refused with exit 1 rather than managed with
  garbage topology keys.
- Monitor identity by EDID: when every output has a distinct EDID token
  (`make.model.serial`, from Muffin's DisplayConfig on Wayland and
  `xrandr --prop` on X11), topology keys and monitor records use the token
  instead of the connector name. A profile saved in one session type then
  restores in the other under renamed connectors, and kernel renumbers no
  longer orphan profiles. Without a distinct token per output the key falls
  back to connector names, and pre-identity profiles stay reachable through a
  connector-name fallback in the auto resolve paths.

### Fixed

- The watcher no longer restart-loops every few seconds on a Wayland login: the
  session check that refused Wayland now accepts it.

## [0.1.0] - 2026-12-01

### Added

- `--check`: probes session type, Nemo version, both stores, topology, view
  flags, grid pitch against the coordinates present, and whether
  `nemo-grid-compensator` is running. Read-only.
- `--list`: the stored profiles, with icon counts. Read-only.
- `--save` and `--save --force`: capture both stores for the current topology.
  `--save` refuses to overwrite; `--force` keeps one generation as `.prev`.
- `--snapshot`: the unguarded write path the watcher uses.
- `--restore`: stops the desktop, writes both stores, reads every write back,
  starts it again. Carries positions in grid cells when the pitch changed.
- `--restore --dry-run`: every write printed, nothing written, including the
  keyfile, gvfs, the state directory and the lock file.
- `--undo`: the arrangement from before the last restore, one deep.
- `--watch` with a systemd user unit: restores on every topology switch, and
  stores the arrangement as Nemo saves it.
- An autostart entry, because a unit that waits for `graphical-session.target`
  is never started under Cinnamon.
- Exit codes as API: `0` ok, `1` cannot be managed here, `2` bad invocation,
  `3` no profile for this topology, `4` lock held, `5` overwrite refused,
  `6` the desktop did not stop or return, `7` a write did not read back.

### Fixed

- A restore killed mid-write left the desktop half applied, and the next save
  overwrote the profile it came from. The profile is now marked before the first
  write, and nothing saves over it until a restore finishes or `--save --force`
  replaces it.
- A panel that came back at a different resolution restored nothing, because the
  topology key carries the resolution. A restore now falls back to the profile
  with the same connectors and keeps every icon visible.
- A profile entry for a file deleted after the capture aborted the whole restore.
  It is skipped by name, like a connector that is gone.
- A failed write returned `1`, the code for a machine that cannot be managed. It
  returns `7`.
- The watcher stat'ed the keyfile only, so a hand rearrangement of file icons was
  never saved, and it marked a change as seen before the save had succeeded.
- The snapshot at exit ignored the rules every tick obeys, so a logout during a
  restore captured a half-written keyfile.
- A resume could read a half-detected topology as an unplug. A tick after a long
  gap now waits before acting on one.
- A profile saved under the panel's old output index is still found after the
  driver renumbers it.
- `--snapshot` cleared the failed-restore mark, and `--check` did not report one.
- Malformed input no longer kills the shell: a short profile record and a zero
  grid pitch are refused by name.
