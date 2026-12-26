extends "res://tests/test_suite.gd"


func _hash(values: PackedFloat32Array, tick: int) -> RoninStateHash:
	var h := RoninStateHash.new()
	h.section(&"agents")
	h.add_f32(values)
	h.section(&"world")
	h.add_int(tick)
	h.add_float(0.25)
	return h


func test_equal_state_equal_digest() -> void:
	var a := _hash(PackedFloat32Array([1, 2, 3]), 10).digest()
	var b := _hash(PackedFloat32Array([1, 2, 3]), 10).digest()
	check_eq(a, b, "same input, same digest")
	check(a >= 0, "digest is a non-negative 63-bit int")


func test_any_change_changes_digest_and_names_the_section() -> void:
	var base := _hash(PackedFloat32Array([1, 2, 3]), 10)
	var moved := _hash(PackedFloat32Array([1, 2, 3.0000002]), 10)
	var later := _hash(PackedFloat32Array([1, 2, 3]), 11)
	check(base.digest() != moved.digest(), "one float ulp changes the digest")
	check(base.digest() != later.digest(), "the tick changes the digest")
	check_eq(base.section_names(), PackedStringArray(["agents", "world"]), "sections in order")
	check(base.section_digests()[0] != moved.section_digests()[0], "agents section differs")
	check_eq(base.section_digests()[1], moved.section_digests()[1], "world section unchanged")


func test_bit_exact_comparison() -> void:
	# Build -0.0 from its bytes: GDScript folds the literals 0.0 and -0.0 into one constant when both
	# appear in a script, and unary minus on 0.0 gives +0.0 (see docs/DETERMINISM.md).
	var raw := PackedFloat32Array([0.0]).to_byte_array()
	raw[3] = 0x80
	var negative_zero := raw.to_float32_array()
	check_eq(negative_zero[0], 0.0, "-0.0 compares equal to 0.0 as a number")
	var pos := _hash(PackedFloat32Array([0.0]), 0).digest()
	var neg := _hash(negative_zero, 0).digest()
	check(pos != neg, "-0.0 and 0.0 hash differently (bit-exact)")


func test_count_limits_hashed_elements() -> void:
	var a := RoninStateHash.new()
	a.add_vec2(PackedVector2Array([Vector2(1, 1), Vector2(2, 2), Vector2(9, 9)]), 2)
	var b := RoninStateHash.new()
	b.add_vec2(PackedVector2Array([Vector2(1, 1), Vector2(2, 2)]))
	check_eq(a.digest(), b.digest(), "only the first count elements are hashed")


func test_hex_and_of_bytes() -> void:
	check_eq(RoninStateHash.to_hex(0x123456789abcdef).length(), 16, "16 hex digits")
	check_eq(RoninStateHash.to_hex(0x0123456789abcdef), "0123456789abcdef", "hex text")
	# MD5("abc") = 900150983cd24fb0d6963f7d28e17f72; its first 8 bytes little-endian, top bit cleared.
	check_eq(RoninStateHash.of_bytes("abc".to_utf8_buffer()), 0x304fd23c98500190, "MD5 prefix of 'abc'")


# Wave 3: adding after digest() was an assert. Release builds strip it: there the add opened a section the
# digest never included, and section_names() no longer matched section_digests(). Now it is refused.
func test_adds_after_digest_are_refused() -> void:
	var h := _hash(PackedFloat32Array([1.0, 2.0]), 3)
	var d := h.digest()
	expect_error("add after digest()")
	h.add_int(5)
	expect_error("section 'late' opened after digest()")
	h.section(&"late")
	expect_error("add after digest()")
	h.add_f32(PackedFloat32Array([9.0]))
	check_eq(h.digest(), d, "the digest is unchanged")
	check_eq(h.section_names(), PackedStringArray(["agents", "world"]), "no section was added")
	check_eq(h.section_digests().size(), 2, "names and digests still match")
