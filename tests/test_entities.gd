extends "res://tests/test_suite.gd"


func _make() -> RoninEntities:
	var e := RoninEntities.new(4)
	e.add_column(&"hp", RoninEntities.Type.I32, 10)
	e.add_column(&"x", RoninEntities.Type.F32)
	e.add_column(&"pos", RoninEntities.Type.VEC2)
	e.add_column(&"flag", RoninEntities.Type.U8)
	return e


func test_spawn_gives_defaults_and_unique_ids() -> void:
	var e := _make()
	var ids := e.spawn_many(10)
	check_eq(e.count, 10, "ten live entities")
	check(e.capacity >= 10, "capacity grew past the initial 4")
	var seen := {}
	for id in ids:
		check(id != RoninEntities.INVALID, "id is never INVALID")
		seen[id] = true
	check_eq(seen.size(), 10, "ids are unique")
	var hp := e.i32(&"hp")
	for i in e.count:
		check_eq(hp[i], 10, "default hp for dense %d" % i)


func test_column_reference_is_live() -> void:
	var e := _make()
	e.spawn_many(3)
	var x := e.f32(&"x")
	x[1] = 4.5
	check_eq(e.f32(&"x")[1], 4.5, "a write through a fetched column is visible in the table")
	e.spawn_many(100) # forces growth
	check_eq(x.size(), e.capacity, "a column fetched before growth sees the new size")
	x[50] = 2.0
	check_eq(e.f32(&"x")[50], 2.0, "and still writes into the table")


func test_despawn_swap_removes_and_keeps_ids_valid() -> void:
	var e := _make()
	var ids := e.spawn_many(5)
	var hp := e.i32(&"hp")
	for i in 5:
		hp[e.index_of(ids[i])] = 100 + i
	check(e.despawn(ids[1]), "despawn a live id")
	check_eq(e.count, 4, "count drops")
	check(not e.is_alive(ids[1]), "despawned id is no longer alive")
	check_eq(e.index_of(ids[4]), 1, "the last entity moved into the hole")
	for i in [0, 2, 3, 4]:
		check_eq(hp[e.index_of(ids[i])], 100 + i, "entity %d kept its component" % i)
	check_eq(hp[4], 10, "the vacated tail slot is back to the default")
	check(not e.despawn(ids[1]), "despawning a stale id is refused")


func test_generations_detect_stale_ids_after_reuse() -> void:
	var e := _make()
	var a := e.spawn()
	e.despawn(a)
	var b := e.spawn()
	check_eq(RoninEntities.slot_of(a), RoninEntities.slot_of(b), "slot reused (LIFO free list)")
	check(RoninEntities.generation_of(b) == RoninEntities.generation_of(a) + 1, "generation bumped")
	check(not e.is_alive(a), "old id is stale")
	check(e.is_alive(b), "new id is alive")
	check_eq(e.index_of(0), -1, "INVALID never resolves")
	check_eq(e.index_of(-5), -1, "negative ids never resolve")


func test_random_operations_keep_bookkeeping_consistent() -> void:
	var e := _make()
	var rng := RoninRng.new(77)
	var live: Array[int] = []
	var tags := {} # id -> value written into hp
	var hp := e.i32(&"hp")
	for step in 3000:
		if live.is_empty() or rng.next_float() < 0.55:
			var id := e.spawn()
			var v := rng.range_int(0, 1000000)
			hp[e.index_of(id)] = v
			tags[id] = v
			live.append(id)
		else:
			var k := rng.next_int(live.size())
			var id := live[k]
			live.remove_at(k)
			tags.erase(id)
			e.despawn(id)
	check_eq(e.count, live.size(), "count matches the model")
	var all_ok := true
	for id in live:
		var d := e.index_of(id)
		all_ok = all_ok and d >= 0 and d < e.count and e.id_at(d) == id and hp[d] == tags[id]
	check(all_ok, "every live id maps to its own components after 3000 random operations")


