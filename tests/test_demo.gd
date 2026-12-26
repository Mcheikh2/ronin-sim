extends "res://tests/test_suite.gd"
## The demo's HUD and drawing, and the minimal example's click (wave 3). The scenes are instanced in the
## headless tree, so their _ready runs; no frame is drawn, and the tests call the same methods the keys,
## the mouse and the frame loop call.

const MAIN_SCENE := "res://demo/main.tscn"
const MINIMAL_SCENE := "res://examples/minimal/minimal.tscn"


func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


func _main() -> Node2D:
	var main: Node2D = (load(MAIN_SCENE) as PackedScene).instantiate()
	_root().add_child(main)
	return main


# Wave 3: the HUD said "1 shocks" and "1 gusts".
func test_hud_counts_one_shock_and_one_gust_in_the_singular() -> void:
	var main := _main()
	var sim: SwarmSim = main.get("sim")
	sim.shocks = 1
	sim.gusts = 1
	var one: String = main.call("_hud_data", 0.016)["events_text"]
	check(one.contains(" · 1 shock · 1 gust"), "one of each reads in the singular: " + one)
	sim.shocks = 2
	sim.gusts = 0
	var more: String = main.call("_hud_data", 0.016)["events_text"]
	check(more.ends_with(" · 2 shocks · 0 gusts"), "other counts read in the plural: " + more)
	main.free()


# Wave 3: after F9 (or a recording rollover) the previous recording's verdict stayed on the HUD
# (capture 08 of wave 1), although the recording it described was gone.
func test_a_new_recording_clears_the_previous_verdict() -> void:
	var main := _main()
	var sim: SwarmSim = main.get("sim")
	var report := RoninReplayReport.new()
	report.ok = true
	report.checks_total = 10
	report.checks_passed = 10
	main.set("verify_report", report)
	check_eq(main.call("_hud_data", 0.016)["verify_state"], "match", "the verdict is shown")
	# F9 without touching user://: the in-memory snapshot is what load_snapshot() restores first.
	main.set("_snapshot", sim.save())
	main.call("load_snapshot")
	check_eq(main.call("_hud_data", 0.016)["verify_state"], "idle", "after F9 the old verdict is gone")
	check(main.get("verify_report") == null, "and the report is dropped")
	main.free()


# Wave 3: the probe ring (radius 90) was drawn outside the field's frame when the probe sat near an edge.
func test_probe_and_shock_wave_are_drawn_inside_the_field_clip() -> void:
	var main := _main()
	var view: Node = main.get("view")
	var marks: Variant = view.get("_marks")
	if not check(marks is Node2D, "the view has a layer for the probe and the shock wave"):
		main.free()
		return
	var clip := (marks as Node2D).get_parent() as Control
	check(clip != null and clip.clip_contents, "that layer sits in a clipping control")
	if clip != null:
		check_eq(clip.size, SwarmSim.WORLD.size, "the clip is the field")
	main.free()


# Wave 3: the minimal example took the viewport's mouse position instead of the click's, and pushed
# on any pressed button, the wheel included.
func test_minimal_example_pushes_on_a_left_click_at_its_position() -> void:
	var node: Node2D = (load(MINIMAL_SCENE) as PackedScene).instantiate()
	_root().add_child(node)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(300, 250)
	click.global_position = click.position
	node.call("_unhandled_input", click)
	check_eq(node.get("_pending_push"), Vector2(300, 250), "the push lands where the click is")
	node.set("_pending_push", Vector2.INF)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(500, 300)
	node.call("_unhandled_input", wheel)
	check_eq(node.get("_pending_push"), Vector2.INF, "the wheel does not push")
	# Through the viewport's own input path as well (in the viewport's coordinates: the headless window is
	# far smaller than the 1600 x 900 base size, so window coordinates would be scaled by the stretch).
	_root().push_input(click, true)
	check_eq(node.get("_pending_push"), Vector2(300, 250), "a click pushed into the viewport arrives")
	# One step with the push moves the dots away from it; the same step without the push does not as much.
	var calm: Node2D = (load(MINIMAL_SCENE) as PackedScene).instantiate()
	_root().add_child(calm)
	var centre: Vector2 = ((node.get_script() as GDScript).get_script_constant_map()["AREA"] as Rect2).get_center()
	node.set("_pending_push", centre)
	node.call("_step")
	calm.call("_step")
	var pushed := _mean_distance(node, centre)
	var still := _mean_distance(calm, centre)
	check(pushed > still + 1.0, "a push spreads the dots (mean distance %.2f with, %.2f without)" % [pushed, still])
	node.free()
	calm.free()


func _mean_distance(node: Node2D, from: Vector2) -> float:
	var dots: RoninEntities = node.get("dots")
	var pos := dots.vec2(&"pos")
	var total := 0.0
	for i in dots.count:
		total += pos[i].distance_to(from)
	return total / float(dots.count)
