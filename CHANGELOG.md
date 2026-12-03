# Changelog

Format based on [Keep a Changelog](https://keepachangelog.com/).
This project follows [Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-01

Everything below was verified on the machine it was written for: Nemo 6.6.3,
Cinnamon, X11, `HDMI-0 1920x1080` plus `eDP-1-1 1680x1050`, 24 desktop icons
(23 once a volume was unplugged mid-session).
Including a physical cable-out/cable-in round trip: both stores came back with
0 of 37 records different. And a hand rearrangement that was never typed: the 15
file icons were moved by mouse, saved at 17:10:09 from the gvfs store alone, and
came back at those exact coordinates after a replug and a second unplug at
17:44:24.

### Added

- `--check`: probes session type, Nemo version, both stores, topology, view
  flags, grid pitch against the coordinates actually present, and whether
  `nemo-grid-compensator` is running. Read-only.
- `--list`: the profiles in the state directory, with icon counts.
- `--save` / `--save --force` / `--snapshot`: capture both stores for the current
  topology. `--save` refuses to overwrite; `--force` keeps one generation as
  `.prev`; `--snapshot` is the unguarded path the watcher uses.
- `--restore`: stop the desktop, write both stores, read every write back,
  start it again. Carries positions in grid cells when the resolution changed.
- `--restore --dry-run`: every write printed, nothing written — not the keyfile,
  not gvfs, not the state directory, not the lock file.
- `--undo`: the arrangement from before the last restore, one deep.
- `--watch` plus `systemd/nemo-icon-layouts-watch.service`: restore on every topology
  change, and keep the current arrangement stored as Nemo saves it.
- Exit codes as API: `0` ok, `1` not manageable, `2` bad invocation, `3` no
  profile for this topology, `4` lock held, `5` overwrite refused, `6` desktop
  did not stop or return, `7` a write did not read back.
- `docs/timestamp-gate.md`: the four-row probe that established how Nemo decides
  whether to honour a stored position.
- `autostart/nemo-icon-layouts-watch.desktop`: starts the watcher when you log in.
  `systemctl --user enable` cannot do it, because Cinnamon never activates
  `graphical-session.target`.

### Fixed

- A profile entry for a file that was deleted after the capture aborted the whole
  restore: `gio set` cannot write metadata for a missing file, and the restore
  stopped there and reported itself as failed. It is now skipped by name, like a
  connector that is gone, and the remaining icons are written.

- A restore that failed part way let the next watcher tick save the half-applied
  screen over the very profile it had failed to apply. The profile is now marked
  `.restore-failed` and nothing overwrites it — not the 3 s ticks, not the
  snapshot on exit — until a restore finishes or `--save --force` replaces it.
- A panel that comes back at a different resolution was not restorable at all:
  the key carries the resolution, so the profile for the same screens at 1440x900
  matched nothing and every icon in it was skipped. A restore now falls back to
  the newest profile with the same connector set, and places **every** icon in
  it — what no longer fits is folded into a free cell of the smaller grid, never
  onto a neighbour, never left off the screen. A resolution change alone loses no
  icon and gains none. At an unchanged pitch an exact profile is still honoured
  pixel for pixel, so the live lattice keeps its column phase.
- A profile saved under `eDP-1-1` is still found after the driver renumbers the
  panel to `eDP-1-2`, which it did across a resume with the cable untouched. The
  output index is ignored when looking a profile up, and only for `eDP-*`.

- A hand rearrangement of the file icons was never saved. Their positions live in
  the gvfs metadata store and only the keyfile was watched, so the drag was
  invisible to the watcher; both stores are stat'ed now.
- A change seen while `nemo-desktop` was restarting, or before Nemo re-stamped the
  layout key, was marked as seen and never retried. The seen-state is assigned
  only after the snapshot succeeds — including when the snapshot itself fails, so
  an unwritable profile directory or a full disk no longer costs the arrangement.
- A resume hands back `xrandr` before the GPU has detected its outputs, so the
  first tick after a wake could read a half-detected topology as an unplug. A
  tick more than 30 s after the previous one now opens a 15 s quiet window.
- The test fixture stubbed `nemo`, `xrandr`, `gio`, `gsettings` and `pgrep` but
  not `notify-send`, so running the suite popped real desktop toasts.

### Notes

- The layout gate is the *absence* of `nemo-icon-view-layout-timestamp`, deleted
  on every restore because Nemo re-stamps it on every load.
- `desktop-grid-adjust` is a percentage pair, not a pixel pitch. The gsettings
  `horizontal-grid-adjust` and `vertical-grid-adjust` are dead keys.
- gvfs metadata values are all strings, `metadata::monitor` included.

### Known limitations

- Specials that appear *after* the desktop loads (a late-mounting share,
  `network://`) cannot be positioned: Nemo's transient term short-circuits the
  comparison for every special link once `keep-aligned` is on.
- Volume identity is the mount label.
- X11 and Cinnamon only, one writer at a time, one `gio` process per file.
- `--watch` polls `xrandr` every 3 s; `xrandr` changes emit no DRM uevent.
- No `.deb` yet: `make install` is the distribution mechanism.
