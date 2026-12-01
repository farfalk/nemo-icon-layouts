# P0 — the layout-timestamp gate, measured

What this answers: what makes Nemo honour a stored icon position instead of
discarding it as stale, and whether that answer covers the special icons too.

Environment: Linux Mint, Cinnamon, Nemo 6.6.3, X11, `use-desktop-grid=true`.
Two outputs: `HDMI-0 1920x1080+0+0` (primary, monitor 0) and
`eDP-1-1 1680x1050+1920+0` (monitor 1). `nemo-icon-view-auto-layout=false` and
`nemo-icon-view-keep-aligned=true` on both `desktop-monitor-N` groups.

Method, identical for every row: flip `org.nemo.desktop show-desktop-icons` to
`false`, wait until `nemo-desktop` is gone, write the position while it is
stopped, flip the key back to `true`, wait for the process to return, sleep 3s,
then read back with `gio info` (ordinary files) or from the keyfile (specials).
One throwaway file, `zzz-p0-probe.txt`, and no other icon was touched.

Positions were deliberately chosen **off-grid** — `500,250`, `600,320` — because
a cell-aligned value cannot distinguish "honoured verbatim" from "snapped to the
same cell". With the pitch measured at this machine as 127 x 92 and the origin at
46,14, none of those coordinates are cells.

## Results

Layout stamps are `nemo-icon-view-layout-timestamp`; the baseline was
`1796107417`.

| Row | Condition | Wrote | Read back | Layout stamp |
|---|---|---|---|---|
| 1 | layout key **deleted**, cell-aligned `427,198` | `427,198` | `427,198` | absent → `1796112966` |
| 1b | layout key **deleted**, off-grid `500,250` | `500,250` | `500,250` | absent → `1796113048` |
| 2 | layout key **present**, fresh item timestamp, off-grid `600,320` | `600,320` | `600,320` | `1796113048` → `1796113052` |
| 3 | layout key **deleted**, specials: `[home]` `700,410`, `[OS.volume]` `820,320` | both | both | absent → `1796113069` |

Desktop restart, every row: process gone in 0–1 s, Cinnamon respawned it within
the 15 s window, no manual `nemo-desktop` launch was ever needed.

## What it establishes

**Deleting `nemo-icon-view-layout-timestamp` is sufficient.** With the key absent
the staleness gate never runs (`layout_timestamp == UNDEFINED_TIME` returns
FALSE before `is_transient` is even computed), so every stored position is
honoured for the whole load. One key removal covers ordinary files and specials
alike.

**Specials are restorable.** `[home]` and `[OS.volume]` both came back exactly,
off-grid. The `is_transient = NEMO_IS_DESKTOP_ICON_FILE && keep_aligned` clause
is real but unreachable while the key is absent, which is why the grid view
hard-coding `keep_aligned=TRUE` does not block a restore.

**A fresh per-item timestamp also works**, for ordinary files: row 2 landed
exactly with the layout key present. So the deletion is the simpler mechanism,
not the only one.

**Nemo re-stamps on every load.** Every restart produced a new layout stamp
(`1796112966`, `1796113048`, `1796113052`, `1796113069`), and row 2's written
item timestamp was overwritten with the load's own value. Consequences for the
tool: the deletion is per-restore, not once; and a layout stamp observed at one
moment says nothing at the next.

**No snapping at the same topology.** Off-grid pixels survived untouched. Cell
maths is therefore only load-bearing when the geometry changes, not as a
correctness requirement for a same-topology restore.

**The toggle is a usable apply step.** Four restarts, no failure, no orphan
process, no reliance on `org.NemoDesktop`. It also gave the ordering the design
needs: the write lands with the desktop genuinely stopped, which is the one
thing that keeps Nemo from overwriting it.

## What this leaves open

Row 3 covers one mounted volume and one built-in link on one machine. Volume
identity is still the label; a relabel or a locale change is untested and is
recorded in `PLAN.md` as a known limitation.

Teardown after the probe: keyfile restored from the byte-level backup, probe
file deleted, `[home]` and `[OS.volume]` verified back at `46,198` and
`101,113`, desktop running.
