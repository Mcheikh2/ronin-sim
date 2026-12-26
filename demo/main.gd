extends Node2D
## Swarm study: the Ronin Sim demo. A fixed 30 Hz RoninClock drives SwarmSim; every tick's inputs and
## state checksum are recorded in a RoninReplay, which V re-simulates and compares while the swarm runs.
## Input (mouse probe, shocks, agent count) only ever reaches the simulation as recorded commands.

const FIELD_ORIGIN := Vector2(20, 16)
const SEED := 2026
const MAX_RECORDED_TICKS := 9000
const VERIFY_BUDGET_USEC := 8000
const SNAPSHOT_PATH := "user://swarm_study.rsim"

var sim: SwarmSim = SwarmSim.new()
var clock: RoninClock = RoninClock.new(SwarmSim.TICKS_PER_SECOND, 4)
var view: SwarmView
var hud: SwarmHud
var replay: RoninReplay = RoninReplay.new()
var verifier: RoninReplayVerifier = null
var verify_report: RoninReplayReport = null
var verify_ticks: int = 0
var inject_desync: bool = false

var _pending: PackedInt32Array = PackedInt32Array()
var _probe_wanted: bool = false
var _probe_target: Vector2 = Vector2.ZERO
var _probe_sent: Vector2i = Vector2i(-1, -1)
var _tick_ms: RoninBench = RoninBench.new(180) # graph history
var _total_ms: RoninBench = RoninBench.new(60) # step + state hash, for the median
var _grid_ms: RoninBench = RoninBench.new(60)
var _field_ms: RoninBench = RoninBench.new(60)
var _agents_ms: RoninBench = RoninBench.new(60)
var _events_ms: RoninBench = RoninBench.new(60)
var _hash_ms: RoninBench = RoninBench.new(60)
var _upload_ms: RoninBench = RoninBench.new(60)
var _speed_window: Array[float] = [0.0, 0.0] # [ticks, seconds]
var _speed: float = 1.0
var _last_checksum: int = 0
var _snapshot: PackedByteArray = PackedByteArray()
var _snapshot_note: String = "F5 saves a snapshot"
var _verify_bytes: int = 0
var _tour: SwarmTour = null


func _ready() -> void:
	clock.budget_usec = 14000
	sim.setup(SEED, SwarmSim.DEFAULT_COUNT)
	view = SwarmView.new()
	view.position = FIELD_ORIGIN
	add_child(view)
	view.setup(sim)
	hud = SwarmHud.new()
	add_child(hud)
	_start_recording()
	if RoninCapture.enabled:
		_tour = SwarmTour.new()
		_tour.run(self)


func _process(delta: float) -> void:
	var ran := clock.advance(delta, _tick)
	if ran > 0:
		view.upload()
		_upload_ms.push(float(view.upload_usec) / 1000.0)
	view.set_alpha(clock.alpha)
	_speed_window[0] += ran
	_speed_window[1] += delta
	if _speed_window[1] >= 0.5:
		_speed = _speed_window[0] / (_speed_window[1] * float(SwarmSim.TICKS_PER_SECOND))
		_speed_window = [0.0, 0.0]
	_verify_step()
	hud.show_data(_hud_data(delta))


func _unhandled_input(event: InputEvent) -> void:
	# While the capture tour drives the demo, only its own events count (a stray real mouse is ignored).
	if RoninCapture.enabled and event.device != SwarmTour.DEVICE:
		return
	if event is InputEventMouseMotion:
		var p: Vector2 = (view.make_input_local(event) as InputEventMouse).position
		if SwarmSim.WORLD.has_point(p):
			set_probe(p)
		else:
			clear_probe()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = (view.make_input_local(event) as InputEventMouse).position
		if SwarmSim.WORLD.has_point(p):
			request_shock(p)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				clock.paused = not clock.paused
			KEY_1:
				request_resize(2500)
			KEY_2:
				request_resize(10000)
			KEY_3:
				request_resize(20000)
			KEY_4:
				request_resize(40000)
			KEY_H:
				view.show_heat = not view.show_heat
			KEY_D:
				view.show_dots = not view.show_dots
			KEY_V:
				start_verify()
			KEY_X:
				inject_desync = not inject_desync
			KEY_F5:
				save_snapshot()
			KEY_F9:
				load_snapshot()


