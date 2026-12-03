# nemo-icon-layouts — build plan

> **Status: grilled, 2026-12-01.** Every decision below survived a grilling
> round against the Nemo 6.6.3 source, three sibling repos and the prior art.
> Facts marked *verified* were read from source or observed on this machine.
> P0 landed on 2026-12-01 (`docs/timestamp-gate.md`), then P1, P2 and P3. P5 is
> written; P4 (`.deb`) waits on its flip condition. The gate is open.

Remember Nemo desktop icon positions per display topology, and put them back.
One script, user space, no root.

Scope ceiling: this fixes *layout selection*. It does not move icons to fit one
arrangement — `nemo-grid-compensator` does that, in Python, MIT, and it raises
`Unsupported("Exactly one active monitor is required.")` by design, so it is not
the upstream to patch.

## Non-goals

GUI, wallpaper, grid compensation, per-workspace layouts, Wayland, other file
managers, JSON schema, config file, i18n, plugin system, panels, a Cinnamon
spice, `.deb` in v0.1, Windows or macOS.

Panels are a different problem with a different shape: dconf keys
(`panels-enabled`, `panels-height`, `panel-zone-icon-sizes`, `enabled-applets`)
plus per-applet JSON in `~/.config/cinnamon/spices/<uuid>/`, no timestamps and no
restart. If that ever gets built it belongs in a spice, which is the one place
the extension API earns its keep (`Main.layoutManager` emits `monitors-changed`).

## Ground truth (verified)

### Which view is running

`org.nemo.desktop use-desktop-grid` is `true` here. The grid view
(`src/nemo-desktop-icon-grid-view.c`) hard-codes `set_keep_aligned (TRUE)` at
`:530` and `set_store_layout_timestamps (TRUE)` at `:534`. The classic view is
the other code path; its keys are the ones in the keyfile.

### The gate, verbatim

`libnemo-private/nemo-icon-container.c`:

```c
if (container->details->layout_timestamp == UNDEFINED_TIME) {
    return FALSE;                                             /* :5747 */
}
is_transient = NEMO_IS_DESKTOP_ICON_FILE (data) && container->details->keep_aligned;
g_signal_emit (container, signals[GET_STORED_LAYOUT_TIMESTAMP], 0, data, &timestamp, &success);
return (!success || is_transient || timestamp < container->details->layout_timestamp);  /* :5757 */
```

**No stored layout timestamp means the gate is off for the whole load.** Deleting
`nemo-icon-view-layout-timestamp` is therefore the restore mechanism: every
stored position becomes honourable, specials included. The key is re-created by
`store_layout_timestamps_now` at `end_loading`, so the deletion is per-load.

`NEMO_IS_DESKTOP_ICON_FILE` is a `GType` test for one class, built only from a
`NemoDesktopLink` (home, computer, trash, network, mounts). Ordinary files are
`NemoVFSFile`. So `is_transient` never fires for your own files; it fires for
every special link, always, while `keep_aligned` is on.

### The gate that actually bites: `auto_layout`

In `finish_adding_new_icons`, the stored position is applied only inside
`if (!container->details->auto_layout)`. That value comes from
`nemo-icon-view-auto-layout` in the **folder** metadata, per `desktop-monitor-N`
group, and **defaults to TRUE**. Under auto-layout, `lay_down_icons_desktop`
recomputes every slot from cell 0,0 and immediately overwrites
`nemo-icon-position` with Nemo's own answer.

Both monitor groups on this machine have `auto-layout=false`, so the tool can
work here. It must never assume that.

### Grid geometry

`snap = BASE × (icon_size / NEMO_DESKTOP_ICON_SIZE_STANDARD) × adjust / 100`,
with `BASE_SNAP_SIZE_X 130.0` and `BASE_SNAP_SIZE_Y 100.0`.

