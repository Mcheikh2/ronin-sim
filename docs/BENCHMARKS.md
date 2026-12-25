# Benchmarks

Every number on this page was measured by `benchmarks/run_benchmarks.gd` on the machine described below.
Nothing is estimated or taken from elsewhere. The complete output of the reference run is
[docs/benchmark-results.md](benchmark-results.md), with the raw numbers in `benchmarks/results/latest.json`.
Three earlier full runs from the same day are kept in `benchmarks/results/` so the spread can be checked.

## How to run

```sh
"$GODOT" --headless --path . --import                                         # once, after cloning
"$GODOT" --headless --path . -s res://benchmarks/run_benchmarks.gd             # full run (14 to 20 s here)
"$GODOT" --headless --path . -s res://benchmarks/run_benchmarks.gd -- --quick  # smoke run, fewer sizes and repetitions
```

A full run prints the report and writes `docs/benchmark-results.md` and `benchmarks/results/latest.json`. A
quick run writes `benchmarks/results/quick.md` and `benchmarks/results/quick.json` instead, so a smoke check
never replaces the reference numbers. Quick numbers use smaller sizes, for example 20,000 events instead of
100,000, so they are not comparable with a full run.

## Machine and method

| | |
|---|---|
| Engine | Godot 4.5.1-stable (official), **editor (debug) build**, `--headless`, single thread |
| CPU | AMD Ryzen 9 7900X 12-Core Processor, 24 hardware threads |
| OS | Windows 11, build 26300 (Godot reports "Windows 10.0.26300") |
| Load | Shared with other build agents (the studio runs several at once). Their load was not controlled |
| Clock | `Time.get_ticks_usec()`, wall time |
| Statistic | Median unless stated; p95 where shown |
| Reference run | Run D, 2026-12-25 08:44, 19.1 s in total |

Method per section, as in the script:

1. **Entities against tick time.** It runs the demo's own simulation (`demo/swarm_sim.gd`: grid rebuild,
   events, flow field, agent integration) at 1,000 to 40,000 agents. Each size gets 10 warm-up ticks, then 90
   timed ticks; the per-phase times come from the simulation's own counters. The state hash is timed
   separately, as the median of 20 calls after 2 warm-ups.
2. **Entity table.** 100,000 entities with three columns (`pos`, `vel`, `hp`). It times spawning into a table
   that grows from 64, despawning a shuffled half, `is_alive` on every id (stale ones included), respawning
   from the free list, and `spawn_many` into a fresh table. Results are nanoseconds per entity.
3. **Grid maintenance.** 10,000 and 40,000 uniform points in a 1200 x 880 field with 16-unit cells. Each of
   15 samples moves the points, then brings three structures up to date with the same positions: a
   `RoninGrid` rebuild, `RoninLinkedGrid.update_all` (checks every point), and `RoninLinkedGrid.move` on just the
   points that moved. "Cell changes" is the mean number of items that crossed a cell border per sample.
4. **Query throughput.** 10,000 uniform points and 2,000 random query centres per query type. Brute force runs
   on a twentieth of the queries because it is slow.
5. **Serialisation.** The demo state after 5 ticks, which holds ids, positions, velocities, gains, the event
   queue and the world fields. Save, parse and verify (`RoninSnapshot.from_bytes`), and restore into a fresh
   simulation are each the median of 15 runs after 2 warm-ups. The restored checksum is then compared with
   the original.
6. **Random numbers.** The median of 7 runs of 200,000 draws each, with the loop overhead included. An empty
   loop is timed on its own so you can subtract it.
7. **Event queue.** 100,000 events at random ticks; the median of 3 runs for schedule, pop and cancel.
8. **Replay.** 2,000 agents for 300 ticks. It times plain stepping, recording (step and a 6-section hash per
   tick), and verification of the recording on a fresh simulation.
9. **Column access style.** 10,000 entities and `pos += vel * dt`, 40 passes. It compares three ways of
   reaching the columns.

## Results (run D, the reference)

### 1. Entities against tick time