# --- actions (the mouse, the keys and the capture tour all go through these) ------------------------

func set_probe(world_pos: Vector2) -> void:
	_probe_wanted = true
	_probe_target = world_pos


func clear_probe() -> void:
	_probe_wanted = false


func request_shock(world_pos: Vector2) -> void:
	_pending.append_array(SwarmSim.shock_command(world_pos))
	view.note_shock(world_pos, sim.tick + SwarmSim.SHOCK_DELAY)


func request_resize(count: int) -> void:
	_pending.append_array(SwarmSim.resize_command(count))


func save_snapshot() -> void:
	var t0 := Time.get_ticks_usec()
	_snapshot = sim.save()
	var err := RoninSnapshot.write_file(SNAPSHOT_PATH, _snapshot)
	_snapshot_note = "saved tick %s · %s KB · %.1f ms%s" % [SwarmPalette.group(sim.tick), SwarmPalette.group(_snapshot.size() / 1024),
		float(Time.get_ticks_usec() - t0) / 1000.0, "" if err == OK else " (file not written)"]


func load_snapshot() -> void:
	var bytes := _snapshot if not _snapshot.is_empty() else RoninSnapshot.read_file(SNAPSHOT_PATH)
	if bytes.is_empty():
		_snapshot_note = "no snapshot yet"
		return
	var t0 := Time.get_ticks_usec()
	var err := sim.restore(bytes)
	if err != OK:
		_snapshot_note = "snapshot refused: %s" % error_string(err)
		return
	_snapshot_note = "restored tick %s · %.1f ms" % [SwarmPalette.group(sim.tick), float(Time.get_ticks_usec() - t0) / 1000.0]
	_probe_sent = Vector2i(-1, -1)
	view.reset_prev()
	view.upload()
	_start_recording()


## Re-simulate a frozen copy of the recording (serialised and loaded back, so the bytes are exercised).
func start_verify() -> void:
	var bytes := replay.to_bytes()
	var frozen := RoninReplay.from_bytes(bytes)
	if frozen == null or frozen.checksum_count() == 0:
		return
	_verify_bytes = bytes.size()
	var driver := SwarmSim.new()
	if inject_desync:
		driver.sabotage_tick = frozen.start_tick + (frozen.end_tick - frozen.start_tick) / 2
	verifier = frozen.verifier(driver)
	verify_ticks = frozen.end_tick - frozen.start_tick
	verify_report = null


# --- internals --------------------------------------------------------------------------------------

func _tick() -> void:
	view.capture_prev()
	var inputs := _pending
	_pending = PackedInt32Array()
	if _probe_wanted:
		var fixed := Vector2i(roundi(_probe_target.x * SwarmSim.FIXED), roundi(_probe_target.y * SwarmSim.FIXED))
		if fixed != _probe_sent or not sim.probe_on:
			inputs.append_array(SwarmSim.probe_command(_probe_target))
			_probe_sent = fixed
	elif sim.probe_on:
		inputs.append_array(SwarmSim.probe_off_command())
		_probe_sent = Vector2i(-1, -1)
	replay.record_inputs(sim.tick, inputs)
	sim.step(inputs)
	var t0 := Time.get_ticks_usec()
	var h := sim.state_hash()
	_last_checksum = h.digest()
	replay.record_checksum(sim.tick, _last_checksum, h.section_digests())
	_hash_ms.push(float(Time.get_ticks_usec() - t0) / 1000.0)
	_tick_ms.push(float(sim.usec_step) / 1000.0)
	_total_ms.push(float(sim.usec_step + Time.get_ticks_usec() - t0) / 1000.0)
	_grid_ms.push(float(sim.usec_grid) / 1000.0)
	_field_ms.push(float(sim.usec_field) / 1000.0)
	_agents_ms.push(float(sim.usec_agents) / 1000.0)
	_events_ms.push(float(sim.usec_events) / 1000.0)
	if replay.checksum_count() >= MAX_RECORDED_TICKS:
		_start_recording()


func _start_recording() -> void:
	replay.begin(SEED, SwarmSim.SCHEMA, sim.tick, sim.save(), SwarmSim.HASH_SECTIONS)
	# A verdict belongs to the recording it checked: after F9 or a rollover that one is gone, so the HUD
	# goes back to idle. A check still running reports on the copy taken when V was pressed.
	verify_report = null


