extends SceneTree
## Wave-3 before and after measurements (VERIFICATION.md, "Wave 3 improvements"). The "before" numbers come
## from the same script copied into a checkout of commit 86e1bd7 (0.1.0). Run from the project folder:
##   "$GODOT" --headless --path . -s res://benchmarks/measure_wave3.gd -- --part=<part> [--file=<path>]
## Parts:
##   count_radius    RoninLinkedGrid.count_radius: 20,000 items, 2,000 queries of radius 40, 7 rounds
##   next_int        RoninRng.next_int(1000) and next_int(2^40): 1,000,000 calls each, 5 rounds
##   make_snapshot   writes a 16 MiB snapshot to --file (input for parse_snapshot)
##   parse_snapshot  RoninSnapshot.from_bytes on --file: time (median of 5) and static memory
##   minimal         static memory of examples/minimal/minimal.tscn after _ready and after 300 ticks
## Each part prints one line starting with "measure:". Memory comes from OS.get_static_memory_usage() and
## OS.get_static_memory_peak_usage(), which the debug (editor) binary tracks; run one part per process so
## an earlier part's peak cannot hide a later one's.

var _part := ""
var _file := ""
var _started := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--part="):
			_part = a.substr(7)
		elif a.begins_with("--file="):
			_file = a.substr(7)


# On the first frame, when the root window is in the tree (the minimal example needs its _ready).
func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	match _part:
		"count_radius":
			_count_radius()
		"next_int":
			_next_int()
		"make_snapshot":
			_make_snapshot()
		"parse_snapshot":
			_parse_snapshot()
		"minimal":
			_minimal()
		_:
			printerr("measure: unknown --part '%s'" % _part)
			quit(2)
			return false
	quit(0)
	return false


func _count_radius() -> void:
	var rng := RoninRng.new(7)
	var grid := RoninLinkedGrid.new(Rect2(0, 0, 1000, 700), 16.0, 20000)
	for i in 20000:
		grid.insert(i, Vector2(rng.range_float(0, 1000), rng.range_float(0, 700)))
	var centres := PackedVector2Array()
	for q in 2000:
		centres.append(Vector2(rng.range_float(0, 1000), rng.range_float(0, 700)))
	var rounds := PackedFloat64Array()
	var found := 0
	for r in 7:
		found = 0
		var t0 := Time.get_ticks_usec()
		for c in centres:
			found += grid.count_radius(c, 40.0)
		rounds.append(float(Time.get_ticks_usec() - t0) / 2000.0)
	rounds.sort()
	print("measure: count_radius %.2f us per call (median of 7 rounds of 2,000; min %.2f, max %.2f), %d items found per round" %
		[rounds[3], rounds[0], rounds[6], found])


func _next_int() -> void:
	var rng := RoninRng.new(11)
	var small := PackedFloat64Array()
	var wide := PackedFloat64Array()
	var sink := 0
	for r in 5:
		var t0 := Time.get_ticks_usec()
		for i in 1000000:
			sink ^= rng.next_int(1000)
		small.append(float(Time.get_ticks_usec() - t0) / 1000.0)
		t0 = Time.get_ticks_usec()
		for i in 1000000:
			sink ^= rng.next_int(1 << 40)
		wide.append(float(Time.get_ticks_usec() - t0) / 1000.0)
	small.sort()
	wide.sort()
	print("measure: next_int(1000) %.0f ns per call, next_int(2^40) %.0f ns per call (medians of 5 rounds of 1,000,000; sink %d)" %
		[small[2], wide[2], sink & 1])


func _make_snapshot() -> void:
	var rng := RoninRng.new(3)
	var big := PackedFloat32Array()
	big.resize(4 * 1024 * 1024)
	rng.fill_floats(big, 0, big.size(), -1.0, 1.0)
	var w := RoninSnapshotWriter.new()
	w.put_int(&"tick", 1234)
	w.put_f32(&"big", big)
	var bytes := w.finish(1, 1234)
	var err := RoninSnapshot.write_file(_file, bytes)
	print("measure: make_snapshot %d bytes to %s (%s)" % [bytes.size(), _file, error_string(err)])


func _parse_snapshot() -> void:
	var bytes := FileAccess.get_file_as_bytes(_file)
	var n := bytes.size()
	var u0 := OS.get_static_memory_usage()
	var p0 := OS.get_static_memory_peak_usage()
	var t0 := Time.get_ticks_usec()
	var snap := RoninSnapshot.from_bytes(bytes)
	var first_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var p1 := OS.get_static_memory_peak_usage()
	var u1 := OS.get_static_memory_usage()
	var ok := snap.error == OK and snap.count_of(&"big") == 4 * 1024 * 1024
	snap = null
	var times := PackedFloat64Array([first_ms])
	for r in 4:
		t0 = Time.get_ticks_usec()
		var s := RoninSnapshot.from_bytes(bytes)
		times.append(float(Time.get_ticks_usec() - t0) / 1000.0)
		ok = ok and s.error == OK
	times.sort()
	print("measure: parse_snapshot %d bytes, %.1f ms (median of 5), peak static memory %+.1f MiB above the usage before the parse (peak before it %+.1f MiB), %+.1f MiB kept by the snapshot, valid %s" %
		[n, times[2], float(p1 - u0) / 1048576.0, float(p0 - u0) / 1048576.0, float(u1 - u0) / 1048576.0, ok])


func _minimal() -> void:
	var u0 := OS.get_static_memory_usage()
	var node: Node2D = (load("res://examples/minimal/minimal.tscn") as PackedScene).instantiate()
	root.add_child(node)
	var u1 := OS.get_static_memory_usage()
	for t in 300:
		node.call("_step")
	var u2 := OS.get_static_memory_usage()
	node.free()
	var u3 := OS.get_static_memory_usage()
	print("measure: minimal example (800 dots) static memory %+.1f KiB after _ready, %+.1f KiB after 300 ticks, %+.1f KiB after free (all relative to before instancing)" %
		[float(u1 - u0) / 1024.0, float(u2 - u0) / 1024.0, float(u3 - u0) / 1024.0])
