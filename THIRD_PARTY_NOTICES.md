# Third-party notices

Ronin Sim's own code, in `addons/ronin_sim/`, `demo/`, `examples/`, `tests/` and `benchmarks/`, is MIT-licensed
(see [LICENSE](LICENSE)). The library itself has **no third-party dependencies**. This file lists everything
else that the repository bundles, needs or builds on. Licences were read from each component's own metadata
on 2026-12-25.

The addon folder carries its own licence (`addons/ronin_sim/LICENSE.md`, the same MIT text as `LICENSE`) and,
since 0.2.0, its own notices file (`addons/ronin_sim/THIRD_PARTY_NOTICES.md`), so a game that copies only that
folder keeps both.

## Bundled

### JetBrains Mono (font, demo only)

* **Files:** `demo/fonts/JetBrainsMono-Regular.ttf`, `demo/fonts/JetBrainsMono-Bold.ttf`
* **Version:** 2.305, from the fonts' `name` table ("Version 2.305; ttfautohint (v1.8.4.7-5d5b)")
* **Copyright:** "Copyright 2020 The JetBrains Mono Project Authors (https://github.com/JetBrains/JetBrainsMono)",
  from the `name` table
* **Licence:** SIL Open Font License 1.1, as stated in the `name` table's licence field. The full text is in
  `demo/fonts/JetBrainsMono-OFL.txt`, downloaded from the project's repository with the fonts.
* **Source:** `https://github.com/JetBrains/JetBrainsMono` (`fonts/ttf/` and `OFL.txt` on the default branch)
* **Use:** the demo's HUD, ruler and labels. The fonts are unmodified. The addon does not use them.

### RoninCapture (screenshot helper, demo only)

* **File:** `addons/ronin_capture/ronin_capture.gd`
* **Origin:** a RONIN Labs studio tool, copied unchanged from the studio's shared tools. It is distributed here
  under this repository's MIT licence.
* **Use:** an autoload that saves frames when the demo is started with `--ronin-shots=<dir>`. In normal play it
  does nothing. It is not part of the library.

## Required, not bundled

### Godot Engine 4.5

* **Use:** the runtime for everything in this repository. All runs used 4.5.1-stable (official).
* **Licence:** MIT (Expat). It was read from the engine itself with `Engine.get_license_text()`, which begins:
  "Copyright (c) 2014-present Godot Engine contributors (see AUTHORS.md). Copyright (c) 2007-2014 Juan
  Linietsky, Ariel Manzur. Permission is hereby granted, free of charge, ...". The engine reports 17
  third-party components in `Engine.get_license_info()`.
* **Note:** a game that exports with Ronin Sim ships the engine and must carry the engine's notices, as for
  any Godot game. Ronin Sim adds nothing to that list.

## Algorithms (no code copied)

These algorithms are implemented in GDScript from their published descriptions. No source code was copied
from their reference implementations.

* **PCG32 (PCG-XSH-RR)** by Melissa E. O'Neill (`https://www.pcg-random.org`). The tests check the output
  against the published reference sequence for seed 42, stream 54.
* **SplitMix64** finaliser by Guy L. Steele Jr., Doug Lea and Christine H. Flood, used for `mix64` and stream
  derivation.
* **FNV-1a** (64-bit) by Glenn Fowler, Landon Curt Noll and Kiem-Phong Vo, used for `fnv1a64` and named streams.
* **MD5** comes from the engine's `HashingContext`. Ronin Sim does not implement it.

## Documentation text

* `CODE_OF_CONDUCT.md` is the Contributor Covenant 2.1 (`https://www.contributor-covenant.org`), licensed
  CC BY 4.0, with this project's contact line.

## Tools used to make the screenshots (not bundled, not needed to use the library)

* `termshot` and the RONIN Labs capture tooling, which renders terminal output through Playwright and Chrome on
  the build machine. None of it is part of this repository.
