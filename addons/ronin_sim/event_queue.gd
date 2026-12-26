class_name RoninEventQueue
extends RefCounted
## Tick-stamped priority queue with a deterministic order.
##
## Events are popped by (tick, priority, insertion order): earlier ticks first, lower priority numbers first
## within a tick, and first-scheduled first among equals. The insertion counter is part of the queue's state
## and is saved with it, so a restored queue pops in exactly the same order. Events scheduled while draining
## a tick for that same tick are popped in the same drain, after the ones already queued.
##
## Storage is struct-of-arrays with a binary heap of slots, so scheduling allocates nothing once warm.
## Payload is deliberately plain: a kind, a target (often an entity id), an int and a float.
##
## [codeblock]
## events.schedule(tick + 30, EV_SPAWN, 0, wave_number)
## while events.pop_due(tick):
##     match events.kind:
##         EV_SPAWN: _spawn_wave(events.a)
## [/codeblock]

## Fields of the event returned by the last successful [method pop_due].
var tick: int = 0
var kind: int = 0
var target: int = 0
var a: int = 0
var b: float = 0.0
var priority: int = 0
var handle: int = 0

## Pops processed since creation (cancelled events are not counted).
var popped_total: int = 0

var _t: PackedInt64Array = PackedInt64Array()
var _p: PackedInt32Array = PackedInt32Array()
var _s: PackedInt64Array = PackedInt64Array()
var _k: PackedInt32Array = PackedInt32Array()
var _tg: PackedInt64Array = PackedInt64Array()
var _a: PackedInt64Array = PackedInt64Array()
var _b: PackedFloat64Array = PackedFloat64Array()
var _gen: PackedInt32Array = PackedInt32Array()
var _state: PackedByteArray = PackedByteArray() # 0 free, 1 pending, 2 cancelled
var _heap: PackedInt32Array = PackedInt32Array()
var _free: PackedInt32Array = PackedInt32Array()
var _seq: int = 0
var _pending: int = 0

const _FREE := 0
const _PENDING := 1
const _CANCELLED := 2
const _SLOT_MASK := 0xFFFFFFFF


## Schedule an event; returns a handle for [method cancel].
func schedule(at_tick: int, event_kind: int, event_target: int = 0, event_a: int = 0, event_b: float = 0.0, event_priority: int = 0) -> int:
	var slot: int
	if _free.is_empty():
		slot = _t.size()
		_t.append(0)
		_p.append(0)
		_s.append(0)
		_k.append(0)
		_tg.append(0)
		_a.append(0)
		_b.append(0.0)
		_gen.append(1)
		_state.append(_FREE)
	else:
		slot = _free[_free.size() - 1]
		_free.resize(_free.size() - 1)
	_t[slot] = at_tick
	_p[slot] = event_priority
	_s[slot] = _seq
	_seq += 1
	_k[slot] = event_kind
	_tg[slot] = event_target
	_a[slot] = event_a
	_b[slot] = event_b
	_state[slot] = _PENDING
	_heap.append(slot)
	_sift_up(_heap.size() - 1)
	_pending += 1
	return (_gen[slot] << 32) | slot


## Cancel a pending event. Returns false when it already ran, was cancelled, or the handle is unknown.
func cancel(event_handle: int) -> bool:
	var slot := event_handle & _SLOT_MASK
	if event_handle <= 0 or slot >= _t.size() or _gen[slot] != (event_handle >> 32) or _state[slot] != _PENDING:
		return false
	_state[slot] = _CANCELLED
	_bump(slot)
	_pending -= 1
	return true


## Pop the next event due at or before [param now] into the public fields. Returns false when none is due.
func pop_due(now: int) -> bool:
	while not _heap.is_empty():
		var slot := _heap[0]
		if _state[slot] == _PENDING and _t[slot] > now:
			return false
		_pop_root()
		var was := _state[slot]
		_release(slot)
		if was == _CANCELLED:
			continue
		tick = _t[slot]
		kind = _k[slot]
		target = _tg[slot]
		a = _a[slot]
		b = _b[slot]
		priority = _p[slot]
		handle = (_gen[slot] << 32) | slot
		_bump(slot)
		_pending -= 1
		popped_total += 1
		return true
	return false


