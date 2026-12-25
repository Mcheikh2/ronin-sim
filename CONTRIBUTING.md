# Contributing to Ronin Sim

Thank you for helping. These are the most useful contributions, roughly in order:

1. **Determinism reports from other platforms.** Run `examples/replay_and_desync.gd` on Linux, macOS, ARM, the
   web export or a double-precision build, and report whether the last line matches `1e026c1a7383a088`
   (see [docs/DETERMINISM.md](docs/DETERMINISM.md)). A mismatch is a valuable report, not a nuisance.
2. **Benchmark results from other machines.** Attach the `docs/benchmark-results.md` that a full run writes,
   with your CPU, OS, and whether you used an editor or an export build.
3. **Bug reports** with the smallest script that shows the problem.
4. **Code**: fixes, faster hot paths with measurements, and new queries or column types.

Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## Set up

You need Godot 4.5.x, the standard build. No .NET is required.

```sh
git clone <this repository> ronin-sim && cd ronin-sim
"$GODOT" --headless --path . --import                       # registers the Ronin* class names
"$GODOT" --headless --path . -s res://tests/run_tests.gd    # must print "0 failed" and exit 0
"$GODOT" --path .                                           # the demo
```

`$GODOT` is the path to your Godot executable. On Windows, the `_console` executable prints to the terminal.

## Before you open a pull request

* **Tests pass.** Run `"$GODOT" --headless --path . -s res://tests/run_tests.gd`. The runner exits with 1 when
  anything fails, and writes the report to `tests/last-run.txt`. Commit that file with your change.
* **New behaviour has a test.** Add a `test_*` method to the matching suite in `tests/`. Suites extend
  `tests/test_suite.gd` and use `check`, `check_eq` and friends. A script error inside a test fails it.
* **Examples still run.** Run the four headless scripts in `examples/` (see [examples/README.md](examples/README.md)).
* **Docs follow the code.** Update the `##` doc comment, [docs/API.md](docs/API.md) and [CHANGELOG.md](CHANGELOG.md).

## Rules the code keeps

* **Typed GDScript.** Give every variable, parameter and return value a type, either explicitly or by `:=`
  inference. Use typed loops (`for g: float in ...`) where the element type is not inferred.
* **Packed arrays in hot paths.** No per-entity `Object`, `Node`, `Dictionary` or `Array` of Variants inside a
  per-tick loop. Fetch columns into typed locals once, outside the loop.
* **No allocation per call in hot paths.** Reuse scratch arrays held by the object, as the grids and the
  event queue do.
* **Determinism.** Library code must not use the global RNG, `Time`, `OS` clocks, `sin`/`cos`/`pow`/`exp`/`log`,
  `Dictionary` iteration over runtime-built keys, or anything else whose result can differ between two runs
  with equal inputs. Clocks may only be used to measure, as in `RoninBench` and the verifier's `report.usec`,
  and in `RoninClock` for the budget, which changes how many ticks run, never what a tick does.
* **Pinned sequences do not change.** The RNG reference values, `hash_u32`, `mix64` and `fnv1a64` outputs
  are part of the public contract, because saves and replays depend on them. A change that alters them is a
  breaking change and needs a new stream or function, not an edit.
* **Formats are versioned.** A change to the snapshot or replay layout bumps `RoninSnapshot.FORMAT_VERSION` or
  `RoninReplay.FORMAT`, keeps reading the old version where it can, and adds a test for both.
* **Doc comments.** Every public class, method and member gets a `##` comment that says what it does and,
  for hot paths, what it costs.
* **Plain names.** Classes keep the `Ronin` prefix. Public API names say what they do (`query_knn`, not `qk`).

## Performance changes

A change made for speed needs numbers. Include in the pull request:

* the benchmark rows it affects, before and after, from full runs on the same machine (`benchmarks/run_benchmarks.gd`);
* your CPU and OS, and whether you used the editor or an export build;
* proof that the results did not change: the test suite, and for the simulation path the replay example's
  checksums.

The suite on a shared machine moves by up to about 50% for microbenchmarks (see
[docs/BENCHMARKS.md](docs/BENCHMARKS.md#run-to-run-spread)). Run before and after back to back, more than once.

## Commit messages and pull requests

* One topic per pull request, explained in plain words: what changed, why, how it was checked.
* Commit messages in the imperative ("Add rectangle query to the linked grid"). The first line stays under
  about 72 characters.
* The [pull request template](.github/PULL_REQUEST_TEMPLATE.md) lists the checks.

## Licence

By contributing you agree that your contribution is licensed under the [MIT licence](LICENSE) of this project.
Do not submit code or assets you cannot license that way. Fonts and assets must carry an open licence that
permits bundling (for example the SIL Open Font License) and be listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Inside the RONIN Labs workspace

On the RONIN Labs build machine, Godot runs through the workspace's isolation helper,
`tools/godot-iso.sh` in `ronin-apps`, instead of plain `godot`:

```sh
source "<ronin-apps>/tools/env.sh"     # sets $GODOT_ISO, $GODOT and $RONIN_ROOT
bash "$GODOT_ISO" --headless --path . --import
bash "$GODOT_ISO" --headless --path . -s res://tests/run_tests.gd
```

The helper takes the same arguments as `godot`. It keeps Godot's editor settings, editor caches and
`user://` data in `.godot-home/` inside the project (ignored by git), so runs never touch the
machine's own Godot settings and projects do not share caches. Everyone else uses the plain `godot`
commands above.

`tests/import_trials.sh` measures the first-import crash described in `VERIFICATION.md` ("Wave 2
fixes"). For each run it clones this repository afresh, gives Godot an empty home of its own (or a
copy of a used one, with `--seed-home=DIR`), imports, and reports crashes and incomplete imports:

```sh
GODOT=godot bash tests/import_trials.sh 6 my-check            # as committed
GODOT=godot bash tests/import_trials.sh 6 threaded --threads=on
```

Its clones go to `.wave2/import-trials/` (ignored by git and by Godot).
