# Screenshots

Every image here is a capture of the real program. Nothing is drawn, mocked or edited. Captures 01 to 08 and 12
come from one windowed run of the demo. The capture tour (`demo/capture_tour.gd`) drives it through real input
events, the same path a mouse and keyboard take, and saves each frame with RoninCapture
(`addons/ronin_capture/ronin_capture.gd`). Images 09 to 11 and 13 are terminal captures of real commands, made
with the studio's `termshot` tool. That tool runs the command and renders its actual output, exit code and
capture time.

Captures 01 to 08, 12 and 13 were made again on 2026-12-26 for 0.2.0 (wave 3), because the HUD's text and the
probe's drawing changed; 09 to 11 are from 2026-12-25. All with Godot 4.5.1 (official build) on Windows 11, and
each PNG was opened and checked after capture.

## Commands

The demo captures (01 to 08 and 12) were made from the project folder with one command. It needs a window, and
it quits by itself after the last shot. On the build machine every Godot run goes through the workspace's
isolation helper (settings, caches and `user://` stay in `.godot-home/`) and every windowed run through its GPU
slot:

```sh
source "$RONIN_ROOT/tools/env.sh"
bash "$RONIN_ROOT/tools/mem-guard.sh" 3             # waits for 3 GB of free memory (shared machine)
bash "$RONIN_ROOT/tools/gpu-slot.sh" bash "$GODOT_ISO" --path . --resolution 1600x900 -- \
  --ronin-shots="E:/MCHEIKH - WORKSPACE/ronin-apps/godot-addons/ronin-sim/.wave3/shots"
cp .wave3/shots/0*.png .wave3/shots/12-probe-at-edge.png docs/screenshots/
```

With a plain Godot install the same run is
`godot --path . --resolution 1600x900 -- --ronin-shots="<absolute folder>"`.

The terminal captures, run from the project folder:

```sh
# 09, 10 and 11 (2026-12-25; "$GODOT" was the plain editor binary then)
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/09-tests-termshot.png --cwd . \
  --title "ronin-sim: headless test suite" --max-lines 80 \
  -- '"$GODOT" --headless --path . -s res://tests/run_tests.gd'
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/10-replay-example-termshot.png --cwd . \
  --title "ronin-sim: replay, desync and snapshot example" \
  -- '"$GODOT" --headless --path . -s res://examples/replay_and_desync.gd'
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/11-benchmarks-quick-termshot.png --cwd . \
  --title "ronin-sim: benchmark suite, quick mode" --max-lines 125 --width 1200 \
  -- '"$GODOT" --headless --path . -s res://benchmarks/run_benchmarks.gd -- --quick'
# 13 (2026-12-26)
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/13-tests-wave3-termshot.png --cwd . \
  --title "ronin-sim: headless test suite, wave 3" --max-lines 90 \
  -- 'bash "/e/MCHEIKH - WORKSPACE/ronin-apps/tools/godot-iso.sh" --headless --path . -s res://tests/run_tests.gd'
```

Capture 11 was made at 08:42, just before quick mode got its own output files. That run still wrote over the
full results, and full run D regenerated them two minutes later. The console output of the current script is
the same. The quick run's numbers come from smaller sizes and fewer repetitions, so they are smoke numbers,
not the reference results.

## The images

| File | What it shows |
|---|---|
| `01-swarm-10k.png` | The demo at tick 336 with 10,000 agents, drawn as motion streaks over the density contours. The HUD shows 5.01 ms per tick (grid rebuild 2.09, flow field 1.12, agents 1.28, state hash 0.44, GPU upload 0.19), 180 fps and 0.99x real time. |
| `02-probe-knn.png` | The probe placed on the densest cell at tick 361. The ring is the radius-90 query that pushes agents away (514 agents inside it). The lines join the probe to its 24 nearest agents from `query_knn`. |
| `03-shock-events.png` | Two clicks, two shocks at tick 378. The first wave has fired, the expanding ring on the right. The second is still in the event queue: its dashed marker reads `SHOCK T-7`, and the HUD lists `2 queued · next 385 · 1 shock · 3 gusts` (the singular is new in 0.2.0). |
| `04-replay-match.png` | After F5 (snapshot at tick 378, 313 KB) and V, the 441-tick recording was re-simulated from its start snapshot in the background. Verdict: MATCH, 441 / 441 checksums equal, re-simulated in 2.16 s while the demo kept 0.99x real time. |
| `05-desync-located.png` | X armed a 0.001 nudge of one agent's velocity at the middle of the recording, then V checked it. Verdict: DESYNC, first divergent tick 272, in `agents.pos` and `agents.vel`. |
| `06-density-contours.png` | The agents hidden with D, leaving the heat layer: the smoothed density the agents steer by, on a log scale, with contour lines. |
| `07-stress-40k.png` | 40,000 agents after pressing 4. 15.10 ms per tick (grid 7.40, agents 5.04, state hash 1.36), 121 fps, 0.98x real time. The probe is on the densest cell (1,672 agents within radius 90). |
| `08-snapshot-restored.png` | F9 restored the tick-378 snapshot in 3.5 ms. The demo is back from 40,000 to 10,000 agents, the replay recording restarted from the restored tick ("35 ticks from 378"), and the verify line is back to "press V to re-simulate the recording and compare": the previous recording's verdict no longer stays on screen (fixed in 0.2.0). |
| `09-tests-termshot.png` | The headless test suite at the first release: 63 passed, 0 failed, exit code 0. The suite has 83 tests in 0.2.0 (capture 13). |
| `10-replay-example-termshot.png` | `examples/replay_and_desync.gd`: a 300-tick recording verifies. A changed simulation is caught at tick 181 in `balls.vel`, damaged bytes are refused, and a snapshot continues identically (tick 200, `1e026c1a7383a088`). |
| `11-benchmarks-quick-termshot.png` | A quick run of all nine benchmark sections in 2.1 s, exit code 0. |
| `12-probe-at-edge.png` | The probe moved near the right edge at tick 428 (140 agents within radius 90). Its ring and its lines stop at the field's frame instead of crossing into the HUD (fixed in 0.2.0: the probe and the shock waves are drawn inside the field's clip). |
| `13-tests-wave3-termshot.png` | The headless suite of 0.2.0: the refusals print their engine errors above the tests that expect them, then 83 passed, 0 failed, exit code 0 (captured again after the 83rd test was added). |

