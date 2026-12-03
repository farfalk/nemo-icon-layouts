#!/usr/bin/env bats
#
# `--check`, which probes the machine and writes nothing.

load test_helper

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
