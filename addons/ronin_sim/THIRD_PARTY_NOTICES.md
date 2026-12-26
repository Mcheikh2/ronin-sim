# Third-party notices: the `ronin_sim` addon folder

This file travels with the addon: a game that copies only `addons/ronin_sim/` keeps it and the addon's
licence (`LICENSE.md`, MIT). Keep both when you copy, vendor or ship the folder. The repository's full
notices (the demo's fonts, the capture helper, the documentation text) are in its top-level
`THIRD_PARTY_NOTICES.md`.

The addon contains no third-party code, fonts, images or data. Every file in this folder was written for
Ronin Sim and is under `LICENSE.md` (MIT). It calls only Godot's built-in classes (`HashingContext`,
`StreamPeerBuffer`, `FileAccess`, `DirAccess`, packed arrays, ...).

These algorithms were implemented in GDScript from their published descriptions; no source code was copied:

* PCG32 (PCG-XSH-RR) by Melissa E. O'Neill (https://www.pcg-random.org)
* the SplitMix64 finaliser by Guy L. Steele Jr., Doug Lea and Christine H. Flood
* FNV-1a (64-bit) by Glenn Fowler, Landon Curt Noll and Kiem-Phong Vo

MD5, used for the state hash and the snapshot checksum, comes from the engine's `HashingContext`.

## The engine

The addon runs on [Godot Engine](https://godotengine.org) 4.5 (MIT), which it does not contain. Godot's own
third-party components are listed at `godotengine.org/license` and in the engine's `COPYRIGHT.txt`; a game
that ships an exported build carries them with the build.