The HUD numbers in the demo captures are medians of the last 60 ticks on a machine shared with other jobs.
The timed reference numbers are in [../BENCHMARKS.md](../BENCHMARKS.md).

The tick on which the desync appears depends on when the tour pressed V, which varies a little between
capture runs (earlier runs reported ticks 266, 269 and 270). Each run locates its own injected nudge exactly.
Whether the first divergent tick names only `agents.vel` or `agents.pos` too depends on whether the nudge's
effect on the position in that tick (about 0.00003 units) survives the 32-bit float rounding at that
position; earlier runs named `agents.vel` alone.

## Review captures (2026-12-25)

These four were made by the independent reviewer, on the same machine, and each PNG was opened and checked.
The two demo frames come from a full rerun of the capture tour at commit `e5e2a37`, which already held the
review's library fixes. The commits after it change `RoninLinkedGrid`, the import setting and the docs,
none of which the demo runs, so the frames show the current demo. The tour's console log from that run:
`01 tick 336, 180 fps`, `04 replay verified: 444 ticks, 444/444 checksums match, 2052.9 ms`, and
`05 DESYNC at tick 269 in agents.vel (last good tick 268)`. Then 40,000 agents at 14.52 ms per tick and
138 fps (frame 07), and the snapshot restored in 3.5 ms (frame 08). It exited by itself with code 0 after 30 s.

| File | What it shows |
|---|---|
| `review-replay-match.png` | Frame 04 of the review's tour, tick 532: MATCH, 444 / 444 checksums equal, 444 ticks re-simulated in 2.05 s. |
| `review-desync-located.png` | Frame 05 of the review's tour, tick 593: DESYNC, first divergent tick 269, in `agents.vel`. |
| `review-minimal-window.png` | Example 5, `examples/minimal/minimal.tscn`, in a window at tick 740: 800 dots stepped at 30 Hz, with the line `tick 740  alpha 0.95  click to push`. It is the first capture of this scene. It shows the window title bar, the engine's fallback font, and the example's fixed 720 x 520 field in the top left of the 1600 x 900 window. The click was not exercised. |
| `review-tests-termshot.png` | The headless suite after the review: 68 passed, 0 failed, exit code 0. |

Commands, from the project folder:

```sh
source "$RONIN_ROOT/tools/env.sh"
bash "$RONIN_ROOT/tools/mem-guard.sh" 3
# review-replay-match.png and review-desync-located.png: the tour writes 01 to 08 into scratch/tour (ignored by git)
"$GODOT" --path . --resolution 1600x900 -- --ronin-shots="E:/MCHEIKH - WORKSPACE/ronin-apps/godot-addons/ronin-sim/scratch/tour"
cp scratch/tour/04-replay-match.png docs/screenshots/review-replay-match.png
cp scratch/tour/05-desync-located.png docs/screenshots/review-desync-located.png

# review-minimal-window.png: start the window, note its process id, capture it by that id, stop it by that id
powershell.exe -NoProfile -Command "\$p = Start-Process -FilePath 'E:\MCHEIKH - WORKSPACE\ronin-apps\tools\godot-4.5.1\Godot_v4.5.1-stable_win64.exe' -ArgumentList '--path','\"E:\MCHEIKH - WORKSPACE\ronin-apps\godot-addons\ronin-sim\"','res://examples/minimal/minimal.tscn' -PassThru; \$p.Id"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "E:\MCHEIKH - WORKSPACE\ronin-apps\tools\winshot.ps1" -ProcessId <id> -Out "E:\MCHEIKH - WORKSPACE\ronin-apps\godot-addons\ronin-sim\scratch\minimal-window.png" -WaitSeconds 20
powershell.exe -NoProfile -Command "Stop-Process -Id <id>"
cp scratch/minimal-window.png docs/screenshots/review-minimal-window.png

# review-tests-termshot.png
node "$RONIN_ROOT/tools/termshot.mjs" --out docs/screenshots/review-tests-termshot.png --cwd . \
  --title "ronin-sim: headless test suite after the review fixes" --max-lines 90 \
  -- '"$GODOT" --headless --path . -s res://tests/run_tests.gd'
```
