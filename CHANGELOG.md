# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). Until 1.0, minor versions may break the API.

## [Unreleased]

Nothing yet.

## [0.2.0] - 2026-12-26

Wave 3 (the hygiene pass before the games adopt the addon) and everything that was listed as unreleased
after 0.1.0. Saves, snapshots, replays and checksums made with 0.1.0 stay valid: neither format changed.

### Migration from 0.1.0

* `RoninRng.next_int(bound)` for a bound above 2^32 now takes two 32-bit draws per try and can return any
  value below the bound. 0.1.0 returned only values below 2^32 for such bounds. Bounds up to 2^32 give the
  same numbers as before, so `range_int` over spans up to 2^32 and every list-size bound are unchanged.
  The two draws cost time: 1.5 to 1.7 µs per call for `next_int(2^40)` against 0.65 to 0.79 µs in 0.1.0
  (`benchmarks/measure_wave3.gd`, busy machine).
* Nine argument checks were `assert()` calls, which release builds strip. They are now refusals with an
  engine error (`push_error`) in every build, and the call is ignored:
  a second `RoninEntities.add_column` with an existing name (the first column and its data are kept); a
  duplicate, empty or over-long (more than 65,535 UTF-8 bytes) `RoninSnapshotWriter` section name (the
  section is not written); `RoninReplay.record_inputs` for a tick before the last recorded one;
  `RoninReplay.record_checksum` for a tick that does not increase, or with a section digest count that
  differs from the replay's section names; `RoninStateHash.section()` and `add_*` after `digest()`.
  `RoninGrid` and `RoninLinkedGrid` built with empty bounds or a cell size of 0 or less report an error and
  fall back to one cell of size 1, so queries stay correct (and scan every item). In a release build 0.1.0
  went on with the bad data: the duplicate column replaced the first one, the duplicate section made the
  whole snapshot unreadable, the out-of-order records were stored (VERIFICATION.md, "Wave 3": the same
  tests in a release export fail on 0.1.0 and pass on 0.2.0).
* `RoninLinkedGrid.update_all(points, n)` removes items `n` and above that were in the grid. 0.1.0 left them
  in, at their old positions.

### Fixed

* `RoninEventQueue.read_from` rejects a queue whose heap is out of order or whose saved insertion counter
  is not above every queued event's; `RoninReplay.from_bytes` rejects input offsets that do not start at 0
  or go back, and input or checksum ticks that do not increase. A crafted file with a valid checksum could
  pass the structural checks before.
* `RoninLinkedGrid.count_radius` counts without building an array (it filled a temporary array per call):
  34 to 36 µs per query of radius 40 among 20,000 items, against 39 to 49 µs in 0.1.0.
* `RoninSnapshot.from_bytes` keeps one copy of the payload and hashes the header and that copy in two steps;
  0.1.0 copied the payload a second time only to hash it. A 16 MiB snapshot: peak static memory during the
  parse 64 MiB before, 32 MiB after; the parse was faster in each of three alternating rounds (medians of
  5 parses: 52.5 to 68.8 ms before, 28.1 to 52.3 ms after, on a busy machine; `benchmarks/measure_wave3.gd`).
* Demo: after F9 or a recording rollover the previous recording's verdict stayed on the HUD; it is cleared
  when a new recording starts. "1 shocks" and "1 gusts" read in the singular. The probe ring and the shock
  wave are drawn inside the field's clip, so a ring near the edge stops at the frame.
* Example 5 (`examples/minimal`) pushed the dots from the viewport's mouse position on any pressed button,
  the mouse wheel included; it now pushes on the left button only, from the click's own position.
* Run from a release export, `tests/run_tests.gd` and `benchmarks/run_benchmarks.gd` wrote their reports into
  the working folder (`res://` is the exported pack there): a run from the repository folder replaced
  `tests/last-run.txt`. In an exported build they now only print (decision D40).

### Added

* `addons/ronin_sim/THIRD_PARTY_NOTICES.md`, so a game that copies only the addon folder keeps the notices
  beside `LICENSE.md`; the release archive `ronin-sim-0.2.0-addon.zip` holds both.
* Tests: 15 new (83 in all). Of the 11 library tests, 9 fail on the 0.1.0 code in a debug run. The
  duplicate-column refusal fails only in a release export, because the debug assert stops the call; there 9
  of the first 10 failed (the counter test below was written after that run). The `count_radius`
  equivalence test guards the rewrite. The 4 demo tests fail on the 0.1.0 demo. The last one,
  `test_restore_without_the_counter_section`, keeps 0.1.0 files loadable: an empty queue saved without its
  insertion counter still loads (the counter reads as 0, as in 0.1.0), and queued events without it are
  rejected.
  `tests/test_demo.gd` instances the demo and the minimal example; the runner now runs on the first frame,
  so those scenes get their `_ready`. `expect_error()` in the test base class, for the refusals.
