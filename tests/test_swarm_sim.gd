extends "res://tests/test_suite.gd"
## The demo simulation exercised end to end: determinism, snapshots mid-run, replay and desync location.

const AGENTS := 1500


func _scripted_inputs(t: int) -> PackedInt32Array:
	var inputs := PackedInt32Array()
	if t >= 10 and t < 40:
		inputs.append_array(SwarmSim.probe_command(Vector2(300.0 + 10.0 * t, 400.0)))
	if t == 40:
		inputs.append_array(SwarmSim.probe_off_command())
	if t == 25:
		inputs.append_array(SwarmSim.shock_command(Vector2(600, 440)))
	if t == 50:
		inputs.append_array(SwarmSim.resize_command(AGENTS + 300))
	if t == 70:
		inputs.append_array(SwarmSim.resize_command(AGENTS - 200))
	return inputs


func _run(seed_in: int, ticks: int) -> SwarmSim:
	var sim := SwarmSim.new()
	sim.setup(seed_in, AGENTS)
	for t in ticks:
		sim.step(_scripted_inputs(sim.tick))
	return sim


func test_same_seed_same_state() -> void:
	var a := _run(11, 90)
	var b := _run(11, 90)
	check_eq(a.checksum(), b.checksum(), "two runs with seed 11 agree after 90 ticks")
	check_eq(a.agents.count, AGENTS - 200, "resize commands applied")
	check(a.shocks == 1 and a.gusts >= 0, "shock event fired once")
	check(_run(12, 90).checksum() != a.checksum(), "another seed gives another state")


func test_snapshot_mid_run_continues_identically() -> void:
	var straight := _run(21, 120)
	var first := _run(21, 45)
	var bytes := first.save()
	var resumed := SwarmSim.new()
	check_eq(resumed.restore(bytes), OK, "snapshot loads")
	check_eq(resumed.checksum(), first.checksum(), "restored state hashes like the saved one")
	while resumed.tick < 120:
		resumed.step(_scripted_inputs(resumed.tick))
	check_eq(resumed.checksum(), straight.checksum(), "save at 45, load, run to 120 = straight run to 120")


func test_load_rejects_damaged_snapshot_and_keeps_state() -> void:
	var sim := _run(5, 20)
	var before := sim.checksum()
	var bytes := sim.save()
	bytes[bytes.size() / 2] = bytes[bytes.size() / 2] ^ 0xFF
	check(sim.restore(bytes) != OK, "damaged snapshot refused")
	check_eq(sim.checksum(), before, "state untouched after the refusal")


func _record(seed_in: int, ticks: int) -> RoninReplay:
	var sim := SwarmSim.new()
	sim.setup(seed_in, AGENTS)
	var replay := RoninReplay.new()
	replay.begin(seed_in, SwarmSim.SCHEMA, sim.tick, sim.save(), SwarmSim.HASH_SECTIONS)
	for t in ticks:
		var inputs := _scripted_inputs(sim.tick)
		replay.record_inputs(sim.tick, inputs)
		sim.step(inputs)
		var h := sim.state_hash()
		replay.record_checksum(sim.tick, h.digest(), h.section_digests())
	return replay


func test_replay_of_demo_session_verifies() -> void:
	var replay := _record(33, 100)
	var report := replay.verify(SwarmSim.new())
	check(report.ok, report.summary())
	check_eq(report.checks_passed, 100, "100 per-tick checksums matched")


func test_injected_desync_is_located() -> void:
	var replay := _record(33, 100)
	var sim := SwarmSim.new()
	sim.sabotage_tick = 64
	var report := replay.verify(sim)
	check_eq(report.first_divergent_tick, 65, "the nudge during step 64 is caught at tick 65")
	check_eq(report.diverged_sections, PackedStringArray(["agents.pos", "agents.vel"]), "position and velocity sections named")