| agents | tick median ms | tick p95 ms | grid ms | field ms | agents ms | state hash ms | ticks/s |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 1,000 | 1.43 | 1.59 | 0.27 | 1.04 | 0.12 | 0.06 | 699 |
| 2,500 | 1.85 | 1.99 | 0.52 | 1.03 | 0.29 | 0.11 | 542 |
| 5,000 | 2.59 | 2.81 | 0.95 | 1.04 | 0.59 | 0.18 | 386 |
| 10,000 | 4.04 | 4.25 | 1.79 | 1.04 | 1.19 | 0.33 | 247 |
| 20,000 | 6.99 | 7.41 | 3.52 | 1.05 | 2.40 | 0.63 | 143 |
| 40,000 | 13.45 | 19.92 | 7.35 | 1.11 | 4.92 | 1.29 | 74 |

The grid rebuild and agent integration grow linearly with the agent count. The flow field costs about 1.05 ms
at any count, because it works per cell, not per agent. A 30 Hz simulation has 33 ms per tick, so on this
build and machine the demo simulation fits 40,000 agents with room for drawing. The 40,000 p95 (19.9 ms) is
noisier than the median; it ranged from 15.8 to 19.9 ms over four runs.

### 2. Entity table (100,000 entities, 3 columns)

| operation | ns per entity |
|---|---:|
| `spawn()` one at a time, table growing from 64 | 491 |
| `despawn()` half, shuffled order (swap-remove) | 1,680 |
| `is_alive()` on every id, stale ones included | 457 |
| `spawn()` again, slots reused from the free list | 407 |
| `spawn_many(n)` into a fresh table | 458 |

Despawn is the expensive operation because swap-remove moves the last entity's value in every column. The run
checked that exactly 50,000 ids were still alive afterwards.

### 3. Grid maintenance: rebuild against incremental update

| points | movement per tick | cell changes | rebuild ms | linked `update_all` ms | linked `move()` on movers ms |
|---:|---|---:|---:|---:|---:|
| 10,000 | all jitter ±1 unit | 612 | 2.91 | 2.25 | 6.70 |
| 10,000 | all jitter ±4 units | 2,344 | 2.90 | 3.43 | 7.90 |
| 10,000 | 10% teleport | 954 | 2.86 | 2.48 | 1.33 |
| 10,000 | 1% teleport | 99 | 2.80 | 1.90 | 0.16 |
| 10,000 | 100% teleport | 6,323 | 2.81 | 5.89 | 10.30 |
| 40,000 | all jitter ±1 unit | 2,402 | 10.93 | 8.87 | 25.88 |
| 40,000 | all jitter ±4 units | 9,236 | 11.16 | 13.54 | 31.57 |
| 40,000 | 10% teleport | 3,806 | 10.90 | 9.77 | 5.49 |
| 40,000 | 1% teleport | 398 | 11.05 | 7.39 | 0.69 |
| 40,000 | 100% teleport | 25,302 | 11.08 | 24.31 | 43.60 |

What this shows:

* **The rebuild costs the same whatever moved**, which is about 0.28 µs per point here.
* **`update_all` is only modestly faster than a rebuild,** and only while few items cross cells (±1 jitter: 2.25
  against 2.91 ms). It loses once more items cross. Both strategies pay a cell check per point, and each relink adds
  unlink and link work on top of it.
* **`move()` on just the movers wins big when few things move:** 0.16 ms against 2.80 ms for a rebuild at 1% of
  10,000, about 17 times faster. This applies when the game knows which entities moved: spawns,
  teleports, sleeping units, buildings. Calling `move()` for every point is the slowest option, because a method
  call per item costs more than the loop inside `update_all`.
* **Radius queries are faster on the rebuilt grid** (next table), because its points sit in contiguous runs.

The practical rule: for agents that all move every tick, use `RoninGrid` and rebuild it. For mostly static
items with a few movers, use `RoninLinkedGrid` and call `move()` for the movers.

### 4. Query throughput (10,000 uniform points, cell 16)

