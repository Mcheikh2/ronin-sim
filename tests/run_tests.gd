extends SceneTree
## Headless test runner:
##   "$GODOT" --headless --path . -s res://tests/run_tests.gd
## Runs every test_* method of the suites below, prints one line per test, writes the same report to
## tests/last-run.txt and exits with code 1 when any test failed (0 otherwise).
## Script errors raised inside a test are caught through a Logger and fail that test.

const SUITES: PackedStringArray = [
	"res://tests/test_rng.gd",
	"res://tests/test_clock.gd",
	"res://tests/test_entities.gd",
	"res://tests/test_grid.gd",
	"res://tests/test_state_hash.gd",
	"res://tests/test_snapshot.gd",
	"res://tests/test_events.gd",
	"res://tests/test_replay.gd",
	"res://tests/test_swarm_sim.gd",
	"res://tests/test_demo.gd",
]


class ErrorCatcher extends Logger:
	## Errors (engine, script, shader) raised since the last reset; warnings are not failures.
	var messages: PackedStringArray = PackedStringArray()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == Logger.ERROR_TYPE_WARNING:
			return
		messages.append("%s:%d in %s(): %s %s" % [file, line, function, code, rationale])

	func _log_message(_message: String, _error: bool) -> void:
		pass


## The errors not declared with expect_error, plus one line for each declared error that did not come.
## Each error takes the first declared fragment it contains that is still unmatched.
static func _unexpected(errors: PackedStringArray, expected: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	var matched := PackedByteArray()
	matched.resize(expected.size())
	for e in errors:
		var hit := -1
		for k in expected.size():
			if matched[k] == 0 and e.contains(expected[k]):
				hit = k
				break
		if hit < 0:
			out.append(e)
		else:
			matched[hit] = 1
	for k in expected.size():
		if matched[k] == 0:
			out.append("expected an error containing \"%s\", none came" % expected[k])
	return out


var _started: bool = false


# The suites run on the first frame rather than in _initialize(): only then is the root window inside the
# tree, so the demo tests (tests/test_demo.gd, wave 3) can add scenes to it and get their _ready().
func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run_all()
	return false


func _run_all() -> void:
	var catcher := ErrorCatcher.new()
	OS.add_logger(catcher)
	var lines := PackedStringArray()
	var passed := 0
	var failed := 0
	var started := Time.get_ticks_usec()
	lines.append("Ronin Sim tests - Godot %s - %s" % [Engine.get_version_info().string, Time.get_datetime_string_from_system(false, true)])
	for path in SUITES:
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			lines.append("FAIL  %s (could not load)" % path)
			failed += 1
			continue
		var suite: Object = script.new()
		var suite_name := path.get_file().get_basename()
		var names: PackedStringArray = PackedStringArray()
		for m in suite.get_method_list():
			var method_name: String = m["name"]
			if method_name.begins_with("test_") and not names.has(method_name):
				names.append(method_name)
		names.sort()
		for test_name in names:
			suite.set("failures", PackedStringArray())
			suite.set("expected_errors", PackedStringArray())
			catcher.messages = PackedStringArray()
			var t0 := Time.get_ticks_usec()
			suite.call(test_name)
			var ms := float(Time.get_ticks_usec() - t0) / 1000.0
			var problems: PackedStringArray = suite.get("failures")
			problems.append_array(_unexpected(catcher.messages, suite.get("expected_errors")))
			if problems.is_empty():
				passed += 1
				lines.append("PASS  %s::%s  (%.1f ms)" % [suite_name, test_name, ms])
			else:
				failed += 1
				lines.append("FAIL  %s::%s  (%.1f ms)" % [suite_name, test_name, ms])
				for p in problems:
					lines.append("        - " + p)
	OS.remove_logger(catcher)
	var total_ms := float(Time.get_ticks_usec() - started) / 1000.0
	lines.append("")
	lines.append("%d passed, %d failed, 0 skipped in %.0f ms" % [passed, failed, total_ms])
	var report := "\n".join(lines) + "\n"
	print(report)
	# Not in an exported build: there a write to res:// lands in the working folder (the repository, when run
	# from it) and would replace the committed report.
	if not OS.has_feature("template"):
		var f := FileAccess.open("res://tests/last-run.txt", FileAccess.WRITE)
		if f != null:
			f.store_string(report)
			f.close()
	quit(1 if failed > 0 else 0)
