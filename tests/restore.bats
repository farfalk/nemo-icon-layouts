#!/usr/bin/env bats
#
# `--restore`, `--undo`, the lock, and what a restore leaves alone.

load test_helper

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

@test "eDP-2 finds a profile saved under eDP-1: the panel index is not identity" {
    # The index in front of eDP moves on its own (eDP-1-1, eDP-1-2, eDP-2 across
    # a resume and a driver update), so a rename must not cost the arrangement.
    # This is the wider case: not a trailing index, a different one entirely.
    make_profile "$NEMO_ICON_LAYOUTS_STATE/profiles/HDMI-0=1920x1080+eDP-1=1680x1050" \
        m 0 HDMI-0 127 92 0 m 1 eDP-1 130 100 0 k home 300 400 1 1
    printf 'epd2\n' >"$XRANDR_MODE"

    run "$NL" --restore
    [ "$status" -eq 0 ]
    [[ "$output" != *"no profile for"* ]]
    [ "$(get_kf home nemo-icon-position)" = "300,400" ]
}

@test "--from applies the profile it names, not the capture the topology has" {
    # A first visit saves whatever is on screen, which then shadows the profile
    # under the same screens. --from is the way past that shadow.
    make_profile "$P" m 0 HDMI-0 127 92 0 m 1 eDP-1-1 130 100 0 k home 46 198 1 1
    make_profile "$NEMO_ICON_LAYOUTS_STATE/profiles/HDMI-0=1920x1080+eDP-1=1680x1050" \
        m 0 HDMI-0 127 92 0 m 1 eDP-1 130 100 0 k home 300 400 1 1

    run "$NL" --restore
    [ "$status" -eq 0 ]
    [ "$(get_kf home nemo-icon-position)" = "46,198" ]

    run "$NL" --restore --from HDMI-0=1920x1080+eDP-1=1680x1050
    [ "$status" -eq 0 ]
    [ "$(get_kf home nemo-icon-position)" = "300,400" ]
}

@test "--from with a key that has no profile exits 3 and names what exists" {
    make_profile "$P" m 0 HDMI-0 127 92 0 m 1 eDP-1-1 130 100 0 k home 46 198 1 1
    # profile_key prints the topology file when there is one, so let this profile
    # advertise the key the listing is meant to show
    printf 'HDMI-0=1920x1080+eDP-1-1=1680x1050\n' >"$P/topology"

    run "$NL" --restore --from HDMI-0=1024x768
    [ "$status" -eq 3 ]
    [[ "$output" == *"no profile for HDMI-0=1024x768"* ]]
    [[ "$output" == *"HDMI-0=1920x1080+eDP-1-1=1680x1050"* ]]
}
