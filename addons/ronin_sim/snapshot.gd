class_name RoninSnapshot
extends RefCounted
## Reads a snapshot made by [RoninSnapshotWriter]: validates the header and checksum, indexes the sections,
## and returns typed copies of them. A damaged or foreign buffer never crashes the reader; it sets
## [member error] and [member error_text] instead.
##
## [codeblock]
## var snap := RoninSnapshot.from_bytes(bytes)
## if snap.error != OK:
##     push_warning(snap.error_text)
##     return
## pos = snap.get_vec2(&"pos")
## [/codeblock]
##
## Layout (little-endian): "RSIM", u16 format version, u16 flags, u32 schema, i64 tick, u32 section count,
## u32 payload size, i64 checksum (63-bit MD5 prefix of the 28 header bytes before it followed by the
## payload), then the payload. Each section is:
## u16 name length, UTF-8 name, u8 type, u32 element count, u32 byte length, bytes.

## "RSIM" read as a little-endian u32.
const MAGIC := 0x4D495352
const FORMAT_VERSION := 1
const HEADER_SIZE := 36

const T_INT := 1
const T_FLOAT := 2
const T_STRING := 3
const T_F32 := 4
const T_F64 := 5
const T_I32 := 6
const T_I64 := 7
const T_BYTES := 8
const T_VEC2 := 9

const _ELEMENT_SIZE := {T_INT: 8, T_FLOAT: 8, T_STRING: 1, T_F32: 4, T_F64: 8, T_I32: 4, T_I64: 8, T_BYTES: 1, T_VEC2: 8}
const _TYPE_NAMES := {T_INT: "int", T_FLOAT: "float", T_STRING: "string", T_F32: "f32", T_F64: "f64",
	T_I32: "i32", T_I64: "i64", T_BYTES: "bytes", T_VEC2: "vec2"}

## OK, or why the buffer was rejected (ERR_FILE_UNRECOGNIZED, ERR_FILE_CORRUPT, ERR_FILE_EOF,
## ERR_FILE_CANT_OPEN for a newer format).
var error: Error = OK
var error_text: String = ""
var format_version: int = 0
var schema: int = 0
var tick: int = 0
## Checksum stored in the header. When [member error] is OK it equals the checksum recomputed over the
## first 28 header bytes and the payload.
var checksum: int = 0
## Size of the whole buffer in bytes.
var byte_size: int = 0

var _payload: PackedByteArray = PackedByteArray()
var _order: PackedStringArray = PackedStringArray()
var _index: Dictionary = {} # name -> PackedInt64Array [type, count, offset, length]


## Parse and validate [param bytes]. Always returns an object; check [member error].
static func from_bytes(bytes: PackedByteArray) -> RoninSnapshot:
	var snap := RoninSnapshot.new()
	snap._parse(bytes)
	return snap


## Names of the sections in the order they were written.
func names() -> PackedStringArray:
	return _order


func has(section_name: StringName) -> bool:
	return _index.has(String(section_name))


## Section type (one of the T_ constants) or 0 when absent.
func type_of(section_name: StringName) -> int:
	var e: PackedInt64Array = _index.get(String(section_name), PackedInt64Array())
	return e[0] if e.size() > 0 else 0


## Element count of a section, or -1 when absent.
func count_of(section_name: StringName) -> int:
	var e: PackedInt64Array = _index.get(String(section_name), PackedInt64Array())
	return e[1] if e.size() > 0 else -1


## Raw bytes of a section (a copy), empty when absent.
func raw(section_name: StringName) -> PackedByteArray:
	var e: PackedInt64Array = _index.get(String(section_name), PackedInt64Array())
	if e.is_empty():
		return PackedByteArray()
	return _payload.slice(e[2], e[2] + e[3])


func get_int(section_name: StringName, default_value: int = 0) -> int:
	if type_of(section_name) != T_INT:
		return default_value
	return raw(section_name).decode_s64(0)


func get_float(section_name: StringName, default_value: float = 0.0) -> float:
	if type_of(section_name) != T_FLOAT:
		return default_value
	return raw(section_name).decode_double(0)


func get_string(section_name: StringName, default_value: String = "") -> String:
	if type_of(section_name) != T_STRING:
		return default_value
	return raw(section_name).get_string_from_utf8()


func get_f32(section_name: StringName) -> PackedFloat32Array:
	return raw(section_name).to_float32_array() if type_of(section_name) == T_F32 else PackedFloat32Array()


func get_f64(section_name: StringName) -> PackedFloat64Array:
	return raw(section_name).to_float64_array() if type_of(section_name) == T_F64 else PackedFloat64Array()


func get_i32(section_name: StringName) -> PackedInt32Array:
	return raw(section_name).to_int32_array() if type_of(section_name) == T_I32 else PackedInt32Array()


func get_i64(section_name: StringName) -> PackedInt64Array:
	return raw(section_name).to_int64_array() if type_of(section_name) == T_I64 else PackedInt64Array()


func get_bytes(section_name: StringName) -> PackedByteArray:
	return raw(section_name) if type_of(section_name) == T_BYTES else PackedByteArray()


func get_vec2(section_name: StringName) -> PackedVector2Array:
	return raw(section_name).to_vector2_array() if type_of(section_name) == T_VEC2 else PackedVector2Array()


