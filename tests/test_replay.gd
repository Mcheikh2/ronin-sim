extends "res://tests/test_suite.gd"
## Replay recording, serialisation and desync detection on a small particle simulation.


class ToySim extends RefCounted:
	## 200 particles, random kicks from a seeded RNG, inputs push particle k by (dx, dy).
	var tick := 0
	var rng := RoninRng.new()
	var pos := PackedVector2Array()
	var vel := PackedVector2Array()
	## When >= 0, the step that starts at this tick nudges particle 17 by one float ulp-ish amount.
	var sabotage_tick := -1

	func reset(seed_in: int) -> void:
		tick = 0
		rng = RoninRng.new(seed_in)
		pos.resize(200)
		vel.resize(200)
		for i in 200:
			pos[i] = Vector2(rng.range_float(0, 100), rng.range_float(0, 100))
			vel[i] = Vector2.ZERO

	func step(inputs: PackedInt32Array) -> void:
		for k in range(0, inputs.size(), 3):
			vel[inputs[k]] += Vector2(inputs[k + 1], inputs[k + 2]) * 0.01
		for i in 200:
			vel[i] = vel[i] * 0.98 + Vector2(rng.range_float(-0.05, 0.05), rng.range_float(-0.05, 0.05))
			pos[i] += vel[i]
		if tick == sabotage_tick:
			vel[17].x += 1e-5
		tick += 1

	func digests() -> RoninStateHash:
		var h := RoninStateHash.new()
		h.section(&"pos")
		h.add_vec2(pos)
		h.section(&"vel")
		h.add_vec2(vel)
		h.section(&"rng")
		h.add_i64(rng.get_state())
		return h

	# Driver protocol for RoninReplay.verify().
	func replay_reset(seed_in: int, _start_state: PackedByteArray) -> void:
		reset(seed_in)

	func replay_step(_tick: int, inputs: PackedInt32Array) -> void:
		step(inputs)

	func replay_checksum() -> int:
		return digests().digest()

	func replay_section_digests() -> PackedInt64Array:
		return digests().section_digests()


func _record(seed_in: int, ticks: int) -> RoninReplay:
	var sim := ToySim.new()
	sim.reset(seed_in)
	var replay := RoninReplay.new()
	replay.begin(seed_in, 1, 0, PackedByteArray(), PackedStringArray(["pos", "vel", "rng"]))
	var input_rng := RoninRng.new(seed_in ^ 0x5555)
	for t in ticks:
		var inputs := PackedInt32Array()
		if t % 9 == 0:
			inputs = PackedInt32Array([input_rng.next_int(200), input_rng.range_int(-50, 50), input_rng.range_int(-50, 50)])
		replay.record_inputs(sim.tick, inputs)
		sim.step(inputs)
		var h := sim.digests()
		replay.record_checksum(sim.tick, h.digest(), h.section_digests())
	return replay


func test_faithful_replay_verifies() -> void:
	var replay := _record(2026, 240)
	var report := replay.verify(ToySim.new())
	check(report.ok, "verification ok: " + report.summary())
	check_eq(report.ticks_run, 240, "all ticks re-simulated")
	check_eq(report.checks_passed, 240, "every checksum matched")
	check_eq(report.first_divergent_tick, -1, "no divergence")


func test_desync_is_located_at_first_divergent_tick_and_section() -> void:
	var replay := _record(2026, 240)
	var sim := ToySim.new()
	sim.sabotage_tick = 150 # the step from 150 to 151 goes wrong
	var report := replay.verify(sim)
	check(not report.ok, "verification fails")
	check_eq(report.first_divergent_tick, 151, "divergence found at tick 151")
	check_eq(report.last_good_tick, 150, "last good tick 150")
	check_eq(report.diverged_sections, PackedStringArray(["vel"]), "only the velocity section differs at 151")
	check(report.summary().begins_with("DESYNC at tick 151 in vel"), "summary names tick and section: " + report.summary())


func test_wrong_inputs_are_detected() -> void:
	var replay := _record(7, 100)
	var bytes := replay.to_bytes()
	var loaded := RoninReplay.from_bytes(bytes)
	check(loaded != null, "replay loads from bytes")
	check_eq(loaded.input_tick_count(), replay.input_tick_count(), "same input ticks")
	var report := loaded.verify(ToySim.new())
	check(report.ok, "loaded replay verifies: " + report.summary())
	# Re-record with one input changed at tick 45: the replay must catch it at 46.
	var altered := RoninReplay.new()
	altered.begin(7, 1, 0, PackedByteArray(), PackedStringArray(["pos", "vel", "rng"]))
	for t in 100:
		var inputs := replay.inputs_at(t)
		if t == 45:
			inputs = PackedInt32Array([inputs[0], inputs[1] + 1, inputs[2]])
		altered.record_inputs(t, inputs)
	for t in range(1, 101):
		altered.record_checksum(t, replay.checksum_at(t), replay._section_sums_at(t - 1))
	var r2 := altered.verify(ToySim.new())
	check_eq(r2.first_divergent_tick, 46, "changed input at tick 45 shows at tick 46")
	check_eq(r2.diverged_sections, PackedStringArray(["pos", "vel"]), "position and velocity differ")


