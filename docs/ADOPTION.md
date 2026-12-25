# Where the RONIN games could use Ronin Sim

The five RONIN games in `ronin-apps/games/` were read on 2026-12-25, read-only. Their code was not changed, and
none of them uses Ronin Sim yet. Each row names a hand-written piece of game code and the class that could
replace it, and says what switching would cost. Paths are relative to each game's folder. Line counts and
behaviour are as read on that date.

## ronin-genesis (world simulation)

| Game code | What it does | Ronin Sim | Notes |
|---|---|---|---|
| `src/game/game_session.gd` `advance(delta, budget_usec)` | Accumulator of simulated days with a CPU budget per frame. The backlog is dropped when the machine cannot keep up. | `RoninClock` (`max_steps_per_frame`, `budget_usec`, `dropped_seconds`) | The same policy. The clock also reports dropped time and limited frames, and gives an interpolation `alpha`. |
| `src/sim/people.gd` | Struct-of-arrays inhabitants with an `alive` flag per slot up to a high-water mark `hw`, a `free_slots` stack, and a separate `uid` per person | `RoninEntities` | Live entities stay dense, so loops lose their `alive[i]` checks and stop at `count`. A generational id would replace the slot-plus-`uid` pair. |
| `src/sim/people.gd`, `src/sim/simulation.gd` | One engine `RandomNumberGenerator` (`sim.rng`) shared by every system | `RoninRng` with `derive_named` streams per system | `RoninRng.new(s)` reproduces the engine's raw `randi()` outputs and internal state on 4.5.1 (tested). The float conversions behind `randf()` and `randf_range()` were not compared, so existing saves could still diverge after a switch. |
| `src/sim/people.gd` `nearest()`, `kill_in_radius()` | Linear scans over every inhabitant | `RoninGrid.nearest`, `query_radius` | The scans are O(n) per call. With a grid rebuilt once per day, they become a few cells' worth of work. Benchmark section 4 measured a 258-fold gain over brute force for small radii at 10,000 points. |
| `src/sim/simulation.gd` `checksum()` | One SHA-256 over every subsystem's arrays, plus sorted-key JSON of the remaining objects | `RoninStateHash` sections | Sections would say which subsystem diverged (grid, wildlife, people, society) instead of only that the world differs. |
| `src/sim/save_io.gd` | Versioned JSON saves | `RoninSnapshotWriter` / `RoninSnapshot` | Binary sections with a checksum and a schema version. This changes the save format, so the game would need a migration step. |

## ronin-agent-arena (programmable robot matches)

| Game code | What it does | Ronin Sim | Notes |
|---|---|---|---|
| `src/core/det_rng.gd` (`DetRng`) | Seeded xorshift32 with values kept below 2^63 | `RoninRng` | PCG32 with independent named streams, so robots, pickups and arena events would not shift each other's rolls. Existing replays would not verify after switching, because the sequences differ. |
| `src/sim/match_sim.gd` | Per-tick state fed into one SHA-256 `HashingContext`, finished into one match checksum | `RoninStateHash` per tick plus `RoninReplay.record_checksum` | One final hash only says that a replay diverged. Per-tick, sectioned checksums would name the tick and the state (robots, pulses, scores) where it happened. |
| `src/league/replay_store.gd` | A replay is the match setup and the final checksum; loading one re-simulates and compares | `RoninReplay` + `RoninReplayVerifier` | The verifier stops at the first divergent tick and can spread the check over frames. |
| `src/sim/match_sim.gd` pairwise robot loops | O(n²) separation between robots | `RoninGrid` | **Not worth it at the arena's robot counts.** A grid pays off at hundreds of entities, not at a handful. |

## ronin-empires (grand strategy)

| Game code | What it does | Ronin Sim | Notes |
|---|---|---|---|
| `src/game/game_session.gd` | Accumulator of months, capped at 24 months per frame, with a budget loop | `RoninClock` | The same catch-up cap, plus an optional CPU budget, `time_scale` for the game speeds, and `paused`. |
| `src/sim/min_heap.gd` (`MinHeap`) | Float key and int value heap with a value tie-break, used by the shortest-path search in `src/sim/world.gd` | (none) | **No direct replacement.** `RoninEventQueue` orders by tick, priority and insertion, and is meant for scheduled events, not path search. Keep `MinHeap`. |
| `src/sim/events.gd` | Yearly historical events (rulers, plagues, droughts, comets) | `RoninEventQueue`, `RoninRng.derive_named` | Worth it only if events start being scheduled ahead, for example a plague that spreads in three months. Named streams would keep, say, weather rolls independent of plague rolls. |

## ronin-factory (factory builder)

| Game code | What it does | Ronin Sim | Notes |
|---|---|---|---|
| `scripts/sim/world.gd` `step()` / `sync()` | Fixed simulation step and a sync to the view | `RoninClock` | Drives `step()` from `_process` with a catch-up cap, and interpolates the view by `alpha`. |
| `scripts/sim/save_io.gd` `state_hash()` | SHA-256 of the canonical JSON of the world | `RoninStateHash` | Hashing packed arrays directly avoids building the JSON string, and sections point at the subsystem that changed: belts, power, machines. |
| `scripts/sim/save_io.gd` | JSON saves | `RoninSnapshot` | As for genesis, this needs a format migration. |

## ronin-startup-wars (company management)

| Game code | What it does | Ronin Sim | Notes |
|---|---|---|---|
| `src/game/main.gd` `_accum` | Accumulates frame time and advances one week once a speed-dependent threshold is reached | `RoninClock` (`ticks_per_second` per speed, or `time_scale`) | A small win: the game advances one week at a time and has little to catch up. |
| `src/sim/save_codec.gd` | Versioned JSON save files | `RoninSnapshot` | Optional. A checksum would come for free. The game's saves are readable JSON by design, which a binary snapshot would give up. |

## Summary

| Module | Games that could use it now |
|---|---|
| `RoninClock` | genesis, empires, factory, startup-wars |
| `RoninStateHash` + `RoninReplay` | agent-arena (replays), genesis and factory (checksums) |
| `RoninRng` | agent-arena, genesis |
| `RoninEntities` | genesis |
| `RoninGrid` | genesis (nearest and radius scans) |
| `RoninSnapshot` | genesis, factory, startup-wars, if they accept a save-format migration |
| `RoninEventQueue` | none today; empires if it starts scheduling events ahead |

The cheapest first step for any of these games is the clock: it changes no saved data. Switching the RNG or
the save format breaks existing replays and saves, so it belongs in a release that already migrates saves.
