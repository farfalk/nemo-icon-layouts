# nemo-icon-layouts — build plan

> **Status: to be grilled.** Nothing in this file is settled until it survives a
> grilling session. Highest-value targets first: the P0 assumption, then the
> build-vs-contribute fork.

Remember Nemo desktop icon positions per display topology, and put them back.
One script, user space, no root.

Scope ceiling: this fixes *layout selection*. It does not move icons to fit one
arrangement — `nemo-grid-compensator` does that, already, in Python, MIT.

## Non-goals

Named so they stay out: GUI, wallpaper, grid compensation, per-workspace
layouts, Wayland, other file managers, JSON schema, config file, i18n,
plugin system, daemon in v0.1, `.deb` in v0.1, Windows or macOS.

## Ground truth (verified, not assumed)

- Positions live in two stores. `~/.config/nemo/desktop-metadata` is a GKeyFile:
  `[desktop-monitor-N]` holds view flags (`keep-aligned`, `auto-layout`,
  `nemo-icon-view-layout-timestamp`, `desktop-grid-adjust=98;92;`), and
  `[home]` / `[trash]` / `[*.volume]` hold `nemo-icon-position=x,y`, `monitor`,
  `icon-scale`, `nemo-icon-position-timestamp`. Real files live in gvfs metadata:
  `metadata::nemo-icon-position`, `::monitor`, `::icon-scale`.
- Positions are **monitor-local pixels** (observed `1570,383` on a 1680-wide
  output). Grid step is per monitor, not derived.
- Nemo discards a stored position when
  `!success || is_transient || timestamp < layout_timestamp`
  (`nemo-icon-container.c:5757`), and the desktop view enables timestamp storage
  (`nemo-desktop-icon-view.c:471`). Nothing in the prior art writes a timestamp.
- No reload API. `org.NemoDesktop` exposes `quit`. Refresh = `nemo-desktop --quit`
  then relaunch.
- Present on this machine: `gio`, `xrandr`, `flock`, `gdbus`, `inotifywait`,
  `python3` + `gi`. **Absent**: `jq`, `gvfs-info`. Nemo 6.6.3, X11, Cinnamon.
- Desktop dir is `~/Scrivania` here — locale-dependent, always via
  `xdg-user-dir DESKTOP`.
- Prior art: `bobapplemac/nemo-grid-compensator` (MIT, active, service + lock +
  recovery journal, single adaptive layout), `aliafacan/snapdesk` (PyQt6 `.deb`,
  manual slots, no timestamps), `desktop-icons-per-workspace@cardsurf` (per
  workspace CSVs, `cinnamon-version` capped at 4.0, dead), `sohan-bhat/scooch`
  (MIT Rust, correct Nemo parsing, different goal).

## Decisions

| # | Decision | Why |
|---|---|---|
| D1 | One Bash script. No Python helper. | `gio` writes metadata; keyfile edits are line surgery inside known groups, where awk is byte-preserving and `GLib.KeyFile` is not. |
| D2 | A profile is one **NUL-delimited** record stream, one per topology. | Filenames may contain newlines or tabs; `mapfile -d ''` reads it natively; `jq` is not installed. |
| D3 | Topology key = sorted `connector=WxH+X+Y[:P]`. Over 180 chars → `sha1sum`, real key kept in `topology` inside the dir. | Stable across monitor-index renumbering, which is the bug being fixed. |
| D4 | Restore in **grid cells**: `cell = round(px / step_saved)`, then `pos = origin_now + cell * step_now`, clamped to work area. Pixels also stored. | Cells survive resolution changes; pixels alone is the XFCE failure mode. |
| D5 | Unknown topology writes nothing, logs, exits 3. | Never-blank rule. A fresh default layout is indistinguishable from data loss. |
| D6 | Apply = `nemo-desktop --quit` + relaunch. `--no-restart` writes only. | Only mechanism that exists. |
| D7 | State in `~/.local/state/nemo-layouts/`; overrides via `NEMO_LAYOUTS_STATE`, `_CONFIG`, `_DESKTOP`. | Fake-home tests, no config file. |

## Phases

Each phase ends with a command whose output is pasted into the PR/commit
message. No phase is done because the code "looks right".

### P0 — timestamp probe (no repo code)

Goal: does a position written *without* `nemo-icon-position-timestamp` survive a
desktop restart, or is it discarded as stale?

