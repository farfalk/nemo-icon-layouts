#!/usr/bin/env bats
#
# Tests for the parts of nemo-icon-layouts that can be exercised without a desktop.
# A fake PATH supplies nemo, xrandr, gio, gsettings and pgrep, so every probe is
# driven from a fixture rather than from whatever this machine happens to be
# running. Nothing here touches the real keyfile, the real gvfs store or the
# real desktop.

setup() {
    NL="${BATS_TEST_DIRNAME}/../nemo-icon-layouts"
    FIX="${BATS_TEST_TMPDIR}"

    export NEMO_ICON_LAYOUTS_STATE="$FIX/state"
    export NEMO_ICON_LAYOUTS_CONFIG="$FIX/nemo"
    export NEMO_ICON_LAYOUTS_DESKTOP="$FIX/desktop"
    export XDG_DATA_HOME="$FIX/data"
    export XDG_STATE_HOME="$FIX/xdg-state"
    export XDG_SESSION_TYPE=x11
    export GIO_STORE="$FIX/gvfs"
    export GSETTINGS_STATE="$FIX/gsettings.state"
    export XRANDR_MODE="$FIX/xrandr.mode"
    export NOTIFY_LOG="$FIX/notify.log"
    export FAKE_NOW="$FIX/now"

    P="$NEMO_ICON_LAYOUTS_STATE/profiles/HDMI-0=1920x1080+eDP-1-1=1680x1050"

    mkdir -p "$NEMO_ICON_LAYOUTS_CONFIG" "$NEMO_ICON_LAYOUTS_DESKTOP" \
        "$XDG_DATA_HOME/gvfs-metadata" "$GIO_STORE"
    printf "'true'\n" >"$GSETTINGS_STATE"
    date +%s >"$FAKE_NOW"
    write_keyfile
    write_bin
}

# A watcher left running by a test that failed before its own kill keeps the
# suite's output pipe open, so bats never exits and the run looks like a hang.
# Teardown is the only place that runs whether the body passed or not.
stop_watch() {
    [ -n "${WPID:-}" ] || return 0
    kill -TERM "$WPID" 2>/dev/null
    wait "$WPID" 2>/dev/null
    WPID=''
}

teardown() { stop_watch; }

write_keyfile() {
    cat >"$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata" <<'EOF'
# keep me: a comment must survive every write
[desktop-monitor-0]
nemo-icon-view-keep-aligned=true
nemo-icon-view-auto-layout=false
nemo-icon-view-layout-timestamp=1796107417
desktop-grid-adjust=98;92;

[home]
nemo-icon-position=46,198
nemo-icon-position-timestamp=1796107417
monitor=0

[trash]
nemo-icon-position=46,14
nemo-icon-position-timestamp=1796107417
monitor=0

[Old Stick.volume]
nemo-icon-position=46,478
nemo-icon-position-timestamp=1783780085
monitor=0

[desktop-monitor-1]
nemo-icon-view-keep-aligned=true
nemo-icon-view-auto-layout=false
nemo-icon-view-layout-timestamp=1796107417
EOF
}

