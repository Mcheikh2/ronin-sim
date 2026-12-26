# Adopting Ronin Sim 0.2.0 in the RONIN games

This page is for the agents and people who move a RONIN game onto Ronin Sim in wave 3. It was written on
2026-12-26 from reading each game's code read-only (paths are relative to the game's folder; nothing in the
games was changed). Follow the steps in order. Where a step says "do not", it protects saves, replays or
determinism that the game already promises.

## 1. Put the addon in the game

1. Take `builds/ronin-sim/ronin-sim-0.2.0-addon.zip` from the RONIN workspace and check it against
   `builds/ronin-sim/SHA256SUMS.txt`.
2. If the game already has `addons/ronin_sim/` (Kingdoms and Beyond Earth do), delete that folder first, so
   no file of the old copy stays behind.
3. Unzip the archive in the game's root folder. It creates `addons/ronin_sim/` with the 13 scripts,
   `README.md`, `LICENSE.md` (MIT) and `THIRD_PARTY_NOTICES.md`. Keep all of them: the scripts name each
   other, and the licence and notices must travel with the code.
4. Ronin Sim has no editor plugin and no autoload. Nothing is enabled in Project Settings; the classes
   (`RoninRng`, `RoninClock`, `RoninEntities`, ...) are global as soon as the project is imported.
5. Import once: `godot --headless --path . --import` (in the RONIN workspace:
   `bash "$RONIN_ROOT/tools/godot-iso.sh" --headless --path . --import`).
6. Add or update the row in the game's `THIRD_PARTY_NOTICES.md`:
   `| Ronin Sim 0.2.0 | addons/ronin_sim/ | RONIN Labs godot-addons/ronin-sim, release 0.2.0 (the commit named in builds/ronin-sim/BUILD.txt) | MIT, addons/ronin_sim/LICENSE.md |`.
   The licence file keeps the name `LICENSE.md` that the 0.1.0 copies already cite.
7. Run the game's own tests. They must pass unchanged before you replace any game code.

## 2. What 0.2.0 changes for a game that already uses 0.1.0

Saves, replays and checksums made with 0.1.0 stay valid: the snapshot and replay formats did not change, the
state hash is computed the same way, and every `RoninRng` call with a bound up to 2^32 gives the same
numbers. What changed (see CHANGELOG.md, "Migration from 0.1.0"):

| Change | Who notices |
|---|---|
| `RoninRng.next_int(bound)` with a bound above 2^32 now draws 63 bits and can return any value below the bound. In 0.1.0 it never returned values of 2^32 or more. | Only code that passes such a bound. Check with `git grep -n "next_int(\|range_int(" -- '*.gd'`: Kingdoms and Beyond Earth pass list sizes and small counts only (read 2026-12-26), so their sequences are unchanged. |
| Mistakes that were `assert()` calls are now refused with an engine error in every build: a second `add_column` with the same name, a duplicate or empty snapshot section name, replay inputs or checksums recorded out of order, a checksum with the wrong number of section digests, `section()` or `add_*` after `digest()`, grids with empty bounds or a zero cell size. In a release build 0.1.0 silently went on with the bad data (shown by running the tests in a release export, VERIFICATION.md). | A game whose tests count engine errors will see them if its code makes one of these mistakes; that is a bug in the game to fix. |
| `RoninSnapshot`, `RoninReplay.from_bytes` and `RoninEventQueue.read_from` reject more damaged or crafted input (an event heap out of order, replay offsets or ticks that do not increase). | Nobody with genuine files. |
| `RoninLinkedGrid.update_all(points, n)` removes items `n` and above. | Code that shrinks its item count through `update_all`. |
| `RoninLinkedGrid.count_radius` no longer builds an array; `RoninSnapshot.from_bytes` keeps one copy of the payload instead of two (peak memory while parsing a 16 MiB snapshot: 64 MiB before, 32 MiB after). | Nobody, except in memory and time. |

## 3. Game by game

### Ronin: Kingdoms (already uses `RoninSnapshot`, `RoninSnapshotWriter`, `RoninRng`, `RoninClock`, `RoninBench`)

- Replace its copy (commit `fcf6099`, 0.1.0) as in section 1. No code change is needed.
- Run its save tests. `scripts/sim/save_io.gd` writes fixed section names, so none of the new refusals
  applies, and a save written before the update must load after it (the format is unchanged).
- Its tests rebuild altered saves through the writer's internal `_section()` (`tests/test_save.gd`), which
  since 0.2.0 refuses a duplicate or empty name with an error instead of an assert. Checked on 2026-12-26 in a
  clone of `2e3c75e` with both 0.2.0 addons (Sim and WorldKit) in place: its 59 tests pass unchanged.
