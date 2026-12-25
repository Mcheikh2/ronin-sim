class_name SwarmSim
extends RefCounted
## The demo's simulation, built only from Ronin Sim parts: thousands of agents ride a slowly changing
## curl-noise flow field and drift away from crowded grid cells. A probe (the mouse) and delayed shock
## waves push them; gusts, scheduled from their own random stream, shift the field.
##
## Everything here is deterministic: integer inputs, PCG32 streams, a hash-based noise, and only
## + - * / and sqrt on floats (no sin, cos or pow, whose results can differ between platforms), plus
## bilinear resampling in native Image code, which is the same float arithmetic run by the engine.
## It is also the replay driver used by the demo, the tests and the benchmarks.

const SCHEMA := 1
const WORLD := Rect2(0.0, 0.0, 1200.0, 848.0)
const CELL := 16.0
const FIELD_CELL := 32.0
const NOISE_SPACING := 4 # field cells per noise lattice cell
const TICKS_PER_SECOND := 30
const DT := 1.0 / 30.0
const NOISE_PERIOD := 150 # ticks between noise keyframes
const DEFAULT_COUNT := 10000
const MAX_AGENTS := 65536

## Input commands come in triples [command, a, b]. Positions are fixed point: round(units * FIXED).
const CMD_PROBE := 1
const CMD_PROBE_OFF := 2
const CMD_SHOCK := 3
const CMD_RESIZE := 4
const FIXED := 16.0

const EV_GUST := 1
const EV_SHOCK := 2

const PROBE_RADIUS := 90.0
const PROBE_PUSH := 9.0
const SHOCK_RADIUS := 180.0
const SHOCK_PUSH := 150.0
const SHOCK_DELAY := 9
const FLOW_SPEED := 600.0 # units per second per unit of potential change across one field cell
const SWIRL := 0.35
const SEPARATION := 4.0
const BLEND := 0.07
const WALL := 24.0
const WALL_PUSH := 0.6

const HASH_SECTIONS: PackedStringArray = ["agents.ids", "agents.pos", "agents.vel", "agents.gain", "events", "world"]

var seed_value: int = 0
var tick: int = 0
var agents: RoninEntities
var grid: RoninGrid
var events: RoninEventQueue
var rng_spawn: RoninRng
var rng_gust: RoninRng
var probe_on: bool = false
var probe_pos: Vector2 = Vector2.ZERO
var flow_offset: int = 0
var last_shock_tick: int = -1000
var last_shock_pos: Vector2 = Vector2.ZERO
var shocks: int = 0
var gusts: int = 0
## Debug aid for the desync demonstration: when tick equals this, one agent is nudged off course.
var sabotage_tick: int = -1

## Agents caught by the probe in the last step (not state; for display).
var probe_hits: int = 0
## Smoothed agents per grid cell that the last step steered by (derived each step, not state).
var density: PackedFloat32Array = PackedFloat32Array()
## Timings of the last step in microseconds (not state).
var usec_grid: int = 0
var usec_events: int = 0
var usec_field: int = 0
var usec_agents: int = 0
var usec_step: int = 0

var _fcols: int = 0
var _frows: int = 0
var _psi: PackedFloat32Array = PackedFloat32Array()
var _flow: PackedVector2Array = PackedVector2Array()
var _steer: PackedVector2Array = PackedVector2Array()
var _lattice_a: PackedFloat32Array = PackedFloat32Array()
var _lattice_b: PackedFloat32Array = PackedFloat32Array()
var _query: PackedInt32Array = PackedInt32Array()


## Start a new world with [param count] agents.
func setup(seed_in: int, count: int) -> void:
	_build_structures()
	seed_value = seed_in
	tick = 0
	var root := RoninRng.new(seed_in)
	rng_spawn = root.derive_named("spawn")
	rng_gust = root.derive_named("gust")
	probe_on = false
	probe_pos = Vector2.ZERO
	flow_offset = 0
	last_shock_tick = -1000
	last_shock_pos = Vector2.ZERO
	shocks = 0
	gusts = 0
	_spawn(count)
	events.schedule(rng_gust.range_int(60, 120), EV_GUST)


## Advance one tick, applying [param inputs] (triples of [command, a, b]).
func step(inputs: PackedInt32Array = PackedInt32Array()) -> void:
	var t0 := Time.get_ticks_usec()
	for k in range(0, inputs.size() - 2, 3):
		_apply_command(inputs[k], inputs[k + 1], inputs[k + 2])
	var pos := agents.vec2(&"pos")
	var n := agents.count
	grid.rebuild(pos, n)
	var t1 := Time.get_ticks_usec()
	while events.pop_due(tick):
		match events.kind:
			EV_GUST:
				flow_offset += rng_gust.range_int(40, 110)
				gusts += 1
				events.schedule(tick + rng_gust.range_int(90, 160), EV_GUST)
			EV_SHOCK:
				_shock(Vector2(float(events.a), events.b) / FIXED)
	var t2 := Time.get_ticks_usec()
	_compute_field()
	var t3 := Time.get_ticks_usec()
	_move_agents()
	tick += 1
	var t4 := Time.get_ticks_usec()
	usec_grid = t1 - t0
	usec_events = t2 - t1
	usec_field = t3 - t2
	usec_agents = t4 - t3
	usec_step = t4 - t0


