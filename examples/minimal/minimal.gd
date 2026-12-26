extends Node2D
## Example 5: the smallest in-game setup. A RoninClock runs a fixed 30 Hz step from _process, the
## simulation lives in a RoninEntities table, and drawing interpolates between the last two ticks.
##
##   "$GODOT" --path . res://examples/minimal/minimal.tscn
##
## Click to push the dots away from the mouse; the click becomes an input applied on the next tick.

const COUNT := 800
const AREA := Rect2(40, 40, 720, 520)

var clock := RoninClock.new(30, 4)
var rng := RoninRng.new(1234)
var dots := RoninEntities.new(COUNT)
var tick: int = 0
var _prev := PackedVector2Array()
var _pending_push := Vector2.INF


func _ready() -> void:
	dots.add_column(&"pos", RoninEntities.Type.VEC2)
	dots.add_column(&"vel", RoninEntities.Type.VEC2)
	dots.spawn_many(COUNT)
	var pos := dots.vec2(&"pos")
	for i in dots.count:
		pos[i] = AREA.get_center() + Vector2(rng.range_float(-80, 80), rng.range_float(-80, 80))
	_prev = pos.duplicate()


func _process(delta: float) -> void:
	clock.advance(delta, _step)
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	# Left button only (the wheel also sends pressed button events), at the click's own position.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_pending_push = (make_input_local(event) as InputEventMouseButton).position


func _step() -> void:
	var pos := dots.vec2(&"pos")
	var vel := dots.vec2(&"vel")
	_prev = pos.duplicate()
	var push := _pending_push
	_pending_push = Vector2.INF
	for i in dots.count:
		var v := vel[i] * 0.98 + Vector2(rng.range_float(-1, 1), rng.range_float(-1, 1)) * 6.0
		if push != Vector2.INF:
			var d := pos[i] - push
			var l := d.length()
			if l > 0.001 and l < 150.0:
				v += d / l * (150.0 - l)
		var p := pos[i] + v * clock.tick_seconds
		if not AREA.has_point(p):
			v = -v
			p = pos[i]
		pos[i] = p
		vel[i] = v
	tick += 1


func _draw() -> void:
	draw_rect(AREA, Color(0.3, 0.3, 0.28), false, 1.0)
	var pos := dots.vec2(&"pos")
	for i in dots.count:
		draw_circle(_prev[i].lerp(pos[i], clock.alpha), 1.6, Color(0.92, 0.91, 0.88))
	draw_string(ThemeDB.fallback_font, Vector2(40, 30), "tick %d  alpha %.2f  click to push" % [tick, clock.alpha])