get_kf() {  # section, key
    awk -v s="$1" -v k="$2" '
        /^\[/ { sec = substr($0, 2, length($0) - 2) }
        sec == s && index($0, k "=") == 1 { print substr($0, length(k) + 2) }
    ' "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata"
}

set_kf() {  # section, key, value
    awk -v s="$1" -v k="$2" -v v="$3" '
        /^\[/ { sec = substr($0, 2, length($0) - 2) }
        sec == s && index($0, k "=") == 1 { print k "=" v; next }
        { print }
    ' "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata" >"$FIX/kf.tmp"
    mv "$FIX/kf.tmp" "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata"
}

store_key() { printf '%s' "$1" | tr '/' '%'; }

put_store() {  # path, attribute, value
    local f="$GIO_STORE/$(store_key "$1")"
    mkdir -p "$GIO_STORE"
    [ -f "$f" ] || : >"$f"
    awk -v k="$2" '$1 != k' "$f" >"$f.tmp"
    printf '%s %s\n' "$2" "$3" >>"$f.tmp"
    mv "$f.tmp" "$f"
    # real gio also rewrites the metadata store the watcher stats for changes,
    # and a test that only writes $GIO_STORE gives the watcher no signal at all.
    # touch, not >>: a zero-byte append never moves the mtime.
    touch "$XDG_DATA_HOME/gvfs-metadata/home"
}

get_store() { sed -n "s/^$2 //p" "$GIO_STORE/$(store_key "$1")" 2>/dev/null || true; }

# A profile written by hand: the token stream --restore reads.
make_profile() {  # dir, then six tokens per record
    local dir=$1
    shift
    mkdir -p "$dir"
    printf '%s\0' "$@" >"$dir/icons"
    printf 'hand-written\n' >"$dir/topology"
}

write_bin() {
    PH="$FIX/bin"
    mkdir -p "$PH"
    cat >"$PH/nemo" <<'EOF'
#!/bin/sh
echo "nemo 6.6.3"
EOF
    cat >"$PH/xrandr" <<'EOF'
#!/bin/sh
# two outputs by default; "one" in $XRANDR_MODE is the unplugged topology,
# "fallback" is the panel alone at a mode X picked instead of 1680x1050, and
# "renamed" is the same two outputs with the internal panel renumbered by the
# driver, which is what a resume did on 2026-12-02
if [ -f "$XRANDR_MODE" ] && [ "$(cat "$XRANDR_MODE")" = renamed ]; then
    cat <<'OUT'
Screen 0: minimum 8 x 8, current 3600 x 1080, maximum 32767 x 32767
HDMI-0 connected primary 1920x1080+0+0 (normal left inverted right x axis y axis) 598mm x 336mm
   1920x1080     60.00*+
eDP-1-2 connected 1680x1050+1920+0 (normal left inverted right x axis y axis) 340mm x 220mm
   1680x1050     60.00*+
DP-1 disconnected (normal left inverted right x axis y axis)
OUT
    exit 0
fi
if [ -f "$XRANDR_MODE" ] && [ "$(cat "$XRANDR_MODE")" = renamedone ]; then
    cat <<'OUT'
Screen 0: minimum 8 x 8, current 1680 x 1050, maximum 32767 x 32767
HDMI-0 connected (normal left inverted right x axis y axis) 598mm x 336mm
eDP-1-2 connected primary 1680x1050+0+0 (normal left inverted right x axis y axis) 340mm x 220mm
   1680x1050     60.00*+
DP-1 disconnected (normal left inverted right x axis y axis)
OUT
    exit 0
fi
if [ -f "$XRANDR_MODE" ] && [ "$(cat "$XRANDR_MODE")" = fallback ]; then
    cat <<'OUT'
Screen 0: minimum 8 x 8, current 1440 x 900, maximum 32767 x 32767
HDMI-0 connected (normal left inverted right x axis y axis) 598mm x 336mm
eDP-1-1 connected primary 1440x900+0+0 (normal left inverted right x axis y axis) 340mm x 220mm
   1440x900      60.00*+
DP-1 disconnected (normal left inverted right x axis y axis)
OUT
    exit 0
fi
if [ -f "$XRANDR_MODE" ] && [ "$(cat "$XRANDR_MODE")" = one ]; then
    cat <<'OUT'
Screen 0: minimum 8 x 8, current 1680 x 1050, maximum 32767 x 32767
HDMI-0 connected (normal left inverted right x axis y axis) 598mm x 336mm
eDP-1-1 connected primary 1680x1050+0+0 (normal left inverted right x axis y axis) 340mm x 220mm
   1680x1050     60.00*+
DP-1 disconnected (normal left inverted right x axis y axis)
OUT
    exit 0
fi
cat <<'OUT'
Screen 0: minimum 8 x 8, current 3600 x 1080, maximum 32767 x 32767
HDMI-0 connected primary 1920x1080+0+0 (normal left inverted right x axis y axis) 598mm x 336mm
   1920x1080     60.00*+
eDP-1-1 connected 1680x1050+1920+0 (normal left inverted right x axis y axis) 340mm x 220mm
   1680x1050     60.00*+
DP-1 disconnected (normal left inverted right x axis y axis)
OUT
EOF
    cat >"$PH/gio" <<'EOF'
#!/usr/bin/env bash
# Enough of gio for the tests: info -a ATTRS... PATH, set -t TYPE PATH ATTR VALUE.
store=${GIO_STORE:?}
key=$(printf '%s' "$1" | tr '/' '%')
case $1 in
    info)
        shift
        attrs=''
        path=''
        while [ $# -gt 0 ]; do
            case $1 in
                -a) attrs=$2; shift 2 ;;
                *) path=$1; shift ;;
            esac
        done
        key=$(printf '%s' "$path" | tr '/' '%')
        printf 'attributes:\n'
        [ -f "$store/$key" ] || exit 0
        for a in ${attrs//,/ }; do
            v=$(sed -n "s/^$a //p" "$store/$key")
            [ -n "$v" ] && printf '  %s: %s\n' "$a" "$v"
        done
        ;;
    set)
        shift
        type=''
        while [ $# -gt 0 ]; do
            case $1 in
                -t) type=$2; shift 2 ;;
                *) break ;;
            esac
        done
        key=$(printf '%s' "$1" | tr '/' '%')
        [ -f "$store/$key" ] || : >"$store/$key"
        awk -v k="$2" '$1 != k' "$store/$key" >"$store/$key.tmp"
        if [ "$type" = unset ]; then
            mv "$store/$key.tmp" "$store/$key"
        else
            printf '%s %s\n' "$2" "$3" >>"$store/$key.tmp"
            mv "$store/$key.tmp" "$store/$key"
        fi
        ;;
esac
EOF
    cat >"$PH/gsettings" <<'EOF'
#!/bin/sh
# org.nemo.desktop show-desktop-icons is the only key anything here touches
case $1 in
    get) cat "${GSETTINGS_STATE:?}" 2>/dev/null || echo "'true'" ;;
    set) printf "'%s'\n" "$4" >"${GSETTINGS_STATE:?}" ;;
esac
EOF
    cat >"$PH/pgrep" <<'EOF'
