---
name: Determinism report
about: Results of the cross-platform checksum check on your machine
title: "[determinism] <OS> / <CPU> / Godot <version>"
labels: determinism
---

Run this from the repository root and paste the full output:

```sh
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . -s res://examples/replay_and_desync.gd
```

The reference machine (Windows 11, x86-64, Godot 4.5.1 official) prints, as its last line:

```
continued from snapshot equals uninterrupted run: true (tick 200, 1e026c1a7383a088)
```

## Output

```
(paste here)
```

## Environment

- OS and version:
- CPU and architecture (x86-64, ARM64, ...):
- Godot version and build (official / custom; single or double precision):
- Editor run or exported build:
- Match with the reference checksum: yes / no
