# AGENTS.md

Single Bash script (`nemo-icon-layouts`) that saves and restores Nemo desktop icon
positions per display topology. No build step. User space, no root.

## Commands

```sh
make check                        # shellcheck + bats — run before every commit
make lint                         # shellcheck only
make test                         # bats only
./nemo-icon-layouts --check            # dev copy
make install                      # -> ~/.local/bin/nemo-icon-layouts
```

Tests run against a fake `$HOME` built in `setup()`: `NEMO_ICON_LAYOUTS_STATE`,
`NEMO_ICON_LAYOUTS_CONFIG`, `NEMO_ICON_LAYOUTS_DESKTOP`, `XDG_DATA_HOME`, and a `PATH`
that supplies stub `nemo` and `xrandr`. Tests must never read the real
`~/.config/nemo/desktop-metadata` or the real gvfs store.

## Invariants — violating any of these is a bug, not a style choice

**Read-only verbs never write.** `--check`, `--list`, `--version`, `--help` and
`--dry-run` must not create, modify or delete anything: not the keyfile, not
gvfs, not the state directory, not even the lock file. `--dry-run` takes no lock
and makes no temp file. A user must be able to run them without thinking.

**One write path.** Every writing verb stops `nemo-desktop`, writes both stores,
reads the writes back, and starts it again. Never write with the desktop running:
it re-stamps and re-lays as it loads. The `EXIT` trap is the only thing allowed to
restart it, and it must, on every path — including a failed write.

**The lock spans stop-write-start,** not just the write. `--save` takes it too,
because a save that runs while a restore is writing captures half of each.
`--watch` holds it for its whole lifetime, so nothing inside the watcher may call
`take_lock` again, and the unit must not carry `ExecStop=`: it would run while
the watcher still holds the lock and fail with exit 4. The watcher traps `TERM`.

**DO NOT add `set -e`.** Most probes are expected to fail on a machine that is
not running Nemo, and `--check` exists to report which one failed. `set -u` and
`pipefail` stay on. Do not paper over a failing probe with `|| true` — test it
with `if !`.

**Exit codes are API.** 0 ok, 1 cannot be managed here, 2 bad invocation,
3 no profile for this topology (no profile, or none for these connectors),
4 lock held, 5 refusing to overwrite, 6 the desktop did not exit, 7 a write did
not happen, or did not read back. Do not renumber. 1 means "this machine cannot
be managed", so it is never the code for a failed write.

**The gate to honour a stored position is `nemo-icon-view-layout-timestamp`,**
and the restore's lever is deleting it: with no layout timestamp Nemo skips the
staleness comparison for the whole load, which covers the specials too. Row 2
below shows a fresh per-item timestamp also works, but for ordinary files only.
Deleting the key is per-restore, because Nemo re-stamps it on every load.

The gate, `nemo-icon-container.c`:

```c
if (container->details->layout_timestamp == UNDEFINED_TIME) {
    return FALSE;                                         /* :5747 */
}
is_transient = NEMO_IS_DESKTOP_ICON_FILE (data) && container->details->keep_aligned;
g_signal_emit (container, signals[GET_STORED_LAYOUT_TIMESTAMP], 0, data, &timestamp, &success);
return (!success || is_transient || timestamp < container->details->layout_timestamp);  /* :5757 */
```

The P0 probe, 2026-12-01, at pitch 127x92 with the origin at 46,14, so no
coordinate sits on a cell and "honoured verbatim" cannot mean "snapped to the
same cell":

| Row | Condition | Wrote | Read back | Layout stamp |
|---|---|---|---|---|
| 1 | key deleted, cell-aligned | `427,198` | `427,198` | absent, then `1796112966` |
| 1b | key deleted, off-grid | `500,250` | `500,250` | absent, then `1796113048` |
| 2 | key present, fresh item timestamp, off-grid | `600,320` | `600,320` | `1796113048`, then `1796113052` |
| 3 | key deleted, `[home]` at `700,410`, `[OS.volume]` at `820,320` | both | both | absent, then `1796113069` |

**`metadata::monitor` is not always obeyed.** A profile naming monitor 0 for
every icon restores onto monitor 0, and Nemo still drew ten of those icons on the
laptop panel after a replug. The positions survive; the window is Nemo's call.

**A second save follows every switch.** About a minute later the watcher records
the same content again, because something rewrites the store once the desktop
settles. It has not changed a profile.

**`auto-layout` is the real precondition.** `nemo-icon-view-auto-layout` must be
`false` on every `desktop-monitor-N` group. Its default is TRUE, and under it
Nemo recomputes every slot and overwrites the stored position. Never write it
ourselves; the desktop's auto-arrange toggle is the fix.

