# API reference

Every class lives in `addons/ronin_sim/`. Each is a `RefCounted` with a global `class_name`, and each script
also carries the same documentation as `##` comments, so the editor's help shows it. Signatures are written as
in GDScript. Unless a parameter is marked otherwise, positions are `Vector2` in world units and ticks are
`int`.

Contents: [RoninClock](#roninclock) · [RoninEntities](#roninentities) · [RoninGrid](#roningrid) ·
[RoninLinkedGrid](#roninlinkedgrid) · [RoninRng](#roninrng) · [RoninStateHash](#roninstatehash) ·
[RoninSnapshotWriter](#roninsnapshotwriter) · [RoninSnapshot](#roninsnapshot) ·
[RoninEventQueue](#ronineventqueue) · [RoninReplay](#roninreplay) · [RoninReplayVerifier](#roninreplayverifier) ·
[RoninReplayReport](#roninreplayreport) · [RoninBench](#roninbench)

---

## RoninClock

Fixed-tick clock. It turns variable frame time into whole simulation ticks.

```gdscript
var clock := RoninClock.new(30)            # rate, max_steps = 4
func _process(delta: float) -> void:
    clock.advance(delta, sim.step)          # runs 0..max_steps_per_frame ticks
    view.draw_interpolated(clock.alpha)
```

| Member | Type | Meaning |
|---|---|---|
| `ticks_per_second` | `int` = 30 | Simulation rate. Setting it updates `tick_seconds` and keeps the accumulated fraction of a tick. |
| `tick_seconds` | `float` | Length of one tick. Use it as the simulation's constant dt. |
| `max_steps_per_frame` | `int` = 4 | Catch-up cap: the most ticks issued in one frame. |
| `budget_usec` | `int` = 0 | CPU budget per frame for `advance`, in microseconds; 0 disables it. At least one due tick always runs. |
| `time_scale` | `float` = 1.0 | Multiplies frame time before it is accumulated. |
| `paused` | `bool` | While true, nothing accumulates and no ticks are issued. |
| `alpha` | `float` | Fraction of a tick left in the accumulator after the last call, in [0, 1). Interpolate drawing by it. |
| `ticks_issued` | `int` | Ticks issued since creation or `reset()`. |
| `steps_last_frame` | `int` | Ticks run by the last `consume` / `advance`. |
| `dropped_seconds` | `float` | Simulation time dropped by the cap or the budget since the last reset. |
| `frames_limited` | `int` | Frames in which the cap or the budget dropped time. |
| `EPSILON_TICKS` | const `1e-6` | Tolerance, so a frame of exactly one tick yields one tick despite rounding. |

| Method | Returns | Description |
|---|---|---|
| `_init(rate: int = 30, max_steps: int = 4)` | | Create a clock. |
| `consume(delta: float)` | `int` | Accumulate `delta` seconds and return how many ticks are due, capped at `max_steps_per_frame`. You run them yourself. Excess whole ticks are dropped. A frame time that is not positive and finite once multiplied by `time_scale` (NaN, an infinity, a negative) is ignored. |
| `advance(delta: float, step: Callable)` | `int` | Accumulate, then call `step` (no arguments) once per due tick. It stops early when `budget_usec` is spent and drops the ticks it did not run. Returns the ticks run. |
| `reset()` | | Clear the accumulator and the statistics. |
| `ticks_to_seconds(ticks: int)` | `float` | Simulated seconds in `ticks`. |
| `seconds_to_ticks(seconds: float)` | `int` | Ticks covering `seconds`, rounded to the nearest tick. |

---

## RoninEntities

A struct-of-arrays entity table with generational ids. Live entities occupy dense indices `[0, count)`.

```gdscript
var agents := RoninEntities.new(1024)
agents.add_column(&"pos", RoninEntities.Type.VEC2)
agents.add_column(&"hp", RoninEntities.Type.F32, 100.0)
var id := agents.spawn()
var pos := agents.vec2(&"pos")          # live column: writes go to the table
for i in agents.count:
    pos[i] += Vector2(1, 0)
agents.despawn(id)                      # the last entity moves into the hole
```

| Member | Type | Meaning |
|---|---|---|
| `enum Type` | `F32, F64, I32, I64, U8, VEC2` | Column types. They map to `PackedFloat32Array`, `PackedFloat64Array`, `PackedInt32Array`, `PackedInt64Array`, `PackedByteArray` and `PackedVector2Array`. |
| `INVALID` | const `0` | The id that never names an entity. |
| `count` | `int` | Number of live entities. |
| `capacity` | `int` | Allocated length of every column. It doubles when full. |

| Method | Returns | Description |
|---|---|---|
| `_init(initial_capacity: int = 64)` | | Create an empty table. |
| `add_column(column_name: StringName, type: Type, default_value: Variant = null)` | | Add a column. Existing and future entities get `default_value`: a `Vector2` for VEC2, a number otherwise. Null means zero. A name that exists already is refused with an error and the call is ignored; the first column and its data stay (0.2.0; 0.1.0 used a debug-only assert). |
| `has_column(column_name)` | `bool` | |
| `column_names()` | `Array[StringName]` | In the order added. |
| `column_type(column_name)` | `Type` | |
| `f32(name)` / `f64(name)` / `i32(name)` / `i64(name)` / `u8(name)` / `vec2(name)` | packed array | The live column (a reference, not a copy). Its length is `capacity`, and only `[0, count)` is meaningful. Fetch once per system into a typed local. |
| `ids()` | `PackedInt64Array` | Live id list: `ids()[i]` is the id at dense index `i` (for `i < count`). |
| `spawn()` | `int` | Create an entity with default components. Its dense index is `count - 1`. Returns its id. |
| `spawn_many(n: int)` | `PackedInt64Array` | Spawn `n` entities; ids in order. |
| `despawn(id: int)` | `bool` | Remove an entity by swap-remove. Returns false for a stale or invalid id. |
| `is_alive(id: int)` | `bool` | |
| `index_of(id: int)` | `int` | Dense index of a live entity, or -1. |
| `id_at(index: int)` | `int` | Id at a dense index, or `INVALID`. |
| `slot_of(id)` (static) | `int` | Stable slot: unique among live entities and reused after despawn. Use it to number items in `RoninLinkedGrid`. |
| `generation_of(id)` (static) | `int` | Generation carried by an id. |
| `reserve(n: int)` | | Make room for `n` entities without growing again. |
| `clear()` | | Remove every entity. Generations keep counting, so old ids stay stale. |
| `write_to(w: RoninSnapshotWriter, prefix: String)` | | Save ids, slots, generations, the free list and every column under `prefix`. |
| `read_from(snap: RoninSnapshot, prefix: String)` | `Error` | Restore a table written by `write_to`. Columns must already be declared with the same types. Columns in place are refilled, so held references stay valid. Inconsistent data, or a column stored with another type, returns `ERR_INVALID_DATA` and leaves the table untouched. |
| `hash_into(h: RoninStateHash, prefix: String)` | | Hash ids and every column, one section each (`prefix + "ids"`, `prefix + column`). |

---

## RoninGrid

A uniform grid over a rectangle, rebuilt each tick by a counting sort. Query results are point indices: the
index into the array given to `rebuild`, for example an entity's dense index. Points outside the bounds go into
the border cells, so queries stay exact.

```gdscript
var grid := RoninGrid.new(Rect2(0, 0, 1200, 848), 16.0)
grid.rebuild(pos, agents.count)
var near := PackedInt32Array()
var n := grid.query_radius(Vector2(600, 424), 48.0, near)
```

| Member | Type | Meaning |
|---|---|---|
| `origin`, `cell_size`, `cols`, `rows` | | Grid geometry, set by `_init(bounds: Rect2, cell: float)`. |
| `point_count` | `int` | Points indexed by the last rebuild. |

| Method | Returns | Description |
|---|---|---|
| `_init(bounds: Rect2, cell: float)` | | Create the grid. Empty bounds or a cell size of 0 or less are reported with an error and replaced by one cell of size 1 at `bounds.position`: queries stay correct and scan every item (0.2.0). |
| `cell_index(p: Vector2)` | `int` | Cell of a point, clamped to the grid. |
| `rebuild(points: PackedVector2Array, n: int)` | | Bucket the first `n` points. O(n + cells). |
| `query_radius(center, radius, out: PackedInt32Array)` | `int` | Indices with distance <= radius. `out` is cleared first and filled in cell order, ascending index within a cell. Returns the count. |
| `count_radius(center, radius)` | `int` | The same count without building a list. |
| `query_rect(rect: Rect2, out)` | `int` | Indices inside `rect`, edges inclusive. |
| `query_knn(center, k, out, out_d2: PackedFloat64Array = [], max_radius: float = INF)` | `int` | The `k` nearest within `max_radius`, nearest first. Ties go to the lower index, so the result is deterministic. Squared distances go to `out_d2`. |
| `nearest(center, max_radius = INF)` | `int` | Index of the nearest point, or -1. |
| `cell_counts()` | `PackedInt32Array` | Points per cell. A live array, so do not modify it; it doubles as a density field. |
| `point_cells()` | `PackedInt32Array` | Cell of each point. Live. |
| `cell_start()`, `sorted_items()`, `sorted_points()` | packed arrays | For custom hot loops. The points of cell `c` are `sorted_points()[cell_start()[c] .. cell_start()[c + 1])`, with their indices in `sorted_items()` at the same positions. Live. |

---

## RoninLinkedGrid

The same queries as `RoninGrid`, but updated incrementally. Each item sits in a doubly linked list of its
cell and is relinked only when it crosses a border. Items are numbers you choose, and they must stay stable
while the item lives, so use `RoninEntities.slot_of(id)`.

| Member | Type | Meaning |
|---|---|---|
| `origin`, `cell_size`, `cols`, `rows` | | Geometry. |
| `item_count` | `int` | Items in the grid. |
| `relinked_last_update` | `int` | Items that changed cell during the last `update_all`. |

| Method | Returns | Description |
|---|---|---|
| `_init(bounds: Rect2, cell: float, initial_items: int = 0)` | | Create the grid. Empty bounds or a cell size of 0 or less: as in `RoninGrid`. |
| `cell_index(p)` | `int` | |
| `contains(item: int)` | `bool` | |
| `insert(item: int, p: Vector2)` | | Add an item. Inserting a present item moves it. A negative item is refused with an error. |
| `remove(item: int)` | | |
| `move(item: int, p: Vector2)` | `bool` | Update a position. Returns true when the item changed cell. An item that is not in the grid (never inserted, or removed) is inserted, and true is returned. |
| `update_all(points: PackedVector2Array, n: int)` | `int` | Move items `0..n-1` to `points[0..n-1]`, inserting missing ones, and remove items `n` and above (0.2.0; 0.1.0 left them in). Returns how many changed cell. |
| `query_radius`, `count_radius`, `query_rect`, `query_knn`, `nearest` | | As in `RoninGrid`. Radius results come in cell order, most recently inserted first within a cell. k-nearest results are sorted exactly as `RoninGrid` sorts them. |
| `cell_counts()` | `PackedInt32Array` | Items per cell. Live. |

---

## RoninRng

PCG32 (PCG-XSH-RR, 64-bit state, 32-bit output) in GDScript. The sequence is fixed by the algorithm, not by
the engine. `RoninRng.new(42, 54)` gives the published reference sequence (0xa15c02b7, 0x7b47f409, ...).
`RoninRng.new(s)` gives the same `next_u32()` values as Godot's `RandomNumberGenerator` seeded with `s` on 4.5.1.
The tests pin both.

| Member | Type | Meaning |
|---|---|---|
| `MULTIPLIER` | const | 6364136223846793005 |
| `DEFAULT_STREAM` | const | 1442695040888963407, the same default as the engine |
| `state`, `inc` | `int` | The 64-bit LCG state and the odd increment (two's complement). |
| `seed_value`, `stream_value` | `int` | What `seed_with` was given; `derive` uses them. |

| Method | Returns | Description |
|---|---|---|
| `_init(seed_in: int = 0, stream: int = DEFAULT_STREAM)` | | Seed like `pcg32_srandom_r(seed, stream)`. |
| `seed_with(seed_in, stream = DEFAULT_STREAM)` | | Reseed. |
| `next_u32()` | `int` | Next output in [0, 2^32). |
| `next_int(bound: int)` | `int` | Uniform in [0, bound) without modulo bias (rejection). A bound up to 2^32 takes one draw per try (the 0.1.0 sequences); a larger bound takes two draws per try (63 bits) and can return any value below it (0.2.0; 0.1.0 returned only values below 2^32). A bound of 1 or less returns 0. |
| `range_int(lo, hi)` | `int` | Uniform in [lo, hi], both inclusive. |
| `next_float()` | `float` | Uniform in [0, 1) from 32 bits. The values are exactly representable, so they are identical everywhere. |
| `range_float(lo, hi)` | `float` | Uniform in [lo, hi). Rounding can still give exactly `hi` when the result is stored as a 32-bit float (a `Vector2`, a `PackedFloat32Array`) or when `lo` is large next to the span. |
| `chance(p)` | `bool` | True with probability `p`. |
| `shuffle(items: Array)` | | Fisher-Yates in place. |
| `shuffle_i32(items: PackedInt32Array)` | | The same for a packed array. |
| `fill_floats(out: PackedFloat32Array, from: int, count: int, lo: float, hi: float)` | | Write `count` uniform floats. The PCG step is inlined, which makes it about three times as fast as calling `next_float()` in a loop (2.7 to 3.2 times over four benchmark runs). The values are stored as 32-bit floats, so one can round up to exactly `hi`: for [0, 1), about 1 draw in 2^25. |
| `derive(stream_id: int)` | `RoninRng` | Another stream of the same seed. It does not depend on how much was drawn from this one. |
| `derive_named(stream_name: String)` | `RoninRng` | `derive` keyed by FNV-1a of the UTF-8 name. |
| `get_state()` / `set_state(saved: PackedInt64Array)` | | `[state, inc, seed, stream]`, for snapshots. |
| `mix64(v)` (static) | `int` | SplitMix64 finaliser, a bijective 64-bit mix. |
| `hash_u32(a, b = 0, c = 0)` (static) | `int` | A stateless 32-bit hash of up to three ints. Use it when randomness must not depend on visiting order. |
| `hash_unit(a, b = 0, c = 0)` (static) | `float` | `hash_u32` mapped to [0, 1). |
| `fnv1a64(bytes: PackedByteArray)` (static) | `int` | 64-bit FNV-1a. |

---

## RoninStateHash

An incremental checksum of simulation state, split into named sections. Each section is MD5-hashed and
cut to 63 bits; `digest()` hashes the section digests in order. The comparison is bit-exact.

```gdscript
var h := RoninStateHash.new()
h.section(&"agents")
h.add_vec2(pos, count)
h.section(&"world")
h.add_int(tick)
var sum := h.digest()
var parts := h.section_digests()       # aligned with h.section_names()
```

| Method | Returns | Description |
|---|---|---|
| `section(section_name: StringName)` | | Start a section. Data added before the first call goes to a section named `state`. After `digest()` it is refused with an error and ignored (0.2.0). |
| `add_int(v: int)`, `add_float(v: float)` | | Scalars, 8 bytes each. |
| `add_bytes(bytes: PackedByteArray)` | | Length first, then the bytes. |
| `add_f32`, `add_f64`, `add_i32`, `add_i64`, `add_u8`, `add_vec2` `(a, count: int = -1)` | | The first `count` elements (all when `count < 0`) as raw bytes. |
| `digest()` | `int` | Finish and return the 63-bit digest. Later `add_*` and `section()` calls are refused with an error and ignored, so the digest and the section list stay final (0.2.0; 0.1.0 used a debug-only assert). |
| `section_names()` | `PackedStringArray` | In the order opened. |
| `section_digests()` | `PackedInt64Array` | One per section. |
| `of_bytes(bytes)` (static) | `int` | The 63-bit MD5 prefix of a buffer. The snapshot header uses the same function. |
| `to_hex(v: int)` (static) | `String` | 16 hexadecimal digits. |

---

## RoninSnapshotWriter

Builds a snapshot: named, typed sections in one `PackedByteArray` with a header. All numbers are little-endian.
Section names are 1 to 65,535 UTF-8 bytes and unique within a snapshot: a duplicate, empty or longer name is
refused with an error and that section is not written (0.2.0; in a release build 0.1.0 wrote it, and a
duplicate made the whole snapshot unreadable).

| Method | Description |
|---|---|
| `put_int(name, v: int)`, `put_float(name, v: float)`, `put_string(name, v: String)` | Scalars. |
| `put_f32`, `put_f64`, `put_i32`, `put_i64`, `put_bytes`, `put_vec2` `(name, a, count: int = -1)` | The first `count` elements (all when `count < 0`). |
| `section_count() -> int` | Sections written so far. |
| `finish(schema: int = 0, tick: int = 0) -> PackedByteArray` | Close and return the buffer. `schema` is your own version number for what the sections mean; the reader hands it back so old saves can be migrated. |

---

## RoninSnapshot

Reads and validates a buffer from `RoninSnapshotWriter`. A damaged or foreign buffer never crashes it: the
reader sets `error` and `error_text` instead.

```gdscript
var snap := RoninSnapshot.from_bytes(bytes)
if snap.error != OK:
    push_warning(snap.error_text)
    return
pos = snap.get_vec2(&"pos")
```

| Member | Meaning |
|---|---|
| `MAGIC`, `FORMAT_VERSION` (1), `HEADER_SIZE` (36) | Format constants. |
| `T_INT`, `T_FLOAT`, `T_STRING`, `T_F32`, `T_F64`, `T_I32`, `T_I64`, `T_BYTES`, `T_VEC2` | Section types. |
| `error: Error` | `OK`, or `ERR_FILE_UNRECOGNIZED` (not a snapshot), `ERR_FILE_CORRUPT` (bad checksum or layout), `ERR_FILE_EOF` (truncated), `ERR_FILE_CANT_OPEN` (newer format). |
| `error_text: String` | Why. |
| `format_version`, `schema`, `tick`, `checksum`, `byte_size` | Header fields. When `error == OK`, `checksum` equals the checksum recomputed over the first 28 header bytes and the payload. |

| Method | Returns | Description |
|---|---|---|
| `from_bytes(bytes)` (static) | `RoninSnapshot` | Parse and validate. It always returns an object, so check `error`. |
| `names()` | `PackedStringArray` | Section names in write order. |
| `has(name)`, `type_of(name)`, `count_of(name)` | | Presence, type constant (0 when absent), element count (-1 when absent). |
| `raw(name)` | `PackedByteArray` | Raw bytes of a section (a copy). |
| `get_int(name, default = 0)`, `get_float(name, default = 0.0)`, `get_string(name, default = "")` | | Scalars. |
| `get_f32`, `get_f64`, `get_i32`, `get_i64`, `get_bytes`, `get_vec2` `(name)` | packed array | Typed copies. Empty when the section is absent. |
| `diff(a, b)` (static) | `Array[Dictionary]` | One entry per difference: `{section, kind: "changed" / "missing" / "added" / "type", first_index, a_count, b_count}`. |
| `type_name(type)` (static) | `String` | |
| `write_file(path, bytes)` (static) | `Error` | Write a temporary file, then rename it over the old one, so a failed write never leaves half a file in place of the old one. The rename replaced an existing file on Windows (checked on 4.5.1). Only if a rename refuses to overwrite is the old file deleted first. |
| `read_file(path)` (static) | `PackedByteArray` | Whole file; empty on failure. |

---

## RoninEventQueue

A tick-stamped priority queue. Events pop by (tick, priority, insertion order): earlier ticks first, lower
priority numbers first within a tick, and first scheduled first among equals. Events scheduled during a drain
for the tick being drained pop in the same drain, after the ones already queued.

```gdscript
events.schedule(tick + 30, EV_SPAWN, 0, wave_number)
while events.pop_due(tick):
    match events.kind:
        EV_SPAWN: _spawn_wave(events.a)
```

| Member | Meaning |
|---|---|
| `tick`, `kind`, `target`, `a`, `b`, `priority`, `handle` | Fields of the event popped by the last successful `pop_due`. |
| `popped_total` | Events popped since creation; cancelled events are not counted. |

| Method | Returns | Description |
|---|---|---|
| `schedule(at_tick, event_kind, event_target = 0, event_a = 0, event_b: float = 0.0, event_priority = 0)` | `int` | Queue an event and return a handle. |
| `cancel(event_handle)` | `bool` | False if the event already ran, was cancelled, or the handle is unknown. |
| `pop_due(now: int)` | `bool` | Pop the next event due at or before `now` into the fields. False when none is due. |
| `process_due(now, handler: Callable, limit = 1000000)` | `int` | Pop every due event and call `handler` with the queue for each. `limit` stops runaway handlers that keep scheduling for the same tick. |
| `peek_tick()` | `int` | Tick of the earliest pending event, or -1. |
| `size()`, `is_empty()`, `clear()` | | Pending count excludes cancelled events. |
| `write_to(w, prefix)` / `read_from(snap, prefix) -> Error` | | Save and restore everything, including the insertion counter and slot generations, so order and handles survive. Inconsistent data returns `ERR_INVALID_DATA` and leaves the queue as it was: an unknown slot state, a heap out of order, or an insertion counter not above every queued event's (the last two since 0.2.0). |
| `hash_into(h: RoninStateHash, section_name: StringName)` | | Hash the whole queue as one section. |

---

## RoninReplay

A recorded run: the seed and an optional start snapshot, the inputs of every tick that had any, and a
checksum of the state after recorded ticks, optionally split into sections. Inputs are opaque
`PackedInt32Array`s. Encode commands as integers (fixed-point positions, ids, flags) so they are exact.

**Driver contract.** `verify` and `verifier` take an object with these methods:

```gdscript
func replay_reset(seed: int, start_state: PackedByteArray) -> void   # rebuild the start state
func replay_step(tick: int, inputs: PackedInt32Array) -> void        # one tick from `tick` to tick + 1
func replay_checksum() -> int
func replay_section_digests() -> PackedInt64Array                     # needed when sections were recorded
```

| Member | Meaning |
|---|---|
| `FORMAT` | Replay layout version (1). |
| `DRIVER_METHODS` | The three required driver method names. |
| `seed_value`, `schema`, `start_tick`, `end_tick` | |
| `start_state: PackedByteArray` | Optional snapshot of the start. When it is empty, the driver rebuilds the start from the seed. |
| `section_names: PackedStringArray` | Names of the recorded checksum sections. |

| Method | Returns | Description |
|---|---|---|
| `begin(seed_in, schema_in = 0, start_tick_in = 0, start_state_in = [], sections = [])` | | Start a recording. |
| `record_inputs(tick, inputs)` | | Inputs applied by the step from `tick`. Empty arrays are skipped. A second call for the same tick appends. A tick before the last recorded one is refused with an error and ignored (0.2.0). |
| `record_checksum(tick, digest, sections: PackedInt64Array = [])` | | Checksum of the state at `tick`, after the step that produced it. Ticks must increase, and `sections` must hold one digest per name given to `begin` (none when `begin` got no names). A tick that does not increase, or a digest count that differs from the names, is refused with an error and nothing is recorded (0.2.0; 0.1.0 checked both with a debug-only assert). |
| `inputs_at(tick)` | `PackedInt32Array` | Empty when none. |
| `input_tick_count()`, `checksum_count()` | `int` | |
| `checksum_at(tick)` | `int` | -1 when that tick has no checksum. |
| `to_bytes()` / `from_bytes(bytes)` (static) | | Serialise as a snapshot buffer, which carries its own checksum. `from_bytes` returns `null` for damaged or inconsistent bytes, including (since 0.2.0) input offsets that do not start at 0 or go back and input or checksum ticks that do not increase. |
| `verify(driver: Object)` | `RoninReplayReport` | Re-simulate the whole replay and compare every checksum. |
| `verifier(driver: Object)` | `RoninReplayVerifier` | An incremental verifier, for spreading the work over frames. |

## RoninReplayVerifier

| Member / method | Description |
|---|---|
| `replay`, `driver`, `report: RoninReplayReport`, `done: bool`, `tick: int` | State. `tick` is the tick the driver is at. |
| `run(max_ticks: int) -> bool` | Advance up to `max_ticks` ticks. It stops at the first mismatch and returns true once finished. |
| `progress() -> float` | Fraction verified, in [0, 1]. |

## RoninReplayReport

| Member | Meaning |
|---|---|
| `ok` | Every recorded checksum matched and the replay ran to its end. |
| `ticks_run`, `checks_total`, `checks_passed` | Progress counters. |
| `last_good_tick`, `first_divergent_tick` | -1 when none. |
| `expected`, `actual` | The two checksums at the divergent tick. |
| `diverged_sections` | Names of the sections whose digests differed there. |
| `error` | Driver problems, such as missing methods; empty when there are none. |
| `end_tick`, `usec` | Replay end, and the wall time spent re-simulating. |
| `summary() -> String` | One line, for example `DESYNC at tick 181 in balls.vel (last good tick 180; expected …, got …)` or `replay verified: 300 ticks, 300/300 checksums match, 675.4 ms`. |

---

## RoninBench

Timing helpers: a one-shot measurement for benchmarks and a rolling window for HUDs.

```gdscript
var r := RoninBench.measure(func(): grid.rebuild(pos, n), 20, 3)
print("rebuild median %.3f ms" % (r.median_usec / 1000.0))
var tick_times := RoninBench.new(240)
tick_times.push(usec)
```

| Member / method | Returns | Description |
|---|---|---|
| `capacity` | `int` | Window length. |
| `_init(window: int = 120)` | | |
| `push(value: float)` | | Add a sample (any unit). |
| `size()`, `mean()`, `maximum()`, `latest()` | | Over the window. |
| `ordered()` | `PackedFloat64Array` | Samples, oldest first. |
| `measure(fn: Callable, reps = 10, warmup = 1)` (static) | `Dictionary` | Run `fn` `warmup` times untimed, then `reps` times timed. Returns `{median_usec, min_usec, max_usec, mean_usec, reps}`. |
| `stats(samples: PackedFloat64Array)` (static) | `Dictionary` | The same statistics for samples you collected yourself. |
