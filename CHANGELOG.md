# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). Until 1.0, minor versions may break the API.

## [Unreleased]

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
