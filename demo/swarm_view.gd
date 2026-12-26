class_name SwarmView
extends Node2D
## Draws a SwarmSim: the density field of its grid, every agent as a MultiMesh dot, and the probe,
## shock waves and ruler on top. Positions reach the GPU once per tick (two float textures, previous and
## current); the dot shader interpolates between them with the clock's alpha.

const TEX_WIDTH := 256
const TEX_HEIGHT := SwarmSim.MAX_AGENTS / TEX_WIDTH
const PROBE_K := 24

var show_heat: bool = true:
	set(v):
		show_heat = v
		if _heat:
			_heat_mat.set_shader_parameter("amount", 1.0 if v else 0.0)
var show_dots: bool = true:
	set(v):
		show_dots = v
		if _dots:
			_dots.visible = v
## Microseconds spent in the last upload().
var upload_usec: int = 0
## Probe readout for the HUD.
var knn_found: int = 0
var knn_nearest: float = 0.0

var _sim: SwarmSim
var _alpha: float = 1.0
var _prev: PackedVector2Array = PackedVector2Array()
var _heat: ColorRect
var _heat_mat: ShaderMaterial
var _dots: MultiMeshInstance2D
var _dots_mat: ShaderMaterial
var _multimesh: MultiMesh
var _quad: QuadMesh
var _img_now: Image
var _img_prev: Image
var _tex_now: ImageTexture
var _tex_prev: ImageTexture
var _img_density: Image
var _tex_density: ImageTexture
var _clip: Control
var _cells: int = 1
var _knn: PackedInt32Array = PackedInt32Array()
var _pending_shocks: Array[Dictionary] = []
var _overlay: Node2D
var _marks: Node2D


func setup(sim: SwarmSim) -> void:
	_sim = sim
	var size := SwarmSim.WORLD.size
	# Heat and dots live in a clipping control: an agent pushed past a soft wall is not drawn outside.
	_clip = Control.new()
	_clip.size = size
	_clip.clip_contents = true
	_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_clip)
	_heat = ColorRect.new()
	_heat.size = size
	_heat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heat_mat = ShaderMaterial.new()
	_heat_mat.shader = preload("res://demo/shaders/heat.gdshader")
	_heat.material = _heat_mat
	_clip.add_child(_heat)
	_cells = sim.grid.cols * sim.grid.rows
	_img_density = Image.create_empty(sim.grid.cols, sim.grid.rows, false, Image.FORMAT_RF)
	_tex_density = ImageTexture.create_from_image(_img_density)
	_heat_mat.set_shader_parameter("density_tex", _tex_density)
	_heat_mat.set_shader_parameter("grid_size", Vector2(sim.grid.cols, sim.grid.rows))
	_heat_mat.set_shader_parameter("ground", SwarmPalette.FIELD)
	_heat_mat.set_shader_parameter("fill_high", SwarmPalette.HEAT_HIGH)
	_heat_mat.set_shader_parameter("line", SwarmPalette.HEAT_LINE)

	_img_now = Image.create_empty(TEX_WIDTH, TEX_HEIGHT, false, Image.FORMAT_RGF)
	_img_prev = Image.create_empty(TEX_WIDTH, TEX_HEIGHT, false, Image.FORMAT_RGF)
	_tex_now = ImageTexture.create_from_image(_img_now)
	_tex_prev = ImageTexture.create_from_image(_img_prev)
	_quad = QuadMesh.new()
	_quad.size = Vector2(2.4, 2.4)
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_2D
	_multimesh.mesh = _quad
	_multimesh.instance_count = SwarmSim.MAX_AGENTS
	for i in SwarmSim.MAX_AGENTS:
		_multimesh.set_instance_transform_2d(i, Transform2D.IDENTITY)
	_multimesh.visible_instance_count = 0
	_dots = MultiMeshInstance2D.new()
	_dots.multimesh = _multimesh
	_dots_mat = ShaderMaterial.new()
	_dots_mat.shader = preload("res://demo/shaders/dots.gdshader")
	_dots_mat.set_shader_parameter("pos_now", _tex_now)
	_dots_mat.set_shader_parameter("pos_prev", _tex_prev)
	_dots_mat.set_shader_parameter("tex_width", TEX_WIDTH)
	_dots_mat.set_shader_parameter("ink", SwarmPalette.INK)
	_dots.material = _dots_mat
	_clip.add_child(_dots)
	# The probe and the shock waves are drawn inside the clip as well, so a ring near the edge stops at the
	# frame. The ruler, the frame and the pending-shock labels stay outside it, on the overlay.
	_marks = Node2D.new()
	_marks.draw.connect(_draw_marks)
	_clip.add_child(_marks)
	_overlay = Node2D.new()
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	reset_prev()
	upload()


## Remember the positions before a step, for interpolation.
func capture_prev() -> void:
	_prev = _sim.agents.vec2(&"pos").duplicate()


## After a restore or a resize jump: no interpolation from stale positions.
func reset_prev() -> void:
	capture_prev()


## Send the current tick to the GPU (positions, previous positions, density).
func upload() -> void:
	var t0 := Time.get_ticks_usec()
	var n := _sim.agents.count
	_multimesh.visible_instance_count = n
	_quad.size = Vector2.ONE * clampf(3.0 - float(n) / 20000.0, 1.5, 2.6)
	# Many agents overlap: dim each one so 40 000 do not burn the field white.
	_dots_mat.set_shader_parameter("dim", clampf(1.15 - float(n) / 60000.0, 0.5, 1.0))
	_write_positions(_img_now, _tex_now, _sim.agents.vec2(&"pos"))
	_write_positions(_img_prev, _tex_prev, _prev)
	if _sim.density.size() == _cells:
		_img_density.set_data(_sim.grid.cols, _sim.grid.rows, false, Image.FORMAT_RF, _sim.density.to_byte_array())
		_tex_density.update(_img_density)
	# Full fill at five times the mean density, so 2 500 and 40 000 agents read on the same scale.
	var mean := float(n) / float(_cells)
	_heat_mat.set_shader_parameter("ref_count", maxf(6.0, mean * 5.0))
	upload_usec = Time.get_ticks_usec() - t0
	_update_probe()
	_overlay.queue_redraw()
	_marks.queue_redraw()


