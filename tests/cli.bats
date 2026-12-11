#!/usr/bin/env bats
#
# Invocation: version, help, and the usage errors.

load test_helper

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

@test "--from without --restore is a usage error" {
    run "$NL" --save --from HDMI-0=1920x1080
    [ "$status" -eq 2 ]
    [[ "$output" == *"--from only makes sense"* ]]
}

@test "--from with no key is a usage error" {
    run "$NL" --restore --from
    [ "$status" -eq 2 ]
    [[ "$output" == *"--from needs a topology key"* ]]
}
