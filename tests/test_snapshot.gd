extends "res://tests/test_suite.gd"


func _sample() -> PackedByteArray:
	var w := RoninSnapshotWriter.new()
	w.put_int(&"tick", 1234)
	w.put_float(&"gravity", -9.81)
	w.put_string(&"label", "swarm · étude")
	w.put_f32(&"f32", PackedFloat32Array([1.5, -2.25, 3.0]))
	w.put_f64(&"f64", PackedFloat64Array([0.1, 1e300]))
	w.put_i32(&"i32", PackedInt32Array([1, -2, 2147483647]), 2)
	w.put_i64(&"i64", PackedInt64Array([-9223372036854775807, 5]))
	w.put_bytes(&"bytes", PackedByteArray([0, 255, 7]))
	w.put_vec2(&"vec2", PackedVector2Array([Vector2(1, 2), Vector2(-3.5, 4)]))
	return w.finish(7, 1234)


func test_round_trip_every_type() -> void:
	var snap := RoninSnapshot.from_bytes(_sample())
	check_eq(snap.error, OK, "parses")
	check_eq(snap.schema, 7, "schema")
	check_eq(snap.tick, 1234, "tick")
	check_eq(snap.format_version, RoninSnapshot.FORMAT_VERSION, "format version")
	check_eq(snap.get_int(&"tick"), 1234, "int")
	check_eq(snap.get_float(&"gravity"), -9.81, "float")
	check_eq(snap.get_string(&"label"), "swarm · étude", "utf-8 string")
	check_eq(snap.get_f32(&"f32"), PackedFloat32Array([1.5, -2.25, 3.0]), "f32")
	check_eq(snap.get_f64(&"f64"), PackedFloat64Array([0.1, 1e300]), "f64")
	check_eq(snap.get_i32(&"i32"), PackedInt32Array([1, -2]), "i32 with count")
	check_eq(snap.get_i64(&"i64"), PackedInt64Array([-9223372036854775807, 5]), "i64")
	check_eq(snap.get_bytes(&"bytes"), PackedByteArray([0, 255, 7]), "bytes")
	check_eq(snap.get_vec2(&"vec2"), PackedVector2Array([Vector2(1, 2), Vector2(-3.5, 4)]), "vec2")
	check_eq(snap.names().size(), 9, "nine sections in order")
	check_eq(snap.get_int(&"missing", -1), -1, "missing section gives the default")
	check_eq(snap.get_f32(&"i32"), PackedFloat32Array(), "wrong type gives an empty array")


func test_every_single_byte_flip_is_rejected() -> void:
	var bytes := _sample()
	var accepted := 0
	for i in bytes.size():
		var bad := bytes.duplicate()
		bad[i] = bad[i] ^ 0x5A
		if RoninSnapshot.from_bytes(bad).error == OK:
			accepted += 1
	check_eq(accepted, 0, "no corrupted copy (%d byte positions) parses as valid" % bytes.size())


func test_truncation_is_rejected_without_crashing() -> void:
	var bytes := _sample()
	var accepted := 0
	for n in bytes.size():
		if RoninSnapshot.from_bytes(bytes.slice(0, n)).error == OK:
			accepted += 1
	check_eq(accepted, 0, "every truncation is rejected")
	check_eq(RoninSnapshot.from_bytes(PackedByteArray()).error, ERR_FILE_EOF, "empty buffer")
	var junk := PackedByteArray()
	junk.resize(100)
	check_eq(RoninSnapshot.from_bytes(junk).error, ERR_FILE_UNRECOGNIZED, "zeros are not a snapshot")


func test_random_garbage_never_parses() -> void:
	var rng := RoninRng.new(3)
	var accepted := 0
	for k in 300:
		var junk := PackedByteArray()
		junk.resize(rng.range_int(0, 300))
		for i in junk.size():
			junk[i] = rng.next_int(256)
		if junk.size() >= 4:
			junk[0] = 0x52
			junk[1] = 0x53
			junk[2] = 0x49
			junk[3] = 0x4D
		if RoninSnapshot.from_bytes(junk).error == OK:
			accepted += 1
	check_eq(accepted, 0, "300 random buffers with a valid magic are rejected")


func test_newer_format_is_refused() -> void:
	var bytes := _sample()
	bytes.encode_u16(4, RoninSnapshot.FORMAT_VERSION + 1)
	var snap := RoninSnapshot.from_bytes(bytes)
	check_eq(snap.error, ERR_FILE_CANT_OPEN, "a newer format version is refused, not misread")


func test_diff_names_the_first_difference() -> void:
	var w1 := RoninSnapshotWriter.new()
	w1.put_f32(&"x", PackedFloat32Array([1, 2, 3, 4]))
	w1.put_int(&"tick", 5)
	w1.put_i32(&"only_a", PackedInt32Array([1]))
	var w2 := RoninSnapshotWriter.new()
	w2.put_f32(&"x", PackedFloat32Array([1, 2, 3.5, 4]))
	w2.put_int(&"tick", 5)
	w2.put_i32(&"only_b", PackedInt32Array([1]))
	var d := RoninSnapshot.diff(RoninSnapshot.from_bytes(w1.finish()), RoninSnapshot.from_bytes(w2.finish()))
	check_eq(d.size(), 3, "three differences")
	check_eq(d[0]["section"], "x", "x differs")
	check_eq(d[0]["first_index"], 2, "at element 2")
	check_eq(d[1]["kind"], "missing", "only_a missing in b")
	check_eq(d[2]["kind"], "added", "only_b added in b")


func test_file_round_trip() -> void:
	var path := OS.get_user_data_dir().path_join("ronin_sim_test/snap.rsim")
	var bytes := _sample()
	check_eq(RoninSnapshot.write_file(path, bytes), OK, "write")
	check_eq(RoninSnapshot.write_file(path, bytes), OK, "overwrite")
	check_eq(RoninSnapshot.read_file(path), bytes, "read back the same bytes")
	DirAccess.remove_absolute(path)
	check_eq(RoninSnapshot.read_file(path).size(), 0, "missing file reads empty")


# Wave 3: a duplicate section name and an empty or over-long name were asserts. Release builds strip them:
# there the duplicate was written (and the reader rejected the whole buffer) and a name past 65,535 bytes
# corrupted it. Now they are refused and the rest of the snapshot is written.
func test_duplicate_or_bad_section_names_are_refused() -> void:
	var w := RoninSnapshotWriter.new()
	w.put_int(&"tick", 7)
	expect_error("duplicate section 'tick'")
	w.put_int(&"tick", 8)
	expect_error("a section name must be 1 to 65535 UTF-8 bytes (got 0)")
	w.put_int(&"", 1)
	expect_error("(got 65536)")
	w.put_int(StringName("n".repeat(65536)), 1)
	w.put_f32(&"x", PackedFloat32Array([1.5]))
	check_eq(w.section_count(), 2, "only the two good sections were written")
	var snap := RoninSnapshot.from_bytes(w.finish())
	check_eq(snap.error, OK, "the snapshot is valid")
	check_eq(snap.get_int(&"tick"), 7, "the first 'tick' is kept")
	check_eq(snap.get_f32(&"x"), PackedFloat32Array([1.5]), "a section after the refused ones is there")