| query | rebuild grid queries/s | linked grid queries/s | mean results | brute force queries/s |
|---|---:|---:|---:|---:|
| radius 16 | 326,797 | 247,678 | 7.5 | 1,268 |
| radius 32 | 143,051 | 111,632 | 29.4 | 1,293 |
| radius 64 | 52,323 | 40,567 | 115.1 | 1,290 |
| k-NN k=8 | 46,728 | 46,641 | 8.0 | n/a |
| k-NN k=32 | 14,695 | 14,447 | 32.0 | n/a |

Both grids return exactly the brute-force result. The tests check this for radius, rectangle and k-nearest
queries, ties included. At radius 16 the rebuilt grid answers about 258 times as many queries per second as
brute force.

### 5. Serialisation (demo state)

| agents | snapshot bytes | save ms | parse + verify ms | restore ms | save MB/s |
|---:|---:|---:|---:|---:|---:|
| 10,000 | 321,008 | 0.91 | 0.71 | 3.36 | 352 |
| 40,000 | 1,281,008 | 3.47 | 2.45 | 12.94 | 369 |

The restored state's checksum equalled the saved one in both rows. Saving is a handful of `to_byte_array()`
copies plus one MD5 pass. Restoring costs more. It parses and verifies the buffer, then builds
a fresh entity table, event queue and grid before swapping them in, so a refused snapshot leaves the running
simulation untouched.

### 6. Random numbers (median of 7 runs of 200,000 draws)

| operation | ns per number |
|---|---:|
| `RoninRng.next_u32()` | 202.3 |
| `RoninRng.next_float()` | 305.3 |
| `RoninRng.fill_floats()` (inlined loop) | 102.4 |
| `RoninRng.hash_u32(i, 7)` (stateless) | 304.0 |
| engine `RandomNumberGenerator.randi()` (C++) | 20.8 |
| empty loop `acc ^= i` (loop overhead) | 11.8 |

A GDScript PCG32 costs about ten times the engine's C++ generator. That price buys a sequence that the
algorithm fixes, rather than the engine version (see [DETERMINISM.md](DETERMINISM.md)). For bulk draws,
`fill_floats` removes the method call and costs about a third of `next_float`.

### 7. Event queue (100,000 events at random ticks, median of 3 runs)

| operation | ns per event |
|---|---:|
| schedule | 894 |
| `pop_due` (in order, heap of 100,000) | 3,787 |
| cancel (every second handle) | 377 |

A pop costs log2(100,000), about 17 levels, of sift-down. Typical games keep far fewer pending events than
this, and the heap is shallower then.

### 8. Replay (2,000 agents, 300 ticks, per-tick checksums with 6 sections)

| measure | value |
|---|---:|
| plain simulation, ticks/s | 533 |
| recording (step + hash), ticks/s | 437 |
| verification (re-simulate + compare), ticks/s | 444 |
| replay size including the start snapshot, bytes | 86,450 |
| verification result | replay verified: 300 ticks, 300/300 checksums match, 675.4 ms |

Recording a sectioned checksum every tick cost about 18% of the simulation speed at this size.
Verification runs at about recording speed. At 2,000 agents, checking a 10-minute session at 30 Hz (18,000
ticks) would therefore take roughly 40 seconds on this build. That last figure is extrapolated, not measured. The demo re-records
every 9,000 ticks to bound memory, and its own verification of a 438-tick recording spent 2.0 s re-simulating at
10,000 agents. That check was spread over frames with an 8 ms budget per frame (capture 04).

### 9. Column access style (10,000 entities, `pos += vel * dt`, 40 passes)

| style | ns per entity |
|---|---:|
| column fetched once into a typed local | 28.2 |
| column read through an object member on every access | 96.7 |
| column fetched with `table.vec2()` on every access | 302.9 |

This is why the API hands out live columns, and why the docs say to fetch them once per system. A member
access costs about 3.4 times a local, and a method call per access about 10.7 times.

## In the demo window

The HUD measures the same phases while the demo renders. Its numbers are medians of the last 60 ticks, read
from the captures in [docs/screenshots](screenshots/README.md). Rendering, the HUD and the probe's k-nearest
query run on the same thread.

