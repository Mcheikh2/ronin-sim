# Ronin Sim

A deterministic, data-oriented simulation toolkit for Godot 4.5, written in plain GDScript.

![The swarm study demo: 10,000 agents drawn as motion streaks over density contours, with the timing HUD on the right](docs/screenshots/01-swarm-10k.png)

*The demo project at tick 335. 10,000 agents are simulated at a fixed 30 Hz and drawn by one MultiMesh as
motion streaks, over contour lines of their own density. The HUD shows what each tick costs. This is a real
capture from Godot 4.5.1. Every picture in this README is listed with the command that made it in
[docs/screenshots/README.md](docs/screenshots/README.md).*

Ronin Sim is thirteen small classes in `addons/ronin_sim/`. They are for games that simulate many things at
once (swarms, colonies, armies, factories, lockstep matches) and need the result to be reproducible: the same
seed and the same inputs give the same state, bit for bit, on the same Godot build. The library has no native
code, no editor plugin and no dependencies besides Godot 4.5.

| You need | Ronin Sim gives you | Class |
|---|---|---|
| A simulation that does not depend on the frame rate | A fixed-tick clock with an accumulator, a cap on catch-up ticks per frame, an optional CPU budget, and an interpolation alpha | `RoninClock` |
| Thousands of entities without thousands of nodes | A struct-of-arrays table: one packed array per component, generational ids and a free list | `RoninEntities` |
| To know who is near a point | A uniform grid rebuilt each tick by a counting sort, plus a linked grid that is updated as items move. Both answer radius, rectangle and exact k-nearest queries | `RoninGrid`, `RoninLinkedGrid` |
| Randomness that saves and replays can rely on | PCG32 in GDScript with independent numbered or named streams, and stateless hashes. Tests pin the known sequences | `RoninRng` |
| Saves and rollback points | Snapshots in one `PackedByteArray`, with a format version, your schema version, the tick and a checksum | `RoninSnapshotWriter`, `RoninSnapshot` |
| To tell whether two runs diverged, and in which part of the state | A state hash split into named sections | `RoninStateHash` |
| Things that happen later | A tick-stamped priority queue with a deterministic order, cancellation, and save and restore | `RoninEventQueue` |
| Replays and desync hunting | An input log and the seed, re-simulated and compared tick by tick. The report names the first tick that diverged and the sections that differ | `RoninReplay`, `RoninReplayVerifier`, `RoninReplayReport` |
| Numbers instead of guesses | A timing helper and a benchmark suite | `RoninBench`, `benchmarks/run_benchmarks.gd` |

## Why it exists

Fast GDScript simulations tend to end up in the same place: state in packed arrays, a spatial grid, positions
pushed to a MultiMesh. Then fixed ticks, seeded randomness, saves and replays get written again for each game.
Five RONIN games in this studio each have their own accumulator, RNG, checksum or save format; see
[docs/ADOPTION.md](docs/ADOPTION.md). The engine covers part of this, but not all of it:

* `_physics_process` runs at a fixed rate, but it is one global clock tied to real time. It cannot
  fast-forward a replay, run a second simulation at another rate, or stop at a CPU budget.
* The documentation of `RandomNumberGenerator` calls its algorithm "an implementation detail" that "should not
  be depended upon". That makes it unsafe for saves and replays.
* A single checksum at the end of a match only shows *that* a run diverged. Ronin Sim records a checksum for
  every tick, split into sections, so a replay check says *when* the run diverged and *in which state*.

[docs/DECISIONS.md](docs/DECISIONS.md) lists the existing addons that were compared and what each leaves out.

**Who it is for:** Godot 4.5 developers who write simulation-heavy games in GDScript. It also suits anyone who
needs replays, deterministic tests of game logic, or headless runs such as balance sweeps, bots and servers.

**Who it is not for:** games built on the engine's physics bodies, which Ronin Sim does not make
deterministic. Networking is not included either: Ronin Sim can be the deterministic core under a lockstep or
rollback layer, but it ships no transport and no netcode. It is not a C# library.

## Screenshots

The demo images are real captures. A scripted tour drives the demo through real input events and saves each
frame. The last image is a terminal capture of the test run. See
[docs/screenshots/README.md](docs/screenshots/README.md).