## Pop every event due at or before [param now], calling [param handler] with this queue for each.
## Returns how many ran. [param limit] guards against handlers that keep scheduling for the same tick.
func process_due(now: int, handler: Callable, limit: int = 1000000) -> int:
	var n := 0
	while n < limit and pop_due(now):
		handler.call(self)
		n += 1
	return n


## Tick of the earliest pending event, or -1 when empty.
func peek_tick() -> int:
	_drop_cancelled_root()
	return _t[_heap[0]] if not _heap.is_empty() else -1


## Pending events (cancelled ones excluded).
func size() -> int:
	return _pending


func is_empty() -> bool:
	return _pending == 0


func clear() -> void:
	for slot in _heap:
		if _state[slot] == _PENDING:
			_bump(slot)
		_release(slot)
	_heap.resize(0)
	_pending = 0


## Save the whole queue, including the insertion counter and slot generations, so handles stay valid.
func write_to(w: RoninSnapshotWriter, prefix: String) -> void:
	w.put_int(StringName(prefix + "seq"), _seq)
	w.put_int(StringName(prefix + "pending"), _pending)
	w.put_int(StringName(prefix + "popped"), popped_total)
	w.put_i64(StringName(prefix + "t"), _t)
	w.put_i32(StringName(prefix + "p"), _p)
	w.put_i64(StringName(prefix + "s"), _s)
	w.put_i32(StringName(prefix + "k"), _k)
	w.put_i64(StringName(prefix + "tg"), _tg)
	w.put_i64(StringName(prefix + "a"), _a)
	w.put_f64(StringName(prefix + "b"), _b)
	w.put_i32(StringName(prefix + "gen"), _gen)
	w.put_bytes(StringName(prefix + "state"), _state)
	w.put_i32(StringName(prefix + "heap"), _heap)
	w.put_i32(StringName(prefix + "free"), _free)


func read_from(snap: RoninSnapshot, prefix: String) -> Error:
	var t := snap.get_i64(StringName(prefix + "t"))
	var n := t.size()
	var p := snap.get_i32(StringName(prefix + "p"))
	var s := snap.get_i64(StringName(prefix + "s"))
	var k := snap.get_i32(StringName(prefix + "k"))
	var tg := snap.get_i64(StringName(prefix + "tg"))
	var aa := snap.get_i64(StringName(prefix + "a"))
	var bb := snap.get_f64(StringName(prefix + "b"))
	var gen := snap.get_i32(StringName(prefix + "gen"))
	var st := snap.get_bytes(StringName(prefix + "state"))
	var heap := snap.get_i32(StringName(prefix + "heap"))
	var fr := snap.get_i32(StringName(prefix + "free"))
	if p.size() != n or s.size() != n or k.size() != n or tg.size() != n or aa.size() != n or bb.size() != n \
			or gen.size() != n or st.size() != n or heap.size() + fr.size() != n:
		return ERR_INVALID_DATA
	# Every slot is in the heap (pending or cancelled) or in the free list, exactly once.
	var seen := PackedByteArray()
	seen.resize(n)
	var pending := 0
	for slot in heap:
		if slot < 0 or slot >= n or (st[slot] != _PENDING and st[slot] != _CANCELLED) or seen[slot] != 0 \
				or gen[slot] <= 0:
			return ERR_INVALID_DATA
		seen[slot] = 1
		if st[slot] == _PENDING:
			pending += 1
	for slot in fr:
		if slot < 0 or slot >= n or st[slot] != _FREE or seen[slot] != 0 or gen[slot] <= 0:
			return ERR_INVALID_DATA
		seen[slot] = 1
	if pending != snap.get_int(StringName(prefix + "pending"), -1):
		return ERR_INVALID_DATA
	# The heap must be in (tick, priority, seq) order and every queued seq below the saved counter (new
	# events take theirs from it). Until 0.2.0 a file with a valid checksum but another order was restored
	# as it was, and its events then came out in the wrong order. A missing counter reads as 0, as in 0.1.0:
	# fine for an empty queue, and below every queued event's seq otherwise (so rejected).
	var seq := snap.get_int(StringName(prefix + "seq"))
	for slot in heap:
		if s[slot] < 0 or s[slot] >= seq:
			return ERR_INVALID_DATA
	for i in range(1, heap.size()):
		var c := heap[i]
		var q := heap[(i - 1) >> 1]
		if not (t[q] < t[c] or (t[q] == t[c] and (p[q] < p[c] or (p[q] == p[c] and s[q] < s[c])))):
			return ERR_INVALID_DATA
	_t = t
	_p = p
	_s = s
	_k = k
	_tg = tg
	_a = aa
	_b = bb
	_gen = gen
	_state = st
	_heap = heap
	_free = fr
	_seq = seq
	_pending = pending
	popped_total = snap.get_int(StringName(prefix + "popped"))
	return OK


