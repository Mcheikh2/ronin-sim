extends "res://tests/test_suite.gd"


func test_exact_frames_give_exact_ticks() -> void:
	var clock := RoninClock.new(30)
	var total := 0
	for i in 300:
		total += clock.consume(1.0 / 30.0)
	check_eq(total, 300, "300 frames of exactly one tick each give 300 ticks")
	var c60 := RoninClock.new(60)
	var t60 := 0
	for i in 600:
		t60 += c60.consume(1.0 / 60.0)
	check_eq(t60, 600, "60 Hz: 600 frames of 1/60 s give 600 ticks")


func test_fast_frames_accumulate_and_alpha_tracks_remainder() -> void:
	var clock := RoninClock.new(30)
	var total := 0
	for i in 144:
		total += clock.consume(1.0 / 144.0)
	check_eq(total, 30, "one second of 144 Hz frames gives 30 ticks")
	clock.reset()
	clock.consume(0.5 / 30.0)
	check_near(clock.alpha, 0.5, 1e-9, "alpha is the fraction of a tick left")


func test_catch_up_cap_drops_backlog() -> void:
	var clock := RoninClock.new(30, 4)
	var due := clock.consume(1.0) # a one-second hitch
	check_eq(due, 4, "at most max_steps_per_frame ticks")
	check_near(clock.dropped_seconds, 26.0 / 30.0, 1e-9, "26 ticks of time dropped")
	check_eq(clock.frames_limited, 1, "one limited frame")
	check_eq(clock.consume(1.0 / 30.0), 1, "the next normal frame is back to one tick")


func test_pause_and_time_scale() -> void:
	var clock := RoninClock.new(20)
	clock.paused = true
	check_eq(clock.consume(1.0), 0, "paused: no ticks")
	clock.paused = false
	clock.time_scale = 2.0
	clock.max_steps_per_frame = 100
	check_eq(clock.consume(0.5), 20, "time_scale 2: half a second gives 20 ticks at 20 Hz")


func test_advance_runs_callable_and_honours_budget() -> void:
	var clock := RoninClock.new(30, 8)
	var counter := [0]
	var ran := clock.advance(4.0 / 30.0, func() -> void: counter[0] += 1)
	check_eq(ran, 4, "advance ran four ticks")
	check_eq(counter[0], 4, "the callable ran four times")
	clock.budget_usec = 1
	var slow := func() -> void:
		var t := Time.get_ticks_usec()
		while Time.get_ticks_usec() - t < 200:
			pass
	ran = clock.advance(5.0 / 30.0, slow)
	check_eq(ran, 1, "a 1 us budget stops after the first tick")
	check(clock.dropped_seconds > 0.0, "budget drops the rest")


func test_simulation_result_is_independent_of_frame_rate() -> void:
	# The same 90 ticks reached through very different frame sequences give the same state.
	var sums: Array[int] = []
	for pattern in [[1.0 / 30.0], [1.0 / 144.0], [0.004, 0.05, 0.011, 0.1]]:
		var clock := RoninClock.new(30, 16)
		var rng := RoninRng.new(5)
		var x := [0.0]
		var ticks := [0]
		var step := func() -> void:
			if ticks[0] < 90:
				x[0] = x[0] * 0.97 + rng.next_float()
				ticks[0] += 1
		var k := 0
		while ticks[0] < 90:
			clock.advance(pattern[k % pattern.size()], step)
			k += 1
		sums.append(hash(x[0]))
	check(sums[0] == sums[1] and sums[1] == sums[2], "identical result for 30 Hz, 144 Hz and jittery frames")


func test_bad_frame_times_are_ignored() -> void:
	# Regression found in review (2026-12-25): one NaN or infinite delta poisoned the accumulator for good,
	# and every later consume() returned -2^63.
	var clock := RoninClock.new(30, 4)
	for bad: float in [NAN, INF, -INF, -1.0]:
		check_eq(clock.consume(bad), 0, "consume(%s) issues no ticks" % bad)
	check_eq(clock.consume(1.0 / 30.0), 1, "the next normal frame gives one tick")
	check_eq(clock.ticks_issued, 1, "ticks_issued is still exact")
	clock.time_scale = INF
	check_eq(clock.consume(1.0 / 30.0), 0, "an infinite time scale is ignored too")
	clock.time_scale = 1.0e300
	check_eq(clock.consume(1.0), 4, "a huge finite backlog is capped, not overflowed")
	clock.time_scale = 1.0
	check_eq(clock.consume(1.0 / 30.0), 1, "and the clock carries on")
	check_eq(clock.ticks_issued, 6, "1 + 4 + 1 ticks issued")


func test_tick_conversions() -> void:
	var clock := RoninClock.new(50)
	check_near(clock.tick_seconds, 0.02, 1e-12, "tick_seconds")
	check_eq(clock.seconds_to_ticks(1.5), 75, "1.5 s = 75 ticks")
	check_near(clock.ticks_to_seconds(10), 0.2, 1e-12, "10 ticks = 0.2 s")
