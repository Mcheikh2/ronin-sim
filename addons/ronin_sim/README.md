# Ronin Sim (addon folder)

A deterministic, data-oriented simulation toolkit for Godot 4.5 in plain GDScript. Version 0.1.0, MIT
licence (see `LICENSE.md` in this folder).

Copy this folder to `res://addons/ronin_sim/` in your project. There is nothing to enable: each script
declares a global `class_name`. Open the project in the editor once, or run
`godot --headless --path <project> --import`, so Godot registers the names.

| File | Class | Purpose |
|---|---|---|
| `clock.gd` | `RoninClock` | Fixed ticks: accumulator, catch-up cap, CPU budget, interpolation alpha |
| `entities.gd` | `RoninEntities` | Struct-of-arrays entity table, generational ids, free list |
| `grid.gd` | `RoninGrid` | Uniform grid rebuilt by counting sort; radius, rectangle and exact k-nearest queries |
| `linked_grid.gd` | `RoninLinkedGrid` | Uniform grid updated incrementally; the same queries |
| `rng.gd` | `RoninRng` | PCG32 with independent streams, SplitMix64, FNV-1a, stateless hashes |
| `state_hash.gd` | `RoninStateHash` | Sectioned 63-bit state checksum |
| `snapshot_writer.gd` | `RoninSnapshotWriter` | Writes sectioned binary snapshots with a version and a checksum |
| `snapshot.gd` | `RoninSnapshot` | Validates, reads and diffs snapshots; writes files through a temporary file and a rename |
| `event_queue.gd` | `RoninEventQueue` | Tick-stamped priority queue with a deterministic order |
| `replay.gd` | `RoninReplay` | Seed, input log and per-tick checksums; verification |
| `replay_verifier.gd` | `RoninReplayVerifier` | Incremental verification that stops at the first divergent tick |
| `replay_report.gd` | `RoninReplayReport` | The result of a verification |
| `bench.gd` | `RoninBench` | Timing helpers |

The files depend on each other only for saving and hashing. `clock.gd`, `rng.gd`, `grid.gd`, `linked_grid.gd`
and `bench.gd` stand alone.

Documentation, examples, tests and benchmarks are in the full repository: `README.md`, `docs/API.md`,
`docs/DETERMINISM.md` and `docs/BENCHMARKS.md`.
