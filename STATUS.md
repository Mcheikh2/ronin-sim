# Ronin Sim — status

Updated: 2026-12-25

## Where it stands

Started. Nothing is built yet.

## Plan

1. Research competitors and open-source implementations (research/ronin-sim.md).
2. ARCHITECTURE.md: modules, data flow, decisions.
3. Addon `addons/ronin_sim`: fixed-tick clock, entity store (struct-of-arrays, generational ids),
   uniform grid, deterministic RNG (PCG32), snapshots with checksum, event queue, replay with desync detection.
4. Headless test runner `tests/run_tests.gd`, results in `tests/last-run.txt`.
5. Benchmark suite with real numbers on this machine, method in docs/BENCHMARKS.md.
6. Demo: monochrome swarm study, 10,000+ agents as MultiMesh dots, density heat overlay, mono HUD.
7. Captures through RoninCapture, a termshot of the tests, README and the open-source package.

## Next steps

Research.
