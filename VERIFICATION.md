# Verification of Ronin Sim (T02)

| | |
|---|---|
| Date | 2026-12-25 |
| Reviewer | verify agent, wave 1, as performance and code quality reviewer. The reviewer did not build the project. |
| Reviewed | commit `529f9f8` (version 0.1.0, four commits on `master`, no remote) |
| Review commits | `46518b9`, `1d81d84`, `e5e2a37`, `767c269`, `b349dda`, then the documentation commit that adds this file |
| Verdict | **verified-with-issues** |

The builder's claims held up: a clean clone imports and passes its tests, the examples print what their
README says, the benchmark numbers are in the documented ranges, and all eleven screenshots are real captures
of the build. The review found and fixed one serious defect. `RoninLinkedGrid.move()` on an item that was not
in the grid corrupted the grid, and the next query never returned. It also fixed four smaller defects. The
review found one problem in the newcomer path: about half of the clean imports crashed the engine. That is
fixed too. The rest is open and of low severity, except one medium item: determinism across machines is still
unverified, as the project itself says.

## Environment

* Windows 11 Pro 10.0.26300, AMD Ryzen 9 7900X (24 hardware threads), NVIDIA GeForce RTX 5070 Ti (OpenGL 3.3,
  driver 621.40, Compatibility renderer). `mem-guard` reported 28,269 to 29,003 MB available before each heavy
  step. The machine was shared with other agents' jobs throughout.
* Godot 4.5.1.stable.official.f62fdbde1 from `ronin-apps/tools/godot-4.5.1`: the `_console` build for
  headless runs and the plain build for one window. Export templates are not installed, so no export was
  attempted and no release build exists.
* Git Bash with git 2.46.2, Node v24.21.0 for `tools/termshot.mjs`, Windows PowerShell 5.1 for
  `tools/winshot.ps1`.
* `$GODOT` comes from `tools/env.sh`. A "clean export" below means `git archive <commit> | tar -x -C scratch/<dir>`:
  a fresh copy with no `.godot/` folder, which is what a newcomer gets from a clone. `scratch/` is git-ignored
  and holds a `.gdignore`. It was deleted at the end of the review.

## What was run, and what happened

### 1. A newcomer on 0.1.0 (`529f9f8`, clean export)

| Command | Result |
|---|---|
| `"$GODOT" --headless --path . -s res://tests/run_tests.gd` before any import | exit 1. All 9 suites "could not load" (0 passed, 9 failed), because the class names are not registered yet. The README says to import first, and the runner fails loudly, as it should. |
| `"$GODOT" --headless --path . --import` | exit 0, no errors, about 4 s. Section 4 shows that this was luck: later clean imports crashed in about half of the runs. |
| `"$GODOT" --headless --path . -s res://tests/run_tests.gd` | **63 passed, 0 failed, 0 skipped**, exit 0 (2,296 ms). This matches the claim. |
| `-s res://examples/fixed_tick_loop.gd` | exit 0. Ticks per frame `[0, 0, 0, 1, 1, 4, 0, 0, 1]`, 7 ticks, 0.20 s dropped, as `examples/README.md` says. |
| `-s res://examples/entities_and_grid.gd` | exit 0. 59 units in radius 60, and brute force agrees. Slot reuse `10/2` after `10/1`, as documented. |
| `-s res://examples/replay_and_desync.gd` | exit 0. The output is identical to the README: DESYNC at tick 181 in `balls.vel` (`62a4f9d679bfc5bd` against `526ef748c4938d9a`), damaged bytes refused, tick 200 `1e026c1a7383a088`. |
| `-s res://examples/event_queue.gd` | exit 0. "cancel the explosion: true; cancel it twice: false"; the restored queue "processed the same events in the same order: true". |
| `-s res://benchmarks/run_benchmarks.gd` (run E, 09:44) | exit 0, 14.9 s. Every row is within or better than the builder's four runs. Section 6 has the numbers. Deterministic outputs match exactly: snapshot sizes 321,008 and 1,281,008 bytes, cell changes 612 / 2,344 / 954 / 99 / 6,323, replay size 86,450 bytes. |

### 2. Defects found on 0.1.0

A probe script (`scratch/fresh/review_probe.gd`, not kept) fed the library invalid and unusual input. Its first
version hung until the 120 s timeout (exit 124). The cause was the first defect below. The probe was then
rewritten to walk the grid's lists with a step limit.

