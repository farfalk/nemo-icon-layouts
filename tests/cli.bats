#!/usr/bin/env bats
#
# Tests for the parts of nemo-layouts that can be exercised without a desktop.
# A fake PATH supplies nemo and xrandr, so every probe is driven from a fixture
# rather than from whatever this machine happens to be running.

setup() {
    NL="${BATS_TEST_DIRNAME}/../nemo-layouts"
    FIX="${BATS_TEST_TMPDIR}"

    export NEMO_LAYOUTS_STATE="$FIX/state"
    export NEMO_LAYOUTS_CONFIG="$FIX/nemo"
    export NEMO_LAYOUTS_DESKTOP="$FIX/desktop"
    export XDG_DATA_HOME="$FIX/data"
    export XDG_SESSION_TYPE=x11

    mkdir -p "$NEMO_LAYOUTS_CONFIG" "$NEMO_LAYOUTS_DESKTOP" "$XDG_DATA_HOME/gvfs-metadata"
    write_keyfile
    write_bin
}

write_keyfile() {
    cat > "$NEMO_LAYOUTS_CONFIG/desktop-metadata" <<'EOF'
[desktop-monitor-0]
nemo-icon-view-keep-aligned=true
nemo-icon-view-auto-layout=false
nemo-icon-view-layout-timestamp=1796107417
desktop-grid-adjust=98;92;

[home]
nemo-icon-position=46,14
nemo-icon-position-timestamp=1796107417
monitor=0

[trash]
nemo-icon-position=46,106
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

write_bin() {
    PH="$FIX/bin"
    mkdir -p "$PH"
    cat > "$PH/nemo" <<'EOF'
#!/bin/sh
echo "nemo 6.6.3"
EOF
    cat > "$PH/xrandr" <<'EOF'
#!/bin/sh
cat <<'OUT'
Screen 0: minimum 8 x 8, current 3600 x 1080, maximum 32767 x 32767
HDMI-0 connected primary 1920x1080+0+0 (normal left inverted right x axis y axis) 598mm x 336mm
   1920x1080     60.00*+
eDP-1-1 connected 1680x1050+1920+0 (normal left inverted right x axis y axis) 340mm x 220mm
   1680x1050     60.00*+
DP-1 disconnected (normal left inverted right x axis y axis)
OUT
EOF
    chmod +x "$PH/nemo" "$PH/xrandr"
    PATH="$PH:$PATH"
}

@test "script passes a syntax check" {
    run bash -n "$NL"
    [ "$status" -eq 0 ]
}

@test "--version prints a semver-looking string" {
    run "$NL" --version
    [ "$status" -eq 0 ]
    [[ "$output" =~ ^nemo-layouts\ [0-9]+\.[0-9]+\.[0-9]+$ ]]
}

@test "-V is equivalent to --version" {
    run "$NL" -V
    [ "$status" -eq 0 ]
    [[ "$output" == "nemo-layouts "* ]]
}

@test "--help exits 0 and lists the verbs and exit codes" {
    run "$NL" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--check"* ]]
    [[ "$output" == *"--list"* ]]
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
    printf '#!/bin/sh\nexit 1\n' > "$FIX/bin/nemo"
    chmod +x "$FIX/bin/nemo"
    run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"nemo"* ]]
}

@test "--check fails when xrandr reports nothing connected" {
    printf '#!/bin/sh\nexit 0\n' > "$FIX/bin/xrandr"
    chmod +x "$FIX/bin/xrandr"
    run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"topology"* ]]
}

@test "--check fails when the keyfile is missing" {
    rm -f "$NEMO_LAYOUTS_CONFIG/desktop-metadata"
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
        "$NEMO_LAYOUTS_CONFIG/desktop-metadata"
    run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"auto-layout=true"* ]]
}

@test "--check fails when the auto-layout key is absent, because Nemo defaults it on" {
    sed -i '/^nemo-icon-view-auto-layout=/d' "$NEMO_LAYOUTS_CONFIG/desktop-metadata"
    run "$NL" --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"defaults it on"* ]]
}

@test "--list is empty and exits 0 with no profiles" {
    run "$NL" --list
    [ "$status" -eq 0 ]
    [[ "$output" == *"no profiles"* ]]
}