- Optional: `RoninStateHash` sections, one per system (population, market, buildings), in its determinism
  test would name the system that diverged instead of only failing.

### Ronin: Beyond Earth (already uses `RoninRng`)

- Replace its copy (commit `fcf6099`) as in section 1. Its uses of `RoninRng` pass list sizes and small counts
  to `next_int` (`src/sim/events.gd`), so every sequence and every save stays the same.
- Nothing else in the game needs Ronin Sim now: the turn resolver advances whole turns, so `RoninClock` does
  not apply.

### Ronin: Genesis (world simulation)

| Game code | Replace with | Steps and pitfalls |
|---|---|---|
| `src/game/game_session.gd` `advance(delta, budget_usec)`: an accumulator of simulated days with a CPU budget per frame | `RoninClock` (`max_steps_per_frame`, `budget_usec`, `dropped_seconds`, `alpha`) | Safe first step: it changes no saved data. Create the clock with the game's days per second, call `clock.advance(delta, _step_one_day)` from `_process`, and show `clock.dropped_seconds` where the HUD shows lag today. Keep the budget the game uses now. |
| `src/sim/people.gd` `nearest()`, `kill_in_radius()`: linear scans over every inhabitant | `RoninGrid` rebuilt once per simulated day, then `nearest` / `query_radius` | Rebuild after movement and before the queries. Benchmark section 4: a radius-16 query over 10,000 points ran 326,797 times per second against 1,268 for brute force. The grid is derived data: never save it; rebuild it after a load. |
| `src/sim/people.gd`: slots with an `alive` flag, a `free_slots` stack and a separate `uid` | `RoninEntities` | Only together with a save migration, because the people arrays are saved. Live entities become dense, so loops stop at `count` and lose their `alive[i]` checks. |
| `src/sim/simulation.gd` `rng` (one engine `RandomNumberGenerator` for every system) | **Do not replace in place.** | `RoninRng.new(s)` reproduces the engine's raw `randi()` (tested), but `randf()`, `randf_range()` and `randi_range()` were not compared, and the game saves its RNG. Switching would change every existing world's future. If a later save version wants per-system streams, use `rng.derive_named("weather")` and migrate the save. |
| `src/sim/simulation.gd` `checksum()` (one SHA-256) | `RoninStateHash`, one section per system | Optional, for tests: a failing determinism test then names `people`, `wildlife` or `society`. Keep the SHA-256 wherever it is stored. |

### Ronin: Empires (grand strategy)

| Game code | Replace with | Steps and pitfalls |
|---|---|---|
| `src/game/game_session.gd`: an accumulator of months (at most 24 per frame at speeds 1 to 4; speed 5 runs as many months as fit in a 12 ms budget, at most 240) | `RoninClock` with `max_steps_per_frame = 24`, `time_scale` for the speeds, and for speed 5 `budget_usec = 12000` with `max_steps_per_frame = 240` | Safe: no saved data changes. Keep the month as the tick. |
| `src/sim/sim.gd` `rng: RandomNumberGenerator`, saved as `rng.state` | **Do not replace.** | The save stores the engine RNG's state and regenerates the static world from the seed, so another generator changes the continuation of every saved game. |
| `src/sim/min_heap.gd` (`MinHeap`, float keys, used by path search in `world.gd` and `world_gen.gd`) | **Keep it.** | `RoninEventQueue` orders by tick, priority and insertion; it is meant for scheduled events, not path search. |
| `src/sim/events.gd`, yearly events | `RoninEventQueue`, only if events start to be scheduled ahead (a plague that spreads over months) | Then save the queue with `write_to` and `read_from` in a new save version. |

### Ronin: Factory (factory builder, a fixed 30 ticks per second)