| | |
|---|---|
| ![Probe with k-nearest lines](docs/screenshots/02-probe-knn.png) | ![Two shock waves scheduled through the event queue](docs/screenshots/03-shock-events.png) |
| **Probe.** The mouse is a probe. The grid answers a radius query and a k-nearest query around it every tick, and the probe pushes agents away. | **Events.** Each click schedules a shock wave 9 ticks ahead in the event queue. One wave has fired (right); the other is still queued, and its marker counts down (`SHOCK T-7`). |
| ![Replay verified](docs/screenshots/04-replay-match.png) | ![Desync located](docs/screenshots/05-desync-located.png) |
| **Replay.** V re-simulates the recording from its start snapshot, a slice per frame: 441 of 441 per-tick checksums matched. | **Desync.** X arms a 0.001 nudge of one agent's velocity in the middle of the recording. The check stops at the first tick that differs (272) and names the sections, here `agents.pos` and `agents.vel`. |
| ![Density contours](docs/screenshots/06-density-contours.png) | ![40,000 agents](docs/screenshots/07-stress-40k.png) |
| **Density.** With the dots hidden, the heat layer shows the smoothed density the agents steer by, as filled contours on a log scale. | **40,000 agents.** About 15.1 ms per tick, mostly the grid rebuild. The clock still holds 0.98x real time at 121 frames per second. |
| ![Snapshot restored](docs/screenshots/08-snapshot-restored.png) | ![Headless test run](docs/screenshots/13-tests-wave3-termshot.png) |
| **Snapshot.** F9 restored the tick-378 snapshot (313 KB) in 3.5 ms. The demo is back from 40,000 to 10,000 agents, the recording restarts there, and the previous verdict is cleared. | **Tests.** The headless suite of 0.2.0: 83 tests, exit code 0 (63 at the first release, 68 after the review; [first capture](docs/screenshots/09-tests-termshot.png)). |

## Install

1. Copy the folder `addons/ronin_sim/` into your project's `addons/` folder. That folder is the whole library.
2. Open the project in the editor once, or run `godot --headless --path <your project> --import`. Godot then
   registers the `class_name` of each script. Until that happens, scripts started with `-s` report
   `RoninClock` and the other names as unknown.

There is no `plugin.cfg` and nothing to enable under Project Settings > Plugins. The classes are plain scripts
with a `class_name`, and the library has no editor features.

## Run the demo, tests, examples and benchmarks

All commands run from the repository root. `godot` is the Godot 4.5.1 executable. On Windows, the `_console`
build prints to the terminal.

```sh
godot --headless --path . --import                       # first run only: builds .godot/ and the class cache
godot --path .                                           # the swarm study demo (window, 1600x900)
godot --headless --path . -s res://tests/run_tests.gd    # all tests; exit code 1 if any fails
godot --headless --path . -s res://examples/replay_and_desync.gd
godot --headless --path . -s res://benchmarks/run_benchmarks.gd             # full run, 14 to 20 s here
godot --headless --path . -s res://benchmarks/run_benchmarks.gd -- --quick  # smoke run, a few seconds
```

The test runner writes its report to `tests/last-run.txt`. A full benchmark run writes
`docs/benchmark-results.md` and `benchmarks/results/latest.json`. A quick run writes
`benchmarks/results/quick.md` and `quick.json`, so it never replaces the full results. The examples are listed in
[examples/README.md](examples/README.md).

### Demo controls

| Input | Effect |
|---|---|
| Move the mouse over the field | Probe: pushes agents away and shows the count within radius 90 and the 24 nearest |
| Left click | Schedule a shock wave 9 ticks ahead |
| `1` `2` `3` `4` | 2,500 / 10,000 / 20,000 / 40,000 agents |
| `Space` | Pause |
| `H` / `D` | Density layer on or off / agents on or off |
| `V` | Re-simulate the recording and compare every tick's checksum |
| `X` | Arm or disarm a deliberate desync for `V` |
| `F5` / `F9` | Save a snapshot (memory and `user://swarm_study.rsim`) / restore it |

Everything that changes the simulation reaches it as an integer command, so it is recorded and replayable:
the probe (with its position in fixed point), shocks and the agent count. Pause, the two layers, verification
and snapshots are tools around the simulation, so they are not recorded.

## A first simulation

This is the shape of every Ronin Sim loop. It is condensed from
[examples/minimal/minimal.gd](examples/minimal/minimal.gd), which runs as written:

```gdscript
extends Node2D

var clock := RoninClock.new(30, 4)       # 30 ticks per second, at most 4 per frame
var rng := RoninRng.new(1234)            # PCG32: the same seed gives the same numbers
var dots := RoninEntities.new(800)       # one packed array per component
var tick: int = 0

func _ready() -> void:
	dots.add_column(&"pos", RoninEntities.Type.VEC2)
	dots.add_column(&"vel", RoninEntities.Type.VEC2)
	dots.spawn_many(800)
	var pos := dots.vec2(&"pos")         # the live column, not a copy
	for i in dots.count:
		pos[i] = Vector2(rng.range_float(40, 760), rng.range_float(40, 560))

func _process(delta: float) -> void:
	clock.advance(delta, _step)          # runs 0..4 whole ticks, whatever the frame rate
	queue_redraw()                       # draw between the last two ticks with clock.alpha

func _step() -> void:
	var pos := dots.vec2(&"pos")         # fetch columns once per system, then loop
	var vel := dots.vec2(&"vel")
	for i in dots.count:
		vel[i] = vel[i] * 0.98 + Vector2(rng.range_float(-1, 1), rng.range_float(-1, 1)) * 6.0
		pos[i] += vel[i] * clock.tick_seconds
	tick += 1
```

