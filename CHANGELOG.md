# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). Until 1.0, minor versions may break the API.

## [Unreleased]

Nothing yet.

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
