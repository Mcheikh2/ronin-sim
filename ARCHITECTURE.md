# Architecture

Ronin Sim is a library of plain `RefCounted` classes. Your game calls it; it never calls your game except
through the callables and driver objects you hand it. Nothing in it is a `Node`, nothing is an autoload, and
nothing runs unless you call it. This page explains how the pieces fit together and how their data is laid
out. The method-by-method reference is [docs/API.md](docs/API.md).

## Principles

1. **Whole ticks only.** The simulation advances in fixed steps of `1 / ticks_per_second` seconds and never
   sees frame time. Drawing interpolates between the last two ticks.
2. **State lives in packed arrays.** One `Packed*Array` per component, indexed densely, so a system is a
   plain loop over typed locals. No per-entity objects or nodes, and no `Dictionary` lookups in hot paths.
3. **Everything that matters is reproducible.** Randomness comes from explicit PCG32 streams. Inputs are
   integers. Event order is total. State can be hashed by section and serialised bit for bit.
4. **Failures are reported, not thrown.** A damaged snapshot or replay sets an error or returns `null`. A
   failed replay check names a tick and the sections that differ.
5. **Every speed claim is measured.** The benchmark suite produces every number in the docs.

## Module map

```mermaid
flowchart LR
    subgraph frame["Your game, every frame"]
        P["_process(delta)"]
    end
    subgraph time["Time"]
        C["RoninClock<br/>accumulator, catch-up cap,<br/>CPU budget, alpha"]
    end
    subgraph state["Simulation state"]
        E["RoninEntities<br/>SoA columns, generational ids"]
        Q["RoninEventQueue<br/>(tick, priority, seq) heap"]
        R["RoninRng<br/>PCG32 streams, hash_u32"]
    end
    subgraph space["Spatial queries"]
        G["RoninGrid<br/>counting-sort rebuild"]
        L["RoninLinkedGrid<br/>incremental relink"]
    end
    subgraph persist["Checksums and persistence"]
        H["RoninStateHash<br/>sectioned MD5, 63-bit"]
        W["RoninSnapshotWriter"]
        S["RoninSnapshot<br/>validate, read, diff"]
    end
    subgraph replay["Replay"]
        RP["RoninReplay<br/>seed, inputs, per-tick sums"]
        V["RoninReplayVerifier"]
        RR["RoninReplayReport"]
    end
    B["RoninBench"]

    P --> C
    C -- "step() per due tick" --> E
    E -- "positions" --> G
    E -- "positions" --> L
    E -- "hash_into" --> H
    Q -- "hash_into" --> H
    E -- "write_to" --> W
    Q -- "write_to" --> W
    W -- "PackedByteArray" --> S
    S -- "read_from" --> E
    S -- "read_from" --> Q
    H -- "digest, section digests" --> RP
    RP -- "to_bytes / from_bytes" --> S
    RP --> V --> RR
```

Dependencies between the library files are few:

* `RoninEntities` and `RoninEventQueue` know `RoninSnapshotWriter`, `RoninSnapshot` and `RoninStateHash`, because
  they can save and hash themselves.
* `RoninReplay` stores itself as a snapshot buffer, so it gets the checksum for free.
* `RoninSnapshot` uses `RoninStateHash.of_bytes` for its checksum.
* `RoninRng`, `RoninClock`, `RoninGrid`, `RoninLinkedGrid` and `RoninBench` depend on nothing.

You can therefore take any subset. A game that only wants the clock and the grid copies two files.

## One frame, one tick

```mermaid
sequenceDiagram
    participant Game as Game (_process)
    participant Clock as RoninClock
    participant Sim as Your step()
    participant Replay as RoninReplay
    participant View as Renderer
    Game->>Clock: advance(delta, _tick)
    loop 0..max_steps_per_frame times, while the budget lasts
        Clock->>Sim: _tick()
        Sim->>Replay: record_inputs(tick, inputs)
        Sim->>Sim: grid.rebuild, events.pop_due, systems over columns, tick += 1
        Sim->>Replay: record_checksum(tick, digest, section digests)
    end
    Game->>View: draw with clock.alpha (between the last two ticks)
```

