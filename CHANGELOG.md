# Changelog

Format based on [Keep a Changelog](https://keepachangelog.com/).
This project follows [Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-01

Everything below was verified on the machine it was written for: Nemo 6.6.3,
Cinnamon, X11, `HDMI-0 1920x1080` plus `eDP-1-1 1680x1050`, 24 desktop icons.
Including a physical cable-out/cable-in round trip: both stores came back with
0 of 37 records different.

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
