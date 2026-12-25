# Determinism

"Deterministic" here means this: **the same seed, the same inputs and the same Godot binary give the same
state, bit for bit, at every tick.** This page lists what was checked, what was not, and the rules a
simulation has to follow for the guarantee to hold.

## What is checked, and how

| Claim | Evidence |
|---|---|
| `RoninRng` sequences are fixed by the algorithm | `test_rng`: the published PCG32 reference for seed 42, stream 54 (0xa15c02b7, 0x7b47f409, ...). Values from an independent Python implementation for negative seeds and streams (`tests/reference/pcg_reference.py`, re-run on 2026-12-25 with the same output). Reference values for SplitMix64, FNV-1a and `hash_u32` |
| `RoninRng` equals the engine's PCG32 today | `test_matches_engine_pcg32_on_default_stream`: 2,000 outputs and the internal state for several seeds, against `RandomNumberGenerator` on 4.5.1 |
| Same seed and inputs give the same state | `test_swarm_sim::test_same_seed_same_state`, `test_replay::test_faithful_replay_verifies`, `test_swarm_sim::test_replay_of_demo_session_verifies` |
| A snapshot continues exactly like the uninterrupted run | `test_swarm_sim::test_snapshot_mid_run_continues_identically`, and example 3 |
| A change is found at the first tick it affects | `test_replay::test_desync_is_located_at_first_divergent_tick_and_section`, `test_swarm_sim::test_injected_desync_is_located`, example 3 (tick 181, `balls.vel`), and the demo (capture 05) |
| The same checksums in separate processes | `examples/replay_and_desync.gd` printed identical checksums in two separate runs on 2026-12-25, at 08:42 for the termshot and again later. The values were `62a4f9d679bfc5bd` and `526ef748c4938d9a` at the divergence and `1e026c1a7383a088` at tick 200 |
| Event order is total and survives a save | `test_events`: a comparison against a reference sort on a random schedule, and a snapshot round trip that keeps order and handles |
| Grid results have a defined order | `test_grid`: k-nearest equals brute force sorted by (distance, index), ties included |

All of this ran on **one machine with one binary**: Windows 11, Ryzen 9 7900X, the official Godot 4.5.1
editor build.

## What is not checked

