# Roadmap

None of this is built. The order reflects what would help users most, as far as is known now. Effort is a
rough guess.

## Next (0.2)

1. **Cross-platform determinism check.** Run the replay example and a recorded demo session on Linux and
   macOS, ideally on ARM too, and publish the checksum comparison. Add a CI job that fails when the pinned
   checksum of `examples/replay_and_desync.gd` changes. *About a day once the machines exist.*
2. **Export-build benchmarks.** Install export templates and measure a release build against the editor
   build, to give the debug-build numbers a known ratio. *Half a day.*
3. **A GDScript resampling path for the demo field,** so the demo's simulation uses only GDScript float
   arithmetic, plus a benchmark of its cost against `Image.resize`. *Half a day.*
4. **Cheaper despawn.** Measure the per-column swap against a loop over raw copies, and add batch despawn for
   many ids at once. *A day.*

## Later

* **Parallel systems.** `WorkerThreadPool` loops for per-entity, order-free systems (integration, field
  sampling). They need measurement of the gain against the thread overhead in GDScript, and proof that the
  results stay bit-identical.
* **Snapshot deltas.** Store only the columns that changed since a base snapshot, for rollback windows and
  smaller autosaves.
* **Rollback helper.** A ring of snapshots plus input re-simulation from a past tick: the core of rollback
  netcode, without the transport.
* **More queries.** Ray and segment queries on the grids, and a capsule or rectangle radius for non-point
  entities.
* **Editor view.** An optional `plugin.cfg` with a dock that shows a replay report and a snapshot diff, but only
  if it can stay out of the runtime path.

## Not planned

* Networking and transport. Use a networking library on top.
* Making the engine's physics bodies deterministic.
* A C++ or C# port inside this repository.