To make the same loop replayable, record the inputs before each step and a checksum after it:

```gdscript
# once: the seed, your schema number, the start tick, a snapshot of the start (may be empty when the
# recording starts at tick 0 and the driver can rebuild that state from the seed), the hash section names
replay.begin(seed, 1, sim.tick, sim.save(), sim.state_hash().section_names())
# every tick:
replay.record_inputs(sim.tick, inputs)               # before stepping (empty inputs are skipped)
sim.step(inputs)
var h := sim.state_hash()                            # your RoninStateHash, e.g. table.hash_into(h, "balls.")
replay.record_checksum(sim.tick, h.digest(), h.section_digests())
# later, on a fresh simulation object that implements the four replay_* driver methods:
print(replay.verify(fresh_sim).summary())            # "DESYNC at tick 181 in balls.vel (...)"
```

[examples/replay_and_desync.gd](examples/replay_and_desync.gd) is the complete version. The full reference is
[docs/API.md](docs/API.md).

## Configuration

Everything is configured in code. There are no project settings.

| What | Where | Default |
|---|---|---|
| Tick rate | `RoninClock.new(rate)` or `clock.ticks_per_second` | 30 |
| Catch-up cap (ticks per frame) | `RoninClock.new(rate, max_steps)` or `clock.max_steps_per_frame` | 4 |
| CPU budget per frame | `clock.budget_usec` (0 = off) | 0 |
| Speed and pause | `clock.time_scale`, `clock.paused` | 1.0, false |
| Grid bounds and cell size | `RoninGrid.new(Rect2, cell)` / `RoninLinkedGrid.new(Rect2, cell, initial_items)` | none |
| Components | `RoninEntities.add_column(name, Type.F32 / F64 / I32 / I64 / U8 / VEC2, default)` | none |
| Random streams | `RoninRng.new(seed, stream)`, `rng.derive(id)`, `rng.derive_named("name")` | stream 1442695040888963407 |
| Snapshot schema version | `RoninSnapshotWriter.finish(schema, tick)` | 0 |
| Replay schema and hash sections | `RoninReplay.begin(seed, schema, start_tick, start_state, sections)` | 0, none |

In the demo the cell size is 16 units, over a 1200 x 848 world.

## Measured performance

These numbers come from a full benchmark run of the Godot 4.5.1 **editor (debug) build**, headless, on an AMD Ryzen
9 7900X under Windows 11. The machine was shared with other jobs, and an export build would be faster, but
export templates are not installed here, so that was not measured. Method, all tables and the spread between
four runs are in [docs/BENCHMARKS.md](docs/BENCHMARKS.md).

| Measure | Result |
|---|---|
| Demo simulation tick, 10,000 agents (grid, events, flow field, movement) | 4.04 ms median, 4.25 ms p95 |
| Demo simulation tick, 40,000 agents | 13.45 ms median, 19.92 ms p95 |
| Grid rebuild, 10,000 points (counting sort) | 2.80 to 2.91 ms in that run; 1.79 to 2.91 ms over four runs |
| Radius-16 queries over 10,000 points | 326,797 per second (7.5 results each) |
| Exact 8-nearest queries over 10,000 points | 46,728 per second |
| Snapshot of the 10,000-agent demo state | 321,008 bytes; save 0.91 ms, parse and verify 0.71 ms, restore 3.36 ms |
| PCG32 `next_u32()` / `fill_floats()` / the engine's C++ `randi()` | 202 / 102 / 21 ns per number |
| Event queue: schedule / pop from a heap of 100,000 / cancel | 894 / 3,787 / 377 ns |
| Replay verification, 2,000 agents, 6 checksum sections per tick | 444 ticks per second |

The linked grid wins clearly only when the caller moves just the items that moved. With 1% of 10,000 points
teleporting, `move()` on the movers took 0.16 ms where a rebuild took 2.80 ms. Its `update_all()`, which
checks every point, was only modestly faster than a rebuild when every point jittered by one unit (2.25 ms
against 2.91 ms). It was slower once points moved further: 3.43 against 2.90 ms at four units, and 5.89
against 2.81 ms when all of them teleported. Radius queries on the rebuilt grid were about 30% faster.