* **Other operating systems, CPUs or compilers.** No checksum has been compared across machines. Where this
  could break is explained under [native code](#native-code-in-the-demo) and
  [transcendental functions](#rules-for-deterministic-simulation-code) below.
* **Double-precision engine builds.** In the standard build `Vector2` and `PackedVector2Array` hold 32-bit
  floats. A build with `precision=double` stores 64-bit floats, so its results and checksums differ, and a
  replay recorded on one build does not verify on the other.
* **Other Godot versions.** GDScript's integer and float semantics are unlikely to change, but native code
  can, and so can the engine's `RandomNumberGenerator`. That is why Ronin Sim has its own.
* **The engine's own systems.** Physics bodies, `Tween`, `AnimationPlayer`, `Timer` and navigation run on their
  own clocks, so Ronin Sim does not make them deterministic. Keep them out of the simulated state.

To help, run `"$GODOT" --headless --path . -s res://examples/replay_and_desync.gd` on another platform and
compare the last line with `1e026c1a7383a088`. Report the result in an issue: a match or a mismatch are both
useful.

## Rules for deterministic simulation code

1. **Step in whole ticks.** Use `clock.tick_seconds` as dt and never the frame's `delta`. `RoninClock` decides
   *how many* ticks run in a frame. The CPU budget changes that count, never what a tick does.
2. **Draw every random number from a `RoninRng` stream.** Do not use `randf()`, `randi()`, `Array.shuffle()`,
   `Array.pick_random()` or the global RNG: they share one engine-owned state that other code can advance.
   Give each system its own stream (`rng.derive_named("weather")`), so adding draws in one system leaves the
   others' rolls unchanged. For per-entity randomness that must not depend on iteration order, use
   `RoninRng.hash_u32(entity, tick, salt)`.
3. **Make inputs integers.** Encode commands as `PackedInt32Array` triples or similar, with positions in fixed
   point. The demo multiplies by 16 and rounds. Record them with `RoninReplay.record_inputs` before the step
   that applies them.
4. **Iterate in a defined order.** Dense index order, sorted ids, grid results in their documented order.
   `Dictionary` iteration follows insertion order in Godot 4, which is deterministic only if the insertions
   are. Never key state by `get_instance_id()` or anything else that differs between runs.
5. **Keep transcendental functions out of the core if you need cross-platform lockstep.** IEEE 754 requires
   `+ - * /` and `sqrt` to be correctly rounded, so they give the same bits everywhere. `sin`, `cos`, `tan`,
   `atan2`, `exp`, `log` and `pow` come from the platform's maths library and may differ in the last bit
   between systems. The demo simulation uses only the five exact operations, plus the native resampling
   described below. Its directions come from finite differences of a hashed value-noise potential, and its
   lengths from `Vector2.length()`, which is a square root. One caveat (added in review): `Vector2.length()`
   is compiled C++ (`sqrt(x * x + y * y)`), so the fused multiply-add risk described under
   [native code](#native-code-in-the-demo) applies to it as well. Arithmetic written out in GDScript runs one
   operation at a time and cannot be fused. This was not compared across platforms either.
6. **No clocks in the step.** `Time.get_ticks_usec()`, `OS.get_unix_time()` and frame counters may decide
   *when* to run a tick, never *what* the tick computes.
7. **Keep presentation out of the state.** Interpolated positions, camera state and the HUD are derived from
   the state and never written back into it.
8. **Mind the two float widths.** GDScript `float` locals are 64-bit and packed float32 columns and `Vector2`
   are 32-bit. Each store rounds. That is deterministic, but moving an intermediate value from a local into a
   column (or back) changes the result. A code change of that kind is a real change, and a replay check will
   report it as one.

## GDScript facts that matter (checked on 4.5.1)

* **`int` is a 64-bit two's-complement integer and multiplication wraps.** PCG32 relies on this for its LCG
  step. The engine-equality and reference tests would fail if it did not hold.
* **`>>` is an arithmetic shift on negative numbers.** PCG32 needs logical shifts, so Ronin Sim masks after
  shifting, for example `(old >> 18) & 0x3FFFFFFFFFFF`.
* **`HashingContext.update()` reports an error for an empty buffer.** `RoninStateHash` hashes a buffer's length
  first and skips the update when the buffer is empty, so empty sections still hash consistently.
* **The literals `0.0` and `-0.0` can be folded into one constant** when both appear in a script, and unary
  minus on `0.0` gave `+0.0` in our checks. The bit-exact hashing test therefore builds `-0.0` from its bytes.
  Because hashing works on raw bytes, `-0.0` and `0.0` (and two NaNs with different payloads) hash
  differently even where they compare equal. Lockstep needs exactly that: bit-identical state, not
  numerically equal state.
* **The engine's `RandomNumberGenerator` is PCG32 today,** and `RoninRng.new(s)` matches it output for output.
  But its documentation calls the algorithm an implementation detail, and the 4.0 release changed
  `randi_range` outputs (the bias fix in godotengine/godot#27094). Saves and replays should not depend on it.
* **`Array.shuffle()` uses the global RNG** (proposal godotengine/godot-proposals#5615), so it cannot be seeded
  per system. Use `RoninRng.shuffle` or `shuffle_i32`.

## Native code in the demo

The demo's flow field is upsampled, and its density blurred, with `Image.resize(..., INTERPOLATE_BILINEAR)` on
`FORMAT_RGF` and `FORMAT_RF` images. That replaced a GDScript loop. The whole field phase, resampling
included, costs about 1.05 ms per tick. The resampling is plain float arithmetic, but compiled C++. On one
build it was deterministic: every replay check without an injected change passed. A different compiler or platform could contract `a * b + c` into a fused multiply-add
or take a different vector path, and change the last bit. That has not been compared. A game that needs
cross-platform lockstep should do such resampling in GDScript, or treat its output as derived data recomputed
from exact inputs.

## How a desync is located

Each tick, the simulation hashes its state into named sections: `agents.ids`, `agents.pos`, `agents.vel`,
`agents.gain`, `events` and `world` in the demo. The replay stores the combined digest and the section
digests. Verification re-runs the inputs on a fresh simulation and compares the digest after every tick. At
the first mismatch it compares the section digests and stops. The report then names the tick, the last good
tick, both checksums and the sections that differ:

```
DESYNC at tick 181 in balls.vel (last good tick 180; expected 62a4f9d679bfc5bd, got 526ef748c4938d9a)
```

The first divergent section is where the difference *appeared*, which is not always where it was *caused*. A
wrong velocity shows in `vel` at once and in `pos` one tick later, so the earliest tick and the narrowest
section are the place to start. To dig further, re-run both simulations to the last good tick, save a snapshot
from each after the divergent tick, and call `RoninSnapshot.diff(a, b)`. It returns the first differing
element of each section.