* `export_presets.cfg` with a "Windows Desktop" preset (committed; it was git-ignored), used to run the test
  suite inside a release export.
* `benchmarks/measure_wave3.gd`: the before and after measurements of this release.
* Demo capture 12 (the probe at the right edge) and capture 13 (the test suite).

### Changed (wave 2, 2026-12-25)

* README: plain `godot` commands instead of the build machine's `"$GODOT"`.

### Added (wave 2, 2026-12-25)

* `tests/import_trials.sh` (fresh-clone import trials: 0 of 12 crashed on the committed one-thread
  import), `.gitignore` entries for `.godot-home/` and `.wave2/`, and a CONTRIBUTING section on the
  workspace's isolation helper.

Fixes from the independent review of 2026-12-25 (see [VERIFICATION.md](VERIFICATION.md)).

### Fixed

* `RoninLinkedGrid.move()` on an item that was not in the grid (never inserted, or removed) unlinked it
  through stale links. That could turn a cell list into a cycle, and the next query on that cell never
  returned. Such an item is now inserted, and `move()` returns true, as `update_all` already did. `insert()`
  and `move()` refuse negative items with an error instead of a debug-only assert.
* `RoninEntities.read_from` accepted a column stored with another type and returned OK with that column
  zeroed. It also accepted a free slot with generation 0, after which `spawn()` could return the invalid
  id 0. Both now return `ERR_INVALID_DATA`.
* `RoninEventQueue.read_from` accepted an unknown slot state, after which `size()` could go negative.
* `RoninClock.consume()`: a single NaN or infinite frame time, or time scale, broke the clock for good, and
  every later call returned a huge negative tick count. Frame times that are not positive and finite are
  now ignored.
* `RoninSnapshot.write_file` deleted the old file before renaming the new one over it, which left a moment
  with no snapshot on disk. It now renames first.
* The demo project imports on one thread (`editor/import/use_multiple_threads=false`). Godot 4.5.1 crashed
  in about half of the clean headless imports while it imported the two fonts in parallel. The demo then
  failed to start.

### Changed

* `RoninLinkedGrid.move()` computes its cell inline, as `update_all` does. With the new guard it is faster
  than in 0.1.0: 3.1 ms per 10,000 calls against 4.1 ms, in an A/B run.
* The documentation of `range_float` and `fill_floats` says that rounding to 32-bit floats can give exactly
  `hi`. `docs/DETERMINISM.md` notes that `Vector2.length()` carries the same fused multiply-add caveat as
  other native code.
* Five regression tests: 68 in total.

## [0.1.0] - 2026-12-25

The first version.

### Added

* `RoninClock`: fixed-tick accumulator with a catch-up cap, an optional CPU budget, time scale, pause, an
  interpolation alpha, and counters for dropped time.
* `RoninEntities`: struct-of-arrays entity table with F32, F64, I32, I64, U8 and VEC2 columns, generational
  ids, swap-remove despawn, a LIFO free list, snapshot save and restore, and sectioned hashing.
* `RoninGrid`: uniform grid rebuilt by counting sort, with radius, count, rectangle, exact k-nearest and
  nearest queries; live access to the sorted arrays for custom loops.
* `RoninLinkedGrid`: incrementally updated uniform grid with the same queries.
* `RoninRng`: PCG32 (XSH-RR) with numbered and named streams, unbiased bounded ints, floats, shuffles,
  inlined bulk `fill_floats`, and the static `mix64`, `hash_u32`, `hash_unit` and `fnv1a64`.
* `RoninStateHash`: sectioned 63-bit MD5-based state checksum.
* `RoninSnapshotWriter` / `RoninSnapshot`: versioned binary snapshots with typed sections, a checksum,
  validation that never crashes on bad input, `diff`, and atomic file writes.
* `RoninEventQueue`: tick-stamped priority queue ordered by (tick, priority, insertion), with cancellable
  handles, `process_due`, snapshot save and restore, and hashing.
* `RoninReplay`, `RoninReplayVerifier`, `RoninReplayReport`: input-log replays with per-tick, optionally
  sectioned checksums, one-shot and incremental verification, and reports that name the first divergent
  tick and the sections that differ.
* `RoninBench`: one-shot measurements and rolling windows.
* The swarm study demo: 10,000 to 40,000 agents drawn with one MultiMesh as interpolated motion streaks,
  density contours, a mono timing HUD, replay verification with optional desync injection, and snapshot
  save and restore.
* 63 headless tests, four headless examples and a minimal scene, a benchmark suite with full and quick
  modes, and the documentation in `docs/`.
