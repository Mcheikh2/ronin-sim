class_name RoninEntities
extends RefCounted
## Struct-of-arrays entity table with generational ids.
##
## Every component is a column: one packed array indexed by the entity's dense index. Live entities always
## occupy indices [0, [member count]), so a system is a plain loop with no "is alive" checks:
## [codeblock]
## var pos := agents.vec2(&"pos")    # the live column, not a copy: writes go to the table
## var vel := agents.vec2(&"vel")
## for i in agents.count:
##     pos[i] += vel[i] * dt
## [/codeblock]
## Despawning moves the last entity into the hole (swap-remove), so dense indices are not stable; keep
## entity ids for references. An id packs a slot index (low 32 bits) and a generation (high 31 bits);
## despawning bumps the slot's generation, so stale ids are detected instead of silently aliasing a new
## entity. Freed slots are reused last-in first-out, which keeps id assignment deterministic.
##
## Fetch columns once per system into typed locals: in GDScript that is about three times faster than
## reading a column through an object member on every access, and about ten times faster than calling
## [method vec2] (or another getter) on every access. Measured in docs/BENCHMARKS.md, section 9.

enum Type { F32, F64, I32, I64, U8, VEC2 }

## The id that never names an entity.
const INVALID := 0
const _SLOT_MASK := 0xFFFFFFFF
const _GEN_LIMIT := 0x7FFFFFFF

## Number of live entities; they occupy dense indices [0, count).
var count: int = 0
## Allocated length of every column.
var capacity: int = 0

var _cols: Dictionary = {} # StringName -> packed array
var _types: Dictionary = {} # StringName -> Type
var _defaults: Dictionary = {} # StringName -> default value
var _order: Array[StringName] = []

var _dense_id: PackedInt64Array = PackedInt64Array() # dense index -> id
var _dense_slot: PackedInt32Array = PackedInt32Array() # dense index -> slot
var _slot_dense: PackedInt32Array = PackedInt32Array() # slot -> dense index or -1
var _slot_gen: PackedInt32Array = PackedInt32Array() # slot -> current generation
var _free: PackedInt32Array = PackedInt32Array() # free slots, used as a stack
var _slot_count: int = 0


func _init(initial_capacity: int = 64) -> void:
	_grow(maxi(1, initial_capacity))


## Add a component column. Existing entities get [param default_value]; so do new ones.
## For VEC2 the default is a Vector2, for the others a number. A name already in use is refused with an
## error and the existing column keeps its data (until 0.2.0 an assert, which release builds strip: there
## the column was replaced and its data lost).
func add_column(column_name: StringName, type: Type, default_value: Variant = null) -> void:
	if _cols.has(column_name):
		push_error("RoninEntities: column '%s' exists; add_column ignored (its data is kept)" % column_name)
		return
	var col: Variant
	var def: Variant
	match type:
		Type.F32:
			col = PackedFloat32Array()
			def = 0.0 if default_value == null else float(default_value)
		Type.F64:
			col = PackedFloat64Array()
			def = 0.0 if default_value == null else float(default_value)
		Type.I32:
			col = PackedInt32Array()
			def = 0 if default_value == null else int(default_value)
		Type.I64:
			col = PackedInt64Array()
			def = 0 if default_value == null else int(default_value)
		Type.U8:
			col = PackedByteArray()
			def = 0 if default_value == null else int(default_value)
		Type.VEC2:
			col = PackedVector2Array()
			def = Vector2.ZERO if default_value == null else Vector2(default_value)
	col.resize(capacity)
	col.fill(def)
	_cols[column_name] = col
	_types[column_name] = type
	_defaults[column_name] = def
	_order.append(column_name)


func has_column(column_name: StringName) -> bool:
	return _cols.has(column_name)


## Column names in the order they were added.
func column_names() -> Array[StringName]:
	return _order.duplicate()


func column_type(column_name: StringName) -> Type:
	return _types[column_name]


## The live F32 column (writes are visible to the table).
func f32(column_name: StringName) -> PackedFloat32Array:
	return _cols[column_name]


func f64(column_name: StringName) -> PackedFloat64Array:
	return _cols[column_name]


func i32(column_name: StringName) -> PackedInt32Array:
	return _cols[column_name]


func i64(column_name: StringName) -> PackedInt64Array:
	return _cols[column_name]


func u8(column_name: StringName) -> PackedByteArray:
	return _cols[column_name]


func vec2(column_name: StringName) -> PackedVector2Array:
	return _cols[column_name]


## Live id list: [code]ids()[i][/code] is the id of dense index i (valid for i < count).
func ids() -> PackedInt64Array:
	return _dense_id


