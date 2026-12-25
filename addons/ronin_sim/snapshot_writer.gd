class_name RoninSnapshotWriter
extends RefCounted
## Builds a snapshot: named, typed sections packed into one [PackedByteArray] with a header that carries a
## format version, your schema version, the tick and a checksum of the payload. Read it back with
## [method RoninSnapshot.from_bytes].
##
## Bulk data is copied with the engine's native [code]to_byte_array()[/code], so writing 10,000 entities is a
## handful of memory copies, not a GDScript loop per element. All numbers are little-endian.
##
## [codeblock]
## var w := RoninSnapshotWriter.new()
## w.put_int(&"tick", tick)
## w.put_vec2(&"pos", pos, count)
## var bytes := w.finish(MY_SCHEMA_VERSION, tick)
## [/codeblock]

var _body: StreamPeerBuffer = StreamPeerBuffer.new()
var _names: Dictionary = {}
var _count := 0


func put_int(section_name: StringName, v: int) -> void:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_s64(0, v)
	_section(section_name, RoninSnapshot.T_INT, 1, b)


func put_float(section_name: StringName, v: float) -> void:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_double(0, v)
	_section(section_name, RoninSnapshot.T_FLOAT, 1, b)


func put_string(section_name: StringName, v: String) -> void:
	var b := v.to_utf8_buffer()
	_section(section_name, RoninSnapshot.T_STRING, b.size(), b)


## Store the first [param count] elements (all when count < 0).
func put_f32(section_name: StringName, a: PackedFloat32Array, count: int = -1) -> void:
	var s := a if count < 0 or count >= a.size() else a.slice(0, count)
	_section(section_name, RoninSnapshot.T_F32, s.size(), s.to_byte_array())


func put_f64(section_name: StringName, a: PackedFloat64Array, count: int = -1) -> void:
	var s := a if count < 0 or count >= a.size() else a.slice(0, count)
	_section(section_name, RoninSnapshot.T_F64, s.size(), s.to_byte_array())


func put_i32(section_name: StringName, a: PackedInt32Array, count: int = -1) -> void:
	var s := a if count < 0 or count >= a.size() else a.slice(0, count)
	_section(section_name, RoninSnapshot.T_I32, s.size(), s.to_byte_array())


func put_i64(section_name: StringName, a: PackedInt64Array, count: int = -1) -> void:
	var s := a if count < 0 or count >= a.size() else a.slice(0, count)
	_section(section_name, RoninSnapshot.T_I64, s.size(), s.to_byte_array())


func put_bytes(section_name: StringName, a: PackedByteArray, count: int = -1) -> void:
	var s := a if count < 0 or count >= a.size() else a.slice(0, count)
	_section(section_name, RoninSnapshot.T_BYTES, s.size(), s)


func put_vec2(section_name: StringName, a: PackedVector2Array, count: int = -1) -> void:
	var s := a if count < 0 or count >= a.size() else a.slice(0, count)
	_section(section_name, RoninSnapshot.T_VEC2, s.size(), s.to_byte_array())


## Number of sections written so far.
func section_count() -> int:
	return _count


## Close the snapshot. [param schema] is your own version number for the meaning of the sections; the
## reader hands it back so old saves can be migrated.
func finish(schema: int = 0, tick: int = 0) -> PackedByteArray:
	var payload := _body.data_array
	var head := StreamPeerBuffer.new()
	head.put_u32(RoninSnapshot.MAGIC)
	head.put_u16(RoninSnapshot.FORMAT_VERSION)
	head.put_u16(0)
	head.put_u32(schema & 0xFFFFFFFF)
	head.put_64(tick)
	head.put_u32(_count)
	head.put_u32(payload.size())
	# The checksum covers the 28 header bytes before it and the whole payload.
	var covered := head.data_array
	covered.append_array(payload)
	head.put_64(RoninStateHash.of_bytes(covered))
	var out := head.data_array
	out.append_array(payload)
	return out


func _section(section_name: StringName, type: int, count: int, bytes: PackedByteArray) -> void:
	var key := String(section_name)
	assert(not _names.has(key), "RoninSnapshotWriter: duplicate section '%s'" % key)
	_names[key] = true
	var name_bytes := key.to_utf8_buffer()
	assert(name_bytes.size() > 0 and name_bytes.size() <= 0xFFFF, "RoninSnapshotWriter: bad section name")
	_body.put_u16(name_bytes.size())
	_body.put_data(name_bytes)
	_body.put_u8(type)
	_body.put_u32(count)
	_body.put_u32(bytes.size())
	_body.put_data(bytes)
	_count += 1
