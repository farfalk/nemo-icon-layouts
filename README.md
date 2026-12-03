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

Nemo stores a position for every desktop icon. It does not store which display
layout that position belonged to. Unplug the external monitor and the next layout
pass overwrites the stored positions with the ones it computed for the remaining
screen. Plug it back in and the old arrangement is gone.

That problem belongs to X11 desktops. Windows keys icon positions per `WxH(dpi)`
and macOS keeps them in each folder's `.DS_Store`. Both draw desktop icons on one
display only, so neither needs an arrangement per display set. An X11 desktop
gives every output its own desktop, so each connector set needs its own.

Five projects overlap with this one, and none does the same job:

| Project | What it does | Why it is not this |
|---|---|---|
| [nemo-grid-compensator](https://github.com/bobapplemac/nemo-grid-compensator) | service, lock, journal, one adaptive layout | single monitor by design; raises `Unsupported` for more |
| [snapdesk](https://github.com/aliafacan/snapdesk) | PyQt6, `.deb`, manual slots | no timestamps, no monitor data |
| [desktop-icons-per-workspace@cardsurf](https://github.com/cardsurf/desktop-icons-per-workspace) | per-workspace CSVs | per *workspace*, not per topology; `cinnamon-version` capped at 4.0 |
| [scooch](https://github.com/sohan-bhat/scooch) | Rust, correct Nemo parsing | different goal: it reads and repairs, it does not restore per topology |
| [linux-desktop-symbole-ordnen](https://github.com/dev-core-busy/linux-desktop-symbole-ordnen) | PyQt6 GUI, both stores | no topology key, no CLI, no tests |

`nemo-grid-compensator` is the most complete of the five, and worth reading for
its lock and recovery journal. This tool builds its own because the
single-monitor rule there is a design decision, not a bug to patch.

Credit to `linux-desktop-symbole-ordnen` (MIT): stopping the desktop before
writing, and writing both stores, are its decisions. Its handling of the layout
timestamp is the opposite of this tool's. That project never bumps the key; this
one deletes it, because of the probe in the next section.

## How Nemo decides whether to honour a stored position

The gate is in `libnemo-private/nemo-icon-container.c`:

```c
if (container->details->layout_timestamp == UNDEFINED_TIME) {
    return FALSE;                                         /* :5747 */
}
is_transient = NEMO_IS_DESKTOP_ICON_FILE (data) && container->details->keep_aligned;
g_signal_emit (container, signals[GET_STORED_LAYOUT_TIMESTAMP], 0, data, &timestamp, &success);
return (!success || is_transient || timestamp < container->details->layout_timestamp);  /* :5757 */
```

With no stored layout timestamp the gate is off for the whole load. That is the
restore mechanism. A four-row probe established it on 2026-12-01, at pitch 127x92
with the origin at 46,14, so no coordinate below sits on a cell and "honoured
verbatim" cannot be confused with "snapped to the same cell":

| Row | Condition | Wrote | Read back | Layout stamp |
|---|---|---|---|---|
| 1 | key deleted, cell-aligned | `427,198` | `427,198` | absent, then `1796112966` |
| 1b | key deleted, off-grid | `500,250` | `500,250` | absent, then `1796113048` |
| 2 | key present, fresh item timestamp, off-grid | `600,320` | `600,320` | `1796113048`, then `1796113052` |
| 3 | key deleted, `[home]` at `700,410` and `[OS.volume]` at `820,320` | both | both | absent, then `1796113069` |

Deleting the key made Nemo honour off-grid positions verbatim, for an ordinary
file and for the specials. A fresh per-item timestamp also worked with the key
present. Nemo re-stamped the layout key on every one of the four restarts, so the
deletion is per restore, never once, and cell arithmetic matters only when the
geometry changes.

`NEMO_IS_DESKTOP_ICON_FILE` is a `GType` test for one class, built only from a
`NemoDesktopLink`: home, computer, trash, network, mounts. Ordinary files are
`NemoVFSFile`, so the transience test never fires for them. It fires for every
special link, always, while `keep_aligned` is on.

The gate that bites in practice is `auto_layout`. In `finish_adding_new_icons`
Nemo applies a stored position only inside `if (!container->details->auto_layout)`.
That value comes from `nemo-icon-view-auto-layout` in the folder metadata, per
`desktop-monitor-N` group, and defaults to true. Under auto-layout
`lay_down_icons_desktop` recomputes every slot from 0,0 and overwrites
`nemo-icon-position` with Nemo's own answer, so nothing stored survives.

Pitch is `130 x 100` pixels times the icon scale times `adjust / 100`.
`desktop-grid-adjust` is a percentage pair, not a pixel pitch: `98;92` on this
machine gives the `127x92` that `--check` reports, and an absent key means
`100;100`. The gsettings keys `horizontal-grid-adjust` and `vertical-grid-adjust`
are dead, referenced by no `.c` file.

## How the tool works

Positions live in two stores, and every verb that writes one writes both:

- `~/.config/nemo/desktop-metadata`, a GKeyFile. `[home]`, `[trash]`,
  `[computer]`, `[network]` and `[<label>.volume]` hold `nemo-icon-position`,
  `monitor` and `icon-scale`. `[desktop-monitor-N]` holds the view flags.
- gvfs metadata for real files: `metadata::nemo-icon-position`,
  `metadata::monitor`, `metadata::icon-scale`. All of them are strings, so every
  write is `gio set -t string`. A `uint32` write changes the type Nemo reads back.

A topology is the sorted set of `connector=WxH` pairs. The offsets are not part
of it: they move when a panel changes size, and connector names survive the
renumbering that breaks an index-based key. A key longer than 180 characters is
hashed with `sha1sum`, and the full key is stored inside the profile.

A restore deletes `nemo-icon-view-layout-timestamp` from every group, which is
the mechanism above, and writes both stores. Nemo re-stamps the key as it loads,
so the deletion happens on every restore. An off-grid position comes back
verbatim at an unchanged topology, because nothing was snapped.

The write is `gsettings set org.nemo.desktop show-desktop-icons false`, a wait
for the process to go, the writes, a read-back of every write, then `true`.
Nothing is spawned, because Cinnamon owns that process and brings it back within
a second. A lock spans the whole stop-write-start sequence, and `--save` takes it
too: a save that ran during a restore would capture half of each.

A profile is one NUL-delimited token stream, so filenames with newlines, tabs or
`|` survive intact. Monitor records come first, so a restore resolves an icon in
a single pass.

A panel that returns at a different resolution has no profile of its own. The
restore then uses a profile for the same connectors and places every icon in it:
what no longer fits on the smaller screen goes into a free cell of the grid that
exists now, never onto a cell another icon holds, and never off the screen. A
position that still fits keeps its pixel. Across a pitch change, cells carry the
arrangement and the grid phase (`px % pitch`) keeps each column's offset.

An icon in the profile whose file is gone is skipped and named, and the rest of
the profile is still written. An icon that is on the desktop but not in the
profile stays where Nemo puts it.

### The watcher

`--watch` sweeps `xrandr` every 3 s. It does not use udev: two topology changes
on the machine this was built for produced zero DRM uevents, `udevadm trigger`
needs root, and a change on an already-connected output is not a uevent at all.
Polling is the only path that could be verified.

A sweep costs up to 3 s of latency, which sits inside the time Nemo takes to
re-create its desktops anyway.

It watches both stores, because a special's drop writes the keyfile and a file
icon's position lives in gvfs instead. It records a change only after the
snapshot succeeds, so a drag made while the desktop was restarting, or a save
that failed, is retried on the next tick.

A profile is stored only while the topology is still the one the watcher settled
on, so the scramble after a switch cannot land in the slot it left, and only
while every monitor that is present carries a layout stamp, because until Nemo
re-stamps a capture cannot tell live rows from history.

A tick more than 30 s after the previous one opens a 15 s quiet window in which
the watcher does not act on the topology. `sleep` does not advance while the
machine is suspended and the wall clock does, and xrandr comes back before the
GPU has finished detecting outputs. Each switch logs whether some connected
output has no mode, or that every connected output has one, which is what
separates a slept display from an unplugged cable.

A panel name can change under the same cable: the nvidia provider renumbered
`eDP-1-1` to `eDP-1-2` across a resume. A trailing `-N` on `eDP-*` is ignored
when a profile is looked up, and only there, because `DP-1-5` and `DP-1-6` are
different connectors.

## Requirements

X11, Nemo 6.x, Cinnamon. `gio`, `xrandr`, `gsettings`, `flock`, `pgrep`, bash 4.4
or newer, coreutils. `--check` verifies all of it and exits non-zero when this
machine cannot be managed.

The tool selects a layout. It does not move icons to fit one arrangement; that
is `nemo-grid-compensator`'s job. There is no GUI, no config file, no plugin, no
per-workspace layout and no Wayland support. Wayland has no per-output desktop
to restore.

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
started. That is how the watcher went missing at the logout of 2026-12-01 21:00.
If an older install left that symlink behind, drop it once:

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
did not come back, `7` a write did not happen or did not read back.

State lives in `~/.local/state/nemo-icon-layouts/`: `profiles/<key>/icons` plus
`topology`, `pre-restore/` for `--undo`, and `lock`. `NEMO_ICON_LAYOUTS_STATE`,
`NEMO_ICON_LAYOUTS_CONFIG` and `NEMO_ICON_LAYOUTS_DESKTOP` override the paths,
which is how the tests drive a fake home.

A restore that stops part way leaves `.restore-failed` in the profile it was
applying. Nothing saves over that profile, neither the watcher's 3 s ticks nor
its snapshot at logout, until a restore finishes or `--save --force` replaces it.

## Limitations

- **Internal metadata keys.** `metadata::nemo-icon-position` and friends are
  Nemo's own; no upstream API promises they stay. The layout-timestamp gate and
  the deletion that uses it are reimplemented from `nemo-icon-container.c`, and a
  Nemo change can break them.
- **Specials that appear late cannot be placed.** The transience test is true for
  every special link once the load is over while `keep_aligned` is on, so a share
  that mounts after the desktop loaded, and `network://`, gets Nemo's own cell.
  Icons present at load, volumes included, are restored exactly. On the machine
  this was built for that was six icons.
- **Volume identity is the label.** Relabelling a volume, or a locale change on
  an unlabelled one, loses its position. Two sticks with the same label swap.
- **`nemo-icon-view-auto-layout` must be off** on every `desktop-monitor-N`.
  Its default is on, and under it Nemo recomputes every slot and overwrites
  whatever was stored. The tool refuses to write rather than pretend.
- **`metadata::monitor` is not always obeyed.** A profile that records every icon
  as monitor 0 restores onto monitor 0, but Nemo still drew ten of those icons on
  the laptop panel after a replug. The positions survive; which window shows an
  icon is Nemo's call.
- **X11 and Cinnamon only**, and it assumes `use-desktop-grid` as shipped.
- **One writer.** `nemo-grid-compensator` writes the same positions; do not run
  both. `--check` says whether it is running.
- **One `gio` process per file per direction.** 24 icons take about a second;
  5,000 would take minutes.
- **3 s polling, not udev.** An `xrandr` change on an already-connected output
  emits no DRM uevent, so the watcher sweeps instead.
- **A second save follows every switch.** About a minute after each one the
  watcher records the same content again, because something rewrites the store
  once the desktop settles. It has not changed a profile.

## Uninstall

```sh
systemctl --user disable --now nemo-icon-layouts-watch  # stops it, drops any old symlink
make uninstall
rm -rf ~/.local/state/nemo-icon-layouts                  # profiles are yours to keep
```

## License

MIT. See [LICENSE](LICENSE).
