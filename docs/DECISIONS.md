# Decisions

This file records the design decisions, with the alternatives considered and the reasons. Newest decisions
are at the end. All were made on 2026-12-25, while building 0.1.0.

## Prior art (what already existed)

These projects were looked at on 2026-12-25. Each description below is what its own page said that day.

| Project | What it is | What it leaves out, for this brief |
|---|---|---|
| GECS | Archetype ECS framework in GDScript | Needs Godot 4.6 or newer. Its page mentions no fixed tick, deterministic RNG, snapshots or replay. |
| PGDECS (sparse_set) | Sparse-set ECS with packed struct-of-arrays buffers | Storage only, with no determinism tooling. Not checked on 4.5. |
| netfox | Rollback networking with a fixed network tick and interpolation | It corrects state from the server, so it does not need bit-exact simulation, and its tooling is tied to networking. |
| Godot Rollback Netcode (Snopek Games) | GGPO-style rollback with state hashing, mismatch detection and a log inspector | The desync tools live inside its networking model and editor, so a single-player or headless simulation cannot take only them. |
| Delta Rollback, gdrollback | Forks and rewrites of the above | The same coupling to networking. |
| godot4-spatial-hash-2d (lsk12345) | Linked spatial hash for 2D | No k-nearest query. |
| horde-lite | Enemy-horde framework with circle and rectangle queries and a single nearest | No k-nearest query; the grid is part of the enemy framework. |
| HordeKit | Commercial horde pack | Not a library. |
| godot-spatial-hash-grid (Skynetplus0) | C++ GDExtension with radius and k-nearest queries | 3D points only, alpha, and prebuilt only for Windows x86-64. |

The gap: nothing packaged determinism tooling (ticks, RNG, hashing, snapshots, replay with desync location)
together with data-oriented storage and spatial queries, as pure GDScript, independent of networking, for
Godot 4.5.

---

### D1. Pure GDScript, no GDExtension

* **Decision:** every class is GDScript. Hot loops are written over typed locals and packed arrays.
* **Alternatives:** a C++ GDExtension, which is faster but needs a native build per platform and a toolchain
  for contributors; C#, which needs the .NET build of Godot.
* **Why:** no native build per platform, nothing for contributors to compile, and readable source. The cost is
  measured. The GDScript PCG32 takes about ten times as long as the engine's C++ `randi()`, so bulk paths are
  inlined: `fill_floats`, the heap comparisons, `hash_u32`.

### D2. The `Ronin` prefix on every `class_name`

* **Why:** `class_name` is global in Godot, and short names like `Grid` or `Clock` collide with game code.

### D3. No `plugin.cfg`

* **Decision:** the addon is a folder of scripts with `class_name`. There is no `EditorPlugin`.
* **Why:** it has no editor features, and a plugin that does nothing would only add an "enable" step and one
  more thing to break. Godot's convention is to add `plugin.cfg` only for editor functionality.

### D4. One table per kind of entity, with columns, not an archetype ECS

* **Decision:** `RoninEntities` is one struct-of-arrays table. A game makes one table per kind of thing (agents,
  bullets, buildings) and writes systems as plain loops.
* **Alternatives:** archetypes with component queries (GECS) or sparse sets (PGDECS).
* **Why:** in GDScript every layer between a loop and the packed array costs a method call or a member
  lookup. Benchmark section 9 measured it: a typed local takes 28 ns per entity, a member access 97 ns and a
  getter call per access 303 ns. The games studied have a few kinds of entity, each with a fixed set of fields.

### D5. Dense swap-remove, LIFO free list, generational ids in one int

* **Decision:** live entities fill `[0, count)`. Despawn moves the last entity into the hole. An id is
  `generation << 32 | slot`. Free slots are reused last in, first out.
* **Why:** systems never test for holes, and stale ids are detected instead of aliasing a newcomer. LIFO reuse
  makes id assignment depend only on the order of spawns and despawns.
* **Cost:** despawn touches every column (1.1 to 1.7 µs per entity at 100,000), and dense indices are not
  stable. `slot_of(id)` is the stable number to use for `RoninLinkedGrid`.