#!/bin/sh
# nemo-desktop runs exactly when show-desktop-icons is true
[ "$(tr -d "'" <"${GSETTINGS_STATE:?}" 2>/dev/null)" = true ] || exit 1
echo 4242
EOF
    cat >"$PH/notify-send" <<'EOF'
#!/bin/sh
# Without this the watcher reaches the real desktop: every test that starts
# --watch on a fresh topology pops a toast at the user with the fixture's
# eDP-1-1=1680x1050 in it, which is indistinguishable from a real event.
printf '%s\n' "$*" >>"${NOTIFY_LOG:?}"
EOF
    cat >"$PH/date" <<'EOF'
#!/bin/sh
# the watcher's only use of the clock. A test moves this file forward to pretend
# the process was frozen, which is the one thing sleep cannot imitate.
cat "${FAKE_NOW:?}"
EOF
    chmod +x "$PH/nemo" "$PH/xrandr" "$PH/gio" "$PH/gsettings" "$PH/pgrep" "$PH/notify-send" "$PH/date"
    PATH="$PH:$PATH"
}

@test "script passes a syntax check" {
    run bash -n "$NL"
    [ "$status" -eq 0 ]
}

@test "--version prints a semver-looking string" {
    run "$NL" --version
    [ "$status" -eq 0 ]
    [[ "$output" =~ ^nemo-icon-layouts\ [0-9]+\.[0-9]+\.[0-9]+$ ]]
}

@test "-V is equivalent to --version" {
    run "$NL" -V
    [ "$status" -eq 0 ]
    [[ "$output" == "nemo-icon-layouts "* ]]
}

@test "--help exits 0 and lists the verbs, the flags and the exit codes" {
    run "$NL" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--check"* ]]
    [[ "$output" == *"--list"* ]]
    [[ "$output" == *"--save"* ]]
    [[ "$output" == *"--restore"* ]]
    [[ "$output" == *"--undo"* ]]
    [[ "$output" == *"--dry-run"* ]]
    [[ "$output" == *"--watch"* ]]
    [[ "$output" == *"Exit codes"* ]]
}

@test "no arguments is a usage error" {
    run "$NL"
    [ "$status" -eq 2 ]
    [[ "$output" == *"Usage:"* ]]
}

@test "an unknown option is a usage error" {
    run "$NL" --definitely-not-an-option
    [ "$status" -eq 2 ]
    [[ "$output" == *"unknown option"* ]]
}

@test "--dry-run without a verb that can dry-run is a usage error" {
    run "$NL" --save --dry-run
    [ "$status" -eq 2 ]
    [[ "$output" == *"--dry-run only makes sense"* ]]
}

@test "--force without --save is a usage error" {
    run "$NL" --restore --force
    [ "$status" -eq 2 ]
    [[ "$output" == *"--force only makes sense"* ]]
}

@test "--check is ready against the fixture" {
    run "$NL" --check
    [ "$status" -eq 0 ]
    [[ "$output" == *"result: ready"* ]]
    [[ "$output" == *"HDMI-0=1920x1080+eDP-1-1=1680x1050"* ]]
    [[ "$output" == *"auto-layout=off"* ]]
}

@test "--check counts current rows only, ignoring stale volume sections" {
    # the fixture carries an off-pitch [Old Stick.volume] whose position
    # timestamp predates the layout timestamp; Nemo would ignore it, so must we
    run "$NL" --check
    [ "$status" -eq 0 ]
    [[ "$output" == *"2 current rows on 92px"* ]]
    [[ "$output" != *"3 current rows"* ]]
}

@test "--check refuses Wayland" {
    XDG_SESSION_TYPE=wayland run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"X11 only"* ]]
}

@test "--check fails when nemo cannot report a version" {
    printf '#!/bin/sh\nexit 1\n' >"$FIX/bin/nemo"
    chmod +x "$FIX/bin/nemo"
    run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"nemo"* ]]
}

@test "--check fails when xrandr reports nothing connected" {
    printf '#!/bin/sh\nexit 0\n' >"$FIX/bin/xrandr"
    chmod +x "$FIX/bin/xrandr"
    run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"topology"* ]]
}

@test "--check fails when the keyfile is missing" {
    rm -f "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata"
    run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"desktop-metadata"* ]]
}

@test "--check fails when the gvfs store is missing" {
    rm -rf "$XDG_DATA_HOME/gvfs-metadata"
    run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"gvfs store"* ]]
}

@test "--check fails when auto-layout is on" {
    sed -i 's/^nemo-icon-view-auto-layout=false$/nemo-icon-view-auto-layout=true/' \
        "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata"
    run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"auto-layout=true"* ]]
}

@test "--check fails when the auto-layout key is absent, because Nemo defaults it on" {
    sed -i '/^nemo-icon-view-auto-layout=/d' "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata"
    run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"defaults it on"* ]]
}

@test "--list is empty and exits 0 with no profiles" {
    run "$NL" --list
    [ "$status" -eq 0 ]
    [[ "$output" == *"no profiles"* ]]
}

@test "--save writes a profile and reports where" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    [[ "$output" == *"saved 2 icons for HDMI-0=1920x1080+eDP-1-1=1680x1050"* ]]
    [ -f "$P/icons" ]
    [ -f "$P/topology" ]
    [ "$(cat "$P/topology")" = "HDMI-0=1920x1080+eDP-1-1=1680x1050" ]
}

@test "--save leaves out the stale volume section Nemo ignores" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    run tr -d '\000' <"$P/icons"
    [[ "$output" != *"Old Stick.volume"* ]]
    [[ "$output" == *"home"* ]]
}

@test "--list counts icons, not the monitor records" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    run "$NL" --list
    [ "$status" -eq 0 ]
    [[ "$output" == *"2 icons"* ]]
}

