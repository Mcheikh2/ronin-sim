extends SceneTree
## Example 4: tick-stamped events with a deterministic order, cancellation and a snapshot mid-way.
##
##   "$GODOT" --headless --path . -s res://examples/event_queue.gd
##
## Events due on the same tick run by priority (lower first), then in the order they were scheduled, so
## two runs with the same inputs always process them identically.

const EV_SPAWN := 1
const EV_HEAL := 2
const EV_EXPLODE := 3
const NAMES := {EV_SPAWN: "spawn", EV_HEAL: "heal", EV_EXPLODE: "explode"}


func _initialize() -> void:
	var q := RoninEventQueue.new()
	q.schedule(10, EV_HEAL, 7, 25)
	q.schedule(10, EV_SPAWN, 0, 3, 0.0, -1) # same tick, lower priority value: runs first
	q.schedule(5, EV_SPAWN, 0, 1)
	var fuse := q.schedule(12, EV_EXPLODE, 3, 0, 2.5)
	q.schedule(10, EV_HEAL, 8, 10) # same tick and priority as the first heal: runs after it
	q.schedule(20, EV_SPAWN, 0, 2)
	print("queued %d events, next due at tick %d" % [q.size(), q.peek_tick()])

	print("cancel the explosion: %s; cancel it twice: %s" % [q.cancel(fuse), q.cancel(fuse)])

	# Snapshot the queue at tick 9, before anything at tick 10 has run.
	var log_a := PackedStringArray()
	for t in range(0, 10):
		while q.pop_due(t):
			log_a.append(_describe(q))
	var w := RoninSnapshotWriter.new()
	q.write_to(w, "events.")
	var saved := w.finish(1, 9)

	# Continue in the original queue and in one restored from the snapshot; both logs must match.
	var restored := RoninEventQueue.new()
	restored.read_from(RoninSnapshot.from_bytes(saved), "events.")
	var tail_a := PackedStringArray()
	var tail_b := PackedStringArray()
	for t in range(10, 30):
		while q.pop_due(t):
			tail_a.append(_describe(q))
		while restored.pop_due(t):
			tail_b.append(_describe(restored))
	for line in log_a:
		print(line)
	for line in tail_a:
		print(line)
	print("restored queue processed the same events in the same order: %s" % (tail_a == tail_b))
	quit(0)


func _describe(q: RoninEventQueue) -> String:
	return "tick %2d  %-8s target %d  a %d  priority %d" % [q.tick, NAMES[q.kind], q.target, q.a, q.priority]
