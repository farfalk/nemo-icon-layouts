# Contributing

## Fork-based workflow

1. Fork, branch, commit, push, open a PR against `master`.
2. Run `make check` before pushing — shellcheck and bats must pass.
3. Keep changes minimal and focused. Match existing style.
4. Read [AGENTS.md](AGENTS.md) — it documents invariants that are easy to break by
   accident, and [README.md](README.md) for what the tool does and how to run it.

## What this project will not take

- A config file, a GUI, a `.deb` in a patch, a JSON schema, or Wayland support.
- A second writing tool. `nemo-grid-compensator` already writes the same
  positions; if you use both, they fight. Warnings about that are welcome,
  silent coexistence is not.
- A change that makes `--check` depend on something the code does not use.

## Testing

Tests never touch the real desktop. `tests/test_helper.bash` builds a fake `$HOME`
and a `PATH` of stubs (`nemo`, `xrandr`, `gio`, `gsettings`, `pgrep`), so every
probe is driven from a fixture. One file per subject: `cli`, `check`, `save`,
`restore`, `geometry`, `watch`, `failure`.

```sh
make test
bats tests/ --filter 'dry-run'
```

A change to the keyfile surgery or the grid maths needs a test that would fail
without it. Two are worth reading before you touch either: the clamp test in
`tests/geometry.bats` and the comment-preservation test in `tests/restore.bats`.

Anything touching the two stores, the lock, or the desktop lifecycle should be
proven on a real machine too, and the command output pasted into the commit
message. "Looks right" is not proof.

## AI-assisted contributions

This project accepts AI-assisted contributions under the following conditions.

### Disclosure

If you use AI tools to help write or modify code, **disclose this in your pull
request description**: which tool, what was generated, and how you verified it.

### Human accountability

All contributions must be submitted by a human who understands the changes and
is prepared to answer questions about them. The decision to include a
contribution is made by a human. AI agents may not open pull requests or push
commits directly.