| Severity | Defect on 0.1.0 | How it showed |
|---|---|---|
| high | `RoninLinkedGrid.move()` on an item that was never inserted, or was removed, unlinked it through stale or zero links | `_counts[-1]` was decremented and item 0 linked to itself (`_next[0] = 0`). The next `query_radius` on that cell looped forever. |
| medium | `RoninEntities.read_from` accepted a column stored with another type | It returned OK, and the column came back as zeros (`hp` read `[0, 0, 0]`). A column that changes type between versions is silently wiped. |
| low | `RoninEntities.read_from` accepted a free slot with generation 0 | The next `spawn()` returned id 0, which is `INVALID`. |
| low | `RoninEventQueue.read_from` accepted slot state 3 in the heap | `size()` went to -1. |
| low | `RoninClock.consume(NAN)` or `consume(INF)` | The accumulator stayed NaN, and every later call returned INT64_MIN. |
| low | `RoninSnapshot.write_file` deleted the old file before renaming the new one over it | This left a moment with no snapshot on disk. The 0.1.0 changelog and manifest called the writes "atomic". `DirAccess.rename_absolute` over an existing file returned OK and replaced it on this machine, so deleting first was not needed. |
| low (docs) | `range_float` and `fill_floats` documented [lo, hi) | Rounding to a 32-bit float gives exactly `hi` for any draw from 0xFFFFFF80 up, about 1 in 2^25 for [0, 1). |

The regression tests written for these (section 3) were first run against the 0.1.0 code: **62 passed, 5
failed**, exit 1. The five failures were the four new tests and the extended one, as expected.

### 3. The fixes, checked

| Command | Result |
|---|---|
| Main folder, `--import` after the fixes | exit 0, no errors or warnings |
| Main folder, tests after `e5e2a37` | 67 passed, 0 failed, exit 0 |
| The four examples on the fixed code | all exit 0. The replay example printed the same checksums as before. `fixed_tick_loop` output is byte-identical to 0.1.0 (`diff`), so the clock change alters nothing for normal frame times. |
| Minimal scene, `--headless --quit-after 90 res://examples/minimal/minimal.tscn` | exit 0, no errors or warnings |
| Main folder, tests after `b349dda` | **68 passed, 0 failed**, exit 0 (2,327 ms) |
| Mutation check of the new grid test | Two deliberate bugs in the inline cell index: clamping at `cols` instead of `cols - 1`, and no clamp at 0. Both made `test_linked_grid_move_agrees_with_update_all` fail, exit 1. The first version of that test hung on the first mutant (exit 124 after 300 s), because it queried a corrupted grid. The test now checks the lists before it queries. |
| Clean export of `b349dda`: `--import` | exit 0, all 6 import products present |
| Clean export of `b349dda`: tests | **68 passed, 0 failed, 0 skipped**, exit 0 (2,338 ms) |
| Clean export of `b349dda`: the four examples and the minimal scene | all exit 0 with 0 error lines. The output matches `examples/README.md` (replay `7.4 ms`, the same three checksums). |

### 4. The import crash (found during the review, fixed in `767c269`)

The review's second clean export crashed during `--import` with a segmentation fault (exit 139). Repeated clean
imports gave these counts:

| Configuration | Clean imports | exit 0, all imported | exit 139 during the font import | exit 139 after a complete import | Other |
|---|---:|---:|---:|---:|---|
| 0.1.0 (`529f9f8`), threaded import (as shipped) | 10 | 5 | 3 | 1 | 1 exit 127 after a complete import |
| review fixes (`e5e2a37`), threaded import | 18 | 9 | 7 | 2 | |
| only the two fonts and a `project.godot` | 3 | 2 | 1 | | |
| an empty project | 3 | 3 | | | |
| `editor/import/use_multiple_threads=false` | 21 | 21 | | | |

* In the commonest failure, both fonts were left as `.fontdata*.tmp` files, with no `uid_cache.bin`. The class
  cache was already written, so **the tests still passed**. But the demo then failed to start. A headless run
  printed `Cannot open file '...JetBrainsMono-Bold.ttf-....fontdata'` and `Failed to compile depended scripts`,
  and then 10 lines of `Nonexistent function 'capture_prev' in base 'Nil'`. The demo's palette script
  (`demo/palette.gd`) preloads both fonts, so a missing font stops every script that uses it from compiling.
* Another threaded import in the same broken folder crashed again. An import on one thread repaired it: exit 0,
  all 6 products.
* Three crashes came after a complete import and printed Godot's crash handler, but without symbols, because
  the official build has no debug information. The engine bug was not investigated further.
* The fix is the project setting above. Two crashes in one configuration that never crashes on one thread
  point at the parallel font import. That fits the evidence, but it is not proof. The setting belongs to the
  demo project only, so games that copy `addons/ronin_sim/` are not affected (D21 in `docs/DECISIONS.md`).
  It was tested on Windows only.
* The CI workflow imports and then fails on a non-zero exit. It would have been flaky in the same way, if the
  crash also happens on Linux, which was not tested.

### 5. Windowed runs (one Godot window at a time, `mem-guard.sh 3` before each)

| Command | Result |
|---|---|
| `"$GODOT" --path . --resolution 1600x900 -- --ronin-shots=".../ronin-sim/scratch/tour"` at `e5e2a37` | The tour ran by itself and exited 0 after 30 s with 8 frames. Its log: tick 336 at 180 fps; `replay verified: 444 ticks, 444/444 checksums match, 2052.9 ms`; `DESYNC at tick 269 in agents.vel (last good tick 268)`; 40,000 agents at 14.52 ms per tick and 138 fps; the snapshot restored in 3.5 ms. The MATCH and DESYNC claims reproduce. The tick differs from the builder's 266, as the screenshot README says it will. |
| `Start-Process` of the plain Godot build with `--path . res://examples/minimal/minimal.tscn`, process id 50612; `winshot.ps1 -ProcessId 50612`; `Stop-Process -Id 50612` | A window titled "Ronin Sim (DEBUG)", captured at tick 740 (alpha 0.95), 800 dots moving inside the 720 x 520 field, then stopped by its id. This is the first capture of the scene. No click was sent, so the push is still unexercised. |
| `node tools/termshot.mjs ... -- '"$GODOT" --headless --path . -s res://tests/run_tests.gd'` | 68 passed, 0 failed, exit 0 |

