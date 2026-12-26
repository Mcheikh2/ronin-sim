class_name RoninStateHash
extends RefCounted
## Incremental checksum of simulation state, split into named sections.
##
## Each section is hashed on its own (MD5, the first 8 bytes kept as a 63-bit int) and the final
## [method digest] hashes the section digests in order. A replay that records the section digests can then
## say not only at which tick two runs diverged but in which part of the state. MD5 is used as a fast,
## fixed, engine-independent checksum against accidental divergence and corruption, not as a security
## measure. Packed arrays are hashed through their raw bytes, so [code]-0.0[/code] and [code]0.0[/code] differ:
## the comparison is bit-exact, which is what lockstep determinism needs.
##
## [codeblock]
## var h := RoninStateHash.new()
## h.section(&"agents")
## h.add_vec2(pos, count)
## h.add_vec2(vel, count)
## h.section(&"world")
## h.add_int(tick)
## var sum := h.digest()
## [/codeblock]

const MASK63 := 0x7FFFFFFFFFFFFFFF

var _names: PackedStringArray = PackedStringArray()
var _digests: PackedInt64Array = PackedInt64Array()
var _ctx: HashingContext = null
var _scalars: StreamPeerBuffer = StreamPeerBuffer.new()
var _open := false
var _final := -1


## Start a new section. Data added before the first call goes to a section named "state".
func section(section_name: StringName) -> void:
	if _final >= 0:
		push_error("RoninStateHash: section '%s' opened after digest(); ignored (the digest is final)" % section_name)
		return
	_close_section()
	_names.append(String(section_name))
	_ctx = HashingContext.new()
	_ctx.start(HashingContext.HASH_MD5)
	_open = true


func add_int(v: int) -> void:
	if not _ensure_open():
		return
	_scalars.put_64(v)


func add_float(v: float) -> void:
	if not _ensure_open():
		return
	_scalars.put_double(v)


## Hash a byte buffer. Its length is hashed first, so [1, 2] + [] and [1] + [2] differ.
func add_bytes(bytes: PackedByteArray) -> void:
	if not _ensure_open():
		return
	_scalars.put_64(bytes.size())
	_flush_scalars()
	if not bytes.is_empty():
		_ctx.update(bytes)


## Hash the first [param count] elements (all when count < 0).
func add_f32(a: PackedFloat32Array, count: int = -1) -> void:
	add_bytes((a if count < 0 or count >= a.size() else a.slice(0, count)).to_byte_array())


func add_f64(a: PackedFloat64Array, count: int = -1) -> void:
	add_bytes((a if count < 0 or count >= a.size() else a.slice(0, count)).to_byte_array())


func add_i32(a: PackedInt32Array, count: int = -1) -> void:
	add_bytes((a if count < 0 or count >= a.size() else a.slice(0, count)).to_byte_array())


func add_i64(a: PackedInt64Array, count: int = -1) -> void:
	add_bytes((a if count < 0 or count >= a.size() else a.slice(0, count)).to_byte_array())


func add_u8(a: PackedByteArray, count: int = -1) -> void:
	add_bytes(a if count < 0 or count >= a.size() else a.slice(0, count))


func add_vec2(a: PackedVector2Array, count: int = -1) -> void:
	add_bytes((a if count < 0 or count >= a.size() else a.slice(0, count)).to_byte_array())


## Finish and return the combined 63-bit digest. Later adds and sections are refused with an error.
func digest() -> int:
	if _final >= 0:
		return _final
	_close_section()
	var all := HashingContext.new()
	all.start(HashingContext.HASH_MD5)
	if not _digests.is_empty():
		all.update(_digests.to_byte_array())
	_final = _first_63_bits(all.finish())
	return _final


## Section names in the order they were opened.
func section_names() -> PackedStringArray:
	digest()
	return _names


## One digest per section, in the order of [method section_names].
func section_digests() -> PackedInt64Array:
	digest()
	return _digests


## The 63-bit MD5-based checksum of a byte buffer (the same function the snapshot header uses).
static func of_bytes(bytes: PackedByteArray) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	if not bytes.is_empty():
		ctx.update(bytes)
	return _first_63_bits(ctx.finish())


## Fixed-width hexadecimal text for a digest, e.g. "1f3a09c4b2d87e55".
static func to_hex(v: int) -> String:
	return "%08x%08x" % [(v >> 32) & 0x7FFFFFFF, v & 0xFFFFFFFF]


static func _first_63_bits(md5: PackedByteArray) -> int:
	return md5.decode_s64(0) & MASK63


# Until 0.2.0 an assert, stripped in release builds: there an add after digest() opened a section the
# digest never included, so section_names() and section_digests() no longer matched.
func _ensure_open() -> bool:
	if _final >= 0:
		push_error("RoninStateHash: add after digest(); ignored (the digest is final)")
		return false
	if not _open:
		section(&"state")
	return true


func _flush_scalars() -> void:
	if _scalars.get_size() > 0:
		_ctx.update(_scalars.data_array)
		_scalars.clear()


func _close_section() -> void:
	if not _open:
		return
	_flush_scalars()
	_digests.append(_first_63_bits(_ctx.finish()))
	_ctx = null
	_open = false