`RoninClock.advance` adds `delta * time_scale` to an accumulator measured in ticks. It calls your step once for
each whole tick, up to `max_steps_per_frame`. If `budget_usec` is set, it stops early once that much CPU time is
spent. Backlog that does not fit is **dropped**: the simulation then runs slower than real time, which is
better than freezing while it tries to catch up. `dropped_seconds` and `frames_limited` report how often that
happened. `alpha` is the fraction of a tick left in the accumulator.

### Tick convention

`tick` counts **completed** steps. The inputs recorded at tick *t* are the ones applied by the step that turns
state *t* into state *t + 1*. The checksum recorded at tick *t + 1* is the state after that step. A replay that
starts from a snapshot taken at tick *s* first compares the checksum at *s*, if one was recorded, then steps
forward. Events scheduled `at_tick = t` are popped by `pop_due(t)`, and the convention is to call that inside the
step that starts at tick *t*.

## Data layouts

### RoninEntities

```
dense index:   0     1     2   ...  count-1 | capacity
column "pos":  p0    p1    p2  ...  p(n-1)  | (default-filled tail)
column "vel":  v0    v1    v2  ...
_dense_id:     id0   id1   id2 ...            id = generation << 32 | slot
_dense_slot:   s0    s1    s2  ...
slot tables:   _slot_dense[slot] -> dense index or -1
               _slot_gen[slot]   -> current generation (starts at 1)
               _free             -> stack of free slots (last in, first out)
```

* Live entities always fill dense indices `[0, count)`, so systems never check for holes.
* `despawn(id)` moves the last entity into the hole in every column (swap-remove), resets the vacated tail to
  the defaults, bumps the slot's generation and pushes the slot on the free stack. That is why despawn is the
  most expensive operation: it touches every column.
* An id holds a slot in its low 32 bits and a generation in the high bits. `index_of(id)` compares the
  generation, so an id kept after its entity died never aliases the newcomer that reuses its slot. Generations
  wrap from 2^31 - 1 back to 1, so 0 (`INVALID`) is never a valid id.
* Free slots are reused last-in first-out, so the ids an entity gets depend only on the sequence of spawns and
  despawns. They do not depend on timing or on hashing.
* Columns are fetched once per system (`var pos := table.vec2(&"pos")`) and written in place. Packed arrays
  are shared by reference, so writes land in the table. `read_from` refills columns in place for the same
  reason, so references that systems already hold stay valid after a restore.

### RoninGrid (rebuild)

`rebuild(points, n)` is a counting sort over `cols * rows` cells:

1. Bin each point. Coordinates are clamped into the border cells, so points outside the bounds are still
   found by queries; they only make the border cells slower.
2. Prefix sums over the counts give `cell_start` (size `cells + 1`).
3. Scatter the points into `sorted_items` (point index) and `sorted_points` (position) in cell order.

The cost is O(n + cells) regardless of how much moved. Cells in a row are adjacent in sorted order, so a
radius query walks one contiguous run of `sorted_points` per row of cells under the circle's bounding box.
k-nearest searches
square rings of cells outward from the query cell. It keeps the best *k* in a sorted buffer ordered by
(squared distance, index) and stops when the ring's lower distance bound passes the k-th best. Ties are
broken by the lower index, so results are deterministic and the tests compare them exactly with brute force.

### RoninLinkedGrid (incremental)

Each cell has a doubly linked list threaded through `_next` and `_prev`, which are indexed by item.
`move(item, p)` recomputes the cell and relinks only when it changed. An item that is not in the grid is
inserted instead, because unlinking it would follow stale links (a review fix). `update_all(points, n)` does
the same for items `0..n-1`. Item numbers must be stable for an item's lifetime. Use `RoninEntities.slot_of(id)`, not the
dense index, which changes on despawn. The queries match `RoninGrid`: the same radius sets, and k-nearest in
the same order.