| Game code | Replace with | Steps and pitfalls |
|---|---|---|
| `scripts/game/game.gd` `_process`: `acc += delta * SPEEDS[speed_i]`, at most `3 * speed` steps per frame, `autoplay.update()` before each `w.step()` | `RoninClock.new(30, 3)` with `time_scale = SPEEDS[speed_i]` and `max_steps_per_frame = 3 * SPEEDS[speed_i]` | Safe: no saved data changes. Pass one callable that calls `autoplay.update()` (when set) and then `w.step()`, so the order stays the same. Draw with `clock.alpha` if you want interpolation. |
| `scripts/sim/save_io.gd` `state_hash()`: SHA-256 of the world's canonical JSON | `RoninStateHash` in the determinism tests | Hashing the packed arrays directly avoids building the JSON; sections would name belts, power or machines. Keep the JSON hash wherever it is stored. |
| `scripts/sim/save_io.gd` JSON saves (terrain regenerated from the seed, changed tiles stored) | **Do not replace** in this wave | A binary snapshot means a save migration and gives up readable saves, and the saves already continue exactly (the game's own determinism tests). |

### Ronin: Startup Wars (weekly company simulation)

| Game code | Replace with | Steps and pitfalls |
|---|---|---|
| `src/game/main.gd` `_accum`: frame time accumulated until a speed-dependent week threshold | `RoninClock` with `ticks_per_second` per speed, or `time_scale` | A small win; safe, no saved data changes. |
| `src/sim/company_sim.gd` (its `rng`, passed to `rivals.gd` and `names.gd`) and `src/sim/autoplayer.gd` (its own `rng`): `RandomNumberGenerator` | **Do not replace.** | The save codec stores exact numbers so a loaded company continues bit for bit; another generator would change every saved company's future. |
| `src/sim/save_codec.gd`: JSON with exact bit patterns | **Keep it.** | Readable saves are a design choice there. |

### Ronin: Agent Arena (programmable robot matches)

| Game code | Replace with | Steps and pitfalls |
|---|---|---|
| `src/core/det_rng.gd` (xorshift32), `src/sim/match_sim.gd` (one SHA-256 per match), `src/league/replay_store.gd` (setup and final checksum, re-simulated on load) | **Do not replace.** | Every stored replay proves itself by re-simulating to the same SHA-256; another RNG or hash would make all of them fail. `DetRng` is already platform-independent integer arithmetic. |
| Finding a desync | `RoninStateHash` sections per tick, in a test only | If a replay ever diverges, a test can hash robots, pulses and scores per tick and record them in a `RoninReplay` beside the game's own replay, to find the first tick and the part that differ, without changing the stored format. |
| `match_sim.gd` pairwise robot loops | **No.** | A grid pays off at hundreds of entities, not at a handful of robots. |

## 4. Pitfalls

**Determinism.** Ronin Sim is deterministic for the same Godot binary on the same machine: the same seed and
inputs give the same per-tick checksums, also across processes. Across machines, operating systems and CPUs
it is not verified (the medium open issue). So:
- Feed the simulation only from its own `RoninRng` streams and from recorded inputs. Never call the global
  `randf()` or `randi()` inside a step, and never read the frame `delta` or `Time` there; `RoninClock` passes
  no delta to the step on purpose.
- Iterate in index order. `Dictionary` iteration follows insertion order: build dictionaries in a fixed order,
  or sort the keys before hashing.
- Floats: `RoninStateHash.add_float` hashes the exact bits. Two platforms that round one operation
  differently produce different checksums; this is detected, not prevented.

**Save data.**
- A snapshot carries your `schema` number: bump it when the sections change, and refuse or migrate older
  ones. `RoninSnapshot.error` is `ERR_FILE_CANT_OPEN` for a newer format version.
- Save the RNG with `rng.get_state()` and restore it with `rng.set_state()`, or the loaded game continues with
  other numbers.
- Grids are derived data: rebuild them after a load instead of saving them.
- `RoninSnapshot.write_file` writes a temporary file and renames it over the old one, so a crash during a save
  never leaves half a file (checked on Windows only).

**Performance** (debug editor build on a shared machine; `docs/BENCHMARKS.md`):
- One tick of the demo with 10,000 agents: 4.04 ms median (grid 1.79, flow field 1.04, agents 1.19, state
  hash 0.33); 40,000 agents: 13.45 ms median, 19.92 ms p95.
- `RoninEntities.despawn` swap-removes: about 1.7 µs per entity in a 100,000-entity table, because every
  column moves. Despawn in a batch at the end of a tick, not inside the loop that reads the columns.
- A snapshot of 10,000 agents: 321,008 bytes, saved in 0.91 ms, parsed and verified in 0.71 ms.
- Fetch a column once per loop (`var pos := table.vec2(&"pos")`) and write through that variable: packed
  arrays are shared, so the writes reach the table, and fetching per element costs a lookup each time.
- The minimal example (800 entities, two `VEC2` columns) adds about 0.46 MiB of static memory after its
  `_ready`, most of it the loaded scene and its compiled script (0.41 MiB stays after the node is freed)
  (`benchmarks/measure_wave3.gd --part=minimal`).

## 5. Check before you commit the game

1. The game's own test suite passes with the addon in place, before any replacement.
2. For each replacement, a test runs a fixed seed for a fixed number of ticks before and after the change and
   compares the game's own checksum (or a `RoninStateHash`).
3. A save made before the change loads after it and continues to the same checksum.
4. `addons/ronin_sim/LICENSE.md` and `addons/ronin_sim/THIRD_PARTY_NOTICES.md` are in the game's repository
   and in its release zip.