## Encode a probe position as an input triple.
static func probe_command(world_pos: Vector2) -> PackedInt32Array:
	return PackedInt32Array([CMD_PROBE, int(round(world_pos.x * FIXED)), int(round(world_pos.y * FIXED))])


static func shock_command(world_pos: Vector2) -> PackedInt32Array:
	return PackedInt32Array([CMD_SHOCK, int(round(world_pos.x * FIXED)), int(round(world_pos.y * FIXED))])


static func resize_command(count: int) -> PackedInt32Array:
	return PackedInt32Array([CMD_RESIZE, count, 0])


static func probe_off_command() -> PackedInt32Array:
	return PackedInt32Array([CMD_PROBE_OFF, 0, 0])


## The whole state as named sections (see HASH_SECTIONS).
func state_hash() -> RoninStateHash:
	var h := RoninStateHash.new()
	agents.hash_into(h, "agents.")
	events.hash_into(h, &"events")
	h.section(&"world")
	h.add_int(tick)
	h.add_int(seed_value)
	h.add_int(1 if probe_on else 0)
	h.add_float(probe_pos.x)
	h.add_float(probe_pos.y)
	h.add_int(flow_offset)
	h.add_int(last_shock_tick)
	h.add_float(last_shock_pos.x)
	h.add_float(last_shock_pos.y)
	h.add_int(shocks)
	h.add_int(gusts)
	h.add_i64(rng_spawn.get_state())
	h.add_i64(rng_gust.get_state())
	return h


func checksum() -> int:
	return state_hash().digest()


## Serialise the state.
func save() -> PackedByteArray:
	var w := RoninSnapshotWriter.new()
	w.put_int(&"seed", seed_value)
	w.put_int(&"tick", tick)
	w.put_int(&"probe_on", 1 if probe_on else 0)
	w.put_float(&"probe_x", probe_pos.x)
	w.put_float(&"probe_y", probe_pos.y)
	w.put_int(&"flow_offset", flow_offset)
	w.put_int(&"last_shock_tick", last_shock_tick)
	w.put_float(&"last_shock_x", last_shock_pos.x)
	w.put_float(&"last_shock_y", last_shock_pos.y)
	w.put_int(&"shocks", shocks)
	w.put_int(&"gusts", gusts)
	w.put_i64(&"rng.spawn", rng_spawn.get_state())
	w.put_i64(&"rng.gust", rng_gust.get_state())
	agents.write_to(w, "agents.")
	events.write_to(w, "events.")
	return w.finish(SCHEMA, tick)


## Restore a state written by [method save]. Leaves the simulation untouched on error.
func restore(bytes: PackedByteArray) -> Error:
	var snap := RoninSnapshot.from_bytes(bytes)
	if snap.error != OK:
		return snap.error
	if snap.schema != SCHEMA:
		return ERR_INVALID_DATA
	var fresh_agents := _new_agent_table(maxi(64, snap.get_int(&"agents.count")))
	var err := fresh_agents.read_from(snap, "agents.")
	if err != OK:
		return err
	var fresh_events := RoninEventQueue.new()
	err = fresh_events.read_from(snap, "events.")
	if err != OK:
		return err
	_build_structures()
	agents = fresh_agents
	events = fresh_events
	seed_value = snap.get_int(&"seed")
	tick = snap.get_int(&"tick")
	probe_on = snap.get_int(&"probe_on") != 0
	probe_pos = Vector2(snap.get_float(&"probe_x"), snap.get_float(&"probe_y"))
	flow_offset = snap.get_int(&"flow_offset")
	last_shock_tick = snap.get_int(&"last_shock_tick")
	last_shock_pos = Vector2(snap.get_float(&"last_shock_x"), snap.get_float(&"last_shock_y"))
	shocks = snap.get_int(&"shocks")
	gusts = snap.get_int(&"gusts")
	rng_spawn = RoninRng.new()
	rng_spawn.set_state(snap.get_i64(&"rng.spawn"))
	rng_gust = RoninRng.new()
	rng_gust.set_state(snap.get_i64(&"rng.gust"))
	return OK


# --- replay driver ---------------------------------------------------------------------------------