## Create an entity with default components and return its id. Its dense index is [code]count - 1[/code].
func spawn() -> int:
	if count == capacity:
		_grow(capacity * 2)
	var slot: int
	if _free.is_empty():
		slot = _slot_count
		_slot_count += 1
		if slot >= _slot_gen.size():
			_grow_slots(maxi(64, _slot_gen.size() * 2))
		_slot_gen[slot] = 1
	else:
		slot = _free[_free.size() - 1]
		_free.resize(_free.size() - 1)
	var dense := count
	count += 1
	var id := (_slot_gen[slot] << 32) | slot
	_slot_dense[slot] = dense
	_dense_slot[dense] = slot
	_dense_id[dense] = id
	return id


## Spawn [param n] entities; returns their ids in order.
func spawn_many(n: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	out.resize(n)
	reserve(count + n)
	for k in n:
		out[k] = spawn()
	return out


## Remove an entity. Returns false when the id is stale or invalid. The last entity moves into the hole.
func despawn(id: int) -> bool:
	var dense := index_of(id)
	if dense < 0:
		return false
	var slot := id & _SLOT_MASK
	var last := count - 1
	if dense != last:
		for column_name in _order:
			var col: Variant = _cols[column_name]
			col[dense] = col[last]
		var moved_slot := _dense_slot[last]
		_dense_slot[dense] = moved_slot
		_dense_id[dense] = _dense_id[last]
		_slot_dense[moved_slot] = dense
	for column_name in _order:
		var col: Variant = _cols[column_name]
		col[last] = _defaults[column_name]
	_dense_id[last] = INVALID
	_dense_slot[last] = -1
	_slot_dense[slot] = -1
	var gen := _slot_gen[slot] + 1
	_slot_gen[slot] = 1 if gen > _GEN_LIMIT else gen
	_free.append(slot)
	count = last
	return true


func is_alive(id: int) -> bool:
	return index_of(id) >= 0


## Dense index of a live entity, or -1 for a stale or invalid id.
func index_of(id: int) -> int:
	if id <= 0:
		return -1
	var slot := id & _SLOT_MASK
	if slot >= _slot_count or _slot_gen[slot] != (id >> 32):
		return -1
	return _slot_dense[slot]


## Id of the entity at dense index [param index].
func id_at(index: int) -> int:
	return _dense_id[index] if index >= 0 and index < count else INVALID


## Stable slot number of an id (unique among live entities; reused after despawn).
static func slot_of(id: int) -> int:
	return id & _SLOT_MASK


## Generation number carried by an id.
static func generation_of(id: int) -> int:
	return id >> 32


## Make sure the columns hold at least [param n] entities without growing again.
func reserve(n: int) -> void:
	if n > capacity:
		_grow(maxi(n, capacity * 2))


## Remove every entity. Generations keep counting, so ids from before stay stale.
func clear() -> void:
	while count > 0:
		despawn(_dense_id[count - 1])


## Store the table in [param w] under sections prefixed with [param prefix].
func write_to(w: RoninSnapshotWriter, prefix: String) -> void:
	w.put_int(StringName(prefix + "count"), count)
	w.put_int(StringName(prefix + "slots"), _slot_count)
	w.put_i64(StringName(prefix + "ids"), _dense_id, count)
	w.put_i32(StringName(prefix + "gen"), _slot_gen, _slot_count)
	w.put_i32(StringName(prefix + "free"), _free)
	for column_name in _order:
		_write_column(w, StringName(prefix + "c." + column_name), column_name)


## Restore a table written by [method write_to]. Columns must already be declared with the same types;
## columns missing from the snapshot keep their defaults. Returns ERR_INVALID_DATA, and leaves the table
## untouched, for inconsistent data or for a column stored with another type.
func read_from(snap: RoninSnapshot, prefix: String) -> Error:
	var n := snap.get_int(StringName(prefix + "count"), -1)
	var slots := snap.get_int(StringName(prefix + "slots"), -1)
	var ids_in := snap.get_i64(StringName(prefix + "ids"))
	var gens := snap.get_i32(StringName(prefix + "gen"))
	var free_in := snap.get_i32(StringName(prefix + "free"))
	if n < 0 or slots < n or ids_in.size() != n or gens.size() != slots or free_in.size() != slots - n:
		return ERR_INVALID_DATA
	# Every slot must be either live exactly once or free exactly once.
	var seen := PackedByteArray()
	seen.resize(slots)
	for k in n:
		var slot := ids_in[k] & _SLOT_MASK
		if slot >= slots or gens[slot] != (ids_in[k] >> 32) or gens[slot] <= 0 or seen[slot] != 0:
			return ERR_INVALID_DATA
		seen[slot] = 1
	for slot in free_in:
		# A free slot's generation is the one its next entity gets, so it must be valid too (0 would give
		# that entity the INVALID id).
		if slot < 0 or slot >= slots or seen[slot] != 0 or gens[slot] <= 0:
			return ERR_INVALID_DATA
		seen[slot] = 1
	for column_name in _order:
		var key := StringName(prefix + "c." + column_name)
		if not snap.has(key):
			continue
		# A section of another type (for example a column changed from F64 to F32 between versions) is
		# refused: reading it would silently give zeros.
		if snap.count_of(key) != n or snap.type_of(key) != _snapshot_type(_types[column_name]):
			return ERR_INVALID_DATA
	# Validated: rebuild the bookkeeping.
	count = 0
	reserve(n)
	if slots > _slot_gen.size():
		_grow_slots(slots)
	_slot_count = slots
	_slot_gen.fill(0)
	for s in slots:
		_slot_gen[s] = gens[s]
	_slot_dense.fill(-1)
	_dense_slot.fill(-1)
	_dense_id.fill(INVALID)
	for k in n:
		var slot := ids_in[k] & _SLOT_MASK
		_dense_id[k] = ids_in[k]
		_dense_slot[k] = slot
		_slot_dense[slot] = k
	_free = free_in
	count = n
	for column_name in _order:
		_read_column(snap, StringName(prefix + "c." + column_name), column_name)
	return OK


## Feed ids and every column (first [member count] elements) into a state hash, one section per column.
func hash_into(h: RoninStateHash, prefix: String) -> void:
	h.section(StringName(prefix + "ids"))
	h.add_int(count)
	h.add_i64(_dense_id, count)
	for column_name in _order:
		h.section(StringName(prefix + column_name))
		match _types[column_name]:
			Type.F32:
				h.add_f32(_cols[column_name], count)
			Type.F64:
				h.add_f64(_cols[column_name], count)
			Type.I32:
				h.add_i32(_cols[column_name], count)
			Type.I64:
				h.add_i64(_cols[column_name], count)
			Type.U8:
				h.add_u8(_cols[column_name], count)
			Type.VEC2:
				h.add_vec2(_cols[column_name], count)


## The snapshot section type that [method write_to] uses for a column type.
static func _snapshot_type(type: Type) -> int:
	match type:
		Type.F32:
			return RoninSnapshot.T_F32
		Type.F64:
			return RoninSnapshot.T_F64
		Type.I32:
			return RoninSnapshot.T_I32
		Type.I64:
			return RoninSnapshot.T_I64
		Type.U8:
			return RoninSnapshot.T_BYTES
		Type.VEC2:
			return RoninSnapshot.T_VEC2
	return 0


func _write_column(w: RoninSnapshotWriter, key: StringName, column_name: StringName) -> void:
	match _types[column_name]:
		Type.F32:
			w.put_f32(key, _cols[column_name], count)
		Type.F64:
			w.put_f64(key, _cols[column_name], count)
		Type.I32:
			w.put_i32(key, _cols[column_name], count)
		Type.I64:
			w.put_i64(key, _cols[column_name], count)
		Type.U8:
			w.put_bytes(key, _cols[column_name], count)
		Type.VEC2:
			w.put_vec2(key, _cols[column_name], count)


## Refill a column in place (resize + append_array mutate the same array), so column references that
## systems already hold stay valid after a restore.
func _read_column(snap: RoninSnapshot, key: StringName, column_name: StringName) -> void:
	var col: Variant = _cols[column_name]
	var def: Variant = _defaults[column_name]
	var data: Variant = null
	if snap.has(key):
		match _types[column_name]:
			Type.F32:
				data = snap.get_f32(key)
			Type.F64:
				data = snap.get_f64(key)
			Type.I32:
				data = snap.get_i32(key)
			Type.I64:
				data = snap.get_i64(key)
			Type.U8:
				data = snap.get_bytes(key)
			Type.VEC2:
				data = snap.get_vec2(key)
	col.resize(0)
	if data == null:
		col.resize(capacity)
		col.fill(def)
		return
	col.append_array(data)
	col.resize(capacity)
	_fill_tail(col, def, count)


func _grow(new_capacity: int) -> void:
	var old := capacity
	capacity = new_capacity
	for column_name in _order:
		var col: Variant = _cols[column_name]
		col.resize(capacity)
		_fill_tail(col, _defaults[column_name], old)
	_dense_id.resize(capacity)
	_dense_slot.resize(capacity)
	for k in range(old, capacity):
		_dense_slot[k] = -1
	if _slot_gen.size() < capacity:
		_grow_slots(capacity)


## Set elements [from, size) to the default; resize already zero-fills, so zero defaults need no loop.
static func _fill_tail(col: Variant, def: Variant, from: int) -> void:
	if typeof(def) == TYPE_VECTOR2:
		if def == Vector2.ZERO:
			return
	elif def == 0:
		return
	if from == 0:
		col.fill(def)
		return
	for k in range(from, col.size()):
		col[k] = def


func _grow_slots(n: int) -> void:
	var old := _slot_gen.size()
	_slot_gen.resize(n)
	_slot_dense.resize(n)
	for s in range(old, n):
		_slot_dense[s] = -1