### D6. PCG32 (XSH-RR) rather than xoshiro

* **Decision:** PCG32 with 64-bit state and an odd increment as the stream selector.
* **Alternatives:** xoshiro128** or xoshiro256**.
* **Why:** the 64-bit LCG step maps exactly onto GDScript's wrapping 64-bit `int`, so it needs no
  multi-word arithmetic. PCG32 is also what the engine's `RandomNumberGenerator` uses today, which gave three
  independent references to test against: the published sequence, the engine's output, and a Python
  implementation. Streams come free with the increment. The engine documents its own algorithm as an
  implementation detail, so the library does not rely on it, but matching it makes mistakes visible.

### D7. Sectioned MD5 state hash, cut to 63 bits

* **Decision:** each named section is hashed with MD5 through `HashingContext`. The first 8 bytes are masked to
  63 bits, so the digest is a non-negative `int`. The digest is a hash of the section digests.
* **Alternatives:** SHA-256 (what two RONIN games use), CRC32, or a GDScript FNV over all the bytes.
* **Why:** native, fixed, and available in every build. The extra strength of SHA-256 buys nothing against
  accidental divergence, which is the only threat here. A GDScript byte loop would be far slower than the
  native hash. MD5 and SHA-256 were not benchmarked against each other in this project. Sections exist so a
  failed check can say *where* the state differs, not only *that* it differs.
* **Not a security measure:** see [SECURITY.md](../SECURITY.md).

### D8. An own snapshot format

* **Decision:** a 36-byte header (magic, format version, flags, your schema, tick, section count, payload size,
  checksum) and named, typed sections. Little-endian. Bulk arrays are copied with `to_byte_array()`. Files are
  written through a temporary file and a rename.
* **Alternatives:** `var_to_bytes` of a Dictionary, JSON, `Resource` files.
* **Why:** `var_to_bytes` is the engine's own encoding and carries no checksum or schema. JSON reads numbers
  back as floats, so 64-bit ids above 2^53 would lose precision, and float bits are not preserved.
  Resources are slow to write for large arrays and carry no checksum. The checksum covers the header and the
  payload, and the tests flip every byte to prove that each flip is rejected.

### D9. Event order by (tick, priority, sequence), stored struct-of-arrays

* **Decision:** a binary heap of slot numbers. Keys are compared inline. Cancellation is lazy, and the
  payload is plain: kind, target, an int and a float.
* **Why:** the sequence counter makes the order total, so equal keys never depend on heap internals. It is
  saved with the queue, so a restored queue pops identically. Plain payloads keep scheduling free of
  allocation once the queue is warm, and keep the queue serialisable without callbacks. Inlining the
  comparisons made pops about 2.5 times faster (optimisation log in [BENCHMARKS.md](BENCHMARKS.md)).

### D10. Replays store inputs and per-tick checksums; drivers are duck-typed

* **Decision:** a replay is the seed, an optional start snapshot, the integer inputs of ticks that had any,
  and a checksum per recorded tick with optional section digests. Verification calls four methods on any
  object (`replay_reset`, `replay_step`, `replay_checksum`, `replay_section_digests`), which are checked with
  `has_method`.
* **Alternatives:** recording state every tick, which is large; a single final checksum, which cannot locate a
  divergence; a required base class.