func test_snapshot_round_trip_preserves_ids_and_columns() -> void:
	var e := _make()
	var ids := e.spawn_many(20)
	for k in [3, 7, 11]:
		e.despawn(ids[k])
	var pos := e.vec2(&"pos")
	var x := e.f32(&"x")
	for i in e.count:
		pos[i] = Vector2(i, -i)
		x[i] = float(i) * 0.5
	var w := RoninSnapshotWriter.new()
	e.write_to(w, "agents.")
	var bytes := w.finish(1, 0)
	var e2 := _make()
	var held := e2.vec2(&"pos") # a reference held across the restore
	var snap := RoninSnapshot.from_bytes(bytes)
	check_eq(snap.error, OK, "snapshot parses")
	check_eq(e2.read_from(snap, "agents."), OK, "restore succeeds")
	check_eq(e2.count, e.count, "same count")
	var same := true
	for i in e.count:
		same = same and e2.id_at(i) == e.id_at(i) and e2.vec2(&"pos")[i] == pos[i] and e2.f32(&"x")[i] == x[i]
	check(same, "ids and columns equal after restore")
	check_eq(held[2], pos[2], "a column reference held across the restore sees the restored data")
	check(not e2.is_alive(ids[3]), "despawned ids stay stale after restore")
	var fresh := e2.spawn()
	var fresh_orig := e.spawn()
	check_eq(fresh, fresh_orig, "the next spawn reuses the same slot and generation in both tables")
	var h1 := RoninStateHash.new()
	e.hash_into(h1, "a.")
	var h2 := RoninStateHash.new()
	e2.hash_into(h2, "a.")
	check_eq(h1.digest(), h2.digest(), "restored table hashes the same")


func test_restore_rejects_inconsistent_data() -> void:
	var w := RoninSnapshotWriter.new()
	w.put_int(&"e.count", 2)
	w.put_int(&"e.slots", 2)
	w.put_i64(&"e.ids", PackedInt64Array([(1 << 32) | 0, (1 << 32) | 0]))
	w.put_i32(&"e.gen", PackedInt32Array([1, 1]))
	w.put_i32(&"e.free", PackedInt32Array())
	var e := _make()
	check_eq(e.read_from(RoninSnapshot.from_bytes(w.finish()), "e."), ERR_INVALID_DATA, "duplicate slot rejected")
	check_eq(e.count, 0, "table untouched after a rejected restore")
	# Found in review (2026-12-25): a free slot with generation 0 was accepted, and the next spawn then
	# returned the INVALID id.
	var w2 := RoninSnapshotWriter.new()
	w2.put_int(&"e.count", 0)
	w2.put_int(&"e.slots", 1)
	w2.put_i64(&"e.ids", PackedInt64Array())
	w2.put_i32(&"e.gen", PackedInt32Array([0]))
	w2.put_i32(&"e.free", PackedInt32Array([0]))
	check_eq(e.read_from(RoninSnapshot.from_bytes(w2.finish()), "e."), ERR_INVALID_DATA, "free slot with generation 0 rejected")


func test_restore_refuses_a_column_of_another_type() -> void:
	# Regression found in review (2026-12-25): a column saved as F64 and read into an F32 column restored as
	# zeros, with OK.
	var a := RoninEntities.new(4)
	a.add_column(&"hp", RoninEntities.Type.F64)
	a.spawn_many(3)
	var hp := a.f64(&"hp")
	hp[1] = 8.0
	var w := RoninSnapshotWriter.new()
	a.write_to(w, "e.")
	var snap := RoninSnapshot.from_bytes(w.finish())
	var b := RoninEntities.new(4)
	b.add_column(&"hp", RoninEntities.Type.F32)
	check_eq(b.read_from(snap, "e."), ERR_INVALID_DATA, "a column stored with another type is refused")
	check_eq(b.count, 0, "and the table is left untouched")
	var c := RoninEntities.new(4)
	c.add_column(&"hp", RoninEntities.Type.F64)
	check_eq(c.read_from(snap, "e."), OK, "the same type still loads")
	check_eq(c.f64(&"hp")[1], 8.0, "with its values")


func test_clear_empties_and_keeps_stale_ids() -> void:
	var e := _make()
	var ids := e.spawn_many(8)
	e.clear()
	check_eq(e.count, 0, "empty")
	var any_alive := false
	for id in ids:
		any_alive = any_alive or e.is_alive(id)
	check(not any_alive, "old ids are stale after clear")


# Wave 3: add_column on a name in use was an assert. Release builds strip asserts, and there the column was
# replaced by a fresh one: every entity's value was lost. Now it is refused in every build.
func test_add_column_twice_is_refused_and_keeps_the_data() -> void:
	var e := _make()
	e.spawn_many(3)
	e.i32(&"hp")[1] = 77
	expect_error("column 'hp' exists")
	e.add_column(&"hp", RoninEntities.Type.F32, 5.0)
	check_eq(e.column_type(&"hp"), RoninEntities.Type.I32, "the column keeps its type")
	check_eq(e.i32(&"hp")[1], 77, "and its values")
	check_eq(e.column_names().size(), 4, "no second column")
