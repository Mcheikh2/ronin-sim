---
name: Bug report
about: Something in Ronin Sim behaves differently from its documentation
title: "[bug] "
labels: bug
---

## What happened

A clear description of the wrong behaviour, and what you expected instead.

## Smallest script that shows it

```gdscript
# A SceneTree script that can run with:
#   "$GODOT" --headless --path . -s res://repro.gd
extends SceneTree
func _initialize() -> void:
	pass
```

## Output

Paste the full console output, including any `SCRIPT ERROR` lines.

## Environment

- Ronin Sim version or commit:
- Godot version (exact, e.g. 4.5.1-stable official):
- Editor run or exported build (debug / release):
- OS and CPU:
- Did `"$GODOT" --headless --path . -s res://tests/run_tests.gd` pass on your setup? (yes / no / not run)
