extends "res://tests/test_suite.gd"
## RoninRng against three oracles: the published PCG32 reference sequence, the engine's own C++ PCG32
## (RandomNumberGenerator) and values from an independent Python implementation (tests/reference/).


func test_pcg32_reference_sequence_seed42_stream54() -> void:
	var rng := RoninRng.new(42, 54)
	var want: PackedInt64Array = [0xa15c02b7, 0x7b47f409, 0xba1d3330, 0x83d2f293, 0xbfa4784b, 0xcbed606e]
	for i in want.size():
		check_eq(rng.next_u32(), want[i], "output %d" % i)


func test_matches_engine_pcg32_on_default_stream() -> void:
	for s in [0, 1, 42, 123456789, -7]:
		var mine := RoninRng.new(s)
		var engine := RandomNumberGenerator.new()
		engine.seed = s
		var same := true
		for i in 2000:
			if mine.next_u32() != engine.randi():
				same = false
				break
		check(same, "seed %d: 2000 outputs equal the engine's randi()" % s)
		check_eq(mine.state, engine.state, "seed %d: internal state equals the engine's" % s)


func test_negative_seed_and_stream_match_python_reference() -> void:
	var rng := RoninRng.new(-7, -123)
	check_eq(rng.next_u32(), 1966738375, "output 0")
	check_eq(rng.next_u32(), 3489430237, "output 1")
	check_eq(rng.next_u32(), 284897647, "output 2")


func test_mix64_matches_splitmix64() -> void:
	check_eq(RoninRng.mix64(0), -2152535657050944081, "mix64(0) = 0xe220a8397b1dcdaf (splitmix64 first output)")
	check_eq(RoninRng.mix64(1), -7995527694508729151, "mix64(1)")
	check_eq(RoninRng.mix64(-1), -1956407806741107680, "mix64(-1)")
	check_eq(RoninRng.mix64(123456789), 2466975172287755897, "mix64(123456789)")


func test_fnv1a64_reference_values() -> void:
	check_eq(RoninRng.fnv1a64("".to_utf8_buffer()), -3750763034362895579, "empty string = offset basis")
	check_eq(RoninRng.fnv1a64("a".to_utf8_buffer()), -5808556873153909620, "'a' = 0xaf63dc4c8601ec8c")
	check_eq(RoninRng.fnv1a64("weather".to_utf8_buffer()), 4051237610556911699, "'weather'")


func test_hash_u32_reference_values() -> void:
	check_eq(RoninRng.hash_u32(1, 2, 3), 1196490211, "hash_u32(1, 2, 3)")
	check_eq(RoninRng.hash_u32(0), 1975269628, "hash_u32(0)")
	check_eq(RoninRng.hash_u32(-5, 7), 1434868471, "hash_u32(-5, 7)")
	var u := RoninRng.hash_unit(9, 9, 9)
	check(u >= 0.0 and u < 1.0, "hash_unit in [0, 1)")


func test_outputs_stay_in_range() -> void:
	var rng := RoninRng.new(2024)
	var ok_u32 := true
	var ok_int := true
	var ok_float := true
	var ok_range := true
	for i in 5000:
		var u := rng.next_u32()
		ok_u32 = ok_u32 and u >= 0 and u <= 0xFFFFFFFF
		var n := rng.next_int(7)
		ok_int = ok_int and n >= 0 and n < 7
		var f := rng.next_float()
		ok_float = ok_float and f >= 0.0 and f < 1.0
		var r := rng.range_int(-3, 3)
		ok_range = ok_range and r >= -3 and r <= 3
	check(ok_u32, "next_u32 in [0, 2^32)")
	check(ok_int, "next_int(7) in [0, 7)")
	check(ok_float, "next_float in [0, 1)")
	check(ok_range, "range_int(-3, 3) inclusive")
	check_eq(rng.next_int(1), 0, "next_int(1) is always 0")


func test_next_int_is_unbiased_enough() -> void:
	# 60,000 rolls of a 6-sided die: each face within 4% of 10,000 (about 10 standard deviations).
	var rng := RoninRng.new(99)
	var counts := PackedInt32Array()
	counts.resize(6)
	for i in 60000:
		counts[rng.next_int(6)] += 1
	for face in 6:
		check(absi(counts[face] - 10000) < 400, "face %d count %d near 10000" % [face, counts[face]])