func replay_reset(seed_in: int, start_state: PackedByteArray) -> void:
	if start_state.is_empty():
		setup(seed_in, DEFAULT_COUNT)
	else:
		var err := restore(start_state)
		assert(err == OK, "SwarmSim: replay start state does not load")


func replay_step(_tick: int, inputs: PackedInt32Array) -> void:
	step(inputs)


func replay_checksum() -> int:
	return checksum()


func replay_section_digests() -> PackedInt64Array:
	return state_hash().section_digests()


# --- internals -------------------------------------------------------------------------------------

func _new_agent_table(capacity: int) -> RoninEntities:
	var table := RoninEntities.new(capacity)
	table.add_column(&"pos", RoninEntities.Type.VEC2)
	table.add_column(&"vel", RoninEntities.Type.VEC2)
	table.add_column(&"gain", RoninEntities.Type.F32, 1.0)
	return table


@warning_ignore("integer_division")
func _build_structures() -> void:
	agents = _new_agent_table(DEFAULT_COUNT)
	grid = RoninGrid.new(WORLD, CELL)
	events = RoninEventQueue.new()
	_fcols = int(ceil(WORLD.size.x / FIELD_CELL))
	_frows = int(ceil(WORLD.size.y / FIELD_CELL))
	_psi.resize((_fcols + 1) * (_frows + 1))
	_flow.resize(_fcols * _frows)
	_steer.resize(grid.cols * grid.rows)
	var lat_cols := _fcols / NOISE_SPACING + 2
	var lat_rows := _frows / NOISE_SPACING + 2
	_lattice_a.resize(lat_cols * lat_rows)
	_lattice_b.resize(lat_cols * lat_rows)


func _apply_command(cmd: int, a: int, b: int) -> void:
	match cmd:
		CMD_PROBE:
			probe_on = true
			probe_pos = Vector2(float(a), float(b)) / FIXED
		CMD_PROBE_OFF:
			probe_on = false
		CMD_SHOCK:
			events.schedule(tick + SHOCK_DELAY, EV_SHOCK, 0, a, float(b))
		CMD_RESIZE:
			_resize(clampi(a, 0, MAX_AGENTS))


func _resize(target: int) -> void:
	if target > agents.count:
		_spawn(target - agents.count)
	while agents.count > target:
		agents.despawn(agents.id_at(agents.count - 1))


## New agents appear in a disc around the centre, still, each with its own speed gain.
func _spawn(n: int) -> void:
	agents.reserve(agents.count + n)
	var pos := agents.vec2(&"pos")
	var gain := agents.f32(&"gain")
	var centre := WORLD.get_center()
	var radius := 0.42 * minf(WORLD.size.x, WORLD.size.y)
	for k in n:
		agents.spawn()
		var i := agents.count - 1
		var offset := Vector2.ZERO
		while true:
			offset = Vector2(rng_spawn.range_float(-1.0, 1.0), rng_spawn.range_float(-1.0, 1.0))
			if offset.length_squared() <= 1.0:
				break
		pos[i] = centre + offset * radius
		gain[i] = rng_spawn.range_float(0.65, 1.35)


func _shock(at: Vector2) -> void:
	shocks += 1
	last_shock_tick = tick
	last_shock_pos = at
	var pos := agents.vec2(&"pos")
	var vel := agents.vec2(&"vel")
	grid.query_radius(at, SHOCK_RADIUS, _query)
	for i in _query:
		var d := pos[i] - at
		var l := d.length()
		if l > 0.001:
			vel[i] += d * ((1.0 - l / SHOCK_RADIUS) * SHOCK_PUSH / l)


