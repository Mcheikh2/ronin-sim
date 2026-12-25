# Ronin Sim: status

Updated: 2026-12-25. Version 0.1.0. Status: **usable**. It has been checked on one platform only; see below.

## Where it stands

All eight required features are built, documented and exercised:

| Feature | Evidence |
|---|---|
| Fixed simulation ticks (`RoninClock`) | 7 tests; `examples/fixed_tick_loop.gd`; it drives the demo and the minimal scene |
| Entity management (`RoninEntities`) | 8 tests, including thousands of random spawn and despawn operations; `examples/entities_and_grid.gd` |
| Spatial partitioning (`RoninGrid`, `RoninLinkedGrid`) | 7 tests against brute force, ties included; example 2; the demo probe (capture 02) |
| Deterministic randomness (`RoninRng`) | 12 tests pinning the published PCG32 reference, the engine's PCG32 and a Python reference |
| State serialisation (`RoninSnapshot*`, `RoninStateHash`) | 7 snapshot and 5 hash tests (every single-byte flip rejected); demo F5/F9 (capture 08) |
| Event processing (`RoninEventQueue`) | 6 tests; `examples/event_queue.gd`; the demo's shocks (capture 03) |
| Simulation replay (`RoninReplay*`) | 6 replay and 5 demo-simulation tests; `examples/replay_and_desync.gd`; demo V and X (captures 04, 05) |
| Benchmark suite | `benchmarks/run_benchmarks.gd`, 9 sections, four full runs; [docs/BENCHMARKS.md](docs/BENCHMARKS.md) |

The demo shows 10,000 agents (up to 40,000) drawn by one MultiMesh as interpolated motion streaks, with a
density contour overlay and a mono HUD. A scripted tour drove it through real input events for 8 captures.

## Last verification (2026-12-25)

* `"$GODOT" --headless --path . --import`: exit 0, no errors.
* `"$GODOT" --headless --path . -s res://tests/run_tests.gd`: 63 passed, 0 failed, 0 skipped
  (`tests/last-run.txt`).
* All four headless examples: exit 0, with the output listed in `examples/README.md`. The minimal scene
  ran headless for 90 frames with no errors.
* The replay example printed the same checksums in separate runs (`1e026c1a7383a088` at tick 200).
* Benchmarks: full run D at 08:44 is the reference (`docs/benchmark-results.md`), and runs A to C are kept in
  `benchmarks/results/`. A quick run at 09:25 wrote only `benchmarks/results/quick.*` and left the reference
  files unchanged.

## Not done or not checked

* Only Windows 11 x86-64 with the official Godot 4.5.1 editor build was used. Linux, macOS, mobile, web,
  double-precision builds and other Godot versions are untested.
* Determinism across machines is unverified. No checksum has been compared across machines.
* There is no exported build and no release-build benchmark, because export templates are not installed here.
* The CI workflow (`.github/workflows/ci.yml`) is written but has never run, because the repository has no
  remote.
* Memory use was not measured.
* The minimal example scene was run only headless, never captured in a window.

## Next steps

1. Cross-platform determinism check, then a CI job that pins the replay example's checksum.
2. Release-build benchmarks once export templates are available.
3. A GDScript resampling path for the demo field.
4. Cheaper and batched despawn.

See [ROADMAP.md](ROADMAP.md).
