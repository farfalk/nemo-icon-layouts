#!/usr/bin/env bats
#
# Failure modes: a mark on disk, and input that must be refused.

load test_helper

@test "a save that fails is retried instead of being marked as seen" {
    # root ignores the permission this test needs
    [ "$(id -u)" -ne 0 ] || skip "needs a non-root user for the unwritable profile"

    run "$NL" --save
    [ "$status" -eq 0 ]

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    wait_boot "$FIX/watch.log"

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
    wait_boot "$FIX/watch.log"

    # the wake: the wall clock jumps and HDMI-0 has not been re-detected yet
    printf 'one\n' >"$XRANDR_MODE"
    printf '%s\n' "$((t0 + 600))" >"$FAKE_NOW"
    sleep 6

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

    "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    wait_boot "$FIX/watch.log"
    printf 'fallback\n' >"$XRANDR_MODE"
    sleep 8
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
