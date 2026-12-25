class_name RoninReplayVerifier
extends RefCounted
## Re-simulates a [RoninReplay] a slice at a time and stops at the first checksum that differs.
##
## [codeblock]
## var v := replay.verifier(fresh_sim)
## func _process(_d): if not v.done: v.run(120)   # 120 ticks per frame keeps the UI live
## [/codeblock]

var replay: RoninReplay
var driver: Object
var report: RoninReplayReport = RoninReplayReport.new()
var done: bool = false
## Tick the driver's state is at.
var tick: int = 0

var _sum_k: int = 0
var _in_k: int = 0
var _started: bool = false
var _has_sections: bool = false


func _init(replay_in: RoninReplay, driver_in: Object) -> void:
	replay = replay_in
	driver = driver_in
	report.end_tick = replay.end_tick
	report.checks_total = replay.checksum_count()
	for m in RoninReplay.DRIVER_METHODS:
		if driver == null or not driver.has_method(m):
			_finish_error("driver is missing method %s()" % m)
			return
	_has_sections = replay.section_names.size() > 0
	if _has_sections and not driver.has_method("replay_section_digests"):
		_finish_error("replay has section digests but the driver has no replay_section_digests()")


## Advance up to [param max_ticks] ticks. Returns true once verification has finished.
func run(max_ticks: int) -> bool:
	if done:
		return true
	var t0 := Time.get_ticks_usec()
	if not _started:
		_started = true
		driver.call("replay_reset", replay.seed_value, replay.start_state)
		tick = replay.start_tick
		_in_k = replay._input_cursor(tick)
		_sum_k = 0
		while _sum_k < report.checks_total and replay._sum_tick_at(_sum_k) < tick:
			_sum_k += 1
		if not _check_current():
			report.usec += Time.get_ticks_usec() - t0
			return true
	var ran := 0
	while ran < max_ticks and tick < replay.end_tick:
		var inputs := PackedInt32Array()
		if replay._input_tick_at(_in_k) == tick:
			inputs = replay._inputs_by_index(_in_k)
			_in_k += 1
		driver.call("replay_step", tick, inputs)
		tick += 1
		ran += 1
		report.ticks_run += 1
		if not _check_current():
			report.usec += Time.get_ticks_usec() - t0
			return true
	report.usec += Time.get_ticks_usec() - t0
	if tick >= replay.end_tick:
		report.ok = report.first_divergent_tick < 0 and report.error.is_empty()
		done = true
	return done


## Fraction of the replay verified so far, in [0, 1].
func progress() -> float:
	var span := replay.end_tick - replay.start_tick
	return 1.0 if span <= 0 else clampf(float(tick - replay.start_tick) / float(span), 0.0, 1.0)


## Compare the driver's state with the checksum recorded for the current tick, if any.
## Returns false (and finishes) on a mismatch.
func _check_current() -> bool:
	if _sum_k >= report.checks_total or replay._sum_tick_at(_sum_k) != tick:
		return true
	var expected := replay._sum_at(_sum_k)
	var actual: int = driver.call("replay_checksum")
	if actual == expected:
		report.checks_passed += 1
		report.last_good_tick = tick
		_sum_k += 1
		return true
	report.first_divergent_tick = tick
	report.expected = expected
	report.actual = actual
	if _has_sections:
		var want := replay._section_sums_at(_sum_k)
		var got: PackedInt64Array = driver.call("replay_section_digests")
		for s in replay.section_names.size():
			if s >= got.size() or got[s] != want[s]:
				report.diverged_sections.append(replay.section_names[s])
	report.ok = false
	done = true
	return false


func _finish_error(text: String) -> void:
	report.error = text
	report.ok = false
	done = true
