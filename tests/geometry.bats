#!/usr/bin/env bats
#
# Pitch, folding, and what a resolution change does to a position.

load test_helper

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

@test "--watch refuses a session type it cannot manage" {
    XDG_SESSION_TYPE=mir run "$NL" --watch
    [ "$status" -eq 1 ]
    [[ "$output" == *"X11 and Wayland only"* ]]
}

@test "--watch runs in a Wayland session whose xrandr names real connectors" {
    XDG_SESSION_TYPE=wayland "$NL" --watch >"$FIX/watch.log" 2>&1 &
    WPID=$!
    wait_boot "$FIX/watch.log"
    stop_watch
    grep -qE 'watch: boot|watch: First time on' "$FIX/watch.log"
}

@test "the user unit runs --watch, and carries no ExecStop the lock would break" {
    local unit="${BATS_TEST_DIRNAME}/../nemo-icon-layouts-watch.service"
    [ -f "$unit" ]
    grep -qx 'ExecStart=%h/.local/bin/nemo-icon-layouts --watch' "$unit"
    ! grep -q '^ExecStop=' "$unit"
    grep -q 'lock' "$unit"
    # Cinnamon never activates graphical-session.target: a unit wanted by it is
    # enabled and never started, which is how the watcher died at a logout
    ! grep -qE '^(WantedBy|PartOf|After)=.*graphical-session[.]target' "$unit"
}

@test "an autostart entry starts the watcher from inside the session" {
    local d="${BATS_TEST_DIRNAME}/../nemo-icon-layouts-watch.desktop"
    [ -f "$d" ]
    grep -qx 'Exec=systemctl --user start nemo-icon-layouts-watch' "$d"
    grep -qx 'X-GNOME-Autostart-enabled=true' "$d"
}