func _verify_step() -> void:
	if verifier == null:
		return
	var t0 := Time.get_ticks_usec()
	while not verifier.done and Time.get_ticks_usec() - t0 < VERIFY_BUDGET_USEC:
		verifier.run(1)
	if verifier.done:
		verify_report = verifier.report
		verifier = null


static func _median(stat: RoninBench) -> float:
	var s := stat.ordered()
	if s.is_empty():
		return 0.0
	return float(RoninBench.stats(s).median_usec)


func _hud_data(delta: float) -> Dictionary:
	var n := sim.agents.count
	var cells := sim.grid.cols * sim.grid.rows
	var probe_text := "move the mouse over the field"
	if sim.probe_on:
		probe_text = "%d in r %d · %d nearest · %.1f u" % [sim.probe_hits, int(SwarmSim.PROBE_RADIUS), view.knn_found, view.knn_nearest]
	var next_tick := sim.events.peek_tick()
	var events_text := "%d queued · next %s · %s · %s" % [sim.events.size(),
		SwarmPalette.group(next_tick) if next_tick >= 0 else "-", count_text(sim.shocks, "shock"), count_text(sim.gusts, "gust")]
	var hex := RoninStateHash.to_hex(_last_checksum)
	var replay_text := "%s ticks from %s · %d with input" % [SwarmPalette.group(replay.checksum_count()),
		SwarmPalette.group(replay.start_tick), replay.input_tick_count()]
	var state := "idle"
	var verify_text := ""
	var verify_detail := ""
	var progress := 0.0
	if verifier != null:
		state = "running"
		progress = verifier.progress()
		verify_text = "re-simulating %s / %s ticks of a %s KB recording" % [SwarmPalette.group(verifier.tick - verifier.replay.start_tick),
			SwarmPalette.group(verify_ticks), SwarmPalette.group(_verify_bytes / 1024)]
		if (verifier.driver as SwarmSim).sabotage_tick >= 0:
			verify_detail = "desync injected at tick %s" % SwarmPalette.group((verifier.driver as SwarmSim).sabotage_tick)
	elif verify_report != null:
		if verify_report.ok:
			state = "match"
			verify_text = "%s / %s checksums equal" % [SwarmPalette.group(verify_report.checks_passed), SwarmPalette.group(verify_report.checks_total)]
			verify_detail = "%s ticks re-simulated in %.2f s" % [SwarmPalette.group(verify_report.ticks_run), float(verify_report.usec) / 1.0e6]
		else:
			state = "desync"
			verify_text = "first divergent tick %s" % SwarmPalette.group(verify_report.first_divergent_tick)
			if verify_report.diverged_sections.size() > 0:
				verify_detail = "in " + "  ".join(verify_report.diverged_sections)
			else:
				verify_detail = verify_report.error
	if state == "idle" and inject_desync:
		verify_text = "desync injection armed: V re-simulates with a nudge"
	return {
		"tick": sim.tick, "alpha": clock.alpha, "paused": clock.paused, "speed": _speed, "steps": clock.steps_last_frame, "max_steps": clock.max_steps_per_frame,
		"agents": n, "grid_cols": sim.grid.cols, "grid_rows": sim.grid.rows, "per_cell": float(n) / float(cells),
		"ms_total": _median(_total_ms), "ms_grid": _median(_grid_ms), "ms_field": _median(_field_ms),
		"ms_agents": _median(_agents_ms), "ms_events": _median(_events_ms), "ms_hash": _median(_hash_ms),
		"ms_upload": _median(_upload_ms), "history": _tick_ms.ordered(), "frame_ms": delta * 1000.0,
		"fps": Engine.get_frames_per_second(), "dropped": clock.dropped_seconds,
		"probe_text": probe_text, "events_text": events_text, "checksum_text": "checksum %s %s %s %s" % [hex.substr(0, 4), hex.substr(4, 4), hex.substr(8, 4), hex.substr(12, 4)],
		"snapshot_text": _snapshot_note, "replay_text": replay_text,
		"verify_state": state, "verify_text": verify_text,
		"verify_detail": verify_detail, "verify_progress": progress,
	}


## "1 shock", "2 shocks", "0 shocks": a count with its noun, singular only for one.
static func count_text(n: int, noun: String) -> String:
	return "%s %s" % [SwarmPalette.group(n), noun if n == 1 else noun + "s"]
