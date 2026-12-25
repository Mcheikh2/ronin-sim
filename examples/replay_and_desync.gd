extends SceneTree
## Example 3: record a replay, verify it, then find the first tick where a changed simulation diverges.
##
##   "$GODOT" --headless --path . -s res://examples/replay_and_desync.gd
##
## Bouncers is a tiny simulation written the Ronin Sim way: state in an entity table, randomness from a
## seeded PCG32 stream, inputs as integer triples, and a sectioned state hash. It also implements the
## four replay driver methods, so RoninReplay can re-run it.


class Bouncers extends RefCounted:
	const BOX := Vector2(320, 240)
	const KICK := 1
	var tick: int = 0
	var rng: RoninRng
	var balls: RoninEntities
	## Set to a tick to simulate a code change (a slightly different bounce) from that tick on.
	var changed_from_tick: int = -1

	func setup(seed_value: int) -> void:
		tick = 0
		rng = RoninRng.new(seed_value).derive_named("balls")
		balls = RoninEntities.new(64)
		balls.add_column(&"pos", RoninEntities.Type.VEC2)
		balls.add_column(&"vel", RoninEntities.Type.VEC2)
		balls.spawn_many(64)
		var pos := balls.vec2(&"pos")
		var vel := balls.vec2(&"vel")
		for i in balls.count:
			pos[i] = Vector2(rng.range_float(0, BOX.x), rng.range_float(0, BOX.y))
			vel[i] = Vector2(rng.range_float(-60, 60), rng.range_float(-60, 60))

	func step(inputs: PackedInt32Array) -> void:
		var pos := balls.vec2(&"pos")
		var vel := balls.vec2(&"vel")
		for k in range(0, inputs.size() - 2, 3):
			if inputs[k] == KICK:
				var i := inputs[k + 1] % balls.count
				vel[i] += Vector2(float(inputs[k + 2]), 0.0)
		var damping := 0.999 if changed_from_tick < 0 or tick < changed_from_tick else 0.998
		for i in balls.count:
			var p := pos[i] + vel[i] * (1.0 / 30.0)
			var v := vel[i] * damping
			if p.x < 0.0 or p.x > BOX.x:
				v.x = -v.x
			if p.y < 0.0 or p.y > BOX.y:
				v.y = -v.y
			pos[i] = p
			vel[i] = v
		tick += 1

	func state_hash() -> RoninStateHash:
		var h := RoninStateHash.new()
		balls.hash_into(h, "balls.")
		h.section(&"world")
		h.add_int(tick)
		h.add_i64(rng.get_state())
		return h

	func save() -> PackedByteArray:
		var w := RoninSnapshotWriter.new()
		w.put_int(&"tick", tick)
		w.put_i64(&"rng", rng.get_state())
		balls.write_to(w, "balls.")
		return w.finish(1, tick)

	# Replay driver.
	func replay_reset(seed_value: int, start_state: PackedByteArray) -> void:
		setup(seed_value)
		if not start_state.is_empty():
			var snap := RoninSnapshot.from_bytes(start_state)
			tick = snap.get_int(&"tick")
			rng.set_state(snap.get_i64(&"rng"))
			balls.read_from(snap, "balls.")

	func replay_step(_tick: int, inputs: PackedInt32Array) -> void:
		step(inputs)

	func replay_checksum() -> int:
		return state_hash().digest()

	func replay_section_digests() -> PackedInt64Array:
		return state_hash().section_digests()


func _initialize() -> void:
	var sim := Bouncers.new()
	sim.setup(42)
	var sections := sim.state_hash().section_names()
	print("hash sections: %s" % ", ".join(sections))

	# Record 300 ticks: inputs (a kick every 50 ticks) and the checksum after every tick.
	var replay := RoninReplay.new()
	replay.begin(42, 1, sim.tick, PackedByteArray(), sections)
	for t in 300:
		var inputs := PackedInt32Array()
		if t % 50 == 25:
			inputs = PackedInt32Array([Bouncers.KICK, t, 90])
		replay.record_inputs(sim.tick, inputs)
		sim.step(inputs)
		var h := sim.state_hash()
		replay.record_checksum(sim.tick, h.digest(), h.section_digests())
	var bytes := replay.to_bytes()
	print("recorded %d ticks, %d with input, %d bytes" % [replay.checksum_count(), replay.input_tick_count(), bytes.size()])

	# Load the bytes back and re-simulate with an unchanged simulation.
	var loaded := RoninReplay.from_bytes(bytes)
	print("same code:    " + loaded.verify(Bouncers.new()).summary())

	# Re-simulate with "new code" that damps differently from tick 180.
	var changed := Bouncers.new()
	changed.changed_from_tick = 180
	var report := loaded.verify(changed)
	print("changed code: " + report.summary())

	# A damaged recording is refused rather than half-read.
	bytes[bytes.size() / 2] ^= 0x40
	print("damaged bytes load: %s" % ("refused" if RoninReplay.from_bytes(bytes) == null else "accepted"))

	# Snapshots restore mid-run: continuing from a snapshot gives the same checksums as never stopping.
	var a := Bouncers.new()
	a.setup(42)
	for t in 100:
		a.step(PackedInt32Array())
	var saved := a.save()
	var b := Bouncers.new()
	b.replay_reset(42, saved)
	for t in 100:
		a.step(PackedInt32Array())
		b.step(PackedInt32Array())
	print("continued from snapshot equals uninterrupted run: %s (tick %d, %s)" % [a.state_hash().digest() == b.state_hash().digest(),
		b.tick, RoninStateHash.to_hex(b.state_hash().digest())])
	quit(0)
