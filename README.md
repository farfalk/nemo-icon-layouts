# nemo-icon-layouts

Remember Nemo's desktop icon positions per display topology, and put them back.

One Bash script, user space, no root. Unplug the external monitor and plug it
back in: the icons return to the arrangement they had in that configuration,
including where they were on the laptop panel.

```
$ nemo-icon-layouts --check
  session        x11
  nemo           6.6.3
  topology       HDMI-0=1920x1080+eDP-1-1=1680x1050
  desktop-monitor-0 auto-layout=off keep-aligned=true pitch=127x92
  result: ready
```

## Why this exists

Nemo stores a position for every desktop icon, but not which display layout the
position belonged to. Unplug the external monitor and the next layout pass
overwrites the stored positions with the ones it computed for the remaining
screen. Windows and macOS draw desktop icons on one display only, so neither has
this problem. An X11 desktop gives every output its own.

Five projects overlap and none restores a layout per display set:
`nemo-grid-compensator` (one adaptive layout, single monitor by design),
`snapdesk` (saves and restores positions from a GUI), `scooch` (moves the
wallpaper clear of the icons, not the icons), cardsurf's applet (per workspace)
and
[linux-desktop-symbole-ordnen](https://github.com/dev-core-busy/linux-desktop-symbole-ordnen)
(GUI, named profiles saved by hand, no working per-topology key). Credit to the
last for stopping the desktop before writing, and for writing both stores. It
never bumps the layout timestamp; this tool deletes it, for the reason below.

## How it works

Positions live in two stores, and every writing verb writes both:

- `~/.config/nemo/desktop-metadata`, a GKeyFile with `[home]`, `[trash]`,
  `[computer]`, `[network]` and `[<label>.volume]` sections.
- gvfs metadata for real files: `metadata::nemo-icon-position`,
  `metadata::monitor`, `metadata::icon-scale`.

A restore stops the desktop, deletes `nemo-icon-view-layout-timestamp` from
every group, writes both stores, reads every write back and starts the desktop
again. With no layout timestamp Nemo skips its staleness comparison for the whole
load, so every stored position is honoured, specials included. Nemo re-stamps the
key as it loads, so the deletion happens on every restore, never once.

A topology is the sorted set of `connector=WxH` pairs, without offsets: those move
when a panel changes size. A panel that comes back at another resolution uses the
profile for the same connectors and places every icon in it, folding what no
longer fits into a free cell rather than off the screen.

`--watch` sweeps `xrandr` every 3 s and stores the arrangement as Nemo saves it,
so a hand rearrangement is kept without typing `--save`. It polls rather than
using udev, because a change on an already-connected output emits no DRM uevent.
At startup it treats the boot as a switch: if a saved profile for the live
topology differs from the current stores it restores it, and if they already
match it does nothing, so a normal login does not restart the desktop.

## Requirements

X11 and Wayland, Nemo 6.x, Cinnamon. `gio`, `xrandr`, `gsettings`, `flock`,
`pgrep`, bash 4.4 or newer. `--check` probes the session type, bash, those five
commands, both stores and the view flags, and exits non-zero when this machine
cannot be managed. It does not check the Cinnamon version or the Nemo version,
only that Nemo answers. On Wayland, Nemo still runs through XWayland and xrandr
must name the real connectors (modern XWayland passes them through); a session
whose xrandr shows only placeholder outputs (`XWAYLAND0`, `default`) is refused,
because a topology key built from them would be garbage.

## Install

```sh
make install                 # the script, the systemd user unit, the autostart entry
make check                   # shellcheck + bats, before you trust it
```

The autostart entry starts the watcher at login, and systemd keeps it supervised.
`make install` does not start it in the session you are already in:

```sh
systemctl --user daemon-reload
systemctl --user start nemo-icon-layouts-watch
```

`systemctl --user enable` is not the mechanism on purpose. Cinnamon never
activates `graphical-session.target`, so a unit wanted by it is enabled and never
started. If an older install left that symlink behind, drop it once:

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
nemo-icon-layouts --restore --from KEY     # put back the profile with that key
nemo-icon-layouts --undo                   # back to before the last restore
nemo-icon-layouts --watch                  # stay up: restore on a switch or at startup, keep this one saved
```

`--check`, `--list`, `--version`, `--help` and `--dry-run` write nothing at all.

Exit codes are API: `0` ok, `1` cannot be managed here, `2` bad invocation,
`3` no profile for this topology (or nothing to undo), `4` another instance holds
the lock, `5` refusing to overwrite a profile, `6` the desktop did not stop or
did not come back, `7` a write did not happen or did not read back.

State lives in `~/.local/state/nemo-icon-layouts/`: `profiles/<key>/` holding
`icons`, `desktop-metadata` and `topology`, then `pre-restore/` for `--undo`, and
`lock`. `NEMO_ICON_LAYOUTS_STATE`, `NEMO_ICON_LAYOUTS_CONFIG` and
`NEMO_ICON_LAYOUTS_DESKTOP` override the paths, which is how the tests drive a
fake home. A restore that stops part way leaves `.restore-failed` in the profile
it was applying, and nothing saves over that profile until a restore finishes or
`--save --force` replaces it.

## Limitations

- **`nemo-icon-view-auto-layout` must be off** on every `desktop-monitor-N`. Its
  default is on, and under it Nemo recomputes every slot and overwrites whatever
  was stored. The tool refuses to write rather than pretend.
- **Internal metadata keys.** `metadata::nemo-icon-position` and friends are
  Nemo's own, and the layout-timestamp gate is reimplemented from
  `nemo-icon-container.c`. A Nemo change can break both.
- **Specials that appear late cannot be placed.** A share that mounts after the
  desktop loaded, and `network://`, gets Nemo's own cell. Icons present at load,
  volumes included, are restored exactly.
- **Volume identity is the label.** Relabelling a volume loses its position. Two
  sticks with the same label swap.
- **One writer.** `nemo-grid-compensator` writes the same positions; do not run
  both. `--check` says whether it is running.
- **One `gio info` per file read, three `gio set` per file written.** A couple of
  dozen icons take about a second; 5,000 would take minutes.
- **3 s polling.** A topology switch costs up to 3 s of latency.
- **A mode set after login is a topology switch.** An autostart helper that
  calls `xrandr --mode`, or a settings applet re-applying a layout, changes the
  key, so the watcher restores a profile and re-places every icon, up to 3 s in,
  on every login. Set the mode before the desktop starts instead, in the
  display manager's setup script or the desktop's own stored monitor
  configuration. The watcher then finds the stores already matching the profile
  at startup and restores nothing.
- **`metadata::monitor` is not always obeyed.** A profile that names one monitor
  for every icon restored onto that monitor, and Nemo still drew some of them on
  the other panel. The positions survive; the window is Nemo's call.
- **Wayland works through XWayland.** Nemo still runs as an X11 client, so
  both stores and the write path are unchanged, and xrandr names the real
  connectors on current XWayland. Profiles are keyed by EDID identity
  (`make.model.serial` per monitor) when every output has a distinct one, so a
  profile saved on X11 restores on Wayland even though the connectors are
  named differently there; without a usable identity source the key falls back
  to connector names. Profiles saved before identities existed stay reachable:
  the auto paths try the connector-name key as a fallback, and `--restore
  --from KEY` names any directory outright. A session whose xrandr shows only
  XWayland placeholder connectors is refused (exit 1).

## Uninstall

```sh
systemctl --user disable --now nemo-icon-layouts-watch  # stops it, drops any old symlink
make uninstall
rm -rf ~/.local/state/nemo-icon-layouts                  # profiles are yours to keep
```

## License

MIT. See [LICENSE](LICENSE).