**`desktop-grid-adjust` is a percentage pair, not a pixel pitch.** Pitch is
`130 x 100` times the zoom scale times `adjust/100`. The gsettings
`horizontal-grid-adjust` and `vertical-grid-adjust` are dead keys.

## Non-obvious implementation details

`topology_key` deliberately drops the `+X+Y` offsets: they move with panels and
scaling, and XFCE's bug 11266 is a one-pixel key miss. Connector name plus
resolution is the identity.

`pitch_of` truncates rather than rounds, so `98%` of 130 is 127. The assertion
in `--check` tolerates that by testing whole millimetres of row spacing, not
pixel equality.

`pitch_assert` counts only rows whose `nemo-icon-position-timestamp` is at least
the monitor group's layout timestamp. The keyfile accumulates history — volume
sections are never deleted, and an unmounted volume's old position was written
under whatever geometry existed then, so it is off-pitch by definition. On this
machine 13 of 22 stored rows were stale and every one of them was off-pitch;
counting them turned `--check` into a false alarm. Nemo re-stamps only icons
that exist in the container, which is why freshness is the right discriminator.

`compensator_state` takes `nemo-grid-compensator`'s own lock for an instant to
test it. That is a read: it must never be held, never created, and never
replaced.

`--list` counts records by counting NUL bytes, because profiles are
NUL-delimited so that filenames with newlines or tabs survive.

## The profile format

One NUL-terminated token stream, six tokens to a record, `m` records first:

```
m <index> <connector> <pitch_x> <pitch_y> <layout_ts>
k <section> <x> <y> <monitor> <scale>     keyfile section
f <path>    <x> <y> <monitor> <scale>     real file, lives in gvfs metadata
```

Monitor records come first so `--restore` resolves an icon in a single pass. Every
*field* is NUL-terminated, not just every record: a name may hold a newline, a tab
or a `|` (one file on this desktop has a `|` in its name). `mapfile -d ''` is the
only reader.

`metadata::*` attributes are **all strings**, `metadata::monitor` included. Write
each with `gio set -t string`; a `uint32` write changes the type Nemo reads back.

Monitor identity in a profile is the connector, resolved to Nemo's monitor index at
restore time, because the index renumbers when outputs come and go. `xrandr`'s
order is the index order. An icon whose connector is gone is skipped and named.

`capture` applies the same staleness filter as `--check`: a section whose position
timestamp predates its monitor's layout timestamp is history Nemo would ignore, and
restoring it would put a year of unmounted volumes back on the desktop.

`map_pos` recovers the grid phase as `px % pitch` rather than assuming an origin,
so a resolution change moves icons by whole cells and keeps their column offsets.
At an unchanged pitch it returns the pixel untouched — P0 showed Nemo honours an
off-grid position verbatim once the layout key is gone.

`keyfile_apply` reads a control file whose first line is `@`, so the first file is
never empty: with an empty first file the classic `FNR == NR` two-file idiom eats
the keyfile's first line.

One `gio` process per file (`gio info` takes a comma-separated attribute list), and
three `gio set` per file written. 24 icons is ~1 s; 5,000 would be minutes. That
limit is in `README.md`, not a surprise to be discovered later.

`--watch` is a 3 s `xrandr` sweep, not `udevadm`: two topology changes on this
machine produced zero DRM uevents, and `udevadm trigger` needs root, so the udev
path cannot be tested here. Do not reintroduce it without a way to prove it.

The watcher stores `profiles/<key>` only while it is still settled on `<key>`
(that is D13: the post-switch scramble can never land in the slot it left) and
only while every *present* monitor carries a layout stamp (until Nemo re-stamps,
`capture_keyfile` cannot tell history from the live layout). The group of an
unplugged output keeps no stamp, which is why the check is over live monitors
only.

**A restore that did not finish marks its profile.** `mark_failed` writes
`.restore-failed` into the directory *before* the first write, not after the
last: a signal or an OOM kill in between returns no code at all, so a mark made
on the way out would never be made. `may_save` is the one guard every save path
asks — the ticks, the exit snapshot — and a restore that succeeds, or an explicit
`--save --force`, clears it. `--snapshot` does not: it is the unguarded write
path, and it does not get to decide that a profile may be replaced. Without that, the next tick writes the half-applied screen over the
very profile that failed to apply: live on 2026-12-03 the failure was one deleted
`.desktop` file, and the 11:21 two-screen capture was gone 40 s later.

**A profile entry for a file that is gone is skipped, not fatal.** Test the path
before `gio set` and name it, exactly like a connector that is gone. `gio` fails
with "No such file or directory" on a deleted file, and one dead entry must not
cost the other icons their positions.