Which grid to use depends on how many items cross cells per tick and whether you know which ones moved.
[docs/BENCHMARKS.md](docs/BENCHMARKS.md) section 3 has the numbers.

### RoninRng

PCG-XSH-RR: a 64-bit LCG state with multiplier 6364136223846793005 and an odd increment that selects the
stream, and a 32-bit output by xorshift-high plus a random rotation. GDScript's `int` is a 64-bit two's-complement
integer whose multiply wraps, which is exactly the LCG step. Right shifts are masked so they behave as logical
shifts. `derive(id)` returns a generator with the same seed on another stream. Its stream selector is
`mix64(stream ^ mix64(id + 1))`, where `mix64` is SplitMix64, so drawing from one stream never shifts another.
`derive_named("name")` keys the stream by FNV-1a of the UTF-8 name. `hash_u32(a, b, c)` is a stateless mix for per-entity randomness that must
not depend on iteration order. The tests pin the published reference sequence for seed 42 and stream 54,
equality with the engine's own PCG32 for several seeds, and values computed by an independent Python
implementation (`tests/reference/pcg_reference.py`).

### RoninStateHash

Each section is fed to its own MD5 `HashingContext`. Scalars are buffered and packed arrays are hashed as raw
bytes, length first. The section digest is the first 8 bytes of the MD5, masked to 63 bits so it is a
non-negative GDScript `int`. `digest()` hashes the section digests in order. Hashing raw bytes makes the
comparison bit-exact: `-0.0` and `0.0` differ, and so do two NaNs with different payloads. MD5 is used because
it is fast, fixed and available in every Godot build. It is not used for security.

### Snapshot format

```
offset size  field
0      4     magic "RSIM"
4      2     format version (1)
6      2     flags (0)
8      4     schema (yours)
12     8     tick
20     4     section count
24     4     payload size
28     8     checksum: 63-bit MD5 prefix of bytes 0..27 followed by the payload
36     ...   payload: sections
section: u16 name length, UTF-8 name, u8 type, u32 element count, u32 byte length, bytes
```

All numbers are little-endian. Bulk arrays are copied with the engine's `to_byte_array()`, so saving 10,000
entities is a few memory copies rather than a loop per element. The reader validates the magic, the version,
the sizes and the checksum before indexing the sections. A newer format is refused (`ERR_FILE_CANT_OPEN`), and
truncated or garbled input is refused without crashing. The tests flip every single byte of a snapshot, and
every flip is rejected. `RoninSnapshot.write_file` writes through a temporary file and a rename.

### RoninEventQueue

The events live in struct-of-arrays slots: tick, priority, sequence number, kind, target, an int, a float,
a generation and a state. A binary heap orders the slot numbers by **(tick, priority, sequence)**. The
sequence number is a counter that increments on every `schedule`, so no two keys are ever equal and the pop
order is total. The comparisons are written inline in `_sift_up` and `_sift_down`. With a method call per
comparison, pops were about 2.5 times slower (see the optimisation log in [docs/BENCHMARKS.md](docs/BENCHMARKS.md)).
Cancelling marks the slot. The heap drops cancelled entries when they reach the root, which is lazy deletion.
Handles carry the slot's generation, so a handle to an event that already ran or was cancelled does nothing.
The counter and the generations are saved with the queue, so a restored queue pops in the same order and old
handles stay valid.

### RoninReplay

```
seed, schema, start_tick, end_tick, start_state (optional snapshot), section_names
inputs:    _in_ticks[k]  -> tick that had inputs
           _in_offsets   -> CSR offsets into _in_data (one int32 stream)
checksums: _sum_ticks[k], _sums[k], _section_sums[k * sections .. +sections]
```

Only ticks that carry inputs take space. A replay serialises to a snapshot buffer, so the file is versioned
and checksummed like any snapshot. `RoninReplayVerifier` does the following:

1. Call `driver.replay_reset(seed, start_state)`.
2. Compare the checksum at the start tick, if one was recorded.
3. For each tick, call `replay_step(tick, inputs)`, then compare `replay_checksum()` with the recorded
   value.
4. At the first mismatch, call `replay_section_digests()`. The verifier compares them with the recorded
   ones, fills `RoninReplayReport` with the tick, the last good tick, the two checksums and the names of the
   sections that differ, and stops.

`run(max_ticks)` lets a game spread the check over frames. The demo gives it 8 ms per frame.

## The demo's rendering path

The demo (`demo/`) shows how to draw tens of thousands of agents without a node per agent:

1. **Simulation** (`SwarmSim`) is built only from library parts. It has an entity table with `ids`, `pos`,
   `vel` and `gain`, a `RoninGrid` (cell 16), a `RoninEventQueue` for shocks and gusts, and two PCG32 streams.
   Steering is a curl-noise flow field computed on a 32-unit grid, upsampled to the 16-unit grid, plus a push down
   the gradient of the smoothed density. Both use the engine's native bilinear `Image.resize`. Every input is
   an integer triple.
2. **Upload, once per tick** (`SwarmView.upload`): the current and previous positions go into two
   `FORMAT_RGF` textures with one texel per agent, by `to_byte_array()` and `ImageTexture.update`. The smoothed
   density goes into a `FORMAT_RF` texture. With 10,000 agents this took about 0.14 ms (the HUD's
   "gpu upload" line).
3. **Dots**: one `MultiMeshInstance2D` with up to 65,536 quad instances and identity transforms. The vertex
   shader reads its own instance's two positions with `texelFetch`, interpolates by the clock's `alpha`, and
   stretches the quad along the motion into a short streak. A jump longer than 40 units draws a plain dot.
4. **Heat**: a full-field `ColorRect` shader samples the density texture with a 16-tap cubic B-spline. It
   maps density on a log scale, fills it, and draws contour lines with `fwidth`, so the lines stay one pixel
   wide at any zoom.
5. **Clip**: the heat and the dots sit inside a `Control` with `clip_contents`, so streaks never paint over the
   frame or the HUD.
6. **HUD** (`SwarmHud`): `_draw` calls with bundled JetBrains Mono. It shows the median of the last 60 ticks
   for each phase and a bar graph of the last 180 ticks. The graph's scale follows the 90th percentile,
   so one slow tick (a resize, for example) does not flatten it.

The demo uses the Compatibility renderer (`gl_compatibility`). The capture tour (`demo/capture_tour.gd`)
drives the demo through `Input.parse_input_event` with its own device id, so the screenshots show the real
input path.

## Testing and measuring

* `tests/run_tests.gd` is a `SceneTree` script that runs every `test_*` method of nine suites. It catches
  script errors through a Godot 4.5 `Logger` added with `OS.add_logger`, so an error inside a test fails that
  test instead of only printing. It writes `tests/last-run.txt` and exits with 1 if anything failed.
* Property-style tests compare the grids with brute force, the event queue with a reference sort, and the
  entity bookkeeping across thousands of random operations. They also flip every byte of a snapshot and
  check that each flip is refused.
* `benchmarks/run_benchmarks.gd` measures with `Time.get_ticks_usec()`, reports medians, and writes Markdown
  and JSON. [docs/BENCHMARKS.md](docs/BENCHMARKS.md) describes the method.

## What is deliberately not here

* **Threads.** This version is single-threaded. Splitting systems across `WorkerThreadPool` tasks needs care
  with shared packed arrays, and a parallel reduction over floats could make results depend on scheduling.
  Per-entity, order-free parallel loops are on the [roadmap](ROADMAP.md). They are not built or measured.
* **Networking.** There is no transport or lockstep session. The replay contract (seed, integer inputs,
  per-tick checksums) is what a lockstep layer needs underneath.
* **A query language or archetypes.** One table per kind of entity, with columns, covers the games studied,
  and every extra layer costs GDScript call overhead. Benchmark section 9 shows that a method call per access
  costs about ten times a typed local.