## Feed the whole queue state into a state hash as one section. Two queues with the same history hash
## the same; a restored queue hashes like the one that was saved.
func hash_into(h: RoninStateHash, section_name: StringName) -> void:
	h.section(section_name)
	h.add_int(_seq)
	h.add_int(_pending)
	h.add_i64(_t)
	h.add_i32(_p)
	h.add_i64(_s)
	h.add_i32(_k)
	h.add_i64(_tg)
	h.add_i64(_a)
	h.add_f64(_b)
	h.add_i32(_gen)
	h.add_u8(_state)
	h.add_i32(_heap)
	h.add_i32(_free)


# The heap compares (tick, priority, seq) inline: with a GDScript method call per comparison, pops were
# about 2.5 times slower (before/after numbers in docs/BENCHMARKS.md). seq is unique: keys never tie.

func _sift_up(i: int) -> void:
	var heap := _heap
	var tt := _t
	var pp := _p
	var ss := _s
	var slot := heap[i]
	var t := tt[slot]
	var p := pp[slot]
	var s := ss[slot]
	while i > 0:
		var parent := (i - 1) >> 1
		var ps := heap[parent]
		var pt := tt[ps]
		if pt < t or (pt == t and (pp[ps] < p or (pp[ps] == p and ss[ps] < s))):
			break
		heap[i] = ps
		i = parent
	heap[i] = slot


func _sift_down(i: int) -> void:
	var heap := _heap
	var tt := _t
	var pp := _p
	var ss := _s
	var n := heap.size()
	var slot := heap[i]
	var t := tt[slot]
	var p := pp[slot]
	var s := ss[slot]
	while true:
		var l := 2 * i + 1
		if l >= n:
			break
		var best := l
		var bs := heap[l]
		var r := l + 1
		if r < n:
			var rs := heap[r]
			var rt := tt[rs]
			var lt := tt[bs]
			if rt < lt or (rt == lt and (pp[rs] < pp[bs] or (pp[rs] == pp[bs] and ss[rs] < ss[bs]))):
				best = r
				bs = rs
		var bt := tt[bs]
		if not (bt < t or (bt == t and (pp[bs] < p or (pp[bs] == p and ss[bs] < s)))):
			break
		heap[i] = bs
		i = best
	heap[i] = slot


func _pop_root() -> void:
	var last := _heap.size() - 1
	_heap[0] = _heap[last]
	_heap.resize(last)
	if last > 0:
		_sift_down(0)


func _release(slot: int) -> void:
	_state[slot] = _FREE
	_free.append(slot)


## Advance a slot's generation so handles that named its previous event go stale.
func _bump(slot: int) -> void:
	_gen[slot] = _gen[slot] + 1 if _gen[slot] < 0x7FFFFFFF else 1


func _drop_cancelled_root() -> void:
	while not _heap.is_empty() and _state[_heap[0]] == _CANCELLED:
		var slot := _heap[0]
		_pop_root()
		_release(slot)
