# Examples

Each example is a short script that runs from the repository root. The first four are headless `SceneTree`
scripts that print what they do and exit with code 0. The fifth is a scene. Run
`"$GODOT" --headless --path . --import` once after cloning, so the `Ronin*` class names are registered.

| # | File | Shows | Command |
|---|---|---|---|
| 1 | `fixed_tick_loop.gd` | `RoninClock` turning uneven frame times, including a 50 ms hitch and a 400 ms stall, into whole 20 Hz ticks. It shows the catch-up cap and the dropped backlog. | `"$GODOT" --headless --path . -s res://examples/fixed_tick_loop.gd` |
| 2 | `entities_and_grid.gd` | `RoninEntities` columns, despawn by swap-remove, generational ids, slot reuse, and `RoninGrid` radius and k-nearest queries checked against brute force | `"$GODOT" --headless --path . -s res://examples/entities_and_grid.gd` |
| 3 | `replay_and_desync.gd` | A small simulation written the Ronin Sim way. It records a replay, verifies it, locates a code change at its first divergent tick and section, refuses damaged bytes, and continues from a snapshot | `"$GODOT" --headless --path . -s res://examples/replay_and_desync.gd` |
| 4 | `event_queue.gd` | `RoninEventQueue` order (tick, then priority, then insertion), cancellation with stale handles, and a snapshot halfway through that replays the rest identically | `"$GODOT" --headless --path . -s res://examples/event_queue.gd` |
| 5 | `minimal/minimal.tscn` | The smallest in-game loop: 800 dots in a `RoninEntities` table stepped at 30 Hz by `RoninClock`, drawn interpolated by `alpha`. Click to push them. | `"$GODOT" --path . res://examples/minimal/minimal.tscn` |

## Output seen on 2026-12-25

These are real runs with Godot 4.5.1 on Windows 11, abridged.

**1. fixed_tick_loop.gd.** The frames were `[16, 17, 16, 50, 16, 400, 16, 16, 16]` ms. The ticks per frame were
`[0, 0, 0, 1, 1, 4, 0, 0, 1]`, so the 400 ms stall ran 4 ticks, the catch-up cap, and 0.20 s of it was
dropped. In total 7 ticks, 0.35 s of simulated time in 0.563 s of frames.

**2. entities_and_grid.gd.** It spawned 2,000 units. After the despawn, the victim is dead and the survivor moved
to index 10 (it was 1,999). The newcomer `10/2` reuses the slot of victim `10/1`, whose id stays dead. The radius
60 query found 59 units, and brute force agreed. It then printed the 5 nearest as slot and generation, and a
busiest cell of 7 units.

**3. replay_and_desync.gd**

```
hash sections: balls.ids, balls.pos, balls.vel, world
recorded 300 ticks, 6 with input, 14964 bytes
same code:    replay verified: 300 ticks, 300/300 checksums match, 7.4 ms
changed code: DESYNC at tick 181 in balls.vel (last good tick 180; expected 62a4f9d679bfc5bd, got 526ef748c4938d9a)
damaged bytes load: refused
continued from snapshot equals uninterrupted run: true (tick 200, 1e026c1a7383a088)
```

The checksums were identical in separate runs. If yours differ on another platform, please open an issue (see
[docs/DETERMINISM.md](../docs/DETERMINISM.md)).

**4. event_queue.gd.** It printed the events in their deterministic order. Cancelling a pending event returned
true and cancelling it again returned false. The queue restored from the halfway snapshot "processed the same
events in the same order: true".

**5. minimal.tscn.** A headless run with `--quit-after 90` loaded the scene and stepped it with no errors. The
review then ran it in a window and captured it at tick 740
([docs/screenshots/review-minimal-window.png](../docs/screenshots/review-minimal-window.png)). The click that
pushes the dots was not exercised. It is a deliberately bare example and uses the engine's fallback font for
its one line of text.
