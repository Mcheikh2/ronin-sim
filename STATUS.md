# Ronin Sim: status

Updated: 2026-12-26. Version 0.2.0 (CHANGELOG). Status: **usable**. It has been checked on one platform only;
see below.

## Wave 3 (2026-12-26): release 0.2.0

* The nine debug-only asserts are refusals with an engine error in every build. Proof in a release
  export (`tools/godot-export.sh`, the committed "Windows Desktop" preset): the test suite of this release run
  inside a release export of 0.1.0 failed 9 of the 10 new library tests; inside a release export of 0.2.0
  all 78 then present passed. The final suite of 83 also passes in a release export (VERIFICATION.md).
* Restore checks: an event heap out of order and replay offsets or ticks that do not increase are rejected.
* Run from a release export, the test runner and the benchmark no longer write their reports into the
  working folder (a run from the repository folder replaced `tests/last-run.txt`).
* `next_int` above 2^32 returns the whole range; `update_all` removes items past `n`; `count_radius` builds
  no array (34 to 36 µs per query against 39 to 49 µs); `from_bytes` keeps one payload copy (a 16 MiB parse
  peaks at 32 MiB instead of 64 MiB, and was faster in each of three alternating rounds: 28 to 52 ms against
  53 to 69 ms on a busy machine).
* Demo: the previous verdict is cleared by F9 and the rollover; "1 shock"; the probe ring is clipped to
  the field. Example 5 pushes on a left click at the click's position. Captures 01 to 08 were made again,
  plus 12 (probe at the edge) and 13 (tests).
* `addons/ronin_sim/` now holds `LICENSE.md` and `THIRD_PARTY_NOTICES.md`; the release archives are
  `builds/ronin-sim/ronin-sim-0.2.0-addon.zip` and `-source.zip`.
* Tests: 83 passed, 0 failed (15 new). [docs/ADOPTION.md](docs/ADOPTION.md) is the step-by-step guide for the
  seven games of wave 3.

## Independent review (2026-12-25)

Verdict: **verified-with-issues**. [VERIFICATION.md](VERIFICATION.md) has every command and result.

* Reproduced from a clean export of 0.1.0: the import, 63 of 63 tests, the four examples' output, the
  benchmark numbers, and all 11 captures, which are real. The review's own run of the capture tour showed
  MATCH 444/444 and DESYNC at tick 269 in `agents.vel`.
* Fixed:
  * `RoninLinkedGrid.move()` on an item not in the grid. It corrupted a cell list, and the next query never
    returned.
  * Restore accepted mistyped columns, free slots of generation 0 and unknown event states.
  * One NaN or infinite frame time broke `RoninClock` for good.
  * `write_file` deleted the old file before the rename.
  * About half of the clean headless imports crashed the engine while it imported the fonts in parallel. The
    project now imports on one thread.
  * `move()` is now faster than in 0.1.0, as well as safe.
* Five regression tests were added: 68 passed, 0 failed.
* Open: one medium item, determinism across machines, which is still unverified. The low items are listed in
  VERIFICATION.md and the manifest.

## Where it stands

All eight required features are built, documented and exercised:

| Feature | Evidence |
|---|---|
| Fixed simulation ticks (`RoninClock`) | 8 tests; `examples/fixed_tick_loop.gd`; it drives the demo and the minimal scene |
| Entity management (`RoninEntities`) | 9 tests, including thousands of random spawn and despawn operations and refused inconsistent restores; `examples/entities_and_grid.gd` |
| Spatial partitioning (`RoninGrid`, `RoninLinkedGrid`) | 9 tests against brute force, ties included, and `move()` against `update_all`; example 2; the demo probe (capture 02) |
| Deterministic randomness (`RoninRng`) | 12 tests pinning the published PCG32 reference, the engine's PCG32 and a Python reference |
| State serialisation (`RoninSnapshot*`, `RoninStateHash`) | 7 snapshot and 5 hash tests (every single-byte flip rejected); demo F5/F9 (capture 08) |
| Event processing (`RoninEventQueue`) | 7 tests; `examples/event_queue.gd`; the demo's shocks (capture 03) |
| Simulation replay (`RoninReplay*`) | 6 replay and 5 demo-simulation tests; `examples/replay_and_desync.gd`; demo V and X (captures 04, 05) |
| Benchmark suite | `benchmarks/run_benchmarks.gd`, 9 sections, four full runs; [docs/BENCHMARKS.md](docs/BENCHMARKS.md) |

The demo shows 10,000 agents (up to 40,000) drawn by one MultiMesh as interpolated motion streaks, with a
density contour overlay and a mono HUD. A scripted tour drove it through real input events for 8 captures.

## Last verification (2026-12-25, by the review, on the final code `b349dda` in a clean export)

* `"$GODOT" --headless --path . --import`: exit 0, all import products present. On one thread, 21 of 21 clean
  imports succeeded. Before the setting, 13 of 28 crashed.
* `"$GODOT" --headless --path . -s res://tests/run_tests.gd`: 68 passed, 0 failed, 0 skipped
  (`tests/last-run.txt`).
* All four headless examples: exit 0, with the output listed in `examples/README.md`. The minimal scene ran
  headless for 90 frames with no errors, and the review captured it in a window.
* The replay example printed the same checksums as the builder's runs (`1e026c1a7383a088` at tick 200).
* Benchmarks: full run D at 08:44 stays the reference (`docs/benchmark-results.md`), and runs A to C are kept
  in `benchmarks/results/`. The review's runs E, F and G (clean exports, not written to the repository) are
  summarised in [docs/BENCHMARKS.md](docs/BENCHMARKS.md#review-runs-2026-12-25).

## Wave 2 (2026-12-25)

* The README's commands read plain `godot`; CONTRIBUTING describes the workspace's isolation helper.
* The one-thread import (D21) held on fresh clones: 0 of 12 first imports crashed, six of them with
  a Godot home that held a copy of a used one.
* A fresh clone of `99586ec` imported (exit 0, 4.6 s) and passed all 68 tests; the demo started
  headless without errors.

## Not done or not checked

* Only Windows 11 x86-64 with the official Godot 4.5.1 editor build was used. Linux, macOS, mobile, web,
  double-precision builds and other Godot versions are untested.
* Determinism across machines is unverified. No checksum has been compared across machines.
* The test suite runs in a release export (Windows), but no benchmark was run in a release build.
* The CI workflow (`.github/workflows/ci.yml`) is written but has never run, because the repository has no
  remote.
* Memory: measured for the minimal example (about 0.46 MiB of static memory after its `_ready`) and for a
  16 MiB snapshot parse; not for the demo as a whole.
* The minimal example's click is exercised by a test (handler and viewport input path), not by a person.
* `write_file` replacing a file by rename, and the one-thread import setting, were checked on Windows only.

## Next steps

1. Cross-platform determinism check, then a CI job that pins the replay example's checksum.
2. Release-build benchmarks (export templates are in the workspace since 2026-12-25; not run yet).
3. A GDScript resampling path for the demo field.
4. Cheaper and batched despawn.

See [ROADMAP.md](ROADMAP.md).
