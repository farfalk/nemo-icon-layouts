# AGENTS.md

One Bash script, `nemo-icon-layouts`, that saves and restores Nemo desktop icon
positions per display topology. User space, no root, no build step.

## Commands

```sh
make check                  # shellcheck + bats, before every commit
make lint                   # shellcheck only
make test                   # bats only
./nemo-icon-layouts --check # dev copy
make install                # -> ~/.local/bin/nemo-icon-layouts
```

Tests build a fake `$HOME` in `setup()`: `NEMO_ICON_LAYOUTS_STATE`,
`NEMO_ICON_LAYOUTS_CONFIG`, `NEMO_ICON_LAYOUTS_DESKTOP`, `XDG_DATA_HOME`, and a
`PATH` of stub `nemo` and `xrandr`. They must never read the real
`~/.config/nemo/desktop-metadata` or the real gvfs store.

## Invariants

Violating one of these is a bug, not a style choice.

**Read-only verbs never write.** `--check`, `--list`, `--version`, `--help` and
`--dry-run` create, modify and delete nothing: not the keyfile, not gvfs, not the
state directory, not the lock file. `--dry-run` takes no lock and makes no temp
file.

**One write path.** Every writing verb stops `nemo-desktop`, writes both stores,
reads the writes back and starts it again. Never write with the desktop running.
The `EXIT` trap is the only thing that restarts it, and it must, on every path,
including a failed write.

**The lock spans stop-write-start.** `--save` takes it too: a save during a
restore captures half of each. `--watch` holds it for its whole lifetime, so
nothing inside the watcher may call `take_lock`, and the unit carries no
`ExecStop=`, which would run while the watcher holds the lock and exit 4. The
watcher traps `TERM` and saves on the way out.

**No `set -e`.** Probes fail on purpose on a machine without Nemo, and `--check`
reports which one failed. `set -u` and `pipefail` stay on. Never paper over a
failing probe with `|| true`; test it with `if !`.

**Exit codes are API.** `0` ok, `1` cannot be managed here, `2` bad invocation,
`3` no profile for this topology, `4` lock held, `5` overwrite refused, `6` the
desktop did not exit, `7` a write did not happen or did not read back. Do not
renumber. `1` never means a failed write.

**The gate.** `libnemo-private/nemo-icon-container.c:5747`: with
`layout_timestamp == UNDEFINED_TIME` the staleness comparison is off for the whole
load, so deleting `nemo-icon-view-layout-timestamp` makes every stored position
honourable, specials included. Nemo re-creates the key at `end_loading`, so the
deletion is per restore. A fresh per-item timestamp also works, for ordinary
files only: `NEMO_IS_DESKTOP_ICON_FILE` short-circuits the comparison for every
special while `keep_aligned` is on.

**`auto-layout` is the real precondition.** `nemo-icon-view-auto-layout` must be
`false` on every `desktop-monitor-N` group. Its default is TRUE, and under it
Nemo recomputes every slot and overwrites the stored position. Never write it
ourselves; the desktop's auto-arrange toggle is the fix.

**`desktop-grid-adjust` is a percentage pair, not a pixel pitch.** Pitch is
`130 x 100` times the zoom scale times `adjust / 100`, truncated. The gsettings
`horizontal-grid-adjust` and `vertical-grid-adjust` are dead keys.

**A profile is NUL-delimited.** Six tokens per record, monitor records first:

```
m <index> <identity> <pitch_x> <pitch_y> <layout_ts>
k <section> <x> <y> <monitor> <scale>     keyfile section
f <path>    <x> <y> <monitor> <scale>     real file, in gvfs metadata
```

`<identity>` is the monitor's EDID token (`make.model.serial`) when every live
output has a distinct one, otherwise its connector name — see the identity
invariant below.

Every *field* is NUL-terminated, not just every record, because a name may hold a
newline, a tab or a `|`. `mapfile -d ''` is the only reader. A record shorter
than six fields is refused, not parsed: under `set -u` a read past the end is a
fatal unbound variable with no message and no marker.

**`metadata::*` values are all strings,** `metadata::monitor` included. Write them
with `gio set -t string`; a `uint32` write changes the type Nemo reads back.

**Monitor identity is the EDID token when every output has one, else the
connector.** The token is `make.model.serial` from the EDID (maker bytes 8-9,
name descriptor tag 0xfc, serial bytes 12-15), read from Muffin's DisplayConfig
on Wayland and from `xrandr --prop` on X11 (XWayland passes no EDID through).
It is all-or-nothing and distinct: a shared or missing token falls back to
connector names for the whole key, because two monitors with one identity
would fold into one profile. `mon_of` matches identity first, then connector
name, so profiles written in either form still resolve. The token survives
kernel renumbers and session-type naming differences, which connector names
do not: this machine's panel has been `eDP-1-2`, `eDP-1-1`, `eDP-1` across
three kernel releases, and the same HDMI port has been `HDMI-0`, `HDMI-1-0`
(X11) and `HDMI-1` (Wayland). Resolved to Nemo's index at restore time because
the index renumbers. `xrandr` order is index order. An icon whose monitor is
gone is skipped and named.

**A restore that did not finish marks its profile.** `mark_failed` writes
`.restore-failed` before the first write, never after the last: a signal or an OOM
kill returns no code at all. `may_save` is the one guard every save path asks; a
finished restore or `--save --force` clears the mark, `--snapshot` never does. The
exit snapshot obeys the tick rules: no save while a write is in flight
(`RESTART=1`) and none until every live monitor carries a layout stamp.

**A killed run cannot report an exit code.** Bash hands the caller `128+N`
whatever the trap returns. Do not test for `7` from a killed restore; assert on
the mark and on the profile.