func test_incremental_verifier_matches_one_shot() -> void:
	var replay := _record(99, 180)
	var v := replay.verifier(ToySim.new())
	var slices := 0
	while not v.run(25):
		slices += 1
		check(v.progress() > 0.0 and v.progress() < 1.0, "progress between 0 and 1")
	check(v.report.ok, "incremental verification ok")
	check_eq(slices, 7, "180 ticks in slices of 25 finish on the 8th call")
	check_eq(v.report.ticks_run, 180, "all ticks run")


func test_damaged_replay_bytes_are_rejected() -> void:
	var bytes := _record(5, 30).to_bytes()
	bytes[bytes.size() - 3] = bytes[bytes.size() - 3] ^ 1
	check(RoninReplay.from_bytes(bytes) == null, "a flipped byte makes the replay unloadable")


func test_driver_without_methods_reports_error() -> void:
	var replay := _record(5, 10)
	var report := replay.verify(RefCounted.new())
	check(not report.ok, "not ok")
	check(report.error.contains("replay_reset"), "error names the missing method: " + report.error)


# Wave 3: these three checks were asserts. Release builds strip asserts: there inputs out of order were
# recorded (and inputs_at could no longer find them), and checksums out of order or with the wrong number
# of section digests made a replay that no longer loads or verifies. Now they are refused in every build.
func test_out_of_order_recording_is_refused() -> void:
	var r := RoninReplay.new()
	r.begin(1, 0, 0, PackedByteArray(), PackedStringArray(["a", "b"]))
	r.record_inputs(5, PackedInt32Array([1]))
	expect_error("inputs for tick 3 recorded after tick 5")
	r.record_inputs(3, PackedInt32Array([2]))
	check_eq(r.input_tick_count(), 1, "the late inputs were not recorded")
	check_eq(r.inputs_at(5), PackedInt32Array([1]), "tick 5 keeps its inputs")
	r.record_checksum(5, 111, PackedInt64Array([1, 2]))
	expect_error("checksum for tick 5 recorded after tick 5")
	r.record_checksum(5, 222, PackedInt64Array([1, 2]))
	expect_error("1 section digests for 2 section names")
	r.record_checksum(6, 333, PackedInt64Array([1]))
	check_eq(r.checksum_count(), 1, "only the first checksum was recorded")
	check_eq(r.checksum_at(5), 111, "and it is the first one")
	check(RoninReplay.from_bytes(r.to_bytes()) != null, "the replay still saves and loads")


# Wave 3: from_bytes checked the sizes of a replay's arrays but not their order, so a buffer with a valid
# checksum and ticks or offsets out of order loaded (and inputs_at returned slices of negative length).
func test_crafted_replay_with_ticks_or_offsets_out_of_order_is_rejected() -> void:
	var good := _crafted_replay(PackedInt64Array([2, 5]), PackedInt32Array([0, 1, 3]), PackedInt64Array([1, 2]))
	check(RoninReplay.from_bytes(good) != null, "the well-formed buffer loads (control)")
	check(RoninReplay.from_bytes(_crafted_replay(PackedInt64Array([5, 2]), PackedInt32Array([0, 1, 3]), PackedInt64Array([1, 2]))) == null,
		"input ticks out of order are rejected")
	check(RoninReplay.from_bytes(_crafted_replay(PackedInt64Array([2, 5]), PackedInt32Array([0, 3, 3]), PackedInt64Array([1, 2]))) != null,
		"an empty input list (equal offsets) is allowed")
	check(RoninReplay.from_bytes(_crafted_replay(PackedInt64Array([2, 5]), PackedInt32Array([0, 4, 3]), PackedInt64Array([1, 2]))) == null,
		"offsets going back are rejected")
	check(RoninReplay.from_bytes(_crafted_replay(PackedInt64Array([2, 5]), PackedInt32Array([1, 2, 3]), PackedInt64Array([1, 2]))) == null,
		"offsets not starting at 0 are rejected")
	check(RoninReplay.from_bytes(_crafted_replay(PackedInt64Array([2, 5]), PackedInt32Array([0, 1, 3]), PackedInt64Array([2, 2]))) == null,
		"checksum ticks that do not increase are rejected")


## A replay buffer written section by section, as RoninReplay.to_bytes does, with the given arrays (three
## input values, no section names). The writer gives it a valid checksum.
func _crafted_replay(in_ticks: PackedInt64Array, offsets: PackedInt32Array, sum_ticks: PackedInt64Array) -> PackedByteArray:
	var w := RoninSnapshotWriter.new()
	w.put_int(&"replay.format", RoninReplay.FORMAT)
	w.put_int(&"replay.seed", 1)
	w.put_int(&"replay.start_tick", 0)
	w.put_int(&"replay.end_tick", 9)
	w.put_bytes(&"replay.start_state", PackedByteArray())
	w.put_string(&"replay.sections", "")
	w.put_i64(&"replay.in_ticks", in_ticks)
	w.put_i32(&"replay.in_offsets", offsets)
	w.put_i32(&"replay.in_data", PackedInt32Array([7, 8, 9]))
	w.put_i64(&"replay.sum_ticks", sum_ticks)
	var sums := PackedInt64Array()
	sums.resize(sum_ticks.size())
	w.put_i64(&"replay.sums", sums)
	w.put_i64(&"replay.section_sums", PackedInt64Array())
	return w.finish(0, 9)