The tour presses F5, which overwrote the demo's own `user://swarm_study.rsim` (section 9).

### 6. Performance

The review ran three full benchmarks, each in a clean export: E (0.1.0, 09:44), F (fixes with the `move()`
guard, 10:17) and G (final code, 10:31). All exited 0, in 14.9, 15.2 and 14.7 s. The table is in
[docs/BENCHMARKS.md, "Review runs"](docs/BENCHMARKS.md#review-runs-2026-12-25). Run D stays the reference.

* Run E reproduced the builder's figures. The 10,000-agent tick took 4.04 ms median and 4.34 ms p95, against
  4.04 ms in run D. At 40,000 agents it took 12.69 ms (13.45 in D). The rows that vary most between runs in
  the builder's spread table came out at the fast end of their ranges or above them, for example radius-16 at
  451,365 queries/s and spawn at 305 ns.
* The guard added to `move()` cost 10 to 15% (F against E). An A/B script ran all variants in one process,
  with 15 samples of 10,000 calls and the order rotated each sample. Its medians: for points that jitter by
  ±1 unit, 4.12 ms for 0.1.0, 4.73 ms with the guard, and 3.09 ms with the guard and the inline cell index.
  For teleports, 8.02, 8.68 and 7.12 ms. Every variant gave identical cell lists and counts. Run G confirms
  this in the real harness: `move()` on all 10,000 jittering points took 3.08 ms (E 4.02), and at 40,000,
  12.79 ms (E 16.26).
* Hot spots reviewed and left as they are: the rebuild grid's counting sort, `update_all`, the event heap,
  `hash_u32` and `fill_floats` are already inlined, as the optimisation log describes. Small costs that remain:
  `RoninLinkedGrid.count_radius` allocates an array per call, and `RoninSnapshot.from_bytes` copies the
  payload with `slice()`. Both are open as low.
* Memory use was not measured by the builder or by the review.

### 7. Screenshots

Every PNG was opened and looked at.

| File | Real capture | Matches its caption | Notes |
|---|---|---|---|
| `01-swarm-10k.png` | yes | yes: tick 335, 4.64 ms per tick, 179 fps | |
| `02-probe-knn.png` | yes | yes: ring of radius 90, 24 nearest lines | |
| `03-shock-events.png` | yes | yes: `SHOCK T-7` at tick 376 | The HUD's events line uses "%d shocks", so a count of one reads "1 shocks". |
| `04-replay-match.png` | yes | yes: MATCH, 438 / 438, 2.01 s | |
| `05-desync-located.png` | yes | yes: DESYNC, tick 266, `agents.vel` | |
| `06-density-contours.png` | yes | yes | |
| `07-stress-40k.png` | yes | yes: 40,000 agents, 14.64 ms, 136 fps, 1,370 in r 90 | The probe ring is not clipped, and it crosses the field frame. |
| `08-snapshot-restored.png` | yes | yes: restored tick 376 in 3.5 ms | The HUD still shows "DESYNC, first divergent tick 266" under a recording that now starts at 376: a stale verdict. |
| `09-tests-termshot.png` | yes | yes: 63 passed, exit 0 | This is the 0.1.0 suite; the caption now says so. |
| `10-replay-example-termshot.png` | yes | yes | |
| `11-benchmarks-quick-termshot.png` | yes | yes: 2.1 s, exit 0 | |
| `review-replay-match.png` (new) | yes | MATCH, 444 / 444, 2.05 s | review tour at `e5e2a37` |
| `review-desync-located.png` (new) | yes | DESYNC, tick 269, `agents.vel` | review tour at `e5e2a37` |
| `review-minimal-window.png` (new) | yes | example 5 at tick 740 | first capture of this scene |
| `review-tests-termshot.png` (new) | yes | 68 passed, 0 failed, exit 0 | |

None was blank, black, half-loaded or a mock-up. The review captures and their exact commands are listed in
[docs/screenshots/README.md](docs/screenshots/README.md).

## Review of the code and the package

* **Code quality.** The library is small, typed throughout, and consistent in naming and layout. The doc
  comments say what the code does, and the decision log explains the trade-offs. The tests are real property
  tests against brute force and reference sequences, plus fuzzing of the snapshot parser. The weak spots were
  the edges: restore validation and calls on items that are not present. Section 2 has the details. One
  pattern remains: nine checks use `assert()` and vanish in release builds. They guard against a duplicate
  column, a duplicate or empty section name, replay inputs and checksums recorded out of order, a wrong
  section count, a hash fed after its digest, and empty grid bounds.
* **Architecture.** Thirteen independent `RefCounted` classes with no globals and no engine singletons in the
  step. Determinism is a matter of discipline, and `docs/DETERMINISM.md` documents it clearly. The demo keeps
  presentation out of the simulated state and feeds input only as recorded commands, so the replay claims are
  tested against the real demo simulation, not a toy.
* **Security.** No `OS.execute`, no network, no `bytes_to_var`, no `load()` of paths from data. Files are touched
  only by `write_file` and `read_file` and by the demo's `user://` path. The snapshot parser checks every length
  against the buffer and survived every byte flip, truncation and random input in the tests. MD5 is documented
  as a check against accidents, not tampering. Reading the code shows two gaps that no test exercises. A crafted
  snapshot with a valid checksum can still restore an event heap out of order. A crafted replay can still
  carry offsets that do not increase. Both are open as low.
* **Dependencies and licences.** The library has none. The demo bundles JetBrains Mono 2.305 under the SIL OFL
  1.1. The version and licence were read from the font files' name tables and match
  `THIRD_PARTY_NOTICES.md`. The project is MIT.
* **Open-source files.** README, LICENSE, CHANGELOG, CONTRIBUTING, CODE_OF_CONDUCT, SECURITY, ROADMAP,
  THIRD_PARTY_NOTICES, ARCHITECTURE, issue and pull request templates, and a CI workflow are all present. The
  workflow says plainly that it has never run. There is no `plugin.cfg`, which is deliberate (D3): the classes
  need no editor plugin.
* **Claims not checked.** The comparison with other addons in the README and the manifest (GECS, netfox and the
  rest) needs web research, which the review did not do. `docs/ADOPTION.md` was spot-checked against the
  studio's games: the accumulators, generators and checksums it names are there.

## Design

The demo meets a high bar. It uses one bone-on-ink palette and JetBrains Mono for the HUD with a clear type
scale, and draws motion streaks over contour lines. The replay verdict is an inverted block that reads at a
glance. The HUD's numbers are real counters, not decoration. Small flaws, all open as low:

* "1 shocks": the events line does not handle the singular.
* A stale verdict. After F9, or when the recording rolls over, the replay block keeps the verdict of the
  previous recording (capture 08). The suggested fix is to clear `verify_report` in `_start_recording()`. It
  was not applied, because it would change what capture 08 shows.
* The probe ring is not clipped to the field (captures 07 and 08).
* There is an empty band between the replay block and the key legend.
* The minimal example is bare by design. It uses the fallback font and a fixed 720 x 520 field in the top
  left of the 1600 x 900 window.

## Fixes made by the review

| Commit | Change |
|---|---|
| `46518b9` | `RoninLinkedGrid.move()` inserts an absent item instead of corrupting the lists. `insert()` and `move()` refuse negative items with `push_error` instead of an assert. New test `test_linked_grid_move_of_absent_item_inserts_it`. |
| `1d81d84` | `RoninEntities.read_from` refuses mistyped columns and free slots of generation 0. `RoninEventQueue.read_from` refuses unknown slot states. New tests `test_restore_refuses_a_column_of_another_type` and `test_restore_rejects_unknown_event_state`; `test_restore_rejects_inconsistent_data` extended. |
| `e5e2a37` | `RoninClock.consume()` ignores frame times that are not positive and finite (new test `test_bad_frame_times_are_ignored`). `write_file` renames first. The rounding of `range_float` and `fill_floats` is documented, and so is the fused multiply-add caveat of `Vector2.length()` in `docs/DETERMINISM.md`. |
| `767c269` | `project.godot` imports on one thread, which fixes the import crash in section 4. |
| `b349dda` | `RoninLinkedGrid.move()` computes its cell inline, which is faster than 0.1.0 even with the guard. New test `test_linked_grid_move_agrees_with_update_all`. |
| documentation commit | `VERIFICATION.md`; the manifest, STATUS, CHANGELOG, API, BENCHMARKS, DECISIONS (D21 to D26), README, the examples and screenshots READMEs; the four review captures; `tests/last-run.txt` (68 passed). |

## Open issues

| Severity | Issue |
|---|---|
| medium | Determinism across machines, operating systems and CPUs is unverified. Only one Windows machine and one Godot binary were used. This is the project's core promise, and its documents state the limit honestly. |
| low | Nine checks use `assert()` and vanish in release builds (listed under code quality). A release build accepts those mistakes silently. |
| low | A crafted snapshot or replay with a valid checksum can restore an event heap out of order or replay offsets that do not increase. This was found by reading the code and was not exercised. |
| low | `RoninRng.next_int(bound)` is documented for bound in [1, 2^32] but does not check it. A larger bound returns values below 2^32 only, and a bound of 0 or less returns 0. |
| low | `RoninLinkedGrid.update_all(points, n)` leaves items n and above in the grid. It does not remove them. |
| low | `RoninLinkedGrid.count_radius` allocates an array per call, and `RoninSnapshot.from_bytes` copies the payload. Both are small costs. |
| low | Demo HUD: the stale replay verdict after F9 or a rollover, "1 shocks", and the probe ring not clipped to the field. |
| low | `write_file` replacing an existing file by rename, and the one-thread import fix, were checked on Windows only. |
| low | `.github/workflows/ci.yml` has never run, and its Linux steps are untested. |
| low | The minimal example's click is not exercised, and memory use is not measured. |

## Side effects outside the project folder

Godot writes to `%APPDATA%\Godot\app_userdata\Ronin Sim` for every run: logs and the shader cache. The test
suite creates `ronin_sim_test` there and removes its file afterwards, but leaves the empty folder. The capture
tour's F5 overwrote the demo's own `swarm_study.rsim` there, which the builder's tour had created. The review's
throwaway font-only and empty projects were given the same project name, with file logging off, so that they
created no new folder. Nothing else outside the project folder was written, and nothing outside it was
deleted.

## Processes

Every Godot process the review started ended by itself or was stopped by its own process id: the windowed tour
exited by itself, and the minimal window was stopped with `Stop-Process -Id 50612`. Two headless runs that hung
were ended by their `timeout`: the first probe and the first mutant test run. One background shell task, a
failed attempt to patch a scratch file through Python, was stopped. No Godot process was running at the end.

## Wave 2 fixes (2026-12-25)

Fix agent, wave 2 (roles: Godot engineer, build engineer). Starting commit `fcf6099`; the changes are
commit `99586ec`, and this record is the commit after it.

### What changed

- README: the user commands read plain `godot` (the Godot 4.5.1 executable) instead of the build
  machine's `"$GODOT"`; the import stays the first step. The manifest's install, launch and test
  commands likewise.
- `.gitignore`: `.godot-home/` (the workspace's isolation helper keeps Godot's settings, caches and
  `user://` there) and `/.wave2/` (scratch of the import trials).
- `tests/import_trials.sh` (new): repeats the first headless import on fresh clones, each with a new
  Godot home of its own, and reports crashes and incomplete imports. CONTRIBUTING: a section on the
  isolation helper and the trials script.

The project already imported on one thread (the review's fix, D21). Wave 2 checked that fix on fresh
clones as committed.

### The first-import crash, measured

Each run: `git clone` of the repository at `fcf6099` into `.wave2/import-trials/<condition>/<NN>/clone`; a
new Godot home (APPDATA, LOCALAPPDATA and the XDG folders pointed into the run's own folder, so no
editor settings or caches carry over); the clone's `project.godot` as committed; then `"$GODOT" --headless --path . --import` with a 300 s limit. "Used home": the new home
is first filled with a copy of a home after one import (Godot's `editor_settings-4.5.tres`,
`debug.keystore` and the 3,033,680-byte `editor_doc_cache-4.5.res`), which stands for a machine where
Godot has run before; the wave-1 reviews tied the crash to that cache. Six runs per condition, run
by `tests/import_trials.sh` from one batch that took the six projects of this kind in turn, one run of
each condition at a time (2026-12-25, 12:06 to 12:24 UTC).

| Condition | Runs | Crashed | Import incomplete | Seconds, mean (range) |
|---|---|---|---|---|
| as committed (one thread), empty home | 6 | 0 | 0 | 4.6 (4.2 to 5.1) |
| as committed (one thread), used home | 6 | **0** | 0 | 3.7 (3.4 to 4.2) |

Across the eight wave-1 projects: Startup Wars and Agent Arena ran 12 imports per condition, the
other six 6; in the five projects that imported on Godot's default threads, 14 of 42 threaded imports
with a used home crashed (5, 5, 1, 1 and 2) and none of the 42 with an empty home; none of the 120
one-thread imports in all eight projects crashed. The one-thread setting cost no measurable time.

### Commands and results

| Command | Result |
|---|---|
| `bash tests/import_trials.sh 1 <condition>/<NN> --rev=fcf6099 [--seed-home=<used home>]`, 12 runs | the table above; one line per run in `docs/import-trials-2026-12-25.txt` |
| fresh clone of `99586ec`, empty Godot home: `bash "$GODOT_ISO" --headless --path . --import` | exit 0, 4.6 s, no error lines |
| the same clone: `bash "$GODOT_ISO" --headless --path . -s res://tests/run_tests.gd` | **68 passed, 0 failed, 0 skipped**, exit 0 |
| the same clone: `bash "$GODOT_ISO" --headless --path . --quit-after 600` (the demo, headless) | exit 0, no error lines |
| working copy: `bash "$GODOT_ISO" --headless --path . -s res://tests/run_tests.gd` (writes `tests/last-run.txt`) | **68 passed, 0 failed, 0 skipped in 2,422 ms**, exit 0 |

`$GODOT_ISO` is the workspace's isolation helper (see CONTRIBUTING); with plain `godot` these are the
README's commands. The trials script printed Godot's version with `"$GODOT" --version` before it pointed `APPDATA` and
`LOCALAPPDATA` at a run's own home; a check with both pointed at empty folders showed that
`--version` writes nothing there, and the script now runs that call with a home of its own too.

### Release folder

`builds/ronin-sim/` did not exist. It now holds two archives of the final commit:
`ronin-sim-addon.zip` (the `addons/ronin_sim/` folder, to unzip into a project's root) and
`ronin-sim-source.zip` (the whole repository), with LICENSE and THIRD_PARTY_NOTICES.md beside them,
`SHA256SUMS.txt` and `BUILD.txt`. No export: templates are not installed.

### Still open

- The open issues above are unchanged; determinism across machines is still the main one.

### Processes

The import trials ran Godot itself, headless and one at a time, with `APPDATA`, `LOCALAPPDATA` and
the XDG folders pointed into each run's own folder under `.wave2/import-trials/` (what the isolation
helper does, with a new home for every run); each batch also printed the version with
`"$GODOT" --version`, which writes nothing (see above). The trials script now makes every call through
the helper when `$GODOT_ISO` is set. Every other Godot process of these fixes ran through the
isolation helper, headless or in a window, one at a time. The batches were background shell jobs that ended by
themselves; none was left running. One stray call of `python` (the Windows Store stub, which waits for
input) hung in a background task and was stopped by its task id. No process this agent did not start
was touched.

## Wave 2 fix verification (independent verifier, 2026-12-25)

An agent that did not write the fixes (roles: software QA engineer, defensive security reviewer,
release engineer) checked the wave-2 changes on 2026-12-25, 13:35 to 15:30 UTC, at commit `2321624`
(`git log fcf6099..2321624`: `99586ec` the change (README commands, `.gitignore`, trials script), `cad0285` and `2321624` the records). Scratch went to the git-ignored `.wave2/verify/` and was deleted
afterwards. Every Godot run went through the isolation helper (`$GODOT_ISO`), one at a time, headless except where a window is named; no Godot process of this run was left.

**Verdict: verified.** The suites pass from the working copy and from the release archive, and the archives are the final commit. Nothing found that the wave-2 record overstates.

### Tests

| Command | Result |
| --- | --- |
| working copy: `bash "$GODOT_ISO" --headless --path . --import`, then `bash "$GODOT_ISO" --headless --path . -s res://tests/run_tests.gd` (output in `tests/last-run.txt`) | import exit 0 in 4767 ms, no error lines; tests exit 0: **68 passed, 0 failed, 0 skipped, 4.2 s** |
| `builds/ronin-sim/ronin-sim-source.zip` unzipped into an empty scratch folder (141 files), then the same two commands there with a new, empty Godot home | import exit 0 in 12,581 ms, no error lines; tests exit 0: **68 passed, 0 failed, 0 skipped, 3.8 s** |
| `builds/ronin-sim/ronin-sim-addon.zip` unzipped into an empty Godot project (a two-line `project.godot`; 28 files), then `--headless --import` with a new home | exit 0, no error lines, 13 global script classes registered; `addons/ronin_sim/LICENSE.md` is inside it |

The counts are the ones the fix agent recorded.

The wave-2 changes here are documentation and tooling (the README and manifest commands read plain
`godot`, `.gitignore`, the trials script); the project already imported on one thread. The commands
were followed as written: import first, then the tests, from the working copy and from the unpacked
source archive, and the addon archive was imported into an empty project (above).

### Release files (`../../builds/ronin-sim/`)

| Check | Result |
| --- | --- |
| `sha256sum -c SHA256SUMS.txt` | every file OK |
| built from the latest commit | `BUILD.txt` names `2321624`, the final commit (committed at 13:18 UTC; the archives' entries carry that commit time). `git archive --format=zip --prefix=ronin-sim/ HEAD` and `git archive --format=zip HEAD addons/<addon folder>`, made again, give archives byte-identical to the ones in `builds/` |
| licence files | `LICENSE` and `THIRD_PARTY_NOTICES.md` inside the source archive, and beside both archives (equal to the repository's) |

### This record

The verifier's own changes (this section, `tests/last-run.txt`, the manifest and the files named
above) are committed in one commit on top of `2321624`. It changes records only, no product code,
test or asset (a script it adds is one of the verifier's probes, kept beside its output), so the
release files stay those of `2321624`, which this section checked; the source archive in `builds/`
is `git archive` of `2321624` and so does not contain this section, and the addon archive holds only
the addon folder, which this commit does not touch. No release file was made again: a verifier does
not change release files.

## Wave 3 improvements (2026-12-26)

Hygiene agent of wave 3 (roles: Godot engineer, release engineer, licence compliance engineer, developer
experience engineer). Starting commit `86e1bd7` (0.1.0 with the review and wave-2 fixes); the result is
release 0.2.0. The work ran in three sessions on 2026-12-25 and 2026-12-26. The first two were cut off before
they committed; the third read their uncommitted changes line by line (the heap check against the sift order,
the insertion counter's post-increment, the wide `next_int` arithmetic, the replay offset checks, the inline
`count_radius` against `query_radius`), ran everything again and kept them. Every Godot run went through the
isolation helper (`$GODOT_ISO`) and every windowed run through the GPU slot, with `TMP`, `TEMP` and `TMPDIR`
in the git-ignored scratch folder `.wave3/`, which is deleted at the end.

Saves, snapshots, replays and checksums made by 0.1.0 stay valid: neither format changed.

### What changed, and why

| Change | Why | Test |
|---|---|---|
| `addons/ronin_sim/THIRD_PARTY_NOTICES.md` beside the addon's `LICENSE.md` (kept under that name, decision D34) | a game that copies only the addon folder keeps the licence and the notices; the addon archive holds both | package check, "Release files" below |
| The nine `assert()` argument checks are refusals with `push_error` in every build: duplicate column; duplicate, empty or over-long snapshot section name; replay inputs or checksums out of order; wrong checksum section count; adds after `digest()`; empty grid bounds or cell (one-cell fallback) | open low of the review: release builds strip asserts and went on with bad data | 5 tests; in a release export of 0.1.0 all 5 fail (below) |
| `RoninEventQueue.read_from` rejects a heap out of order or an insertion counter not above every queued event's; an empty queue saved without the counter still loads (decision D39) | open low: a crafted file with a valid checksum passed the structural checks | `test_restore_rejects_a_heap_out_of_order`, `test_restore_without_the_counter_section` |
| `RoninReplay.from_bytes` rejects input offsets that do not start at 0 or go back, and ticks that do not increase | the same open low, for replays | `test_crafted_replay_with_ticks_or_offsets_out_of_order_is_rejected` |
| `RoninRng.next_int` above 2^32 takes two draws and covers the whole range | open low: such bounds only returned values below 2^32 | `test_next_int_above_two_to_the_32` |
| `RoninLinkedGrid.update_all(points, n)` removes items `n` and above; `count_radius` counts without an array; `RoninSnapshot.from_bytes` keeps one payload copy | open lows of the review | `test_linked_grid_update_all_drops_items_past_n`, a `count_radius` equivalence test, measurements below |
| Demo: the previous verdict is cleared when a recording starts; "1 shock", "1 gust"; probe ring and shock waves drawn inside the field's clip | open low (capture 08 of 0.1.0) | 3 tests in `tests/test_demo.gd`; captures 03, 08 and 12 |
| Example 5 pushes on a left click only, from the click's position | open low: the click was never exercised; the handler pushed on any pressed button, the wheel included, from the viewport's mouse position | `test_minimal_example_pushes_on_a_left_click_at_its_position` |
| The runner starts on the first frame (so the demo's scenes get `_ready`); `expect_error()` for the refusals | needed by the tests above | |
| `tests/run_tests.gd` and `benchmarks/run_benchmarks.gd` write their reports only outside an exported build | found in this pass: in a release export `res://` writes land in the working folder, so a run from the repository folder replaced `tests/last-run.txt` | before and after below |
| `export_presets.cfg` committed; `.gitignore` gains `/.wave3/` | `tools/godot-export.sh` needs the preset | the release runs below |
| `addons/ronin_sim/README.md` 0.2.0; CHANGELOG with "Migration from 0.1.0"; README, API, STATUS; `docs/ADOPTION.md` rewritten; decisions D30 to D40; `benchmarks/measure_wave3.gd`; captures 01 to 08, 12 and 13 | the games of wave 3 follow the guide literally, so its claims were checked against their code (read only, at the commits named in it) | captures opened and checked |

The changes of behaviour (refusals instead of asserts, `next_int` above 2^32, `update_all`) are in CHANGELOG
"Migration from 0.1.0". No public name was removed.

### Commands and results

| Command | Result |
|---|---|
| The final tests against the 0.1.0 library (scratch copy of `86e1bd7` with the new tests, demo and examples), debug editor binary | **74 passed, 9 failed**: the nine library tests of the table above. The duplicate-column refusal passes there, because the debug assert stops the call |
| The same against 0.1.0 in a release export (first session, 00:30, before the counter test existed) | **69 passed, 9 failed**: 9 of the 10 new library tests failed, the duplicate column among them; the `count_radius` test, a guard for the rewrite, passed |
| Working copy, 02:19: `bash "$GODOT_ISO" --headless --path . --import`, then the suite through `termshot` (capture 13) | import exit 0, no error lines; **83 passed, 0 failed, 0 skipped** in 6,249 ms |
| Release export, 02:33: `bash "$RONIN_ROOT/tools/godot-export.sh" . "Windows Desktop" .wave3/export/final/RoninSim.exe release`, then `GODOT=<that exe> RONIN_GODOT_HOME=<scratch> bash "$GODOT_ISO" --headless -s res://tests/run_tests.gd` from the repository folder | export exit 0 (pack 530,956 bytes); **83 passed, 0 failed, 0 skipped** in 5,339 ms. The run replaced `tests/last-run.txt` with its own report (the defect above) |
| Before the report fix, 02:36: the same exported build run from a scratch working folder that held files named like the reports, each containing the word `sentinel` (`tests/last-run.txt`, `tests/bench-last-run.txt`, `docs/benchmark-last-run.txt`, `benchmarks/results/quick.md` and `quick.json`), with the suite and then `benchmarks/run_benchmarks.gd -- --quick` | the run replaced `tests/last-run.txt`, `benchmarks/results/quick.md` and `quick.json` |
| After the report fix, 02:39: the suite in the editor binary again (it writes `tests/last-run.txt`), a new release export (pack 531,084 bytes), its suite run from the repository folder, then the scratch-folder run as before | editor: **83 passed, 0 failed, 0 skipped**; release export: **83 passed, 0 failed, 0 skipped**; `tests/last-run.txt` has the same SHA-256 before and after the release run (`12010cf3a43be83a`...); in the scratch folder every file still reads `sentinel` |
| Beyond Earth (scratch clone of `ronin-beyond-earth` at `95869d6`, which vendors Sim 0.1.x): `--import`, its `tests/run_tests.gd`, then the same with `addons/ronin_sim` replaced by 0.2.0 | with its own copy: 85 passed, 0 failed, 635 checks; with 0.2.0: import exit 0, no error lines, **85 passed, 0 failed, 635 checks** |
| Kingdoms (scratch clone at `2e3c75e`) with Sim and WorldKit 0.2.0 in place | **59 passed, 0 failed, 0 skipped**; its valleys unchanged for seven seeds (WorldKit's VERIFICATION.md) |
| `benchmarks/measure_wave3.gd` parts, 0.1.0 and 0.2.0 alternating, 02:2x | table below |

### Measurements

`benchmarks/measure_wave3.gd`, debug editor binary, one part per process, three rounds with 0.2.0 run first
and 0.1.0 (the same script in the scratch copy of `86e1bd7`) right after, on a machine busy with other builds:

| Part | 0.1.0 | 0.2.0 |
|---|---|---|
| `from_bytes` of a 16 MiB snapshot: peak static memory above the start | +64.0 MiB (each round) | +32.0 MiB (each round) |
| `from_bytes`, median of 5 parses | 61.6 / 68.8 / 52.5 ms | 52.3 / 28.1 / 29.2 ms |
| `count_radius`, 20,000 items, radius 40, median of 7 rounds of 2,000 | 43.1 / 48.7 / 39.2 µs | 34.3 / 35.8 / 34.4 µs |
| `next_int(1000)`, median of 5 rounds of 1,000,000 | 673 / 762 / 677 ns | 831 / 746 / 755 ns |
| `next_int(2^40)` | 650 / 792 / 673 ns (one draw, values below 2^32 only) | 1,561 / 1,524 / 1,665 ns (two draws, the whole range) |
| minimal example, static memory after `_ready` / after 300 ticks | +463.0 / +471.0 KiB | +464.1 / +472.2 KiB |

The two draws make `next_int` above 2^32 about twice as slow; below 2^32 the path is the same as 0.1.0's
apart from one comparison, and the differences there are within the machine's noise.

### Still open

| Severity | Issue |
|---|---|
| medium | Determinism across machines, operating systems and CPUs is unverified: one Windows machine and one Godot 4.5.1 binary (the editor build and a release export). Needs another machine or a CI runner, which only the user can provide (no remote is configured, by rule). |
| low | `write_file`'s rename-over and the one-thread import fix were checked on Windows only; the CI workflow has never run. |
| low | No release-build benchmark yet; the memory use of a running simulation is not measured. |
| low | `RoninRng.next_int(bound)` returns 0 for a bound of 1 or less instead of reporting an error (documented). |

### Processes and scratch

Every Godot process of this pass was a foreground or background job with a timeout that exited by itself; none
was left running. Two Godot processes seen on the machine belonged to another agent and were not touched. No
server was started and no port used. The scratch folder `.wave3/` (the copies of 0.1.0 and of Beyond Earth,
logs, exports and measurement files) is deleted at the end; every number above that came from it is copied
here.

### Release files (`../../builds/ronin-sim/`, 0.2.0)

| Check | Result |
|---|---|
| `sha256sum -c SHA256SUMS.txt` | every file OK |
| built from the final commit | `BUILD.txt` names `3ebb50e`, the wave-3 release commit; both `git archive` commands, run again into a scratch folder, give byte-identical archives |
| `ronin-sim-0.2.0-addon.zip` unzipped into an empty project (`config_version=5`, one-thread import), then `--import` with a new Godot home | exit 0, no error lines, 13 global classes registered; `addons/ronin_sim/` holds 29 files, `LICENSE.md` and `THIRD_PARTY_NOTICES.md` among them |
| `ronin-sim-0.2.0-source.zip` unzipped into an empty folder (149 files), then `--import` and the tests with a new Godot home | import exit 0, no error lines; tests exit 0: **83 passed, 0 failed, 0 skipped in 4,753 ms** |

SHA-256: `ronin-sim-0.2.0-addon.zip` `5e8210e078285a3bae0734a0482c96b486ab3e76b3e3fd19bcbe1ea72df086e7`, `ronin-sim-0.2.0-source.zip` `331b152a48ef7fe89156a6d4402ca9de085bb917edccfde8aaeed18ed342e866`.

This subsection and the manifest's build block are committed on top of `3ebb50e`. That commit changes records
only, so the release files stay those of `3ebb50e`: the source archive does not contain this subsection, and
the addon archive holds only `addons/ronin_sim/`, which the commit does not touch.