`desktop-grid-adjust` is a **percentage pair, not a pixel pitch**. This machine:
`98;92` on `[desktop-monitor-0]`, absent on `[desktop-monitor-1]` (absent means
`100;100`). With `default-zoom-level=standard` the scale is 1.0, and the stored
y-coordinates are 14, 106, 198, 290, 382, 566 — every one is 14 + k×92, which is
`100 × 0.92`. The formula is confirmed against live data.

`org.nemo.icon-view horizontal-grid-adjust` and `vertical-grid-adjust` are dead
keys, referenced by no `.c` file. Do not use them.

### Stores

- Ordinary files: gvfs `metadata::nemo-icon-position`, `::monitor`,
  `::icon-scale`. Nothing else.
- Specials: keyfile sections `[home]`, `[trash]`, `[computer]`, `[network]`,
  `[<label>.volume]`. The section name is the volume **label**, `/` → `-`, with
  `.volume.2` appended only on a live collision. Nothing ever deletes them, so
  a remount finds its old section. Relabelling, a locale change on an unlabelled
  volume, or two same-label sticks will lose or swap a position.
- Positions are monitor-local. Nemo runs one desktop window and one icon
  container per monitor. `metadata::monitor` decides which window shows a file;
  if it disagrees with the display, the icon is snapped to the cell containing
  its stored point instead of placed exactly.

### Applying a change

`gsettings set org.nemo.desktop show-desktop-icons false`, wait until
`nemo-desktop` is genuinely gone, write, set it back to `true`, wait for return.
Cinnamon supervises the restart; nothing is spawned and there is no child to
reap. This is what `nemo-grid-compensator` ships. `org.NemoDesktop` exists and
exposes `quit`, but this is the mechanism to use.

### Prior art

Nobody restores Nemo layouts per display topology. Four projects come close and
none arrives: `nemo-grid-compensator` (single adaptive layout, one monitor
only), `snapdesk` (manual slots, no timestamps, no monitor data), `scooch`
(read-only, different goal), `desktop-icons-per-workspace@cardsurf` (per
workspace, `cinnamon-version` capped at 4.0).

`dev-core-busy/linux-desktop-symbole-ordnen` (MIT, Oct 2026, PyQt6, GUI only) is
the closest: correct stop-then-write ordering, both stores, per-item position
timestamps, and it deliberately never bumps the layout key. It has no topology
key, no CLI and no tests. We build our own and credit three of its decisions.

Why the problem is Linux-specific: Windows keys icon positions per folder by
`WxH(dpi)` and macOS keeps them in each folder's `.DS_Store`, and **both draw
desktop icons on one display only** — so neither platform has a per-topology
problem at all. Linux desktop environments are the only ones that give every
output a desktop.

Tooling: `gio`, `xrandr`, `flock`, `gdbus`, `inotifywait`, `shellcheck 0.9.0`,
`bats 1.10.0` present. `jq` and `gvfs-info` absent — never reference them.

## Decisions