Method: pick one throwaway file, `gio set` a new position, `nemo-desktop --quit`,
relaunch, read back. Then repeat writing position **and** timestamp. Record both
results in `docs/timestamp-gate.md`.

Exit: two rows of evidence in that file.
Gate: no `--save`/`--restore` code before this lands — everything downstream
depends on the answer.
Needs a go-ahead: it moves one icon on the live desktop.

### P1 — read-only CLI

`--check`, `--list`, `--version`, `--help`. No writes at all.

Exit: `nemo-layouts --check` prints nemo version, session type, desktop dir, both
store paths, topology key; exits 1 on Wayland or unmatched Nemo.
Debt gate: every probe tolerates absence without a blanket `|| true`; shellcheck
clean; bats covers no-nemo-desktop, missing keyfile, missing gvfs store, empty
`xrandr`, non-X11.
Cut: no `--json` unless a consumer exists.

### P2 — `--save`, `--restore`, `--dry-run`, `--undo`

Both stores in, both stores out, atomic (`.tmp` + `mv`), verified by re-read.

Exit: two topologies saved and swapped back and forth on this machine twice,
`--dry-run` showing the exact writes; bats proves a fixture round-trips and that
a clipped position is clamped, not dropped.
Debt gate: temp dirs trapped; lock held; write verified by re-reading; restored
positions re-checked against the timestamp gate from P0.
Cut: no daemon, no watcher, no auto-save.

### P3 — automation (conditional, defer until manual restore annoys you)

`--watch` daemon + systemd **user** unit, hooked into the existing
`cinnamon-panel-hotplug.service` rather than a second watcher.

Exit: after a real hotplug, positions match the target topology without typing
anything; `journalctl --user` shows one line per switch.
Debt gate: single-writer lock that `nemo-grid-compensator` would also respect;
no orphan watcher after a failed start; debounce logs once, not per event.
Cut: no GUI indicator, no notifications.

### P4 — packaging (conditional on someone else asking)

`make install` → `~/.local` (primary). `make deb` → generated `DEBIAN/`, built
with `dpkg-deb --build --root-owner-group`, `Architecture: all`,
`Depends: libglib2.0-bin`. One staging function feeds both. `Conflicts` against
the script install, or `PATH` silently picks a stale copy.

Exit: `dpkg-deb -c` file list matches `make install`'s destinations; bats asserts
both.

### P5 — publish

README carries the prior-art table and the limitations (internal metadata keys,
timestamp gate, X11 only, no upstream support, two tools must not both write).
CHANGELOG, LICENSE (MIT), CONTRIBUTING.

Shipping is yours: branch, push, PR, tag. This plan stops at a pushed branch.

## Debt audit (ai-debt-detector, specialised)

Run before each phase exit:

1. **Failure modes** — empty `xrandr`; `gio` missing; keyfile unreadable;
   read-only state dir; disk full mid-write; `nemo-desktop` refuses to quit;
   two monitors with identical modes and sizes.
2. **Orphans** — staging dirs, the spawned `nemo-desktop`, lock files, the
   watcher, `--dry-run` temp files. Each needs a `trap` or a supervisor.
3. **Edge cases** — filename with newline or tab; icon off-screen after a
   resolution drop; icon on a disconnected monitor; monitor renumbering; zero
   icons; `icon-scale != 1`; 5,000 icons.
4. **Hallucinated deps** — `gvfs-info` and `jq` are **not installed**; use `gio`.
   Never reference a command that P1's `--check` does not verify.
5. **Drift** — Bash, `print_*` helpers, sourced libraries, bats: the conventions
   already used in `distro-drift` and `asus-linux-mint`.

## Ponytail tripwires

- Script over **700 lines** → the design is wrong, delete a feature.
- Over **12 files** before P4 → something is being abstracted for nobody.
- Any new file must either replace an existing one or close a gate failure.
- After two weeks: if `--check` + manual `--restore` is enough, P3 never happens.

## Open questions, with defaults

- License: MIT. Change only if you object.
- `--json`: not built. Add when an agent needs it.
- Reuse `scooch`'s Rust parser: no. Read it for the grid maths, write none of it.
- Contribute to `nemo-grid-compensator` instead: a real option — it already owns
  service, lock, journal. Decide after P0, when the timestamp answer is known.

## v0.1 done means

On this laptop, with the HDMI monitor plugged and unplugged, the icons come back
to the arrangement they had in that configuration, every time, and `--dry-run`
explains what it moved before it does it.