* **Why:** inputs are small (the demo's 438-tick recording is mostly its start snapshot). Per-tick checksums
  find the first divergent tick, and a duck-typed driver lets inner classes and existing simulation objects
  serve without inheriting anything. `RoninReplayVerifier.run(max_ticks)` spreads the check over frames.

### D11. Two grid strategies behind the same queries

* **Decision:** `RoninGrid` rebuilds by counting sort, and `RoninLinkedGrid` relinks incrementally. Both answer
  the same radius, rectangle and k-nearest queries with exact, deterministic results.
* **Why:** which one is faster depends on how many items cross cells and whether the caller knows which ones
  moved. It was measured rather than assumed: see section 3 of [BENCHMARKS.md](BENCHMARKS.md). The rebuild
  wins for swarms where everything moves; `move()` on the movers wins by about 17 times when 1% move.

### D12. The clock drops backlog instead of catching up forever

* **Decision:** at most `max_steps_per_frame` ticks per frame, and an optional CPU budget. Time that does not
  fit is dropped and counted in `dropped_seconds`.
* **Alternatives:** `_physics_process`, which is one global real-time clock; an unbounded catch-up.
* **Why:** an unbounded catch-up turns one slow frame into a spiral of slower frames. A per-object clock can
  also fast-forward a replay, run a second simulation at another rate, or run headless.

### D13. Demo: Compatibility renderer, MultiMesh with position textures

* **Decision:** `gl_compatibility`. One `MultiMeshInstance2D` with identity instance transforms. Agent
  positions, current and previous, are uploaded once per tick into `FORMAT_RGF` textures, and the vertex
  shader interpolates them by the clock's alpha and stretches each quad into a motion streak.
* **Alternatives:** `set_instance_transform_2d` per agent per frame, which is a GDScript call per agent per
  frame; per-agent nodes; `_draw` calls.
* **Why:** the upload is two `to_byte_array()` copies per tick (about 0.14 ms at 10,000 agents in the HUD), and
  interpolation costs nothing on the CPU. Compatibility runs on the widest range of GPUs.

### D14. Demo: the heat layer draws the simulation's own density

* **Decision:** the heat overlay samples the density field the agents steer by: the counts per grid cell,
  blurred. A 16-tap cubic B-spline in the shader smooths it, on a log scale, with contour lines from `fwidth`.
  Contour levels are not clamped, so dense peaks draw as rings of summits instead of a flat plateau.
* **Why:** the first version binned raw counts and showed lattice noise and jagged contours. Drawing the
  quantity the simulation actually uses is both honest and smoother.

### D15. Demo: native `Image` resampling for the field

* **Decision:** the flow field and the density blur use `Image.resize(..., INTERPOLATE_BILINEAR)` on float
  images.
* **Why:** a piecewise-constant field drew visible grid lines in the motion. The native resize took about 19
  to 30 µs per call when it was checked; a GDScript loop doing the same per cell was not written. The native
  path is deterministic on the build tested. It is compiled C++,
  though, so the cross-platform caveat is documented in [DETERMINISM.md](DETERMINISM.md).

### D16. Demo: the heat and the dots are clipped to the field

* **Decision:** both sit inside a `Control` with `clip_contents`.
* **Why:** in the first captures, agents near the edges were drawn over the frame and the ruler.

### D17. Capture tour: its own device id, unaccumulated input, waits in ticks

* **Decision:** the tour sends real `InputEvent`s through `Input.parse_input_event` with `device = 77`. While
  capturing, the demo ignores events from other devices. The tour turns off `Input.use_accumulated_input`,
  re-sends a probe move until the simulation confirms it, and waits in simulation ticks rather than frames.
* **Why:** one capture run lost a probe move. The likely cause is a real mouse over the window, whose events
  merged with or replaced the tour's. The monitor runs at 180 Hz, so waiting in frames left the swarm too young in the shots. Input
  is handled on the next frame, so the first wait also skips two frames.

### D18. Quick benchmarks write their own files

* **Decision:** `--quick` writes `benchmarks/results/quick.*`. Only a full run writes `docs/benchmark-results.md`
  and `benchmarks/results/latest.json`.
* **Why:** an early quick run overwrote the full results with smaller, incomparable numbers.

### D19. Own test runner instead of a test framework

* **Decision:** `tests/run_tests.gd` is a short `SceneTree` script. Suites extend a small base class, and a
  Godot 4.5 `Logger` turns script errors inside a test into a failure of that test.
* **Why:** no dependency to install or keep in step with the engine. It produces a plain report file and an
  exit code a CI job can read.

### D20. MIT licence

* **Why:** MIT is the norm for Godot addons and matches the engine's own licence.

## Review decisions (2026-12-25)

These were made by the independent reviewer, not by the builder. The evidence is in
[VERIFICATION.md](../VERIFICATION.md).

### D21. The demo project imports on one thread

* **Decision:** `project.godot` sets `editor/import/use_multiple_threads=false`.
* **Why:** 13 of 28 clean headless imports crashed with a segmentation fault, for the 0.1.0 commit and the
  fixed one alike. In 10 of them the crash came while the two fonts were importing on parallel threads. The
  fonts were left as `.tmp` files, and the demo then failed to compile, because `demo/palette.gd` preloads
  them. The
  tests still passed. A project with only the two fonts crashed too (1 of 3), and an empty project did not
  (0 of 3). On one thread, 21 of 21 clean imports succeeded: 16 before the setting was committed and 5 after. With three assets, one thread costs nothing. The setting belongs
  to the demo project, so games that copy `addons/ronin_sim/` are not affected. The engine bug itself was
  not investigated, because the official build has no debug symbols.

### D22. `RoninLinkedGrid.move()` inserts an item that is not in the grid

* **Decision:** an absent item takes the insert path, and `move()` returns true. A negative item is refused
  with `push_error` in `insert()` and `move()`.
* **Alternatives:** an error and no change, or an assert.
* **Why:** `update_all` already inserts missing items, so the two methods now agree. An assert disappears in
  release builds, and the corruption it was meant to prevent (a cell list turned into a cycle, then a query
  that never returns) is far worse than an extra insert.

### D23. `move()` computes its cell inline

* **Decision:** `move()` uses the same inline cell computation as `update_all` (`int()` truncation, then a
  clamp) instead of calling `cell_index()`.
* **Why:** the guard from D22 cost 10 to 15%. The inline computation more than pays it back: in an A/B run,
  3.09 ms per 10,000 calls against 4.12 ms for 0.1.0, with identical cell lists. A test drives one grid with
  `move()` and one with `update_all` through jitter and teleports outside the bounds, and compares every
  item's cell with `cell_index()`.

### D24. Restore refuses a column stored with another type

* **Decision:** `RoninEntities.read_from` compares each column section's stored type with the declared one
  and returns `ERR_INVALID_DATA` on a mismatch. Free slots must also have a valid generation.
* **Alternatives:** convert between types, or keep reading zeros.
* **Why:** silent zeros after a column changes type between versions is the worst outcome for a save system.
  Converting would hide a schema change that the game should handle, with its own `schema_version`.

### D25. The clock ignores frame times that are not positive and finite

* **Decision:** `consume()` ignores a frame whose `delta * time_scale * ticks_per_second` is NaN, infinite
  or not above zero, and counts whole ticks as a float before the catch-up cap.
* **Why:** one bad frame time, for example from a division by zero in the caller, otherwise broke the clock
  for good. For every normal frame time the arithmetic is the same as in 0.1.0, so tick counts do not change.
  The clock example prints the same output as before.

### D26. `write_file` renames before it deletes

* **Decision:** the temporary file is renamed over the old file directly. The old file is deleted first only
  if that rename fails.
* **Why:** on Windows the engine's rename replaced an existing file (checked on 4.5.1), so deleting first only
  opened a moment with no snapshot on disk. On Linux and macOS the engine uses `rename()`, which replaces the
  target in one step. That was not tested here.

## Wave 2 (2026-12-25)

### D27. Users read plain `godot`; contributors on the build machine use the isolation helper

* The README and the manifest show plain `godot` commands, the import first. `"$GODOT"` is a variable
  of the build machine's workspace, meaningless to anyone else.
* CONTRIBUTING describes the workspace's `tools/godot-iso.sh`, which keeps Godot's settings, caches and
  `user://` in `.godot-home/` (ignored by git), and `tests/import_trials.sh`.

### D28. The one-thread import stays (D21, checked again)

* 12 fresh-clone imports as committed, six with a Godot home that held a copy of a used one: none
  crashed. Across the eight wave-1 projects, 14 of 42 threaded imports with a used home crashed and
  none of 120 one-thread imports.

### D29. The release folder holds the addon and the source as archives

* No export templates, so no export; an addon is used from source anyway. `builds/ronin-sim/` has
  `ronin-sim-addon.zip` (the `addons/ronin_sim/` folder) and `ronin-sim-source.zip` (`git archive` of
  the final commit), with LICENSE, THIRD_PARTY_NOTICES.md, `SHA256SUMS.txt` and `BUILD.txt`.
