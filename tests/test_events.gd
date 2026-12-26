extends "res://tests/test_suite.gd"


func _drain(q: RoninEventQueue, now: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	while q.pop_due(now):
		out.append(q.a)
	return out


func test_order_is_tick_then_priority_then_insertion() -> void:
	var q := RoninEventQueue.new()
	q.schedule(5, 0, 0, 1)
	q.schedule(3, 0, 0, 2)
	q.schedule(5, 0, 0, 3, 0.0, -1)
	q.schedule(5, 0, 0, 4)
	q.schedule(3, 0, 0, 5)
	check_eq(q.size(), 5, "five pending")
	check_eq(_drain(q, 2), PackedInt64Array(), "nothing due before tick 3")
	check_eq(_drain(q, 5), PackedInt64Array([2, 5, 3, 1, 4]), "tick asc, priority asc, then first-scheduled first")
	check(q.is_empty(), "drained")


func test_payload_fields_and_handles() -> void:
	var q := RoninEventQueue.new()
	var h := q.schedule(10, 7, 123456789012, -42, 2.5, 3)
	check(q.pop_due(10), "due at its tick")
	check_eq([q.tick, q.kind, q.target, q.a, q.b, q.priority, q.handle], [10, 7, 123456789012, -42, 2.5, 3, h], "fields")
	check(not q.cancel(h), "a handle of an event that ran cannot cancel")


func test_cancel_skips_event_and_stale_handles_do_nothing() -> void:
	var q := RoninEventQueue.new()
	var a := q.schedule(1, 0, 0, 1)
	var b := q.schedule(1, 0, 0, 2)
	check(q.cancel(a), "cancel pending")
	check(not q.cancel(a), "cancel twice fails")
	check_eq(q.size(), 1, "one pending")
	check_eq(_drain(q, 1), PackedInt64Array([2]), "cancelled event never pops")
	var c := q.schedule(2, 0, 0, 3) # reuses a freed slot
	check(not q.cancel(a), "stale handle cannot cancel the event now in its slot")
	check(not q.cancel(b), "handle of a popped event is stale too")
	check(q.cancel(c), "the new handle works")


func test_events_scheduled_during_drain_for_same_tick_run_after() -> void:
	var q := RoninEventQueue.new()
	q.schedule(4, 0, 0, 1)
	q.schedule(4, 0, 0, 2)
	var seen := PackedInt64Array()
	var chained := [false]
	q.process_due(4, func(ev: RoninEventQueue) -> void:
		seen.append(ev.a)
		if not chained[0]:
			chained[0] = true
			ev.schedule(4, 0, 0, 99)
			ev.schedule(5, 0, 0, 100))
	check_eq(seen, PackedInt64Array([1, 2, 99]), "same-tick event added during the drain runs after the queued ones")
	check_eq(q.peek_tick(), 5, "the tick-5 event waits")


func test_matches_reference_sort_on_random_schedule() -> void:
	var rng := RoninRng.new(8)
	var q := RoninEventQueue.new()
	var model: Array = []
	for i in 2000:
		var t := rng.range_int(0, 50)
		var p := rng.range_int(-2, 2)
		q.schedule(t, 0, 0, i, 0.0, p)
		model.append([t, p, i])
	model.sort()
	var want := PackedInt64Array()
	for m in model:
		want.append(m[2])
	check_eq(_drain(q, 1000), want, "2000 random events pop in (tick, priority, insertion) order")


func test_snapshot_round_trip_preserves_order_and_handles() -> void:
	var rng := RoninRng.new(9)
	var q := RoninEventQueue.new()
	var handles: Array[int] = []
	for i in 300:
		handles.append(q.schedule(rng.range_int(0, 40), rng.range_int(0, 3), i, i, float(i) * 0.5, rng.range_int(0, 2)))
	for i in range(0, 300, 7):
		q.cancel(handles[i])
	_drain(q, 10)
	var w := RoninSnapshotWriter.new()
	q.write_to(w, "ev.")
	var q2 := RoninEventQueue.new()
	check_eq(q2.read_from(RoninSnapshot.from_bytes(w.finish()), "ev."), OK, "restore")
	var h1 := RoninStateHash.new()
	q.hash_into(h1, &"ev")
	var h2 := RoninStateHash.new()
	q2.hash_into(h2, &"ev")
	check_eq(h1.digest(), h2.digest(), "restored queue hashes the same")
	var live_handle := -1
	for i in range(299, -1, -1):
		if i % 7 != 0 and q.cancel(handles[i]):
			live_handle = handles[i]
			break
	check(live_handle != -1 and q2.cancel(live_handle), "a handle taken before the save cancels in the restored queue")
	q.schedule(20, 1, 0, 777)
	q2.schedule(20, 1, 0, 777)
	check_eq(_drain(q, 100), _drain(q2, 100), "both queues pop the same sequence")


func test_restore_rejects_unknown_event_state() -> void:
	# Found in review (2026-12-25): a heap slot whose state byte was neither pending nor cancelled (here 3)
	# was accepted; it then popped as an event and drove size() below zero.
	var w := RoninSnapshotWriter.new()
	w.put_int(&"q.seq", 1)
	w.put_int(&"q.pending", 0)
	w.put_int(&"q.popped", 0)
	w.put_i64(&"q.t", PackedInt64Array([5]))
	w.put_i32(&"q.p", PackedInt32Array([0]))
	w.put_i64(&"q.s", PackedInt64Array([0]))
	w.put_i32(&"q.k", PackedInt32Array([1]))
	w.put_i64(&"q.tg", PackedInt64Array([0]))
	w.put_i64(&"q.a", PackedInt64Array([0]))
	w.put_f64(&"q.b", PackedFloat64Array([0.0]))
	w.put_i32(&"q.gen", PackedInt32Array([1]))
	w.put_bytes(&"q.state", PackedByteArray([3]))
	w.put_i32(&"q.heap", PackedInt32Array([0]))
	w.put_i32(&"q.free", PackedInt32Array())
	var q := RoninEventQueue.new()
	check_eq(q.read_from(RoninSnapshot.from_bytes(w.finish()), "q."), ERR_INVALID_DATA, "state 3 in the heap is rejected")
	check_eq(q.size(), 0, "the queue is left empty")


# Wave 3: read_from checked that every slot was in the heap or the free list once, but not the heap's
# order, so a buffer with a valid checksum and its heap out of order was restored and then popped its events
# in the wrong order.
func test_restore_rejects_a_heap_out_of_order() -> void:
	var q := RoninEventQueue.new()
	for i in 6:
		q.schedule(10 + i, 1, i)
	var w := RoninSnapshotWriter.new()
	q.write_to(w, "ev.")
	var snap := RoninSnapshot.from_bytes(w.finish())
	var ok := RoninEventQueue.new()
	check_eq(ok.read_from(_rewritten(snap, snap.get_i32(&"ev.heap"), snap.get_int(&"ev.seq")), "ev."), OK, "the same sections load (control)")
	var reversed := snap.get_i32(&"ev.heap")
	reversed.reverse()
	var q2 := RoninEventQueue.new()
	check_eq(q2.read_from(_rewritten(snap, reversed, snap.get_int(&"ev.seq")), "ev."), ERR_INVALID_DATA, "a heap out of order is rejected")
	check(q2.is_empty(), "and the queue is left as it was")
	var q3 := RoninEventQueue.new()
	check_eq(q3.read_from(_rewritten(snap, snap.get_i32(&"ev.heap"), 3), "ev."), ERR_INVALID_DATA,
		"an insertion counter below a queued event's is rejected")


## The queue sections of [param snap] written again, with another heap and insertion counter.
func _rewritten(snap: RoninSnapshot, heap: PackedInt32Array, seq: int) -> RoninSnapshot:
	var w := RoninSnapshotWriter.new()
	w.put_int(&"ev.seq", seq)
	w.put_int(&"ev.pending", snap.get_int(&"ev.pending"))
	w.put_int(&"ev.popped", snap.get_int(&"ev.popped"))
	w.put_i64(&"ev.t", snap.get_i64(&"ev.t"))
	w.put_i32(&"ev.p", snap.get_i32(&"ev.p"))
	w.put_i64(&"ev.s", snap.get_i64(&"ev.s"))
	w.put_i32(&"ev.k", snap.get_i32(&"ev.k"))
	w.put_i64(&"ev.tg", snap.get_i64(&"ev.tg"))
	w.put_i64(&"ev.a", snap.get_i64(&"ev.a"))
	w.put_f64(&"ev.b", snap.get_f64(&"ev.b"))
	w.put_i32(&"ev.gen", snap.get_i32(&"ev.gen"))
	w.put_bytes(&"ev.state", snap.get_bytes(&"ev.state"))
	w.put_i32(&"ev.heap", heap)
	w.put_i32(&"ev.free", snap.get_i32(&"ev.free"))
	return RoninSnapshot.from_bytes(w.finish())


# Wave 3 (continuation): a queue saved without its insertion counter section restored, as in 0.1.0, with the
# counter at 0 when no event was queued; the first draft of the heap check read the missing counter as -1
# and restored that. With queued events a missing counter is rejected (every queued event's seq is >= 0).
func test_restore_without_the_counter_section() -> void:
	var empty := RoninEventQueue.new()
	var w := RoninSnapshotWriter.new()
	empty.write_to(w, "ev.")
	var q := RoninEventQueue.new()
	check_eq(q.read_from(_without_counter(RoninSnapshot.from_bytes(w.finish())), "ev."), OK, "an empty queue loads without its counter")
	var again := RoninSnapshotWriter.new()
	q.write_to(again, "ev.")
	check_eq(RoninSnapshot.from_bytes(again.finish()).get_int(&"ev.seq", -99), 0, "the counter is 0, as in 0.1.0")
	var full := RoninEventQueue.new()
	full.schedule(4, 0, 1)
	full.schedule(9, 0, 2)
	var w2 := RoninSnapshotWriter.new()
	full.write_to(w2, "ev.")
	var q2 := RoninEventQueue.new()
	check_eq(q2.read_from(_without_counter(RoninSnapshot.from_bytes(w2.finish())), "ev."), ERR_INVALID_DATA,
		"queued events without the counter are rejected")


## Every queue section of [param snap] except the insertion counter "ev.seq".
func _without_counter(snap: RoninSnapshot) -> RoninSnapshot:
	var w := RoninSnapshotWriter.new()
	w.put_int(&"ev.pending", snap.get_int(&"ev.pending"))
	w.put_int(&"ev.popped", snap.get_int(&"ev.popped"))
	w.put_i64(&"ev.t", snap.get_i64(&"ev.t"))
	w.put_i32(&"ev.p", snap.get_i32(&"ev.p"))
	w.put_i64(&"ev.s", snap.get_i64(&"ev.s"))
	w.put_i32(&"ev.k", snap.get_i32(&"ev.k"))
	w.put_i64(&"ev.tg", snap.get_i64(&"ev.tg"))
	w.put_i64(&"ev.a", snap.get_i64(&"ev.a"))
	w.put_f64(&"ev.b", snap.get_f64(&"ev.b"))
	w.put_i32(&"ev.gen", snap.get_i32(&"ev.gen"))
	w.put_bytes(&"ev.state", snap.get_bytes(&"ev.state"))
	w.put_i32(&"ev.heap", snap.get_i32(&"ev.heap"))
	w.put_i32(&"ev.free", snap.get_i32(&"ev.free"))
	return RoninSnapshot.from_bytes(w.finish())