**The exit snapshot obeys the same rules as a tick.** It refuses while a write is
in flight (`RESTART=1`: the keyfile on disk is half of one) and until every live
monitor carries a layout stamp, because that is exactly when a capture cannot
tell live rows from history.

**A killed run cannot report an exit code.** Bash hands the caller 128+N when the
shell dies of a signal, whatever the `EXIT` trap returns, so `on_exit`'s
`rc=$EX_VERIFY` fires only for an exit that is *not* a signal death. Do not write
a test that expects 7 from a killed restore — assert on the mark and on the
profile instead. What protects the profile is `.restore-failed` on disk before the
first write, not the code.

**One writer, one guard, one reader.** `write_profile` is the only place a
profile is written; `may_save` is the only place "not over a failed restore" is
decided; `profile_key` is the only place a directory is turned back into a key.
Each of these existed two or three times, and every copy that was missed became
the same bug — the marker had to be added to two of three save paths by hand, and
the exit snapshot nearly shipped without it. A fourth copy is the bug.

**A record shorter than six fields is refused, not parsed.** With `set -u`,
reading `tok[i+5]` past the end is a fatal "unbound variable": no message, no
marker, exit 1. Check `i + 6` against the count first. The same applies to any
index a corrupt or truncated profile can drive.

**Both stores are watched, and nothing is marked seen before it is saved.** A
special's drop writes the keyfile; a *file* icon's position lives in
`gvfs-metadata/home`, and a file-only drag may never touch the keyfile. So
`watch_store` stats both, and assigns the seen-state only after `snapshot_to`
succeeds: a change seen while `nemo-desktop` is restarting must be retried on the
next tick. Marking it first loses a hand-made arrangement silently, which is how
2026-12-01's 10:29 realignment disappeared. The same holds for a save that
*fails*: `WATCH_STAT` is assigned only in the branch where `snapshot_to` returned
true, so an unwritable profile or a full disk is retried on every tick instead of
being marked as seen — with one warning per distinct change, not one per tick.

**A wake is not an unplug.** `sleep` does not advance while the machine is
suspended, the wall clock does, so a tick more than `SUSPEND_GAP` (30 s) after
the previous one opens a `WAKE_QUIET` (15 s) window in which the topology is not
acted on: xrandr comes back before the GPU has finished detecting outputs, and a
half-detected topology is indistinguishable from a pulled cable. Each switch logs
whether a connector is still connected without a mode, or that every connected
output has one — that line is what separates a slept display from an unplug.

**The unit is started by an autostart entry, never by `enable`.**
`graphical-session.target` is never activated by Cinnamon, so a unit wanted by it
is enabled and never started: that is how the watcher disappeared at the logout
of 2026-12-01 21:00 and was still absent after the resume of 2026-12-02 08:12.
`autostart/nemo-icon-layouts-watch.desktop` starts the unit from inside the
session, which is also the first moment `DISPLAY` exists. Do not put
`WantedBy=`/`PartOf=`/`After=graphical-session.target` back in the unit.

**The eDP output index is not identity.** The nvidia provider renumbers its one
internal output across a resume: `eDP-1-1` became `eDP-1-2` at 08:12 on
2026-12-02 with the cable untouched. `existing_profile_dir` therefore ignores a
trailing `-N` on `eDP-*` when it looks a profile up, and only there — `DP-1-5`
and `DP-1-6` are genuinely different connectors, so nothing else is collapsed.
Saves still go through `profile_dir`, so a renamed output gains its own directory
on the next save and the old one stays as history.

**A resolution change is not a different desktop.** The key carries the
resolution, so a panel that comes back at 1440x900 matches no profile — that is
what `resolve_profile` is for: exact, then the panel's old index, then the same
*connector set*. A near-miss restore places **every** icon in the profile, and
that is not a nicety: an icon left out keeps whatever out-of-range position its
section already holds, and the restore deletes the layout gate, so Nemo honours
that position and draws the icon off the screen. What no longer fits is folded
into the first free cell of the grid that exists now (`fit_pos`), never onto a
cell another icon already holds. The user's rule, verbatim: every icon visible
before a resolution change is visible after it, none lost, none gained. That is
also what Windows does, minus its silent repack of the icons that *did* fit.

`fit_pos` must not be called in a command substitution: it records the cells it
has given out in `FIT_USED`, and a subshell throws that away, so every folded
icon would land in the same cell.

**Late-appearing specials cannot be placed, ever.** `is_transient` is true for
every `NemoDesktopLink` with `keep_aligned` on, after the load. A share that
mounts later, or `network://`, gets Nemo's own cell and the section is rewritten
to match. Do not "fix" this by writing `nemo-icon-position-timestamp` values: no
timestamp can help, the transient term short-circuits the comparison.
