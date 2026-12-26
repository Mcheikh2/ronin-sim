class_name RoninRng
extends RefCounted
## Deterministic PCG32 random number generator (PCG-XSH-RR, 64-bit state, 32-bit output) in GDScript.
##
## The sequence is fixed by the algorithm, not by the engine: [code]RoninRng.new(42, 54)[/code] gives the
## published PCG32 reference sequence (0xa15c02b7, 0x7b47f409, ...) and [code]RoninRng.new(s)[/code] gives
## the same raw [method next_u32] values as Godot's [RandomNumberGenerator] seeded with [code]s[/code]; the
## test suite pins both. Unlike the engine's generator this one is safe to depend on in saves and replays.
##
## Independent streams: [method derive] returns a generator for a numbered or named stream of the same seed.
## Drawing from one stream never shifts another, so adding randomness to one system leaves the others' rolls
## unchanged. For per-entity randomness that must not depend on iteration order, use the stateless
## [method hash_u32] / [method hash_unit] functions instead.
##
## Implementation notes: the state update relies on two's-complement wrap-around of GDScript's 64-bit integer
## multiply; right shifts are masked to behave as logical shifts. Both are checked by the tests.

## PCG32 multiplier (6364136223846793005).
const MULTIPLIER := 6364136223846793005
## Stream selector used when none is given: the same default as Godot's RandomNumberGenerator.
const DEFAULT_STREAM := 1442695040888963407
const MASK32 := 0xFFFFFFFF
const _INV_2_32 := 1.0 / 4294967296.0

## The 64-bit LCG state (two's complement).
var state: int = 0
## The odd LCG increment that selects the stream.
var inc: int = 1
## The seed given to [method seed_with], kept so [method derive] can build sibling streams.
var seed_value: int = 0
## The stream given to [method seed_with].
var stream_value: int = DEFAULT_STREAM


func _init(seed_in: int = 0, stream: int = DEFAULT_STREAM) -> void:
	seed_with(seed_in, stream)


## Reseed exactly like the reference [code]pcg32_srandom_r(seed, stream)[/code].
func seed_with(seed_in: int, stream: int = DEFAULT_STREAM) -> void:
	seed_value = seed_in
	stream_value = stream
	state = 0
	inc = (stream << 1) | 1
	next_u32()
	state += seed_in
	next_u32()


## Next 32-bit output as a non-negative int in [0, 2^32).
func next_u32() -> int:
	var old := state
	state = old * MULTIPLIER + inc
	var xorshifted := ((((old >> 18) & 0x3FFFFFFFFFFF) ^ old) >> 27) & MASK32
	var rot := (old >> 59) & 31
	return ((xorshifted >> rot) | (xorshifted << ((32 - rot) & 31))) & MASK32


## Uniform int in [0, bound) without modulo bias (PCG's rejection method). A bound up to 2^32 takes one
## 32-bit draw per try, so those sequences are the ones of 0.1.0. A larger bound takes two draws per try
## (63 random bits); until 0.2.0 it returned only values below 2^32. A bound of 1 or less returns 0.
func next_int(bound: int) -> int:
	if bound <= 1:
		return 0
	if bound > 0x100000000:
		return _next_int_wide(bound)
	var threshold := (0x100000000 - bound) % bound
	while true:
		var r := next_u32()
		if r >= threshold:
			return r % bound
	return 0


# next_int for a bound above 2^32: 63 bits from two draws ((a << 31) | (b >> 1)), and the rejection
# threshold 2^63 mod bound written without overflow (0x7FFF... - bound + 1 is 2^63 - bound).
func _next_int_wide(bound: int) -> int:
	var threshold := (0x7FFFFFFFFFFFFFFF - bound + 1) % bound
	while true:
		var r := (next_u32() << 31) | (next_u32() >> 1)
		if r >= threshold:
			return r % bound
	return 0


## Uniform int in [lo, hi], both inclusive.
func range_int(lo: int, hi: int) -> int:
	if hi <= lo:
		return lo
	return lo + next_int(hi - lo + 1)


## Uniform float in [0, 1) with 32 random bits (exactly representable, so identical everywhere).
func next_float() -> float:
	return float(next_u32()) * _INV_2_32


## Uniform float in [lo, hi). Rounding can still give exactly [param hi]: when the result is stored in a
## 32-bit float (a [Vector2] or a PackedFloat32Array), or when [param lo] is large next to the span.
func range_float(lo: float, hi: float) -> float:
	return lo + (hi - lo) * next_float()


## True with probability [param p].
func chance(p: float) -> bool:
	return next_float() < p