@test "--save refuses to replace a profile without --force, and keeps one generation with it" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    run "$NL" --save
    [ "$status" -eq 5 ]
    [[ "$output" == *"already exists"* ]]
    run "$NL" --save --force
    [ "$status" -eq 0 ]
    [ -f "$P/icons.prev" ]
    [ -f "$P/topology.prev" ]
}

@test "--snapshot overwrites without the guard" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    run "$NL" --snapshot
    [ "$status" -eq 0 ]
    [[ "$output" == *"saved 2 icons"* ]]
    [ ! -f "$P/icons.prev" ]
}

@test "--save refuses when auto-arrange is on, and writes nothing" {
    sed -i 's/^nemo-icon-view-auto-layout=false$/nemo-icon-view-auto-layout=true/' \
        "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata"
    run "$NL" --save
    [ "$status" -eq 1 ]
    [[ "$output" == *"auto-arrange"* ]]
    [ ! -d "$NEMO_ICON_LAYOUTS_STATE" ]
}

@test "--restore --dry-run writes nothing and shows every write" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    before_kf=$(sha1sum <"$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata")
    before_store=$(cat "$GIO_STORE"/* 2>/dev/null || true)
    run "$NL" --restore --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"would write 2 icons"* ]]
    [[ "$output" == *"keyfile [home] nemo-icon-position=46,198 monitor=0"* ]]
    [[ "$output" == *"drop nemo-icon-view-layout-timestamp"* ]]
    [ "$(sha1sum <"$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata")" = "$before_kf" ]
    [ "$(cat "$GIO_STORE"/* 2>/dev/null || true)" = "$before_store" ]
}

@test "--restore --dry-run does not create the state directory" {
    [ ! -d "$NEMO_ICON_LAYOUTS_STATE" ]
    run "$NL" --restore --dry-run
    [ "$status" -eq 3 ]
    [ ! -d "$NEMO_ICON_LAYOUTS_STATE" ]
}

@test "--restore writes both stores back and drops the layout timestamp" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    set_kf home nemo-icon-position 999,999
    set_kf home monitor 1

    run "$NL" --restore
    [ "$status" -eq 0 ]
    [[ "$output" == *"restored restore"* ]]
    [ "$(get_kf home nemo-icon-position)" = "46,198" ]
    [ "$(get_kf home monitor)" = "0" ]
    [ "$(get_kf trash nemo-icon-position)" = "46,14" ]
    ! grep -q '^nemo-icon-view-layout-timestamp=' "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata"
    [ "$(cat "$GSETTINGS_STATE")" = "'true'" ]
}

@test "--restore keeps the comment, the view flags and the sections it was not asked about" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    run "$NL" --restore
    [ "$status" -eq 0 ]
    grep -qx '# keep me: a comment must survive every write' \
        "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata"
    [ "$(get_kf desktop-monitor-0 desktop-grid-adjust)" = "98;92;" ]
    [ "$(get_kf desktop-monitor-0 nemo-icon-view-auto-layout)" = "false" ]
    [ "$(get_kf 'Old Stick.volume' nemo-icon-position)" = "46,478" ]
}

@test "at an unchanged pitch an off-grid pixel comes back verbatim" {
    make_profile "$P" m 0 HDMI-0 127 92 1796107417 k home 1570 383 0 1
    run "$NL" --restore
    [ "$status" -eq 0 ]
    [ "$(get_kf home nemo-icon-position)" = "1570,383" ]
}

@test "a position past the new grid is clamped into the last whole cell, not dropped" {
    # pitch goes 130x100 -> 260x200; y=900 is cell 9, and 9 cells no longer fit
    sed -i 's/^desktop-grid-adjust=98;92;$/desktop-grid-adjust=200;200;/' \
        "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata"
    make_profile "$P" m 0 HDMI-0 130 100 1796107417 k home 46 900 0 1
    run "$NL" --restore
    [ "$status" -eq 0 ]
    [ "$(get_kf home nemo-icon-position)" = "46,800" ]
}

@test "an icon whose connector is gone is skipped and the rest are still written" {
    make_profile "$P" m 0 DP-9 127 92 0 m 1 eDP-1-1 130 100 0 \
        k home 46 198 0 1 k trash 46 14 1 1
    run "$NL" --restore
    [ "$status" -eq 0 ]
    [[ "$output" == *"skip home: DP-9 is not connected"* ]]
    [ "$(get_kf trash nemo-icon-position)" = "46,14" ]
    [ "$(get_kf trash monitor)" = "1" ]
}

@test "a section the keyfile has no group for is appended" {
    make_profile "$P" m 0 HDMI-0 127 92 0 k 'New Stick.volume' 300 400 0 1
    run "$NL" --restore
    [ "$status" -eq 0 ]
    [ "$(get_kf 'New Stick.volume' nemo-icon-position)" = "300,400" ]
    [ "$(get_kf 'New Stick.volume' monitor)" = "0" ]
}

@test "a file icon round-trips through gvfs metadata" {
    local note="$NEMO_ICON_LAYOUTS_DESKTOP/note.txt"
    : >"$note"
    put_store "$note" metadata::nemo-icon-position 100,200
    put_store "$note" metadata::monitor 0

    run "$NL" --save
    [ "$status" -eq 0 ]
    [[ "$output" == *"saved 3 icons"* ]]

    put_store "$note" metadata::nemo-icon-position 10,10
    run "$NL" --restore
    [ "$status" -eq 0 ]
    [ "$(get_store "$note" metadata::nemo-icon-position)" = "100,200" ]
    [ "$(get_store "$note" metadata::monitor)" = "0" ]
}

@test "a file with no stored position is left alone" {
    : >"$NEMO_ICON_LAYOUTS_DESKTOP/plain.txt"
    run "$NL" --save
    [ "$status" -eq 0 ]
    [[ "$output" == *"saved 2 icons"* ]]
}

@test "--restore on an unknown topology exits 3 and names what does exist" {
    # a different connector set, not just a different resolution: the same
    # screens at another mode is now a fallback restore, not a refusal
    mkdir -p "$NEMO_ICON_LAYOUTS_STATE/profiles/DP-9=2560x1440"
    printf 'DP-9=2560x1440\n' >"$NEMO_ICON_LAYOUTS_STATE/profiles/DP-9=2560x1440/topology"

    run "$NL" --restore
    [ "$status" -eq 3 ]
    [[ "$output" == *"DP-9=2560x1440"* ]]
}

@test "a fallback mode on the same screens restores every icon, folding only what no longer fits" {
    # saved at 1680x1050; the panel comes back at 1440x900. 1570 is past the last
    # whole cell of a 1440-wide screen, so it must move -- but it must stay on the
    # desktop: an icon left out keeps an out-of-range position, and the restore
    # deletes the layout gate, so Nemo would honour it and hide the icon.
    make_profile "$NEMO_ICON_LAYOUTS_STATE/profiles/eDP-1-1=1680x1050" \
        m 0 eDP-1-1 127 92 0 k home 46 198 0 1 k trash 1570 383 0 1
    printf 'fallback\n' >"$XRANDR_MODE"

    run "$NL" --restore
    [ "$status" -eq 0 ]
    [[ "$output" == *"no profile for eDP-1-1=1440x900"* ]]
    [[ "$output" == *"folded to fit"* ]]
    [ "$(get_kf home nemo-icon-position)" = "46,198" ]
    # folded into a free cell, not onto home's: two icons in one cell is how a
    # restore loses one of them
    pos=$(get_kf trash nemo-icon-position)
    [ "$pos" != "46,198" ]
    [ "$pos" != "1570,383" ]
    [[ "$pos" =~ ^([0-9]+),([0-9]+)$ ]]
    [ "${BASH_REMATCH[1]}" -le 1313 ]
}

@test "a fallback leaves no icon off the screen and stacks no two in one cell" {
    # 13 columns of a 1680-wide screen; a 1440-wide one holds 10, so three must
    # move. Every one of them must still be somewhere Nemo can draw, and none may
    # land on a cell another icon already holds.
    local i out args=()
    for i in $(seq 0 12); do args+=(k "s$i" $((53 + i * 127)) 45 0 1); done
    make_profile "$NEMO_ICON_LAYOUTS_STATE/profiles/eDP-1-1=1680x1050" \
        m 0 eDP-1-1 127 92 0 "${args[@]}"
    printf 'fallback\n' >"$XRANDR_MODE"

    run "$NL" --restore
    [ "$status" -eq 0 ]
    [[ "$output" == *"3 of 13 icons folded to fit"* ]]

    out=$(awk -F= '/^\[s[0-9]+\]/{ getline; print $2 }' \
        "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata")
    [ "$(printf '%s\n' "$out" | grep -c .)" -eq 13 ]
    # inside the 1440x900 screen, given the 127x92 pitch: last whole cell is 1313
    printf '%s\n' "$out" | awk -F, '$1 > 1313 || $2 > 808 { bad = 1 } END { exit bad + 0 }'
    [ -z "$(printf '%s\n' "$out" | sort | uniq -d)" ]
}


@test "an exact profile is not displaced by a nearer-looking one at another resolution" {
    make_profile "$P" m 0 HDMI-0 127 92 0 m 1 eDP-1-1 127 92 0 k home 300 400 0 1
    make_profile "$NEMO_ICON_LAYOUTS_STATE/profiles/HDMI-0=1920x1080+eDP-1-1=1440x900" \
        m 0 HDMI-0 127 92 0 k home 900 500 0 1

    run "$NL" --restore
    [ "$status" -eq 0 ]
    [[ "$output" != *"folded to fit"* ]]
    [ "$(get_kf home nemo-icon-position)" = "300,400" ]
}

@test "at the same resolution nothing is folded, so an off-grid pixel is untouched" {
    make_profile "$P" m 0 HDMI-0 127 92 0 m 1 eDP-1-1 127 92 0 \
        k home 1570 383 0 1 k trash 1800 1000 0 1

    run "$NL" --restore
    [ "$status" -eq 0 ]
    [[ "$output" != *"folded to fit"* ]]
    # 1800,1000 is past the last whole cell of a 1920x1080 screen, and an exact
    # profile is still honoured verbatim: that is the rule that keeps the live
    # lattice's column phase, and fitting only exists because the geometry changed
    [ "$(get_kf home nemo-icon-position)" = "1570,383" ]
    [ "$(get_kf trash nemo-icon-position)" = "1800,1000" ]
}

@test "--restore refuses when another instance holds the lock" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    exec 9>>"$NEMO_ICON_LAYOUTS_STATE/lock"
    flock -n 9
    run "$NL" --restore
    exec 9>&-
    [ "$status" -eq 4 ]
    [[ "$output" == *"another instance holds"* ]]
}

@test "--undo goes back to the arrangement from before the last restore" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    set_kf home nemo-icon-position 300,300

    run "$NL" --restore
    [ "$status" -eq 0 ]
    [ "$(get_kf home nemo-icon-position)" = "46,198" ]

    run "$NL" --undo
    [ "$status" -eq 0 ]
    [ "$(get_kf home nemo-icon-position)" = "300,300" ]
}

@test "--undo with nothing to undo exits 3" {
    run "$NL" --undo
    [ "$status" -eq 3 ]
    [[ "$output" == *"nothing to undo"* ]]
}

@test "--watch is refused with --dry-run, which it cannot honour" {
    run "$NL" --watch --dry-run
    [ "$status" -eq 2 ]
    [[ "$output" == *"--dry-run only makes sense"* ]]
}

@test "--watch refuses a machine it cannot manage" {
    XDG_SESSION_TYPE=wayland run "$NL" --watch
    [ "$status" -eq 1 ]
    [[ "$output" == *"X11 only"* ]]
}

@test "the user unit runs --watch, and carries no ExecStop the lock would break" {
    local unit="${BATS_TEST_DIRNAME}/../systemd/nemo-icon-layouts-watch.service"
    [ -f "$unit" ]
    grep -qx 'ExecStart=%h/.local/bin/nemo-icon-layouts --watch' "$unit"
    ! grep -q '^ExecStop=' "$unit"
    grep -q 'lock' "$unit"
    # Cinnamon never activates graphical-session.target: a unit wanted by it is
    # enabled and never started, which is how the watcher died at a logout
    ! grep -qE '^(WantedBy|PartOf|After)=.*graphical-session[.]target' "$unit"
}

@test "an autostart entry starts the watcher from inside the session" {
    local d="${BATS_TEST_DIRNAME}/../autostart/nemo-icon-layouts-watch.desktop"
    [ -f "$d" ]
    grep -qx 'Exec=systemctl --user start nemo-icon-layouts-watch' "$d"
    grep -qx 'X-GNOME-Autostart-enabled=true' "$d"
}

@test "make install lands the script, the unit and the autostart entry" {
    local stage="$FIX/stage"
    run make -s -C "${BATS_TEST_DIRNAME}/.." install DESTDIR="$stage"
    [ "$status" -eq 0 ]
    [ -x "$stage$HOME/.local/bin/nemo-icon-layouts" ]
    [ -f "$stage$HOME/.config/systemd/user/nemo-icon-layouts-watch.service" ]
    [ -f "$stage$HOME/.config/autostart/nemo-icon-layouts-watch.desktop" ]
}

@test "a renumbered eDP output still finds the profile saved under the old name" {
    make_profile "$NEMO_ICON_LAYOUTS_STATE/profiles/HDMI-0=1920x1080+eDP-1-1=1680x1050" \
        m 0 HDMI-0 127 92 0 m 1 eDP-1-1 130 100 0 k home 300 400 0 1
    printf 'renamed\n' >"$XRANDR_MODE"

    run "$NL" --restore
    [ "$status" -eq 0 ]
    [ "$(get_kf home nemo-icon-position)" = "300,400" ]
}

@test "--watch notices a topology change and restores that profile without being told" {
    make_profile "$NEMO_ICON_LAYOUTS_STATE/profiles/eDP-1-1=1680x1050" \
        m 0 eDP-1-1 127 92 0 k home 300 400 0 1

    ( sleep 4; printf 'one\n' >"$XRANDR_MODE" ) &
    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    sleep 13
    stop_watch

    grep -q 'watch: settled on HDMI-0=1920x1080+eDP-1-1=1680x1050' "$FIX/watch.log"
    grep -q 'watch: HDMI-0=1920x1080+eDP-1-1=1680x1050 -> eDP-1-1=1680x1050, restored' "$FIX/watch.log"
    # the fixture's unplugged topology still lists HDMI-0 as connected, just
    # without a mode, so the switch has to say which of the two it saw
    grep -q 'watch: HDMI-0 connected without a mode' "$FIX/watch.log"
    [ "$(get_kf home nemo-icon-position)" = "300,400" ]
}

@test "--watch says one line the first time it lands on an unknown topology" {
    ( sleep 4; printf 'one\n' >"$XRANDR_MODE" ) &
    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    sleep 13
    stop_watch

    grep -q 'First time on eDP-1-1=1680x1050' "$FIX/watch.log"
    # the toast says the same thing, and it must go through the fixture: a test
    # that reaches the real notification daemon looks exactly like a real event
    grep -q 'First time on eDP-1-1=1680x1050' "$NOTIFY_LOG"
    # and it then remembers the arrangement without being asked: on the next
    # tick the new topology has a profile of its own
    [ -f "$NEMO_ICON_LAYOUTS_STATE/profiles/eDP-1-1=1680x1050/icons" ]
}

@test "a change seen while the desktop was down is saved once it is back, not dropped" {
    run "$NL" --save
    [ "$status" -eq 0 ]

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    sleep 4

    printf "'false'\n" >"$GSETTINGS_STATE"    # the desktop is coming back: pgrep says no
    sleep 1
    set_kf home nemo-icon-position 300,400     # an icon is moved while it is down
    sleep 4                                    # ticks pass over that change
    printf "'true'\n" >"$GSETTINGS_STATE"     # back up, and nothing changes again
    sleep 5

    # read the profile while the watcher is still running: on TERM it snapshots
    # unconditionally, which would mask a change that was dropped
    stored=$(tr '\0' '\n' <"$P/icons" | paste - - - - - - | awk -F'\t' '$2 == "home" { print $3 "," $4 }')
    [ "$stored" = "300,400" ]

    stop_watch
}

@test "the watcher watches the gvfs store too, because a file drag writes there" {
    local note="$NEMO_ICON_LAYOUTS_DESKTOP/note.txt"
    : >"$note"
    put_store "$note" metadata::nemo-icon-position 100,200
    put_store "$note" metadata::monitor 0

    run "$NL" --save
    [ "$status" -eq 0 ]

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    sleep 4

    # only gvfs changes: the keyfile is left alone, exactly like a file-only drag
    put_store "$note" metadata::nemo-icon-position 640,480
    sleep 5

    stored=$(tr '\0' '\n' <"$P/icons" | paste - - - - - - |
        awk -F'\t' '$1 == "f" && $2 ~ /note[.]txt$/ { print $3 "," $4 }')
    [ "$stored" = "640,480" ]

    stop_watch
}

@test "a profile entry for a file that is gone is skipped, not fatal" {
    local note="$NEMO_ICON_LAYOUTS_DESKTOP/note.txt"
    local gone="$NEMO_ICON_LAYOUTS_DESKTOP/gone.txt"
    : >"$note"
    put_store "$note" metadata::nemo-icon-position 100,200
    put_store "$note" metadata::monitor 0
    : >"$gone"
    put_store "$gone" metadata::nemo-icon-position 300,300
    run "$NL" --save
    [ "$status" -eq 0 ]

    # the file is deleted after it was captured: one dead entry must not cost
    # note.txt its position, which is what happened live on 2026-12-03
    rm -f "$gone"
    put_store "$note" metadata::nemo-icon-position 10,10
    run "$NL" --restore
    [ "$status" -eq 0 ]
    [[ "$output" == *"gone.txt: the file is gone"* ]]
    [ "$(get_store "$note" metadata::nemo-icon-position)" = "100,200" ]
}

@test "the watcher does not save over a profile whose restore did not finish" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    : >"$P/.restore-failed"

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    sleep 4
    set_kf home nemo-icon-position 300,400    # a change the watcher would save
    sleep 5

    grep -q 'not saving over HDMI-0=1920x1080+eDP-1-1=1680x1050' "$FIX/watch.log"
    stored=$(tr '\0' '\n' <"$P/icons" | paste - - - - - - | awk -F'\t' '$2 == "home" { print $3 "," $4 }')
    [ "$stored" = "46,198" ]

    # and the exit snapshot honours it too, or every logout would undo the guard
    stop_watch
    stored=$(tr '\0' '\n' <"$P/icons" | paste - - - - - - | awk -F'\t' '$2 == "home" { print $3 "," $4 }')
    [ "$stored" = "46,198" ]
}

@test "a restore killed mid-write keeps the profile and marks it" {
    # a file icon, so the gvfs write loop actually runs and can be interrupted
    local note="$NEMO_ICON_LAYOUTS_DESKTOP/note.txt"
    : >"$note"
    put_store "$note" metadata::nemo-icon-position 100,200
    put_store "$note" metadata::monitor 0
    run "$NL" --save
    [ "$status" -eq 0 ]
    local before
    before=$(md5sum <"$P/icons")
    set_kf home nemo-icon-position 300,400

    # The script's own child, killed while the script waits for it. The mark has
    # to already be on disk: written after the last write, a kill in between
    # leaves nothing behind, and the next tick saves the half-applied screen.
    mkdir -p "$FIX/killmid"
    cat >"$FIX/killmid/gio" <<'EOF'
#!/bin/sh
if [ "$1" = set ] && [ ! -e "$GIO_KILLED" ]; then
    : >"$GIO_KILLED"
    kill -TERM "$PPID"
    sleep 0.3
    exit 0
fi
exec "$GIO_REAL" "$@"
EOF
    chmod +x "$FIX/killmid/gio"
    export GIO_KILLED="$FIX/gio.killed" GIO_REAL="$PH/gio"

    run env PATH="$FIX/killmid:$PATH" "$NL" --restore
    # a death by signal is 128+N to the caller whatever the trap returns
    [ "$status" -ne 0 ]
    [ -e "$P/.restore-failed" ]
    [ "$(md5sum <"$P/icons")" = "$before" ]
}

@test "--check names a profile whose restore did not finish" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    : >"$P/.restore-failed"

    run "$NL" --check
    [[ "$output" == *"HDMI-0=1920x1080+eDP-1-1=1680x1050 did not finish"* ]]
}

@test "a truncated record is refused with a name, not a crash on an unset field" {
    make_profile "$P" m 0 HDMI-0 127 92 0 k home 300
    run "$NL" --restore
    [ "$status" -ne 0 ]
    # set -u would otherwise kill the shell here with no message at all
    [[ "$output" == *"bad record"*"ends the stream"* ]]
}

@test "a zero grid pitch is refused instead of writing an empty position" {
    # grid-adjust=0;0 would reach x % 0 in fit_pos and write "," as a position,
    # which every read-back would then confirm
    sed -i 's/^desktop-grid-adjust=98;92;$/desktop-grid-adjust=0;0;/' \
        "$NEMO_ICON_LAYOUTS_CONFIG/desktop-metadata"
    make_profile "$P" m 0 HDMI-0 127 92 0 m 1 eDP-1-1 127 92 0 k home 300 400 0 1

    run "$NL" --restore
    [ "$status" -eq 1 ]
    [[ "$output" == *"pitch is 0x0"* ]]
    [ "$(get_kf home nemo-icon-position)" = "46,198" ]
}

@test "a restore that could not write marks the profile, and a good one clears it" {
    # root ignores the permission this test needs
    [ "$(id -u)" -ne 0 ] || skip "needs a non-root user for an unwritable keyfile"

    run "$NL" --save
    [ "$status" -eq 0 ]
    [ ! -e "$P/.restore-failed" ]

    chmod 500 "$NEMO_ICON_LAYOUTS_CONFIG"    # the keyfile rewrite cannot write
    run "$NL" --restore
    chmod 700 "$NEMO_ICON_LAYOUTS_CONFIG"
    # 7, not 1: this machine is manageable, the write is what failed
    [ "$status" -eq 7 ]
    [ -e "$P/.restore-failed" ]

    run "$NL" --restore
    [ "$status" -eq 0 ]
    [ ! -e "$P/.restore-failed" ]

    # an explicit --save also says the screen is the truth again
    : >"$P/.restore-failed"
    run "$NL" --save --force
    [ "$status" -eq 0 ]
    [ ! -e "$P/.restore-failed" ]
}

@test "a save that fails is retried instead of being marked as seen" {
    # root ignores the permission this test needs
    [ "$(id -u)" -ne 0 ] || skip "needs a non-root user for the unwritable profile"

    run "$NL" --save
    [ "$status" -eq 0 ]

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    sleep 4

    chmod 500 "$P"                            # the next save cannot write
    set_kf home nemo-icon-position 300,400    # a hand-made change
    sleep 5
    grep -q 'could not save the arrangement' "$FIX/watch.log"

    # the cause goes away and nothing else changes: only a retry can save this,
    # because the failed attempt must not have consumed the change
    chmod 700 "$P"
    sleep 6

    # read the profile while the watcher runs: on TERM it snapshots
    # unconditionally, which would hide a change that was marked as seen
    stored=$(tr '\0' '\n' <"$P/icons" | paste - - - - - - | awk -F'\t' '$2 == "home" { print $3 "," $4 }')
    [ "$stored" = "300,400" ]

    stop_watch
}

@test "a wake does not trust the displays it sees before the GPU is back" {
    local t0
    t0=$(cat "$FAKE_NOW")
    make_profile "$NEMO_ICON_LAYOUTS_STATE/profiles/eDP-1-1=1680x1050" \
        m 0 eDP-1-1 127 92 0 k home 300 400 0 1

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    sleep 4

    # the wake: the wall clock jumps and HDMI-0 has not been re-detected yet
    printf 'one\n' >"$XRANDR_MODE"
    printf '%s\n' "$((t0 + 600))" >"$FAKE_NOW"
    sleep 5

    # inside the quiet window a missing output is a driver in progress, so the
    # laptop-only profile must not be restored over the live arrangement
    grep -q 'back from suspend' "$FIX/watch.log"
    [ "$(get_kf home nemo-icon-position)" = "46,198" ]

    # and when the window expires the switch happens exactly as before
    printf '%s\n' "$((t0 + 620))" >"$FAKE_NOW"
    sleep 8
    [ "$(get_kf home nemo-icon-position)" = "300,400" ]

    stop_watch
}

@test "--watch survives the panel coming back at another mode" {
    make_profile "$NEMO_ICON_LAYOUTS_STATE/profiles/eDP-1-1=1680x1050" \
        m 0 eDP-1-1 127 92 0 k home 300 400 0 1 k trash 1570 383 0 1

    ( sleep 4; printf 'fallback\n' >"$XRANDR_MODE" ) &
    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    sleep 13
    stop_watch

    # without the fallback lookup this is "First time on eDP-1-1=1440x900" and
    # the arrangement stays unreachable while the panel is in fallback
    grep -q 'watch: HDMI-0=1920x1080+eDP-1-1=1680x1050 -> eDP-1-1=1440x900, restored from eDP-1-1=1680x1050' "$FIX/watch.log"
    grep -q 'folded to fit' "$FIX/watch.log"
    [ "$(get_kf home nemo-icon-position)" = "300,400" ]
}

@test "a profile written under the old panel name restores onto the renumbered one" {
    make_profile "$NEMO_ICON_LAYOUTS_STATE/profiles/eDP-1-1=1680x1050" \
        m 0 eDP-1-1 127 92 0 k home 300 400 0 1
    printf 'renamedone\n' >"$XRANDR_MODE"

    run "$NL" --restore
    [ "$status" -eq 0 ]
    # not "skip home: eDP-1-1 is not connected": every icon in the profile must
    # resolve, which is what failed live at 2026-12-02 16:27
    [[ "$output" != *"is not connected"* ]]
    [ "$(get_kf home nemo-icon-position)" = "300,400" ]
}
