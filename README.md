# nemo-icon-layouts

Remember Nemo's desktop icon positions per display topology, and put them back.

One Bash script, user space, no root. Unplug the external monitor and plug it
back in: the icons return to the arrangement they had in that configuration,
every time — including where they were on the laptop panel.

```
$ nemo-icon-layouts --check
  session        x11
  nemo           6.6.3
  topology       HDMI-0=1920x1080+eDP-1-1=1680x1050
  desktop-monitor-0 auto-layout=off keep-aligned=true pitch=127x92
  result: ready
```

## Why this exists

Nemo already stores a position for every desktop icon. What it does not store is
*which display layout that position belonged to*: unplug the external monitor and
the next layout pass overwrites the stored positions with the ones it computed
for the remaining screen. Plug it back in and the old arrangement is gone.

That is a Linux-only problem. Windows keys icon positions per folder by
`WxH(dpi)` and macOS keeps them in each folder's `.DS_Store`, and both draw
desktop icons on one display only. Only X11 desktops give every output its own
desktop, so only they need a layout per topology.

Five projects come close. None arrives:

| Project | What it does | Why it is not this |
|---|---|---|
| [nemo-grid-compensator](https://github.com/bobapplemac/nemo-grid-compensator) | service, lock, journal, one adaptive layout | single monitor by design; raises `Unsupported` for more |
| [snapdesk](https://github.com/aliafacan/snapdesk) | PyQt6, `.deb`, manual slots | no timestamps, no monitor data |
| [desktop-icons-per-workspace@cardsurf](https://github.com/cardsurf/desktop-icons-per-workspace) | per-workspace CSVs | per *workspace*, not per topology; `cinnamon-version` capped at 4.0 |
| [scooch](https://github.com/sohan-bhat/scooch) | Rust, correct Nemo parsing | different goal: it reads and repairs, it does not restore per topology |
| [linux-desktop-symbole-ordnen](https://github.com/dev-core-busy/linux-desktop-symbole-ordnen) | PyQt6 GUI, both stores | no topology key, no CLI, no tests |

`nemo-grid-compensator` is the mature one and it is worth reading for its lock
and recovery journal. We build our own because its single-monitor rule is a
design decision, not a bug to patch.

Credit to `linux-desktop-symbole-ordnen` (MIT): the stop-then-write ordering and
writing both stores are its decisions, and `docs/timestamp-gate.md` is the
opposite of its third — it never bumps the layout key, we delete it, because the
probe showed the transient term is what actually gates the special icons.

## How it works

Positions live in two stores, and every verb writes both:

- `~/.config/nemo/desktop-metadata`, a GKeyFile. `[home]`, `[trash]`,
  `[computer]`, `[network]` and `[<label>.volume]` hold `nemo-icon-position`,
  `monitor` and `icon-scale`. `[desktop-monitor-N]` holds the view flags.
- gvfs metadata for real files: `metadata::nemo-icon-position`,
  `metadata::monitor`, `metadata::icon-scale`.

A topology is the sorted set of `connector=WxH` pairs. Offsets are payload, not
identity: they move when a panel changes size, and connector names survive the
renumbering that breaks an index-based key.

To make Nemo honour a stored position, `nemo-icon-view-layout-timestamp` is
deleted from the keyfile while the desktop is stopped. With no layout timestamp
Nemo skips the "is this stale?" comparison for the whole load. Nemo re-stamps the
key as it loads, so the deletion happens on every restore, never once.

The write is `gsettings set org.nemo.desktop show-desktop-icons false`, wait for
the process to go, write, read every write back, then set it to `true`. Nothing
is spawned; Cinnamon already owns that process.

A profile is one NUL-delimited token stream, so filenames with newlines, tabs or
`|` survive intact. On a topology that changed resolution, positions are carried
in grid cells and the grid phase (`px % pitch`) is preserved, so icons move by
whole cells instead of piling into the corner.

## Requirements

X11, Nemo 6.x, Cinnamon. `gio`, `xrandr`, `gsettings`, `flock`, `pgrep`, bash 4.4
or newer, coreutils. `--check` verifies all of it and exits non-zero if this
machine cannot be managed.

Wayland is out of scope: there is no per-output desktop to restore.

## Install

```sh
make install                 # the script, the systemd user unit, the autostart entry
make check                   # shellcheck + bats, before you trust it
```

The autostart entry starts the watcher when you log in, and systemd keeps it
supervised. `make install` alone does not start it in the session you are already
in:

```sh
systemctl --user daemon-reload
systemctl --user start nemo-icon-layouts-watch
```

`systemctl --user enable` is deliberately not the mechanism. Cinnamon never
activates `graphical-session.target`, so a unit wanted by it is enabled and never
started — which is exactly how the watcher disappeared at the logout of
2026-12-01 21:00. If an older install left that symlink behind, drop it once:

```sh
systemctl --user disable nemo-icon-layouts-watch
```

## Usage

```sh
nemo-icon-layouts --check                  # probe this machine, write nothing
nemo-icon-layouts --list                   # profiles in the state directory
nemo-icon-layouts --save                   # save this topology's arrangement
nemo-icon-layouts --save --force           # replace it, keeping one generation
nemo-icon-layouts --restore                # put it back
nemo-icon-layouts --restore --dry-run      # print every write, perform none
nemo-icon-layouts --undo                   # back to before the last restore
nemo-icon-layouts --watch                  # stay up: restore on a switch, keep this one saved
```

`--check`, `--list`, `--version`, `--help` and `--dry-run` write nothing at all.

Exit codes are API: `0` ok, `1` cannot be managed here, `2` bad invocation,
`3` no profile for this topology (or nothing to undo), `4` another instance holds
the lock, `5` refusing to overwrite a profile, `6` the desktop did not stop or
did not come back, `7` a write did not read back.

State lives in `~/.local/state/nemo-icon-layouts/`: `profiles/<key>/icons` plus
`topology`, `pre-restore/` for `--undo`, and `lock`. `NEMO_ICON_LAYOUTS_STATE`,
`NEMO_ICON_LAYOUTS_CONFIG` and `NEMO_ICON_LAYOUTS_DESKTOP` override the paths, which is how
the tests drive a fake home.

## Limitations

- **Internal metadata keys.** `metadata::nemo-icon-position` and friends are
  Nemo's own; no upstream API promises they stay. The timestamps gate and the
  delete-it trick are reimplemented from `nemo-icon-container.c`, and a Nemo
  change can break them.
- **Specials that appear late cannot be placed.** `is_transient` is true for
  every special link once the load is over while `keep-aligned` is on, so a share
  that mounts *after* the desktop loaded — and `network://` — gets Nemo's own
  cell. Icons present at load, including volumes, are restored exactly.
- **Volume identity is the label.** Relabelling a volume, or a locale change on
  an unlabelled one, loses its position. Two sticks with the same label swap.
- **`nemo-icon-view-auto-layout` must be off** on every `desktop-monitor-N`.
  Its default is on, and under it Nemo recomputes every slot and overwrites
  whatever was stored. The tool refuses to write rather than pretend.
- **X11 and Cinnamon only**, and it assumes `use-desktop-grid` as shipped.
- **One writer.** `nemo-grid-compensator` writes the same positions; do not run
  both. `--check` says whether it is running.
- **One `gio` process per file per direction.** 24 icons is about a second;
  5,000 would be minutes.
- **3 s polling, not udev.** An `xrandr` change on an already-connected output
  emits no DRM uevent, so the watcher sweeps instead. See `PLAN.md`.

## Uninstall

```sh
systemctl --user disable --now nemo-icon-layouts-watch  # stops it, drops any old symlink
make uninstall
rm -rf ~/.local/state/nemo-icon-layouts                  # profiles are yours to keep
```

## License

MIT. See [LICENSE](LICENSE).
