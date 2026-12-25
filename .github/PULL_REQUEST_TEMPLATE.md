## What and why

Describe the change in plain words, and the problem it solves. Link the issue if there is one.

## How it was checked

- [ ] `"$GODOT" --headless --path . -s res://tests/run_tests.gd` reports 0 failed, and `tests/last-run.txt` is committed
- [ ] New behaviour has a test
- [ ] The headless examples in `examples/` still run and print what `examples/README.md` says
- [ ] For a speed change: benchmark rows before and after, from back-to-back full runs on the same machine (CPU, OS, editor or export build)
- [ ] For anything in the simulation path: `examples/replay_and_desync.gd` still prints `1e026c1a7383a088`, or the change explains why it must not

## Contract checks

- [ ] Typed GDScript; no per-entity objects, nodes or Variant arrays in hot paths
- [ ] No global RNG, clocks or transcendental functions in library code that affects state
- [ ] Pinned sequences (RNG, `hash_u32`, `mix64`, `fnv1a64`) unchanged, or the change is marked breaking
- [ ] Snapshot or replay layout unchanged, or the format version is bumped with a test for both versions
- [ ] `##` doc comments, `docs/API.md` and `CHANGELOG.md` updated

## Licence

- [ ] I can license this contribution under the project's MIT licence
