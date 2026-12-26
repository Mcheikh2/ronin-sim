class_name SwarmTour
extends RefCounted
## Screenshot tour for the swarm study, run only with `-- --ronin-shots="<dir>"`.
## It drives the demo through the same input path a person uses: mouse and key events are pushed with
## Input.parse_input_event and arrive in main.gd's _unhandled_input. Events carry DEVICE so a real mouse
## resting over the window during capture cannot interfere. Waits are counted in simulation ticks, so
## the shots show the same moments whatever the monitor's refresh rate.

const DEVICE := 77

var _main: Node2D


func run(main: Node2D) -> void:
	_main = main
	# Motion events are merged per frame by default. Delivering each tour event on its own keeps a real
	# mouse moving over the window from merging with them (the likely cause of one lost probe move).
	Input.use_accumulated_input = false
	var sim: SwarmSim = main.get("sim")
	print("[tour] seed %d, %d agents" % [sim.seed_value, sim.agents.count])
	await _wait_ticks(330)
	await RoninCapture.shot("01-swarm-10k")
	_log("01")

	# Probe: radius query + 24 nearest neighbours around the densest cell.
	var dense := _densest_point(sim, Vector2.ZERO)
	await _probe_to(dense)
	await _wait_ticks(18)
	await RoninCapture.shot("02-probe-knn")
	_log("02")

	# Two shocks: the first has fired (wave visible), the second is still scheduled in the event queue.
	var a := _densest_point(sim, dense)
	_click(a)
	await _wait_ticks(12)
	var b := Vector2(SwarmSim.WORLD.size.x - a.x, SwarmSim.WORLD.size.y - a.y).clamp(Vector2(120, 120), SwarmSim.WORLD.size - Vector2(120, 120))
	_click(b)
	await _wait_ticks(2)
	await RoninCapture.shot("03-shock-events", 2)
	_log("03")

	# Save a snapshot, let the swarm run on, verify the whole recording.
	_key(KEY_F5)
	await _wait_ticks(60)
	_key(KEY_V)
	await _wait_verify()
	await RoninCapture.shot("04-replay-match")
	_log("04")

	# Arm the desync injection and verify again: the report names the first divergent tick and sections.
	_key(KEY_X)
	await RoninCapture.frames(4)
	_key(KEY_V)
	await _wait_verify()
	_key(KEY_X)
	await RoninCapture.shot("05-desync-located")
	_log("05")

	# Density alone: dots off, probe off.
	_move(Vector2(SwarmSim.WORLD.size.x + 200.0, 300.0))
	_key(KEY_D)
	await _wait_ticks(15)
	await RoninCapture.shot("06-density-contours")
	_log("06")
	_key(KEY_D)

	# Stress: 40 000 agents.
	_key(KEY_4)
	await _wait_ticks(150)
	await _probe_to(_densest_point(sim, Vector2.ZERO))
	await _wait_ticks(8)
	await RoninCapture.shot("07-stress-40k")
	_log("07")

	# Restore the snapshot saved before shot 04 (back to 10 000 agents) and keep running.
	_key(KEY_F9)
	await _wait_ticks(30)
	await RoninCapture.shot("08-snapshot-restored")
	_log("08")

	# Wave 3: the probe near the right edge. Its ring and lines stop at the field's frame.
	await _probe_to(Vector2(SwarmSim.WORLD.size.x - 30.0, SwarmSim.WORLD.size.y * 0.5))
	await _wait_ticks(8)
	await RoninCapture.shot("12-probe-at-edge")
	_log("12")
	RoninCapture.finish()


## Move the probe with a mouse event and check that the simulation received it; resend if it did not.
func _probe_to(world_pos: Vector2) -> void:
	var sim: SwarmSim = _main.get("sim")
	for attempt in 3:
		_move(world_pos)
		await _wait_ticks(2)
		if sim.probe_on and sim.probe_pos.distance_to(world_pos) < 0.5:
			return
		print("[tour] probe move to %s not applied yet (attempt %d)" % [world_pos, attempt + 1])


## Let the simulation advance [param n] ticks (frames keep rendering meanwhile). Pushed input is
## handled on the next frame, so wait for that first: a restore must not move the target tick.
func _wait_ticks(n: int) -> void:
	await RoninCapture.frames(2)
	var sim: SwarmSim = _main.get("sim")
	var target := sim.tick + n
	var guard := 0
	while sim.tick < target and guard < 60000:
		await RoninCapture.frames(1)
		guard += 1


func _wait_verify() -> void:
	await RoninCapture.frames(2)
	var guard := 0
	while _main.get("verifier") != null and guard < 20000:
		await RoninCapture.frames(10)
		guard += 10


func _log(shot: String) -> void:
	var sim: SwarmSim = _main.get("sim")
	var report: RoninReplayReport = _main.get("verify_report")
	print("[tour] %s tick %d agents %d fps %d%s" % [shot, sim.tick, sim.agents.count, Engine.get_frames_per_second(),
		"" if report == null else " | " + report.summary()])


## Centre of the grid cell holding the most agents, at least 160 units from [param avoid] (zero: no limit).
func _densest_point(sim: SwarmSim, avoid: Vector2) -> Vector2:
	var counts := sim.grid.cell_counts()
	var best := -1
	var best_n := -1
	for c in counts.size():
		var p := _cell_centre(sim, c)
		if avoid != Vector2.ZERO and p.distance_to(avoid) < 160.0:
			continue
		if p.x < 60.0 or p.y < 60.0 or p.x > SwarmSim.WORLD.size.x - 60.0 or p.y > SwarmSim.WORLD.size.y - 60.0:
			continue
		if counts[c] > best_n:
			best_n = counts[c]
			best = c
	return SwarmSim.WORLD.get_center() if best < 0 else _cell_centre(sim, best)


@warning_ignore("integer_division")
func _cell_centre(sim: SwarmSim, c: int) -> Vector2:
	return Vector2((float(c % sim.grid.cols) + 0.5) * SwarmSim.CELL, (float(c / sim.grid.cols) + 0.5) * SwarmSim.CELL)


func _to_screen(world_pos: Vector2) -> Vector2:
	return world_pos + _main.get("view").position


func _move(world_pos: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.device = DEVICE
	e.position = _to_screen(world_pos)
	e.global_position = e.position
	Input.parse_input_event(e)


func _click(world_pos: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.device = DEVICE
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = _to_screen(world_pos)
		e.global_position = e.position
		Input.parse_input_event(e)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.device = DEVICE
		e.keycode = code
		e.physical_keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)