**A gone file is skipped, not fatal.** Test the path before `gio set` and name it,
like a connector that is gone. One dead entry must not cost the other icons their
position.

**Both stores are watched, and nothing is marked seen before it is saved.** A
special's drop writes the keyfile, a file icon's position lives in gvfs, and a
file-only drag may never touch the keyfile. `watch_store` stats both and assigns
the seen-state only after `snapshot_to` succeeds, so a change seen during a
restart, or a failed save, is retried on the next tick. One warning per distinct
change, not one per tick. The gvfs side is stat-ed as `home*`, database plus
`home-*.log` journals: gvfsd-metadata merges the journal into `home` only every
60 s or at 32 KB, so stat-ing `home` alone can miss a drag for a minute or more.

**A boot is a switch.** The watcher starts with no key, so the first tick runs
the same settle/resolve/restore path as a cable event. If the live stores already
equal the profile for the topology that is up (layout timestamp ignored, Nemo
re-stamps it every load) it logs and does not restart the desktop; otherwise it
restores, so a keyfile left behind by another arrangement is fixed instead of
saved over the profile (2026-12-14 14:00).

**The watcher stores only what it can trust.** `profiles/<key>` is written only
while the topology is still `<key>`, so a scramble after a switch cannot land in
the slot it left, and only while every present monitor carries a layout stamp,
because until Nemo re-stamps a capture cannot tell history from the live layout.
The group of an unplugged output keeps no stamp, which is why the check covers
live monitors only.

**A wake is not an unplug.** A tick more than `SUSPEND_GAP` (30 s) after the
previous one opens a `WAKE_QUIET` (15 s) window: xrandr returns before the GPU has
detected its outputs, and a half-detected topology looks like a pulled cable. Each
switch logs whether a connected output lacks a mode, which is the line that
separates a slept display from an unplug.

**A resolution change is not a different desktop.** The key carries the
resolution, so `resolve_profile` tries exact, then the panel's old index, then the
same connector set. A near-miss restore places every icon in the profile, because
an icon left out keeps an out-of-range position that Nemo then honours, drawing it
off the screen. What does not fit is folded by `fit_pos` into the first free cell,
never onto a cell another icon holds. `fit_pos` must not be called in a command
substitution: it records its cells in `FIT_USED`, and a subshell discards them.

**The eDP index is not identity — and neither is any connector name.** The
panel has been `eDP-1-1`, `eDP-1-2`, `eDP-1` and `eDP-2` on the same cable,
across resumes and a driver update. EDID tokens supersede this when available;
`normalise_conn` and `normalise_key` still drop the whole eDP index for the
name-based fallback, in any position, so `eDP-1` and `eDP-2` are one screen.
`mon_of` goes through `normalise_conn` too, so a profile whose monitor records
name the old connector still resolves; without that, every icon in it is
skipped as not connected. Only eDP is collapsed in the name path: `DP-1-5` and
`DP-1-6` are different connectors. Saves go through `profile_dir`: with
identities a renamed output keeps its profile (same physical monitor, same
key); in the name fallback a renamed output gains its own directory and the
old one stays as history. `resolve_auto` tries the live key first, then the
same screens under their connector names, so pre-identity profiles stay
reachable; `--from` keeps single-key semantics.

**`--restore --from KEY` names a profile outright,** and the exact directory name
is checked before any normalised match. That is the only way back to a profile
that a first-visit capture under a renumbered connector set now shadows, and it
is why the near-miss fallback must never outrank an exact name.

**The unit is started by the autostart entry, never by `enable`.**
`graphical-session.target` is never activated by Cinnamon, so a unit wanted by it
is enabled and never started. `nemo-icon-layouts-watch.desktop` starts
it from inside the session, the first moment `DISPLAY` exists. Do not put
`WantedBy=`, `PartOf=` or `After=graphical-session.target` back.

**Late-appearing specials cannot be placed.** A share that mounts after the load,
and `network://`, gets Nemo's own cell. Do not try to fix this by writing
`nemo-icon-position-timestamp`: the transient term short-circuits the comparison.

## Non-obvious details

`topology_key` drops the `+X+Y` offsets: they move with panels and scaling, and
XFCE's bug 11266 is a one-pixel key miss. Identity plus resolution is identity:
the EDID token when every output has a distinct one, the connector name
otherwise.

`pitch_assert` counts only rows whose `nemo-icon-position-timestamp` is at least
their monitor group's layout timestamp. Volume sections are never deleted, so an
unmounted volume's row is off-pitch by definition and would turn `--check` into a
false alarm. `capture` applies the same filter, so a restore cannot reinstate a
year of unmounted volumes.

`map_pos` recovers the grid phase as `px % pitch`, so a resolution change moves
icons by whole cells and keeps their column offsets. At an unchanged pitch it
returns the pixel untouched.

`compensator_state` borrows `nemo-grid-compensator`'s lock for an instant to test
it. That is a read: never held, never created, never replaced.

`--list` counts records by counting NUL bytes.

`keyfile_apply` reads a control file whose first line is `@`, so the first file is
never empty: with an empty first file the `FNR == NR` two-file idiom eats the
keyfile's first line.

One `gio info` per file read, since it takes a comma-separated attribute list, and
three `gio set` per file written. A couple of dozen icons is about a second; 5,000
would be minutes.

Three functions exist once each, and a fourth copy is the bug: `write_profile`
writes a profile, `may_save` decides "not over a failed restore", `profile_key`
turns a directory back into a key.

Two behaviours have no explanation yet. Nemo does not always obey
`metadata::monitor`: a profile naming one monitor for every icon restored onto it,
and some icons still drew on the other panel. And a second save follows every
switch about a minute later, identical in content, because something rewrites the
store once the desktop settles.
