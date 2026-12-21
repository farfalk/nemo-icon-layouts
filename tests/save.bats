#!/usr/bin/env bats
#
# Capture: `--save`, `--save --force`, `--snapshot`, `--list`.

load test_helper

@test "--save writes a profile and reports where" {
    run "$NL" --save
    [ "$status" -eq 0 ]
    [[ "$output" == *"saved 2 icons for HDMI-0=1920x1080+eDP-1-1=1680x1050"* ]]
    [ -f "$P/icons" ]
    [ -f "$P/topology" ]
    [ "$(cat "$P/topology")" = "HDMI-0=1920x1080+eDP-1-1=1680x1050" ]
}

@test "--save works in a Wayland session too" {
    XDG_SESSION_TYPE=wayland run "$NL" --save
    [ "$status" -eq 0 ]
    [[ "$output" == *"saved 2 icons for HDMI-0=1920x1080+eDP-1-1=1680x1050"* ]]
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
