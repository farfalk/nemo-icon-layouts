#!/usr/bin/env bats
#
# Monitor identity: an EDID token keys a profile by physical monitor, so a
# profile saved in one session type restores in the other under renamed
# connectors, and a kernel renumber cannot orphan it. Without a usable
# identity source every key falls back to connector names.

load test_helper

# 128-byte EDID fixtures with valid checksums: ACR R271 serial 0x92905169,
# SDC ATNA60DL04-0 serial 0. The parser reads maker (bytes 8-9), serial
# (12-15, little-endian) and the 0xfc name descriptor (blocks at 54/72/90/108).
ACR_HEX='00ffffffffffff000472010069519092
00010400000000000000000000000000
00000000000000000000000000000000
000000000000000000fc005232373120
20202020202020200000000000000000
00000000000000000000000000000000
00000000000000000000000000000000
000000000000000000000000000000a6'

SDC_HEX='00ffffffffffff004c83ae4100000000
00010400000000000000000000000000
00000000000000000000000000000000
000000000000000000fc0041544e4136
30444c30342d30200000000000000000
00000000000000000000000000000000
00000000000000000000000000000000
0000000000000000000000000000004c'

# xrandr stub answering --query with two connected outputs and --prop with
# their EDID blocks. Connector names come from ID_EXT / ID_PANEL.
id_xrandr() {
    cat >"$FIX/bin/xrandr" <<'EOF'
#!/bin/sh
hex() { printf '%s' "$1" | tr -d ' \t\n' | fold -w32 | sed 's/^/\t\t/'; printf '\n'; }
if [ "$1" = "--prop" ]; then
    printf '%s\n' "$ID_EXT connected primary 1920x1080+0+0 (normal left inverted right x axis y axis) 598mm x 336mm"
    printf '\tEDID: \n'
    hex "$ID_ACR_HEX"
    printf '%s\n' "$ID_PANEL connected 1680x1050+1920+0 (normal left inverted right x axis y axis) 340mm x 220mm"
    printf '\tEDID: \n'
    hex "$ID_SDC_HEX"
    exit 0
fi
printf '%s\n' 'Screen 0: minimum 8 x 8, current 3600 x 1080, maximum 32767 x 32767'
printf '%s\n' "$ID_EXT connected primary 1920x1080+0+0 (normal left inverted right x axis y axis) 598mm x 336mm"
printf '%s\n' '   1920x1080     60.00*+'
printf '%s\n' "$ID_PANEL connected 1680x1050+1920+0 (normal left inverted right x axis y axis) 340mm x 220mm"
printf '%s\n' '   1680x1050     60.00*+'
EOF
    chmod +x "$FIX/bin/xrandr"
}

# gdbus stub answering GetCurrentState with one 4-tuple per monitor, the
# shape muffin_ids parses. ID_DUP=1 gives both monitors the same identity.
id_gdbus() {
    cat >"$FIX/bin/gdbus" <<'EOF'
#!/bin/sh
if [ "$ID_DUP" = 1 ]; then
    printf '%s\n' "(uint32 2, [(('$ID_EXT', 'ACR', 'R271', '0x92905169'), []), (('$ID_PANEL', 'ACR', 'R271', '0x92905169'), [])], [])"
else
    printf '%s\n' "(uint32 2, [(('$ID_EXT', 'ACR', 'R271', '0x92905169'), []), (('$ID_PANEL', 'SDC', 'ATNA60DL04-0 ', '0x00000000'), [])], [])"
fi
EOF
    chmod +x "$FIX/bin/gdbus"
}

@test "save keys the profile by EDID identity when every output has one" {
    export ID_EXT=HDMI-0 ID_PANEL=eDP-1-1 ID_ACR_HEX="$ACR_HEX" ID_SDC_HEX="$SDC_HEX"
    id_xrandr
    run "$NL" --save
    [ "$status" -eq 0 ]
    local key="ACR.R271.92905169=1920x1080+SDC.ATNA60DL04-0.0=1680x1050"
    local dir="$NEMO_ICON_LAYOUTS_STATE/profiles/$key"
    [ -f "$dir/icons" ]
    [ "$(cat "$dir/topology")" = "$key" ]
    local records
    records=$(tr '\0' '\n' <"$dir/icons")
    [[ "$records" == *"ACR.R271.92905169"* ]]
    [[ "$records" == *"SDC.ATNA60DL04-0.0"* ]]
    [[ "$records" != *"HDMI-0"* ]]
}

@test "a profile saved on X11 restores on Wayland under renamed connectors" {
    export ID_EXT=HDMI-0 ID_PANEL=eDP-1-1 ID_ACR_HEX="$ACR_HEX" ID_SDC_HEX="$SDC_HEX"
    id_xrandr
    run "$NL" --save
    [ "$status" -eq 0 ]

    # the live arrangement drifts, then the same physical monitors appear on
    # Wayland with renumbered connectors and the same EDIDs
    set_kf home nemo-icon-position 300,400
    export ID_EXT=HDMI-1 ID_PANEL=eDP-1 ID_DUP=0
    id_xrandr
    id_gdbus
    XDG_SESSION_TYPE=wayland run "$NL" --restore
    [ "$status" -eq 0 ]
    [[ "$output" == *"ACR.R271.92905169=1920x1080+SDC.ATNA60DL04-0.0=1680x1050"* ]]
    [[ "$output" == *"0 skipped"* ]]
    [ "$(get_kf home nemo-icon-position)" = "46,198" ]
}

@test "two outputs sharing one EDID identity fall back to connector names" {
    export ID_EXT=HDMI-1 ID_PANEL=eDP-1 ID_DUP=1 ID_ACR_HEX="$ACR_HEX" ID_SDC_HEX="$SDC_HEX"
    id_xrandr
    id_gdbus
    XDG_SESSION_TYPE=wayland run "$NL" --save
    [ "$status" -eq 0 ]
    [ -f "$NEMO_ICON_LAYOUTS_STATE/profiles/HDMI-1=1920x1080+eDP-1=1680x1050/icons" ]
}

@test "a session with no identity source keys by connector name" {
    export ID_EXT=HDMI-1 ID_PANEL=eDP-1 ID_ACR_HEX="$ACR_HEX" ID_SDC_HEX="$SDC_HEX"
    id_xrandr
    # gdbus keeps the default stub (exit 1): no DisplayConfig answer
    XDG_SESSION_TYPE=wayland run "$NL" --save
    [ "$status" -eq 0 ]
    [ -f "$NEMO_ICON_LAYOUTS_STATE/profiles/HDMI-1=1920x1080+eDP-1=1680x1050/icons" ]
}