| capture | agents | total ms per tick | grid | field | agents | state hash | GPU upload | frame rate | speed |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 01-swarm-10k | 10,000 | 4.64 | 1.88 | 1.08 | 1.25 | 0.40 | 0.14 | 179 fps | 0.99x |
| 07-stress-40k | 40,000 | 14.64 | 7.23 | 1.08 | 4.94 | 1.34 | 0.19 | 136 fps | 0.98x |

The speed is simulated time over wall time, averaged over half a second. By capture 07 the clock had dropped 0.43 s
of backlog over the whole session, against 0.03 s by capture 01 (HUD: "clock dropped"). Where in between it
was dropped was not recorded.

## Run-to-run spread

Four full runs were made within 13 minutes on the shared machine, all with the same library code. Run A predates two method changes: from run B on, RNG rows are the median of 7 runs and
event rows the median of 3, where run A used one run of each.

| measure | A 08:31 | B 08:34 | C 08:40 | D 08:44 | range |
|---|---:|---:|---:|---:|---|
| tick median, 10,000 agents, ms | 4.11 | 4.07 | 4.14 | 4.04 | 4.04 to 4.14 |
| tick median, 40,000 agents, ms | 13.25 | 13.21 | 13.70 | 13.45 | 13.21 to 13.70 |
| tick p95, 40,000 agents, ms | 15.75 | 18.06 | 18.59 | 19.92 | 15.75 to 19.92 |
| grid rebuild, 10k, ±1 jitter, ms | 1.98 | 2.11 | 2.23 | 2.91 | 1.98 to 2.91 |
| linked `update_all`, 10k, ±1 jitter, ms | 1.48 | 1.87 | 1.95 | 2.25 | 1.48 to 2.25 |
| linked `move()`, 10k, 1% teleport, ms | 0.14 | 0.09 | 0.10 | 0.16 | 0.09 to 0.16 |
| radius 16, rebuild grid, queries/s | 451,977 | 431,499 | 375,516 | 326,797 | 326,797 to 451,977 |
| k-NN 8, rebuild grid, queries/s | 66,955 | 62,292 | 58,297 | 46,728 | 46,728 to 66,955 |
| `spawn()`, ns | 306 | 430 | 437 | 491 | 306 to 491 |
| `despawn()`, ns | 1,061 | 1,463 | 1,102 | 1,680 | 1,061 to 1,680 |
| snapshot save, 10k, ms | 0.89 | 0.69 | 0.70 | 0.91 | 0.69 to 0.91 |
| snapshot restore, 10k, ms | 3.68 | 3.14 | 3.36 | 3.36 | 3.14 to 3.68 |
| `next_u32()`, ns | 192.6 | 220.1 | 227.4 | 202.3 | 192.6 to 227.4 |
| engine `randi()`, ns | 27.0 | 25.8 | 21.5 | 20.8 | 20.8 to 27.0 |
| event schedule, ns | 917 | 1,112 | 1,114 | 894 | 894 to 1,114 |
| event pop, ns | 4,047 | 4,394 | 4,338 | 3,787 | 3,787 to 4,394 |
| replay verification, ticks/s | 514 | 422 | 445 | 444 | 422 to 514 |
| column via typed local, ns | 29.6 | 30.9 | 38.0 | 28.2 | 28.2 to 38.0 |

How to read it:

* **Whole-tick numbers are stable.** The 10,000-agent median moved by 2.5% across the four runs.
* **Microbenchmarks moved by up to about 50%.** Run D happened to be the slowest run for the grid and the
  entity table, and the fastest for events and most RNG rows. Other jobs on the machine are the likely cause. Treat a
  difference under about 30% between two microbenchmark rows as noise.
* Run D is the reference only because it is the last full run, made with the final script. It is not the
  best or the worst run.

## Optimisation log

Two quick runs on 2026-12-25 bracket the optimisation pass, one at 07:53 before it and one at 07:55 after it.
The pass made four changes:

* The event heap compares (tick, priority, seq) inline instead of calling a method.
* `hash_u32` inlines its mixing steps.
* Grid binning uses `int()` truncation instead of `floor()`, with clamping.
* Entity columns skip refilling zero defaults after a resize.

