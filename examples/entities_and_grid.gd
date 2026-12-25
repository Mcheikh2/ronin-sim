extends SceneTree
## Example 2: an entity table with columns, generational ids, and grid queries.
##
##   "$GODOT" --headless --path . -s res://examples/entities_and_grid.gd


func _initialize() -> void:
	var world := Rect2(0, 0, 800, 600)
	var rng := RoninRng.new(7).derive_named("spawn")

	# A table with three columns. Columns are Packed arrays; fetch them once into typed locals.
	var units := RoninEntities.new(256)
	units.add_column(&"pos", RoninEntities.Type.VEC2)
	units.add_column(&"vel", RoninEntities.Type.VEC2)
	units.add_column(&"hp", RoninEntities.Type.F32, 100.0)
	var ids := units.spawn_many(2000)
	var pos := units.vec2(&"pos")
	var vel := units.vec2(&"vel")
	for i in units.count:
		pos[i] = Vector2(rng.range_float(0, world.size.x), rng.range_float(0, world.size.y))
		vel[i] = Vector2(rng.range_float(-1, 1), rng.range_float(-1, 1)) * 20.0
	print("spawned %d units, capacity %d" % [units.count, pos.size()])

	# Despawn by id. The last unit moves into the hole (swap-remove), ids stay valid.
	var victim := ids[10]
	var survivor := ids[1999]
	units.despawn(victim)
	print("victim alive: %s, survivor alive: %s at index %d (was 1999)" % [units.is_alive(victim),
		units.is_alive(survivor), units.index_of(survivor)])

	# The freed slot is reused with a new generation, so the old id does not come back to life.
	var newcomer := units.spawn()
	print("newcomer %s reuses the slot of victim %s; the victim id stays dead: %s" % [_id(newcomer), _id(victim),
		not units.is_alive(victim)])

	# Integrate one tick, then index positions in a uniform grid and query it.
	for i in units.count:
		pos[i] += vel[i] * (1.0 / 30.0)
	var grid := RoninGrid.new(world, 20.0)
	grid.rebuild(pos, units.count)
	var centre := Vector2(400, 300)
	var near := PackedInt32Array()
	var found := grid.query_radius(centre, 60.0, near)
	var brute := 0
	for i in units.count:
		if pos[i].distance_squared_to(centre) <= 3600.0:
			brute += 1
	print("radius 60 around %s: %d units (brute force agrees: %s)" % [centre, found, found == brute])

	var knn := PackedInt32Array()
	var d2 := PackedFloat64Array()
	grid.query_knn(centre, 5, knn, d2)
	var parts := PackedStringArray()
	for j in knn.size():
		parts.append("%s at %.1f" % [_id(units.id_at(knn[j])), sqrt(d2[j])])
	print("5 nearest: " + ", ".join(parts))
	print("nearest index %d, units in the busiest cell: %d" % [grid.nearest(centre), _max(grid.cell_counts())])
	quit(0)


func _max(a: PackedInt32Array) -> int:
	var m := 0
	for v in a:
		m = maxi(m, v)
	return m


## Ids pack a slot and a generation; print them as slot/generation.
func _id(id: int) -> String:
	return "%d/%d" % [RoninEntities.slot_of(id), RoninEntities.generation_of(id)]