## Shuffle an Array in place (Fisher-Yates driven by this generator).
func shuffle(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := next_int(i + 1)
		var t: Variant = items[i]
		items[i] = items[j]
		items[j] = t


## Shuffle a PackedInt32Array in place.
func shuffle_i32(items: PackedInt32Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := next_int(i + 1)
		var t := items[i]
		items[i] = items[j]
		items[j] = t


## Write [param count] uniform floats in [lo, hi) into [param out] starting at [param from]. The PCG step is
## inlined: roughly three times as fast as calling [method next_float] in a loop (docs/BENCHMARKS.md, section 6).
## The values are stored as 32-bit floats, and rounding to 32 bits can give exactly [param hi] (for [0, 1),
## any draw from 0xFFFFFF80 up, about 1 in 2^25).
func fill_floats(out: PackedFloat32Array, from: int, count: int, lo: float, hi: float) -> void:
	if out.size() < from + count:
		out.resize(from + count)
	var s := state
	var span := (hi - lo) * _INV_2_32
	for k in count:
		var old := s
		s = old * MULTIPLIER + inc
		var xs := ((((old >> 18) & 0x3FFFFFFFFFFF) ^ old) >> 27) & MASK32
		var rot := (old >> 59) & 31
		out[from + k] = lo + span * float(((xs >> rot) | (xs << ((32 - rot) & 31))) & MASK32)
	state = s


## A generator for stream [param stream_id] of this generator's seed. The result does not depend on how
## many numbers were drawn from this generator, and distinct ids give unrelated sequences.
func derive(stream_id: int) -> RoninRng:
	return RoninRng.new(seed_value, mix64(stream_value ^ mix64(stream_id + 1)))


## [method derive] keyed by a name (hashed with FNV-1a over UTF-8, which is stable across engine versions).
func derive_named(stream_name: String) -> RoninRng:
	return derive(fnv1a64(stream_name.to_utf8_buffer()))


## Current position as [state, inc, seed, stream], for snapshots.
func get_state() -> PackedInt64Array:
	return PackedInt64Array([state, inc, seed_value, stream_value])


## Restore a position saved by [method get_state].
func set_state(saved: PackedInt64Array) -> void:
	state = saved[0]
	inc = saved[1] | 1
	seed_value = saved[2]
	stream_value = saved[3]


# --- stateless (counter-based) randomness ---------------------------------------------------------

## SplitMix64 finalizer: a bijective 64-bit mix. Returns a two's-complement 64-bit int.
static func mix64(v: int) -> int:
	var z := v + -7046029254386353131 # 0x9E3779B97F4A7C15
	z = (z ^ ((z >> 30) & 0x3FFFFFFFF)) * -4658895280553007687 # 0xBF58476D1CE4E5B9
	z = (z ^ ((z >> 27) & 0x1FFFFFFFFF)) * -7723592293110705685 # 0x94D049BB133111EB
	return z ^ ((z >> 31) & 0x1FFFFFFFF)


## A 32-bit hash of up to three integers. Same inputs, same output, on every platform; use it for
## randomness that must not depend on the order entities are visited in.
static func hash_u32(a: int, b: int = 0, c: int = 0) -> int:
	# mix64(mix64(mix64(a) ^ b) ^ c), inlined: three nested calls cost more than the arithmetic.
	var z := a + -7046029254386353131
	z = (z ^ ((z >> 30) & 0x3FFFFFFFF)) * -4658895280553007687
	z = (z ^ ((z >> 27) & 0x1FFFFFFFFF)) * -7723592293110705685
	z = (z ^ ((z >> 31) & 0x1FFFFFFFF)) ^ b
	z += -7046029254386353131
	z = (z ^ ((z >> 30) & 0x3FFFFFFFF)) * -4658895280553007687
	z = (z ^ ((z >> 27) & 0x1FFFFFFFFF)) * -7723592293110705685
	z = (z ^ ((z >> 31) & 0x1FFFFFFFF)) ^ c
	z += -7046029254386353131
	z = (z ^ ((z >> 30) & 0x3FFFFFFFF)) * -4658895280553007687
	z = (z ^ ((z >> 27) & 0x1FFFFFFFFF)) * -7723592293110705685
	z = z ^ ((z >> 31) & 0x1FFFFFFFF)
	return (z >> 16) & MASK32


## [method hash_u32] mapped to a float in [0, 1).
static func hash_unit(a: int, b: int = 0, c: int = 0) -> float:
	return float(hash_u32(a, b, c)) * _INV_2_32


## 64-bit FNV-1a of a byte buffer (two's complement result).
static func fnv1a64(bytes: PackedByteArray) -> int:
	var h := -3750763034362895579 # 0xcbf29ce484222325
	for byte in bytes:
		h = (h ^ byte) * 1099511628211
	return h