These numbers were copied from the console output at the time. The two runs' result files were not kept, and
quick mode uses smaller sizes, so the rows are only comparable with each other, not with the tables above.

| measure (quick mode) | before | after |
|---|---:|---:|
| demo tick median, 10,000 agents, ms | 5.39 | 4.25 |
| of which grid rebuild, ms | 2.47 | 1.82 |
| demo tick median, 1,000 agents, ms | 1.90 | 1.61 |
| `RoninGrid.rebuild`, 10k points, ms | about 2.3 | 1.89 to 1.91 |
| linked `update_all`, ±1 jitter, ms | 1.91 | 1.45 |
| `hash_u32`, ns | 699.8 | 306.0 |
| `fill_floats`, ns | 120.5 | 102.2 |
| event schedule, ns | 1,391 | 852 |
| event pop, ns | 7,151 | 2,839 |
| `next_u32` (unchanged code, a noise reference), ns | 185.6 | 187.4 |

The inline heap comparisons made pops about 2.5 times faster, and inlining `hash_u32` more than halved its
cost. The flow field was then rewritten before the reference runs to use native `Image` resampling. That was a
different algorithm, not a tuning pass: the field phase measured 1.39 and 1.21 ms in the two quick runs above
with the old code, and 1.03 to 1.11 ms in the four reference runs.

## Review runs (2026-12-25)

An independent review ran the full benchmark three more times, each time in a clean `git archive` export of
the commit under test, on the same machine. Run E measured the 0.1.0 code. Run F measured the review's fixes,
including a guard in `RoninLinkedGrid.move()` against items that are not in the grid. Run G measured the final
code, in which `move()` also computes its cell inline. Run D stays the reference above. The review's commands
and logs are listed in [VERIFICATION.md](../VERIFICATION.md).

| measure | D 08:44 (0.1.0) | E 09:44 (0.1.0) | F 10:17 (guard) | G 10:31 (final) |
|---|---:|---:|---:|---:|
| tick median, 10,000 agents, ms | 4.04 | 4.04 | 4.11 | 4.02 |
| tick median, 40,000 agents, ms | 13.45 | 12.69 | 13.09 | 12.66 |
| linked `update_all`, 10k, ±1 jitter, ms | 2.25 | 1.41 | 1.47 | 1.40 |
| linked `move()` on movers, 10k, ±1 jitter, ms | 6.70 | 4.02 | 4.65 | 3.08 |
| linked `move()` on movers, 10k, 10% teleport, ms | 1.33 | 0.76 | 0.82 | 0.67 |
| linked `move()` on movers, 10k, 1% teleport, ms | 0.16 | 0.08 | 0.09 | 0.07 |
| linked `move()` on movers, 40k, ±1 jitter, ms | 25.88 | 16.26 | 18.63 | 12.79 |
| snapshot restore, 10k, ms | 3.36 | 2.98 | 2.96 | 3.00 |
| replay verification, ticks/s | 444 | 531 | 529 | 530 |
| total run time, s | 19.1 | 14.9 | 15.2 | 14.7 |

Runs E to G were faster than run D in most rows, including rows whose code never changed, such as
`update_all`, restore and replay verification. The machine was probably less busy then, so compare E, F and G
with each other rather than with D. The guard made `move()` 10 to 15% slower (F against E). An
A/B run in one process, with 15 interleaved samples of 10,000 calls, measured medians of 4.12 ms for the
0.1.0 `move()`, 4.73 ms with the guard, and 3.09 ms with the guard and the inline cell index, for points
that jitter by up to 1 unit. All three gave identical cell lists. The conclusions above still hold: call `move()`
only for the few items that moved, and `update_all` when most of them did.

## Caveats

* **Debug build only.** Export templates are not installed on this machine, so no release build exists and none
  was measured. A release build is expected to be faster for GDScript, but how much faster was not measured
  here.
* **One machine.** The numbers say how the pieces compare with each other. They do not tell you how fast your
  game will run on other hardware.
* **Shared machine.** See the spread above.
* **Single thread.** Nothing here uses `WorkerThreadPool`.