func set_alpha(a: float) -> void:
	_alpha = a
	_dots_mat.set_shader_parameter("alpha", a)


## Show where a requested shock will land and when.
func note_shock(world_pos: Vector2, due_tick: int) -> void:
	_pending_shocks.append({"pos": world_pos, "due": due_tick})


func _write_positions(img: Image, tex: ImageTexture, pos: PackedVector2Array) -> void:
	var bytes := pos.to_byte_array()
	bytes.resize(TEX_WIDTH * TEX_HEIGHT * 8)
	img.set_data(TEX_WIDTH, TEX_HEIGHT, false, Image.FORMAT_RGF, bytes)
	tex.update(img)


func _update_probe() -> void:
	knn_found = 0
	knn_nearest = 0.0
	if not _sim.probe_on:
		return
	var d2 := PackedFloat64Array()
	knn_found = _sim.grid.query_knn(_sim.probe_pos, PROBE_K, _knn, d2)
	if knn_found > 0:
		knn_nearest = sqrt(d2[0])


func _process(_delta: float) -> void:
	_overlay.queue_redraw()
	_marks.queue_redraw()


func _draw_overlay() -> void:
	var o := _overlay
	var size := SwarmSim.WORLD.size
	var font: Font = SwarmPalette.FONT_REGULAR
	# Frame and ruler.
	o.draw_rect(Rect2(Vector2.ZERO, size), SwarmPalette.RULE_STRONG, false, 1.0)
	for x in range(0, int(size.x) + 1, 50):
		var long := x % 200 == 0
		o.draw_line(Vector2(x, size.y), Vector2(x, size.y + (7 if long else 3)), SwarmPalette.RULE_STRONG, 1.0)
		if long and x < int(size.x):
			o.draw_string(font, Vector2(x + 3, size.y + 14), str(x), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, SwarmPalette.MUTED)
	o.draw_string(font, Vector2(size.x - 120, size.y + 14), "%d × %d units" % [int(size.x), int(size.y)], HORIZONTAL_ALIGNMENT_RIGHT, 117, 9, SwarmPalette.MUTED)
	for y in range(0, int(size.y) + 1, 50):
		var long := y % 200 == 0
		o.draw_line(Vector2(-(7 if long else 3), y), Vector2(0, y), SwarmPalette.RULE_STRONG, 1.0)
	# Pending shocks: a dashed ring with the ticks left.
	var tick := _sim.tick
	var still: Array[Dictionary] = []
	for s in _pending_shocks:
		var left: int = int(s.due) - tick
		if left < 0:
			continue
		still.append(s)
		var p: Vector2 = s.pos
		for k in 24:
			var a0 := TAU * float(k) / 24.0
			o.draw_arc(p, 18.0, a0, a0 + TAU / 48.0, 4, SwarmPalette.INK, 1.5, true)
		o.draw_line(p + Vector2(-4, 0), p + Vector2(4, 0), SwarmPalette.INK, 1.0)
		o.draw_line(p + Vector2(0, -4), p + Vector2(0, 4), SwarmPalette.INK, 1.0)
		var label := "SHOCK T-%d" % left
		var lw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		o.draw_rect(Rect2(p + Vector2(22, -16), Vector2(lw + 8, 15)), SwarmPalette.GROUND, true)
		o.draw_rect(Rect2(p + Vector2(22, -16), Vector2(lw + 8, 15)), SwarmPalette.RULE_STRONG, false, 1.0)
		o.draw_string(font, p + Vector2(26, -5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SwarmPalette.INK)
	_pending_shocks = still


# Inside the clipping control: the shock wave and the probe.
func _draw_marks() -> void:
	var o := _marks
	# Shock wave after it fired.
	var since := _sim.tick - _sim.last_shock_tick
	if since >= 0 and since < 24:
		var f := (float(since) + _alpha) / 24.0
		var r := SwarmSim.SHOCK_RADIUS * (0.25 + 0.75 * sqrt(f))
		var c := SwarmPalette.INK
		c.a = 0.85 * (1.0 - f)
		o.draw_arc(_sim.last_shock_pos, r, 0.0, TAU, 128, c, 1.5, true)
		c.a *= 0.4
		o.draw_arc(_sim.last_shock_pos, SwarmSim.SHOCK_RADIUS, 0.0, TAU, 128, c, 1.0, true)
	# Probe: radius ring, k nearest agents, crosshair.
	if _sim.probe_on:
		var p := _sim.probe_pos
		var ring := SwarmPalette.INK
		ring.a = 0.75
		o.draw_arc(p, SwarmSim.PROBE_RADIUS, 0.0, TAU, 128, ring, 1.0, true)
		var pos := _sim.agents.vec2(&"pos")
		var line := SwarmPalette.INK
		line.a = 0.45
		for j in knn_found:
			var i := _knn[j]
			if i >= pos.size():
				continue
			var a: Vector2 = _prev[i] if i < _prev.size() else pos[i]
			var q := a.lerp(pos[i], _alpha)
			o.draw_line(p, q, line, 1.0, true)
			o.draw_arc(q, 3.5, 0.0, TAU, 12, SwarmPalette.INK, 1.0, true)
		for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			o.draw_line(p + d * 5.0, p + d * 12.0, SwarmPalette.INK, 1.0)
