#!/usr/bin/env bats
#
# `--watch`, its unit, the autostart entry and installation.

load test_helper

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

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    wait_boot "$FIX/watch.log"
    printf 'one\n' >"$XRANDR_MODE"
    sleep 8
    stop_watch

    grep -q 'watch: starting on HDMI-0=1920x1080+eDP-1-1=1680x1050' "$FIX/watch.log"
    grep -q 'watch: HDMI-0=1920x1080+eDP-1-1=1680x1050 -> eDP-1-1=1680x1050, restored' "$FIX/watch.log"
    # the fixture's unplugged topology still lists HDMI-0 as connected, just
    # without a mode, so the switch has to say which of the two it saw
    grep -q 'watch: HDMI-0 connected without a mode' "$FIX/watch.log"
    [ "$(get_kf home nemo-icon-position)" = "300,400" ]
}

@test "--watch says one line the first time it lands on an unknown topology" {
    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    wait_boot "$FIX/watch.log"
    printf 'one\n' >"$XRANDR_MODE"
    sleep 8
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
    wait_boot "$FIX/watch.log"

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
    wait_boot "$FIX/watch.log"

    # only gvfs changes: the keyfile is left alone, exactly like a file-only drag
    put_store "$note" metadata::nemo-icon-position 640,480
    sleep 6

    stored=$(tr '\0' '\n' <"$P/icons" | paste - - - - - - |
        awk -F'\t' '$1 == "f" && $2 ~ /note[.]txt$/ { print $3 "," $4 }')
    [ "$stored" = "640,480" ]

    stop_watch
}

@test "a drag that lands only in the gvfs journal log is still saved" {
    local note="$NEMO_ICON_LAYOUTS_DESKTOP/note.txt"
    : >"$note"
    put_store "$note" metadata::nemo-icon-position 100,200
    put_store "$note" metadata::monitor 0

    run "$NL" --save
    [ "$status" -eq 0 ]

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    wait_boot "$FIX/watch.log"

    # gvfsd-metadata appends to home-*.log first and merges into home only every
    # 60 s or at 32 KB, so the stat of home alone would not move
    put_store_journal "$note" metadata::nemo-icon-position 640,480
    sleep 6

    stored=$(tr '\0' '\n' <"$P/icons" | paste - - - - - - |
        awk -F'\t' '$1 == "f" && $2 ~ /note[.]txt$/ { print $3 "," $4 }')
    [ "$stored" = "640,480" ]

    stop_watch
}

@test "a boot whose keyfile already matches the profile does not restart the desktop" {
    run "$NL" --save
    [ "$status" -eq 0 ]

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    wait_boot "$FIX/watch.log"
    stop_watch

    grep -q 'watch: starting on HDMI-0=1920x1080+eDP-1-1=1680x1050' "$FIX/watch.log"
    grep -q 'watch: boot on HDMI-0=1920x1080+eDP-1-1=1680x1050 already matches the saved profile' "$FIX/watch.log"
    ! grep -q ', restored' "$FIX/watch.log"
}

@test "a boot whose keyfile was left by another arrangement restores the profile" {
    # the keyfile says home is at 46,198; the profile for the topology that is up
    # says 300,400, as it did at 2026-12-14 14:00 when the laptop came up alone
    make_profile "$P" m 0 HDMI-0 127 92 0 m 1 eDP-1-1 130 100 0 k home 300 400 0 1

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    wait_boot "$FIX/watch.log"
    stop_watch

    grep -q 'watch: boot on HDMI-0=1920x1080+eDP-1-1=1680x1050, restored' "$FIX/watch.log"
    [ "$(get_kf home nemo-icon-position)" = "300,400" ]
    stored=$(tr '\0' '\n' <"$P/icons" | paste - - - - - - | awk -F'\t' '$2 == "home" { print $3 "," $4 }')
    [ "$stored" = "300,400" ]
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
    wait_boot "$FIX/watch.log"
    set_kf home nemo-icon-position 300,400    # a change the watcher would save
    sleep 6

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