func test_derived_streams_are_independent_of_parent_draws() -> void:
	var a := RoninRng.new(7)
	var b := RoninRng.new(7)
	for i in 100:
		b.next_u32()
	var sa := a.derive(3)
	var sb := b.derive(3)
	var same := true
	for i in 100:
		same = same and sa.next_u32() == sb.next_u32()
	check(same, "derive(3) gives the same stream however much the parent was used")
	var s1 := a.derive(1)
	var s2 := a.derive(2)
	var equal := 0
	for i in 1000:
		if s1.next_u32() == s2.next_u32():
			equal += 1
	check(equal < 3, "streams 1 and 2 differ (%d equal outputs of 1000)" % equal)
	var w1 := a.derive_named("weather")
	var w2 := RoninRng.new(7).derive_named("weather")
	check_eq(w1.next_u32(), w2.next_u32(), "named streams are reproducible")


func test_state_round_trip() -> void:
	var rng := RoninRng.new(555, 17)
	for i in 37:
		rng.next_u32()
	var saved := rng.get_state()
	var expected := PackedInt64Array()
	for i in 10:
		expected.append(rng.next_u32())
	var other := RoninRng.new()
	other.set_state(saved)
	var got := PackedInt64Array()
	for i in 10:
		got.append(other.next_u32())
	check_eq(got, expected, "restored generator continues the same sequence")


func test_fill_floats_matches_range_float() -> void:
	var a := RoninRng.new(31337)
	var b := RoninRng.new(31337)
	var buf := PackedFloat32Array()
	a.fill_floats(buf, 0, 500, -2.0, 3.0)
	var same := true
	for i in 500:
		var v := PackedFloat32Array([b.range_float(-2.0, 3.0)])[0]
		same = same and buf[i] == v
	check(same, "fill_floats equals range_float rounded to float32")
	check_eq(a.state, b.state, "both generators advanced by 500")


func test_shuffle_is_deterministic_permutation() -> void:
	var items: Array = []
	for i in 50:
		items.append(i)
	var copy := items.duplicate()
	RoninRng.new(4).shuffle(items)
	RoninRng.new(4).shuffle(copy)
	check_eq(items, copy, "same seed, same order")
	var sorted := items.duplicate()
	sorted.sort()
	var expected: Array = []
	for i in 50:
		expected.append(i)
	check_eq(sorted, expected, "a permutation of the input")
	var ints := PackedInt32Array(range(20))
	RoninRng.new(4).shuffle_i32(ints)
	var ints_sorted := ints.duplicate()
	ints_sorted.sort()
	check_eq(ints_sorted, PackedInt32Array(range(20)), "shuffle_i32 permutes")


# Wave 3: next_int(bound) above 2^32 computed a negative rejection threshold and returned only values below
# 2^32. Bounds up to 2^32 keep their 0.1.0 sequences (pinned by the reference tests above).
func test_next_int_above_two_to_the_32() -> void:
	var r := RoninRng.new(77)
	var bound := 1 << 40
	var high := 0
	var bad := 0
	for k in 2000:
		var v := r.next_int(bound)
		if v < 0 or v >= bound:
			bad += 1
		if v >= 1 << 32:
			high += 1
	check_eq(bad, 0, "values outside [0, 2^40)")
	# 2000 draws below 2^32 out of 2^40 would happen with probability (2^-8)^2000.
	check(high > 1900, "values above 2^32 come out (%d of 2000)" % high)
	var odd := (1 << 62) + 12345
	var r2 := RoninRng.new(3)
	var ok := true
	for k in 200:
		var v := r2.next_int(odd)
		ok = ok and v >= 0 and v < odd
	check(ok, "a bound near 2^62 stays in range")
	var a := RoninRng.new(5)
	var b := RoninRng.new(5)
	check_eq(a.next_int(1 << 32), b.next_u32(), "a bound of exactly 2^32 is one plain draw, as before")