## Supported platforms and requirements

* **Godot:** 4.5.x, standard build. No .NET build is needed and there is no native code. Every test, benchmark
  and capture was made with the official 4.5.1 build.
* **Tested on:** Windows 11 (build 26300; Godot reports it as Windows 10.0.26300), x86-64, Ryzen 9 7900X. That
  is the only platform tested.
* **Should work on:** anything Godot 4.5 runs on, because the library is plain GDScript. Linux, macOS, Android,
  iOS and the web export are **not tested**.
* **Demo:** uses the Compatibility renderer (OpenGL 3.3-class GPU). It needs a window: capture and display do
  not work headless, although the simulation itself does.
* **Memory:** not measured. The largest state used here, 40,000 agents, makes a 1,281,008-byte snapshot.

## Known limitations

* **Determinism has only been checked on one build and one machine.** Same seed, same inputs, same Godot
  binary: the same checksums every tick. That is tested. Different operating systems, CPUs or a
  double-precision engine build have not been compared. [docs/DETERMINISM.md](docs/DETERMINISM.md) lists what
  could differ and how to stay safe.
* **Measured only on the editor build.** Godot export templates are not installed on the build machine, so
  there is no exported demo and no release-build benchmark.
* **Single-threaded.** Everything runs on the calling thread. At 40,000 agents the demo tick is about 13 ms,
  and its p95 was 19.9 ms in the reference run.
* **The state hash is MD5-based.** It guards against accidental divergence and corruption, not tampering.
  Snapshots are not encrypted or signed; see [SECURITY.md](SECURITY.md).
* **Despawn costs about 1.1 to 1.7 µs per entity** in a 100,000-entity table, because swap-remove moves every
  column. Spawn and `is_alive` cost about 0.2 to 0.5 µs.
* **The demo holds at most 65,536 agents** (`SwarmSim.MAX_AGENTS`, the MultiMesh instance count). The library
  itself has no fixed limit.
* **The demo's field uses the engine's native image resampling** (`Image.resize`, bilinear). It is
  deterministic on the build tested, but it is C++ arithmetic compiled per platform; see
  [docs/DETERMINISM.md](docs/DETERMINISM.md).
* **The capture tour's input timing varies from run to run.** The tick on which the desync shows up in the
  screenshots differs between capture runs (272 in the current set). Each run still locates its own injected
  desync exactly.
* **The API is young (0.2.0).** Two RONIN games carry copies of 0.1.0 (Kingdoms, Beyond Earth); none has
  shipped yet.

## Which RONIN games could use it

[docs/ADOPTION.md](docs/ADOPTION.md) is the step-by-step guide for the seven RONIN games of wave 3: how to put the
addon in a game, what 0.2.0 changes for the two games that carry 0.1.0, and per game which hand-written code
a class can replace, which it must not (saves and replays that would stop matching), and why. Two examples: ronin-genesis
can take `RoninClock` and `RoninGrid` without touching its saves, but must keep its engine RNG; ronin-agent-arena
must keep its own RNG and match checksum, because every stored replay proves itself by them.

## Repository layout

```
addons/ronin_sim/     the library (13 scripts, MIT); this is all you copy
addons/ronin_capture/ capture helper used by the demo's screenshot tour (a studio tool)
demo/                 the swarm study: simulation, MultiMesh view, shaders, HUD, capture tour, fonts
examples/             four headless scripts and one minimal scene
tests/                headless test runner and suites; last-run.txt is the latest report
benchmarks/           benchmark runner and raw results
docs/                 API, architecture notes, benchmarks, determinism, decisions, adoption, screenshots
```

## Documentation

* [docs/API.md](docs/API.md): every public class, method and field.
* [ARCHITECTURE.md](ARCHITECTURE.md): modules, data flow, the tick convention, data layouts, the demo's
  rendering path.
* [docs/BENCHMARKS.md](docs/BENCHMARKS.md): method, results, run-to-run variation, what was optimised.
* [docs/DETERMINISM.md](docs/DETERMINISM.md): what is guaranteed, what is not, and the GDScript pitfalls found.
* [docs/DECISIONS.md](docs/DECISIONS.md): design decisions and why.
* [docs/ADOPTION.md](docs/ADOPTION.md): where the RONIN games could use it.
* [ROADMAP.md](ROADMAP.md), [CHANGELOG.md](CHANGELOG.md).

## Contributing

Bug reports, determinism reports from other platforms and benchmark results from other machines are all
welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first: it explains how to run the tests and what a change
must keep true, such as typed GDScript, no nodes in hot paths and pinned sequences. Everyone taking part
follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

MIT; see [LICENSE](LICENSE). The demo bundles JetBrains Mono under the SIL Open Font License 1.1; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