| # | Decision | Why |
|---|---|---|
| D1 | One Bash script, no Python helper. Keyfile edits by awk line surgery; `gio` for gvfs. | `GLib.KeyFile` round-trips values but not bytes or comments. Line surgery is the conservative choice for a file Nemo also rewrites. |
| D2 | A profile is one NUL-delimited record stream per topology, read with `mapfile -d ''`. | Filenames may contain newlines or tabs; `jq` is not installed. |
| D3 | Topology identity = sorted `connector=WxH` pairs. Offsets, arrangement and geometry are payload, not identity. Over 180 chars → `sha1sum`, full key stored inside the profile. | Connector names survive index renumbering. Offsets move with panels and scaling, and XFCE's bug 11266 is exactly a one-pixel key miss. |
| D4 | Two rules, chosen by whether the pitch changed. Same pitch: the pixel comes back verbatim, off-grid included. Changed pitch: `cell = px / pitch_saved`, `pos = phase + cell * pitch_now`, staying inside the last whole cell. | Cells survive a resolution change; pixels alone is the XFCE failure mode. But at an unchanged pitch a pixel is already a cell, and P0 proved Nemo honours an off-grid one verbatim — transforming it there would only perturb a layout that was right. |
| D5 | Unknown topology — now meaning an unknown *connector set*, since another resolution of the same screens is D17 — `--restore` writes nothing, exits 3, names the profiles that do exist. The watcher says one line instead — "first time on `X`; your arrangement will be remembered" — and remembers it on departure. | Never-blank rule: a fresh default layout is indistinguishable from data loss. |
| D6 | Apply by toggling `org.nemo.desktop show-desktop-icons`, waiting for exit, writing, toggling back. | Deletes the spawned-process orphan class from the debt audit. Cinnamon already owns the lifecycle. |
| D7 | State in `~/.local/state/nemo-icon-layouts/`; overrides via `NEMO_ICON_LAYOUTS_STATE`, `_CONFIG`, `_DESKTOP`. | Fake-home tests, no config file. Matches `distro-drift`'s override convention. |
| D8 | One profile slot per topology plus a one-generation `.prev`. `--save` refuses to overwrite without `--force`; the automatic `--snapshot` always writes the current slot. | Explicit snapshot is the whole product, so the overwrite is the deliberate act. The automatic path must not trip that guard. |
| D9 | No write unless `nemo-icon-view-auto-layout=false` on every `desktop-monitor-N`. | Otherwise the restore is a silent no-op and the save captures Nemo's own re-gridding. The fix is the desktop's auto-arrange toggle, not ours. |
| D10 | `--undo` restores the pre-restore snapshot, one deep. | The snapshot is taken before every restore anyway, so undo is nearly free. |
| D11 | stderr and exit codes in the CLI. `notify-send` only from the watcher, and only for an unknown topology and auto-layout. | A toast you cannot act on is noise, and it is how a daemon gets muted. A near miss is no longer toasted because it is no longer a failure: it restores. |
| D12 | Own systemd user unit: `udevadm monitor --subsystem-match=drm` plus a slow `xrandr` sweep as backstop. | `cinnamon-panel-hotplug.service` exists for a different bug with an upstream fix; the day it is deleted, icon restore would die with it. |
| D13 | Departure snapshot only while `nemo-icon-view-layout-timestamp` still equals the value recorded at the last settle; otherwise skip and log. Plus `ExecStop=` for session end. | Nemo reacts to the same hotplug event we do. Without the check we can capture the new topology's scramble into the old topology's slot. |
| D14 | Specials included. Volume identity is the label, with its consequences documented. | Deleting the layout key makes them honourable for free. Label-keyed identity is a known limitation, deferred to v0.2. |
| D15 | Icons absent from the profile stay where Nemo puts them. Profile icons whose file is gone are skipped, by name, before the write is attempted. | Nemo already collision-resolves. A second placement algorithm is a second thing to test at 5,000 icons. The one exception is D17, where we must place every icon or one disappears off-screen. |
| D18 | A restore that does not finish marks its profile `.restore-failed`; the mark is written *before* the first write, `may_save` is the single guard every save path asks, and a successful restore or `--save --force` clears it (`--snapshot` does not). | The save after a failed restore is not a record of anything the user asked for, and it destroys the profile that was one write away from being applied. Windows has no analogue: it only ever records, so it has nothing to protect and no restore to fail. |
| D17 | A resolution change on the same connector set restores the nearest profile (`resolve_profile`: exact, then the panel's old index, then the connector set), placing **every** icon in it; what no longer fits is folded into the first free cell of the grid that exists now. | Leaving an icon out is not neutral: its section keeps an out-of-range position, and the restore deletes the layout gate, so Nemo honours it and draws the icon off-screen. Folding onto an occupied cell loses one of the two. This is Windows' outcome — everything visible — without Windows' silent repack of the icons that did fit. |
| D16 | Exit codes are API from P1: 0 ok, 1 not applicable, 3 no profile for this topology, 4 lock held, 5 overwrite refused, 6 desktop did not exit, 7 write verification failed. | `distro-drift` treats `--diff`'s status as API. Same discipline. |

## Phases

Each phase ends with a command whose output is pasted into the commit message.
No phase is done because the code "looks right".

### P0 — probe (no repo code)

Four rows in `docs/timestamp-gate.md`, one throwaway file:

1. Ordinary file, `auto-layout=false`, `keep-aligned=true`, layout key deleted,
   restart, read back. Exact position or snapped?
2. Same file, layout key present, fresh `nemo-icon-position-timestamp`,
   restart, read back.
3. One volume icon, layout key deleted, restart: does its `[label.volume]`
   position survive?
4. `nemo-icon-view-layout-timestamp` recorded before and after every restart, so
   "it survived" cannot be confused with "Nemo re-stamped everything".

**Landed 2026-12-01.** All four rows are in `docs/timestamp-gate.md`. Deleting
the layout key made Nemo honour off-grid positions verbatim, for an ordinary
file (`500,250`) and for the specials (`[home]` and `[OS.volume]`). A fresh
per-item timestamp also worked with the key present. Nemo re-stamped the layout
key on every one of four restarts, and the toggle restarted the desktop in 0–1 s
each time without ever needing a manual launch. Two consequences for P2: the
deletion is per-restore, not once; and cell maths is only load-bearing when the
geometry changes, since nothing was snapped at a fixed topology.

### P1 — read-only CLI

`--check`, `--list`, `--version`, `--help`. No writes at all.

`--check` prints and verifies: Nemo version, session type, desktop dir, both
store paths, topology key, `auto-layout=false` on every monitor group, computed
pitch against the coordinates actually present, `gio` present, and whether
`nemo-grid-compensator` is running (a non-destructive `flock` probe on its lock
file, released immediately). Exit 1 on Wayland or unmatched Nemo.

Debt gate: every probe tolerates absence without a blanket `|| true`;
shellcheck clean under `distro-drift`'s `.shellcheckrc`
(`external-sources=true`, `disable=SC1091`); bats covers no-nemo, missing
keyfile, missing gvfs store, empty `xrandr`, non-X11.

Cut: no `--json` until a consumer exists.

### P2 — `--save`, `--snapshot`, `--restore`, `--dry-run`, `--undo`

Both stores in, both stores out, atomic (`.tmp` + `mv`), verified by re-reading.
Lock held across the whole stop-write-start sequence. `nemo-desktop` restarted
by the trap on every exit path, including a failed write.

Exit: two topologies saved and swapped back and forth twice, `--dry-run` showing
the exact writes; bats proves a fixture round-trips and that a clipped position
is clamped, not dropped.

**Landed 2026-12-01.** 38 bats tests green, shellcheck clean. On this machine:
`--save` captured 24 icons (9 keyfile sections + 15 files) for
`HDMI-0=1920x1080+eDP-1-1=1680x1050`; an identity `--restore` took 1.06 s end to
end and came back with all 37 records unchanged and the keyfile still 2876 bytes.
Nemo re-stamped both layout timestamps afterwards, which is the per-restore
deletion confirmed. Then HDMI-0 was switched off with `xrandr` and back, twice:
each replug scrambled 20 records, each `--restore` brought back 37/37. Two
profiles exist, 24 icons each.

What the write path turned out to be:

- gvfs metadata is **all strings**, `metadata::monitor` included. `gio set -t
  string` for every attribute; a `uint32` write would break the type Nemo reads.
- `gio info` takes a comma-separated attribute list, so it costs one process per
  file rather than three. 24 icons → 24 processes at save. The same one-per-file
  cost would make 5,000 icons take minutes; that limit is documented, not hidden.
- Monitor identity is the connector, resolved to Nemo's index at restore time. A
  saved icon whose connector is not connected is skipped, not lost.
- `map_pos` recovers the grid phase as `px % pitch`, so a resolution change moves
  icons by whole cells and keeps their column offsets. At an unchanged pitch
  nothing is transformed: P0 proved an off-grid pixel survives verbatim. `fit_pos`
  then makes a near-miss restore total: 24 icons at pitch 127 on a 1680-wide
  screen hold 13 columns, a 1440-wide one holds 10, and the three that no longer
  fit go to the first free cell rather than onto the neighbours that do.
- The stale-section filter from `--check` is the capture filter too. Nemo never
  deletes a volume section, so a profile carrying all 22 would restore a year of
  history over the live layout.
- `metadata::nemo-icon-position-timestamp` is never written: with the layout key
  deleted, the per-item gate cannot fire.

### P3 — automation

`--watch` plus a systemd **user** unit. Departure capture with the D13 guard,
settle wait, first-visit line, `ExecStop=` snapshot. A single-writer lock at
`~/.local/state/nemo-icon-layouts/lock`; `--check` warns when the compensator is
running rather than pretending the two exclude each other.

Exit: after a real hotplug, positions match the target topology without typing
anything; `journalctl --user` shows one line per switch.

**Landed 2026-12-01.** 43 bats tests, shellcheck clean, 1046 lines. Live, with
`--watch` running and no manual command issued: `xrandr --output HDMI-0 --off`
→ `watch: HDMI-0=1920x1080+eDP-1-1=1680x1050 -> eDP-1-1=1680x1050, restored`,
then `watch: saved eDP-1-1=1680x1050`; replug → the reverse, then
`watch: saved HDMI-0=1920x1080+eDP-1-1=1680x1050`. 15/15 file icons and
`home`, `trash`, `computer` came back exactly. `systemd/nemo-icon-layouts-watch.service`
is a user unit with no `ExecStop=`.

**Physical unplug, 2026-12-01 10:09, unit under `systemd --user`, `NRestarts=0`.**
Cable out: `watch: ... -> eDP-1-1=1680x1050, restored` at :01, `watch: saved
eDP-1-1=1680x1050` at :04. Cable back in: the reverse at :09, saved at :13. A
snapshot of both stores taken before the unplug and after the replug differed in
**0 of 37 records**. Two things this proved that an `xrandr` toggle could not: a
physically disconnected output never enters the topology key (`HDMI-0
disconnected` carries no `WxH+X+Y` token, so the same parser that ignores an
`--off` output ignores an unplugged one), and Cinnamon brought the output back at
its saved mode, so it matched the profile instead of arriving as a near miss.
P3's exit criterion is met.

**The rearrangement was kept too, which answers the grilling's A17.** Same
session: the arrangement was changed with both screens attached, then unplugged
and replugged. Four `watch: saved HDMI-0=...` lines at 10:11:02-12 record the
change as it was made — every icon drop makes Nemo write the keyfile, and the
watcher stores it, no `--save` typed. The profile's sha went `a33b44407549` →
`b0a63ab48617`. Unplug at :33 restored eDP-1-1, replug at :45 restored the new
two-monitor arrangement. Comparing all 24 profile records against the live
desktop afterwards: 24/24 identical, including the filename that contains a
literal `|`. What moved: the right-hand cluster two cells at pitch 127, and the
six late-mounting specials from the left column to the second one.

**Correction, same day: the generalisation above was wrong.** Those 10:11
captures were specials, and a special's drop does write the keyfile. A *file*
icon's position lives in the gvfs metadata store instead, and that build stat'ed
only the keyfile, so a hand rearrangement of the file icons was never saved. The
proof is the 10:29 attempt that failed: no `saved eDP-1-1` between 10:28:35 and
the switch at 10:29:40, so the realignment was dropped and the profile handed
back hours later still carried the old split. `1baa0d7` fixes it: `watch_store`
stats both stores and assigns the seen-state only after the snapshot succeeds.

**Re-verified 17:05-17:45 with that fix, live, four points.** Unplug at 17:05:33
(`every connected output has a mode`, so a real disconnect) restored the stored
laptop profile unchanged — specials at x 53/180 with y ≡ 45, files at x ≡ 46 with
y = 14/15, the 30 px / 7 px split delivered from storage. The split was then
removed by hand: the 15 file icons moved onto the specials' lattice, and
`watch: saved eDP-1-1=1680x1050` at 17:10:09 recorded it **from the gvfs store
alone** (the keyfile's mtime stayed 17:05:34). Replug at 17:22:40 restored the
two-screen profile and left the laptop profile untouched at 17:10:09. Unplug at
17:44:24 restored it again, and all 15 file positions came back at exactly the
coordinates 17:10:09 saved: 561,45 · 815,45 · 942,45 · 1196,45 · 1450,45 ·
1450,137 · 1450,229 · 1577,45 · 1577,137 · 1577,229 · 1577,321 · 1577,413 ·
1577,505 · 1577,597 · 561,229. A17 is answered by this run, not by the 10:11 one.

**What that run also showed and did not explain.** The two-screen profile still
records all 23 icons as `monitor 0` on the older 46/14 lattice, so replugging
restored that rather than the split on screen; Nemo renders ten of those icons on
the laptop panel regardless, so `metadata::monitor` is not obeyed the way the
restore writes it. Every switch is also followed by a second save about 57 s
later with identical content (17:05:37 → 17:06:34, 17:22:44 → 17:23:40, 17:44:28
→ 17:45:26): something rewrites the store after the desktop settles, harmlessly
so far.

**Two behaviours that run forced.** `c85b014`: each switch logs whether a
connector is connected without a mode, or that every connected output has one. On
this machine every switch said the latter while the kernel logged
`nvidia-modeset: WARNING: GPU:0: Unable to read EDID for display device Acer
R271 (HDMI-0)`, so the flapping was a real link drop, not a parser bug.
`a8d2440`: a wall-clock gap over 30 s opens a 15 s quiet window, because a
resume hands xrandr back before the GPU is ready.

**Two deviations from D12/D13, both by evidence.**

*No `udevadm`.* Two `xrandr` topology changes produced **zero** DRM uevents:
`stdbuf -oL udevadm monitor --subsystem-match=drm --property --udev` logged its
3 banner lines and nothing else, and `udevadm trigger` needs root, so the udev
path could not be exercised here at all. A change on an already-connected output
is not a uevent. The watcher sweeps `xrandr` every 3 s instead: one mechanism
instead of two, no new dependency, no `stdbuf` buffering hazard, and it is the
only path that could be verified on this machine. The cost is up to 3 s of
latency, inside the time Nemo takes to re-create its desktops anyway.

*No departure capture, no `ExecStop=`.* The departure window belongs to Nemo
(0-1 s) and a sweep cannot win it: the D13 guard would have refused almost every
capture, and a first-visit topology would never have been remembered. So the
guard was moved, not dropped: the watcher stores `profiles/<key>` only while
`topology_key` still equals the key it is settled on, so the scramble after a
switch cannot land in the slot it left, and only while every *present* monitor
carries its layout stamp, because until Nemo re-stamps, the staleness filter
cannot fire and a snapshot would re-import history. `ExecStop=` is impossible as
specified: it runs while the watcher still holds the lock, so it would exit 4
every time; the watcher traps `TERM` and saves on the way out instead.

**A limitation the live run found, for v0.2.** Nemo's gate makes
`is_transient = NEMO_IS_DESKTOP_ICON_FILE (data) && keep_aligned` true for every
special link, unconditionally, *after* the load is over. So a special that
appears late — a share that mounts after the desktop loaded, and `network://`
which queries asynchronously — can never be positioned from the keyfile; Nemo
places it in the next free cell and rewrites the section. Six icons on this
desktop are in that class (five mounts plus `network`); the 15 files and the
three specials present at load are exact. D14's "specials included for free" is
therefore true only for specials that exist when the desktop loads.

### P4 — packaging (deferred)

Flip condition: a second person who will not run `make`. Then copy
`asus-linux-mint`'s shape — one staging function feeding both targets,
`dpkg-deb --build --root-owner-group`, `Depends: libglib2.0-bin`, `Conflicts`
against the script install — and none of its content: no maintainer scripts,
because there is no daemon to enable and no package to displace.

### P5 — publish

README carries the prior-art table, the credit line to
`dev-core-busy/linux-desktop-symbole-ordnen`, and the limitations: internal
metadata keys, the layout-timestamp gate and the delete-it trick, X11 and
Cinnamon only, two tools must not write at once, label-keyed volume identity.
CHANGELOG, LICENSE (MIT), CONTRIBUTING.

**Landed 2026-12-01.** `README.md` with the prior-art table, the credit and ten
limitations; `LICENSE` (MIT, matching `distro-drift`'s holder line);
`CHANGELOG.md` in Keep a Changelog form; `CONTRIBUTING.md` with the fork
workflow and the same AI-disclosure policy the sibling repos use. Twelve files
in the tree, which is the ceiling, not over it.

Shipping is yours: branch, push, PR, tag. Nothing was pushed, no tag was made,
no PR was opened.

## Debt audit (ai-debt-detector, specialised)

Run before each phase exit.

1. **Failure modes** — empty `xrandr`; `gio` missing; keyfile unreadable;
   read-only state dir; disk full mid-write; `nemo-desktop` won't exit;
   `auto-layout` turned on mid-session; a topology with two identical modes.
2. **Orphans** — staging dirs, lock files, the watcher, `--dry-run` temp files,
   `.prev` growth. Each needs a `trap` or a supervisor. There is no spawned
   `nemo-desktop` to reap, by D6.
3. **Edge cases** — filename with newline or tab; icon off-screen after a
   resolution drop; icon on a disconnected monitor; monitor renumbering; zero
   icons; `icon-scale != 1`; 5,000 icons; a volume relabelled between save and
   restore.
4. **Hallucinated deps** — `gvfs-info` and `jq` are absent; use `gio`. Never
   reference a command `--check` does not verify.
5. **Drift** — follow `distro-drift`: single extensionless script, greppable
   `VERSION=`, `set -uo pipefail` with no `set -e` (documented in the header),
   `die <code> "msg"`, `mktemp -d` + `trap ... EXIT`, Makefile with
   `lint`/`test`/`check`.

## Ponytail tripwires

- Script over **1,200 lines** → the design is wrong, delete a feature.
  **Breached, and still not decided:** 1,360 lines on 2026-12-03 after a
  refactor of the write path and nine failure modes the debt audit found. The
  duplication that made the count grow is gone (one writer, one guard, one
  reader), so the remainder is features: `--undo`, `--snapshot`,
  `compensator_state`, `run_check`'s 140 lines. Cutting the three small ones
  reaches ~1,305; only splitting the file or dropping `--check` reaches 1,200.
  Raised from 700 on 2026-12-01 by decision. P2 landed at 891 lines, 710 of them
  code, and every piece of it is load-bearing: two stores, two identities (section
  label and file path), the gate, the lock, the desktop lifecycle, and the
  read-back. The 700 was written before the write path existed. "Finish the plan,
  we'll refactor later." P3 is expected near 1,030.
- Over **12 files** before P4 → something is being abstracted for nobody. Count
  the mandatory nine: script, `Makefile`, `tests/cli.bats`, `docs/timestamp-gate.md`,
  `README.md`, `LICENSE`, `CHANGELOG.md`, `.shellcheckrc`, `AGENTS.md`.
- Any new file must either replace an existing one or close a gate failure.
- If the watcher needs a second timer, the design is wrong.

## Open questions, with defaults

- `.deb`: deferred with the flip condition above.
- `skills/nemo-icon-layouts/SKILL.md`: optional, following `distro-drift`. Not in v0.1.
- Volume identity by UUID or mount path, so a relabel stops losing a position.
  v0.2.
- `--json`: not built. A GUI or menu wrapper is the likely first consumer.

## v0.1 done means

On this laptop, with the HDMI monitor plugged and unplugged, the icons come back
to the arrangement they had in that configuration, every time, without typing
anything; `--dry-run` explains what it will move before it moves it; and
`--check` names the precondition — `auto-layout`, missing stores, another
writer — instead of failing silently.
