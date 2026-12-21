# Shared fixtures for every *.bats file in this directory.
#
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

# Block until the boot switch has logged its line ("boot on ..." or "First time
# on ..."), so a test that then flips $XRANDR_MODE cannot race the settle.
wait_boot() {  # watch.log
    local i=0
    while [ "$i" -lt 40 ]; do
        grep -qE 'watch: boot|watch: First time on' "$1" 2>/dev/null && return 0
        sleep 0.5
        i=$((i + 1))
    done
    return 1
}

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

store_write() {  # path, attribute, value — the fake gio store only
    local f="$GIO_STORE/$(store_key "$1")"
    mkdir -p "$GIO_STORE"
    [ -f "$f" ] || : >"$f"
    awk -v k="$2" '$1 != k' "$f" >"$f.tmp"
    printf '%s %s\n' "$2" "$3" >>"$f.tmp"
    mv "$f.tmp" "$f"
}

put_store() {  # path, attribute, value
    store_write "$@"
    # real gio also rewrites the metadata store the watcher stats for changes,
    # and a test that only writes $GIO_STORE gives the watcher no signal at all.
    # touch, not >>: a zero-byte append never moves the mtime.
    touch "$XDG_DATA_HOME/gvfs-metadata/home"
}

put_store_journal() {  # path, attribute, value — the way gvfsd-metadata really writes
    store_write "$@"
    # the write lands in home-*.log first; home itself moves only when the
    # journal merges, every 60 s or at 32 KB
    printf 'journal\n' >>"$XDG_DATA_HOME/gvfs-metadata/home-journal.log"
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
if [ -f "$XRANDR_MODE" ] && [ "$(cat "$XRANDR_MODE")" = epd2 ]; then
    cat <<'OUT'
Screen 0: minimum 8 x 8, current 3600 x 1080, maximum 32767 x 32767
HDMI-0 connected primary 1920x1080+0+0 (normal left inverted right x axis y axis) 598mm x 336mm
   1920x1080     60.00*+
eDP-2 connected 1680x1050+1920+0 (normal left inverted right x axis y axis) 340mm x 220mm
   1680x1050     60.00*+
DP-1 disconnected (normal left inverted right x axis y axis)
OUT
    exit 0
fi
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
    cat >"$PH/gdbus" <<'EOF'
#!/bin/sh
# No DisplayConfig unless a test provides one: identity lookups fail closed
# into connector-name keys, and no test ever reaches the real session bus.
exit 1
EOF
    chmod +x "$PH/nemo" "$PH/xrandr" "$PH/gio" "$PH/gsettings" "$PH/pgrep" "$PH/notify-send" "$PH/date" "$PH/gdbus"
    PATH="$PH:$PATH"
}