## Compare two snapshots section by section. Returns one Dictionary per difference:
## {"section", "kind": "changed" | "missing" | "added" | "type", "first_index", "a_count", "b_count"}.
## first_index is the first differing element (or -1 when only the counts differ).
static func diff(a: RoninSnapshot, b: RoninSnapshot) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for n in a._order:
		if not b._index.has(n):
			out.append({"section": n, "kind": "missing", "first_index": -1, "a_count": a.count_of(n), "b_count": -1})
			continue
		var ea: PackedInt64Array = a._index[n]
		var eb: PackedInt64Array = b._index[n]
		if ea[0] != eb[0]:
			out.append({"section": n, "kind": "type", "first_index": -1, "a_count": ea[1], "b_count": eb[1]})
			continue
		var ra := a.raw(n)
		var rb := b.raw(n)
		if ra == rb:
			continue
		var first := _first_difference(ra, rb, int(_ELEMENT_SIZE[ea[0]]))
		out.append({"section": n, "kind": "changed", "first_index": first, "a_count": ea[1], "b_count": eb[1]})
	for n in b._order:
		if not a._index.has(n):
			out.append({"section": n, "kind": "added", "first_index": -1, "a_count": -1, "b_count": b.count_of(n)})
	return out


## Human-readable name of a section type constant.
static func type_name(type: int) -> String:
	return String(_TYPE_NAMES.get(type, "unknown"))


## Write [param bytes] to [param path] through a temporary file and a rename, so a failed write never
## leaves a half-written snapshot in place of the previous one.
static func write_file(path: String, bytes: PackedByteArray) -> Error:
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		var mk := DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			return mk
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(bytes)
	var werr := f.get_error()
	f.close()
	if werr != OK:
		DirAccess.remove_absolute(tmp)
		return werr
	# Rename over the old file directly. The engine's rename replaced an existing file on Windows (checked
	# on 4.5.1), and on Linux and macOS it is the system rename(), which replaces the target in one step
	# (not tested here). Deleting the old file first would open a moment with no snapshot at all, so that
	# is only the fallback for a rename that refuses to overwrite.
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
		err = DirAccess.rename_absolute(tmp, path)
	return err


## Read a whole file; empty on failure.
static func read_file(path: String) -> PackedByteArray:
	if not FileAccess.file_exists(path):
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)


@warning_ignore("integer_division")
static func _first_difference(ra: PackedByteArray, rb: PackedByteArray, element_size: int) -> int:
	var n := mini(ra.size(), rb.size())
	for i in n:
		if ra[i] != rb[i]:
			return i / element_size
	return -1 if ra.size() == rb.size() else n / element_size


func _fail(code: Error, text: String) -> void:
	error = code
	error_text = text
	_order = PackedStringArray()
	_index = {}
	_payload = PackedByteArray()


func _parse(bytes: PackedByteArray) -> void:
	byte_size = bytes.size()
	if bytes.size() < HEADER_SIZE:
		_fail(ERR_FILE_EOF, "snapshot too short: %d bytes" % bytes.size())
		return
	if bytes.decode_u32(0) != MAGIC:
		_fail(ERR_FILE_UNRECOGNIZED, "not a Ronin Sim snapshot (bad magic)")
		return
	format_version = bytes.decode_u16(4)
	if format_version > FORMAT_VERSION or format_version == 0:
		_fail(ERR_FILE_CANT_OPEN, "unsupported snapshot format version %d" % format_version)
		return
	if bytes.decode_u16(6) != 0:
		_fail(ERR_FILE_CORRUPT, "reserved header flags are set")
		return
	schema = bytes.decode_u32(8)
	tick = bytes.decode_s64(12)
	var section_count := bytes.decode_u32(20)
	var payload_size := bytes.decode_u32(24)
	checksum = bytes.decode_s64(28)
	if HEADER_SIZE + payload_size != bytes.size():
		_fail(ERR_FILE_EOF if HEADER_SIZE + payload_size > bytes.size() else ERR_FILE_CORRUPT,
			"payload size %d does not match buffer of %d bytes" % [payload_size, bytes.size()])
		return
	# One copy of the payload, kept by the snapshot (so later changes to the caller's buffer do not reach
	# it); the checksum is computed over the header bytes and that copy in two steps. Until 0.2.0 the payload
	# was copied a second time, behind the 28 header bytes, only to be hashed.
	_payload = bytes.slice(HEADER_SIZE)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(bytes.slice(0, 28))
	if not _payload.is_empty():
		ctx.update(_payload)
	if (ctx.finish().decode_s64(0) & RoninStateHash.MASK63) != checksum:
		_fail(ERR_FILE_CORRUPT, "checksum mismatch: snapshot is damaged")
		return
	var pos := 0
	for s in section_count:
		if pos + 2 > payload_size:
			_fail(ERR_FILE_CORRUPT, "section table truncated")
			return
		var name_len := _payload.decode_u16(pos)
		pos += 2
		if name_len == 0 or pos + name_len + 9 > payload_size:
			_fail(ERR_FILE_CORRUPT, "section %d header truncated" % s)
			return
		var section_name := _payload.slice(pos, pos + name_len).get_string_from_utf8()
		pos += name_len
		var type := _payload.decode_u8(pos)
		var count := _payload.decode_u32(pos + 1)
		var length := _payload.decode_u32(pos + 5)
		pos += 9
		if not _ELEMENT_SIZE.has(type):
			_fail(ERR_FILE_CORRUPT, "section '%s' has unknown type %d" % [section_name, type])
			return
		if pos + length > payload_size or (type != T_STRING and count * int(_ELEMENT_SIZE[type]) != length):
			_fail(ERR_FILE_CORRUPT, "section '%s' has inconsistent size" % section_name)
			return
		if _index.has(section_name):
			_fail(ERR_FILE_CORRUPT, "duplicate section '%s'" % section_name)
			return
		_index[section_name] = PackedInt64Array([type, count, pos, length])
		_order.append(section_name)
		pos += length
	if pos != payload_size:
		_fail(ERR_FILE_CORRUPT, "%d trailing bytes after the last section" % (payload_size - pos))