## Flow field: curl of a scalar potential = value noise (blended between two keyframes) + a gentle
## bowl that makes the whole swarm circulate. Then per density cell: flow + push down the density gradient.
@warning_ignore("integer_division")
func _compute_field() -> void:
	var tau := tick + flow_offset
	var frame := tau / NOISE_PERIOD
	var s := float(tau % NOISE_PERIOD) / float(NOISE_PERIOD)
	s = s * s * (3.0 - 2.0 * s)
	var lat_cols := _fcols / NOISE_SPACING + 2
	var lat_rows := _frows / NOISE_SPACING + 2
	for ly in lat_rows:
		for lx in lat_cols:
			var key := lx + 1013 * ly
			_lattice_a[ly * lat_cols + lx] = RoninRng.hash_unit(seed_value, key, frame)
			_lattice_b[ly * lat_cols + lx] = RoninRng.hash_unit(seed_value, key, frame + 1)
	var lat_a := _lattice_a
	var lat_b := _lattice_b
	var psi := _psi
	var vcols := _fcols + 1
	var inv_spacing := 1.0 / float(NOISE_SPACING)
	var cx := float(_fcols) * 0.5
	var cy := float(_frows) * 0.5
	var bowl := SWIRL / (cx * cx + cy * cy)
	for vy in _frows + 1:
		var u := float(vy) * inv_spacing
		var ly0 := int(u)
		var fy := u - float(ly0)
		fy = fy * fy * (3.0 - 2.0 * fy)
		var dy := float(vy) - cy
		for vx in vcols:
			var w := float(vx) * inv_spacing
			var lx0 := int(w)
			var fx := w - float(lx0)
			fx = fx * fx * (3.0 - 2.0 * fx)
			var j := ly0 * lat_cols + lx0
			var a00 := lat_a[j] + (lat_b[j] - lat_a[j]) * s
			var a10 := lat_a[j + 1] + (lat_b[j + 1] - lat_a[j + 1]) * s
			var a01 := lat_a[j + lat_cols] + (lat_b[j + lat_cols] - lat_a[j + lat_cols]) * s
			var a11 := lat_a[j + lat_cols + 1] + (lat_b[j + lat_cols + 1] - lat_a[j + lat_cols + 1]) * s
			var top := a00 + (a10 - a00) * fx
			var bottom := a01 + (a11 - a01) * fx
			var dx := float(vx) - cx
			psi[vy * vcols + vx] = top + (bottom - top) * fy + bowl * (dx * dx + dy * dy)
	var flow := _flow
	var k := FLOW_SPEED * 0.5
	for fy2 in _frows:
		for fx2 in _fcols:
			var v0 := fy2 * vcols + fx2
			var p00 := psi[v0]
			var p10 := psi[v0 + 1]
			var p01 := psi[v0 + vcols]
			var p11 := psi[v0 + vcols + 1]
			# velocity = (d psi / dy, -d psi / dx)
			flow[fy2 * _fcols + fx2] = Vector2((p01 + p11 - p00 - p10) * k, (p00 + p01 - p10 - p11) * k)
	# Resampling runs in native Image code: the flow is upsampled to the density grid and the per-cell
	# counts are blurred (half size and back, bilinear), so the steering has no 32- or 16-unit steps.
	var gcols := grid.cols
	var grows := grid.rows
	var flow_img := Image.create_from_data(_fcols, _frows, false, Image.FORMAT_RGF, flow.to_byte_array())
	flow_img.resize(gcols, grows, Image.INTERPOLATE_BILINEAR)
	var flow_fine := flow_img.get_data().to_vector2_array()
	var counts_f := PackedFloat32Array(Array(grid.cell_counts()))
	var dens_img := Image.create_from_data(gcols, grows, false, Image.FORMAT_RF, counts_f.to_byte_array())
	dens_img.resize((gcols + 1) / 2, (grows + 1) / 2, Image.INTERPOLATE_BILINEAR)
	dens_img.resize(gcols, grows, Image.INTERPOLATE_BILINEAR)
	var dens := dens_img.get_data().to_float32_array()
	density = dens
	var steer := _steer
	for gy in grows:
		var row := gy * gcols
		var up_off := -gcols if gy > 0 else 0
		var down_off := gcols if gy < grows - 1 else 0
		for gx in gcols:
			var c := row + gx
			var left := dens[c - 1] if gx > 0 else dens[c]
			var right := dens[c + 1] if gx < gcols - 1 else dens[c]
			steer[c] = flow_fine[c] + Vector2(left - right, dens[c + up_off] - dens[c + down_off]) * SEPARATION


func _move_agents() -> void:
	var pos := agents.vec2(&"pos")
	var vel := agents.vec2(&"vel")
	var gain := agents.f32(&"gain")
	probe_hits = 0
	if probe_on:
		probe_hits = grid.query_radius(probe_pos, PROBE_RADIUS, _query)
		for i in _query:
			var d := pos[i] - probe_pos
			var l := d.length()
			if l > 0.001:
				vel[i] += d * ((1.0 - l / PROBE_RADIUS) * PROBE_PUSH / l)
	if sabotage_tick == tick and agents.count > 0:
		vel[agents.count >> 1] += Vector2(0.001, 0.0)
	var cell_of := grid.point_cells()
	var steer := _steer
	var lo_x := WORLD.position.x + WALL
	var hi_x := WORLD.end.x - WALL
	var lo_y := WORLD.position.y + WALL
	var hi_y := WORLD.end.y - WALL
	for i in agents.count:
		var v := vel[i]
		v += (steer[cell_of[i]] * gain[i] - v) * BLEND
		var p := pos[i]
		if p.x < lo_x:
			v.x += (lo_x - p.x) * WALL_PUSH
		elif p.x > hi_x:
			v.x -= (p.x - hi_x) * WALL_PUSH
		if p.y < lo_y:
			v.y += (lo_y - p.y) * WALL_PUSH
		elif p.y > hi_y:
			v.y -= (p.y - hi_y) * WALL_PUSH
		vel[i] = v
		pos[i] = p + v * DT
