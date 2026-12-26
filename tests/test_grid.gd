extends "res://tests/test_suite.gd"
## Both grids against brute force on random points, including points outside the bounds and exact ties.

const BOUNDS := Rect2(0, 0, 400, 300)


func _points(n: int, seed_in: int, spill: float) -> PackedVector2Array:
	var rng := RoninRng.new(seed_in)
	var pts := PackedVector2Array()
	pts.resize(n)
	for i in n:
		pts[i] = Vector2(rng.range_float(-spill, BOUNDS.size.x + spill), rng.range_float(-spill, BOUNDS.size.y + spill))
	return pts


func _brute_radius(pts: PackedVector2Array, n: int, c: Vector2, r: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in n:
		var dx := pts[i].x - c.x
		var dy := pts[i].y - c.y
		if dx * dx + dy * dy <= r * r:
			out.append(i)
	return out


func _brute_knn(pts: PackedVector2Array, n: int, c: Vector2, k: int) -> PackedInt32Array:
	var pairs: Array = []
	for i in n:
		var dx := pts[i].x - c.x
		var dy := pts[i].y - c.y
		pairs.append([dx * dx + dy * dy, i])
	pairs.sort()
	var out := PackedInt32Array()
	for j in mini(k, pairs.size()):
		out.append(pairs[j][1])
	return out


func _sorted(a: PackedInt32Array) -> PackedInt32Array:
	var s := a.duplicate()
	s.sort()
	return s


func test_rebuild_grid_radius_matches_brute_force() -> void:
	var pts := _points(3000, 11, 40.0)
	var grid := RoninGrid.new(BOUNDS, 16.0)
	grid.rebuild(pts, pts.size())
	var rng := RoninRng.new(5)
	var out := PackedInt32Array()
	var all_ok := true
	for q in 200:
		var c := Vector2(rng.range_float(-60, 460), rng.range_float(-60, 360))
		var r := rng.range_float(0.0, 70.0)
		grid.query_radius(c, r, out)
		var want := _brute_radius(pts, pts.size(), c, r)
		all_ok = all_ok and _sorted(out) == want and grid.count_radius(c, r) == want.size()
	check(all_ok, "200 random radius queries equal brute force (points spill 40 units outside)")


func test_rebuild_grid_knn_matches_brute_force_with_ties() -> void:
	var pts := _points(2000, 12, 30.0)
	# Exact ties: four points at the same distance from (200, 150), plus duplicates.
	pts.append_array(PackedVector2Array([Vector2(210, 150), Vector2(190, 150), Vector2(200, 160), Vector2(200, 140), Vector2(210, 150)]))
	var grid := RoninGrid.new(BOUNDS, 16.0)
	grid.rebuild(pts, pts.size())
	var out := PackedInt32Array()
	var d2 := PackedFloat64Array()
	var rng := RoninRng.new(6)
	var all_ok := true
	for q in 150:
		var c := Vector2(rng.range_float(-50, 450), rng.range_float(-50, 350))
		var k := rng.range_int(1, 40)
		grid.query_knn(c, k, out, d2)
		all_ok = all_ok and out == _brute_knn(pts, pts.size(), c, k)
	check(all_ok, "150 random k-NN queries equal brute force, order included")
	grid.query_knn(Vector2(200, 150), 5, out, d2)
	check_eq(out, _brute_knn(pts, pts.size(), Vector2(200, 150), 5), "ties broken by lower index")
	check_eq(grid.nearest(Vector2(210, 150)), pts.size() - 5, "nearest picks the lower index of duplicates")


func test_knn_respects_max_radius() -> void:
	var pts := PackedVector2Array([Vector2(10, 10), Vector2(50, 10), Vector2(300, 200)])
	var grid := RoninGrid.new(BOUNDS, 16.0)
	grid.rebuild(pts, 3)
	var out := PackedInt32Array()
	check_eq(grid.query_knn(Vector2(12, 10), 3, out, PackedFloat64Array(), 45.0), 2, "only two within 45 units")
	check_eq(grid.nearest(Vector2(300, 10), 20.0), -1, "nothing within 20 units")


func test_rect_query_matches_brute_force() -> void:
	var pts := _points(1500, 13, 20.0)
	var grid := RoninGrid.new(BOUNDS, 25.0)
	grid.rebuild(pts, pts.size())
	var rect := Rect2(37.5, 80.0, 120.0, 61.0)
	var out := PackedInt32Array()
	grid.query_rect(rect, out)
	var want := PackedInt32Array()
	for i in pts.size():
		var p := pts[i]
		if p.x >= rect.position.x and p.x <= rect.end.x and p.y >= rect.position.y and p.y <= rect.end.y:
			want.append(i)
	check_eq(_sorted(out), want, "rect query equals brute force")


func test_cell_counts_sum_to_point_count() -> void:
	var pts := _points(999, 14, 10.0)
	var grid := RoninGrid.new(BOUNDS, 20.0)
	grid.rebuild(pts, 900)
	var total := 0
	for c in grid.cell_counts():
		total += c
	check_eq(total, 900, "counts cover exactly the first n points")
	check_eq(grid.cell_start()[grid.cols * grid.rows], 900, "prefix sums end at n")


func test_linked_grid_matches_rebuild_grid_through_movement() -> void:
	var n := 1500
	var pts := _points(n, 15, 25.0)
	var linked := RoninLinkedGrid.new(BOUNDS, 16.0, n)
	var rebuilt := RoninGrid.new(BOUNDS, 16.0)
	var rng := RoninRng.new(16)
	var a := PackedInt32Array()
	var b := PackedInt32Array()
	var all_ok := true
	var moved_total := 0
	for frame in 12:
		for i in n:
			pts[i] += Vector2(rng.range_float(-9.0, 9.0), rng.range_float(-9.0, 9.0))
		moved_total += linked.update_all(pts, n)
		rebuilt.rebuild(pts, n)
		for q in 20:
			var c := Vector2(rng.range_float(-30, 430), rng.range_float(-30, 330))
			var r := rng.range_float(1.0, 60.0)
			linked.query_radius(c, r, a)
			rebuilt.query_radius(c, r, b)
			all_ok = all_ok and _sorted(a) == _sorted(b)
			var k := rng.range_int(1, 25)
			linked.query_knn(c, k, a)
			rebuilt.query_knn(c, k, b)
			all_ok = all_ok and a == b
	check(all_ok, "linked grid answers like the rebuild grid over 12 frames of movement")
	check(moved_total > 0 and moved_total < 12 * n, "only some items changed cell (%d of %d moves)" % [moved_total, 12 * n])
	var count_total := 0
	for c in linked.cell_counts():
		count_total += c
	check_eq(count_total, n, "linked cell counts stay consistent")


func test_linked_grid_move_agrees_with_update_all() -> void:
	# move() computes the cell inline (review, 2026-12-25); it must place every item exactly where
	# cell_index() and update_all() do, including points outside the bounds, which clamp to the edge cells.
	var n := 1200
	var pts := _points(n, 21, 30.0)
	var by_move := RoninLinkedGrid.new(BOUNDS, 16.0, n)
	var by_update := RoninLinkedGrid.new(BOUNDS, 16.0, n)
	for i in n:
		by_move.insert(i, pts[i])
	by_update.update_all(pts, n)
	var rng := RoninRng.new(22)
	var a := PackedInt32Array()
	var b := PackedInt32Array()
	var sound := true
	var cells_ok := true
	var answers_ok := true
	var relinks := 0
	for frame in 10:
		for i in n:
			if rng.range_int(0, 9) == 0: # about one in ten teleports, possibly far outside
				pts[i] = Vector2(rng.range_float(-200, 600), rng.range_float(-200, 500))
			else:
				pts[i] += Vector2(rng.range_float(-9.0, 9.0), rng.range_float(-9.0, 9.0))
			if by_move.move(i, pts[i]):
				relinks += 1
		relinks -= by_update.update_all(pts, n)
		if not _linked_lists_are_sound(by_move):
			sound = false # a corrupted list can be a cycle, and a query on it would never return
			break
		for i in n:
			cells_ok = cells_ok and by_move._cell[i] == by_move.cell_index(pts[i]) and by_move._cell[i] == by_update._cell[i]
		cells_ok = cells_ok and by_move.cell_counts() == by_update.cell_counts()
		for q in 10:
			var c := Vector2(rng.range_float(-30, 430), rng.range_float(-30, 330))
			var r := rng.range_float(1.0, 60.0)
			by_move.query_radius(c, r, a)
			by_update.query_radius(c, r, b)
			answers_ok = answers_ok and _sorted(a) == _sorted(b)
			var k := rng.range_int(1, 25)
			by_move.query_knn(c, k, a)
			by_update.query_knn(c, k, b)
			answers_ok = answers_ok and a == b
	check(sound, "the cell lists stay sound after every frame")
	check(cells_ok, "after every frame each item sits in the cell cell_index() and update_all() give it")
	check(answers_ok, "radius and k-nearest answers equal those of the update_all grid")
	check_eq(relinks, 0, "move() reports a cell change exactly when update_all() counts one")


func test_linked_grid_insert_remove() -> void:
	var g := RoninLinkedGrid.new(BOUNDS, 10.0)
	g.insert(5, Vector2(15, 15))
	g.insert(9, Vector2(16, 14))
	g.insert(2, Vector2(200, 200))
	check_eq(g.item_count, 3, "three items")
	var out := PackedInt32Array()
	g.query_radius(Vector2(15, 15), 3.0, out)
	check_eq(_sorted(out), PackedInt32Array([5, 9]), "both near items found")
	g.remove(5)
	g.query_radius(Vector2(15, 15), 3.0, out)
	check_eq(out, PackedInt32Array([9]), "removed item gone")
	check(g.move(9, Vector2(205, 199)), "move across cells reports a relink")
	check(not g.move(9, Vector2(205.5, 199.5)), "move inside a cell does not relink")
	check_eq(g.nearest(Vector2(201, 201)), 2, "nearest after moves")
	g.remove(42)
	check_eq(g.item_count, 2, "removing an absent item is a no-op")


## Walk every cell list of a linked grid with a step limit (a corrupted list can be a cycle, which would make
## a query loop forever). True when every list ends, holds only items of its own cell, matches its cell count,
## and the lists together hold item_count items.
func _linked_lists_are_sound(g: RoninLinkedGrid) -> bool:
	var total := 0
	var counts := g.cell_counts()
	for c in g.cols * g.rows:
		var it: int = g._head[c]
		var steps := 0
		while it >= 0:
			if steps > g.item_count or g._cell[it] != c:
				return false
			steps += 1
			it = g._next[it]
		if steps != counts[c]:
			return false
		total += steps
	return total == g.item_count


func test_linked_grid_move_of_absent_item_inserts_it() -> void:
	# Regression found in review (2026-12-25): move() on an item that was never inserted, or was removed,
	# unlinked it through stale or zero links. That turned a cell list into a cycle, and the next query on
	# that cell never returned.
	var g := RoninLinkedGrid.new(BOUNDS, 10.0, 8)
	g.insert(0, Vector2(395, 295)) # the last cell
	g.insert(1, Vector2(5, 5))
	check(g.move(3, Vector2(50, 50)), "move() of a never-inserted item inserts it and reports a cell change")
	g.insert(4, Vector2(6, 6))
	g.remove(4)
	check(g.move(4, Vector2(200, 150)), "move() of a removed item inserts it again")
	check(g.move(9, Vector2(120, 80)), "move() past the reserved items grows the grid and inserts")
	check_eq(g.item_count, 5, "item_count counts every inserted item")
	var sound := _linked_lists_are_sound(g)
	check(sound, "every cell list ends, holds only its own items and matches the cell counts")
	if sound: # a query on a corrupted grid could hang, so only query a sound one
		var out := PackedInt32Array()
		g.query_rect(BOUNDS, out)
		check_eq(_sorted(out), PackedInt32Array([0, 1, 3, 4, 9]), "a whole-field query finds exactly the inserted items")
		check_eq(g.nearest(Vector2(52, 52)), 3, "the moved-in item is found where it was put")


# Wave 3: empty bounds or a zero cell were an assert; release builds strip it, and a zero cell made every
# cell index infinite. Now both grids say so and fall back to one cell, where queries stay exact.
func test_grids_with_empty_bounds_or_cell_fall_back_to_one_cell() -> void:
	var pts := _points(200, 31, 40.0)
	expect_error("RoninGrid: empty bounds or cell")
	var g := RoninGrid.new(BOUNDS, 0.0)
	g.rebuild(pts, pts.size())
	expect_error("RoninLinkedGrid: empty bounds or cell")
	var lg := RoninLinkedGrid.new(Rect2(10, 10, 0, 0), 16.0)
	lg.update_all(pts, pts.size())
	check_eq(Vector2i(g.cols, g.rows), Vector2i(1, 1), "RoninGrid: one cell")
	check_eq(Vector2i(lg.cols, lg.rows), Vector2i(1, 1), "RoninLinkedGrid: one cell")
	var out := PackedInt32Array()
	for c: Vector2 in [Vector2(50, 50), Vector2(390, 10), Vector2(-30, 320)]:
		var want := _brute_radius(pts, pts.size(), c, 60.0)
		g.query_radius(c, 60.0, out)
		check_eq(_sorted(out), want, "RoninGrid radius query at %s" % c)
		lg.query_radius(c, 60.0, out)
		check_eq(_sorted(out), want, "RoninLinkedGrid radius query at %s" % c)
		check_eq(lg.count_radius(c, 60.0), want.size(), "RoninLinkedGrid count at %s" % c)


# Wave 3: update_all(points, n) moved items 0..n-1 but left items n and above in the grid, so after the
# entity table shrank the dead entities were still found by queries.
func test_linked_grid_update_all_drops_items_past_n() -> void:
	var pts := _points(300, 32, 0.0)
	var lg := RoninLinkedGrid.new(BOUNDS, 25.0)
	lg.update_all(pts, 300)
	lg.update_all(pts, 120)
	check_eq(lg.item_count, 120, "items 120..299 are gone")
	check(not lg.contains(120) and not lg.contains(299) and lg.contains(119), "contains() agrees")
	var out := PackedInt32Array()
	lg.query_radius(Vector2(200, 150), 1000.0, out)
	check_eq(out.size(), 120, "a query over everything finds 120 items")
	var g := RoninGrid.new(BOUNDS, 25.0)
	g.rebuild(pts, 120)
	var want := PackedInt32Array()
	for c: Vector2 in [Vector2(40, 40), Vector2(200, 150), Vector2(380, 290)]:
		g.query_radius(c, 70.0, want)
		lg.query_radius(c, 70.0, out)
		check_eq(_sorted(out), _sorted(want), "same answer as RoninGrid.rebuild(points, 120) at %s" % c)
	check(_linked_lists_are_sound(lg), "cell lists stay sound")
	lg.update_all(pts, 300)
	check_eq(lg.item_count, 300, "growing again re-inserts them")


func test_linked_grid_count_radius_matches_query_radius() -> void:
	var pts := _points(500, 33, 30.0)
	var lg := RoninLinkedGrid.new(BOUNDS, 20.0)
	lg.update_all(pts, pts.size())
	var rng := RoninRng.new(5)
	var out := PackedInt32Array()
	var differ := 0
	for k in 200:
		var c := Vector2(rng.range_float(-20, 420), rng.range_float(-20, 320))
		var r := rng.range_float(0.0, 90.0)
		if lg.count_radius(c, r) != lg.query_radius(c, r, out):
			differ += 1
	check_eq(differ, 0, "count_radius differs from query_radius")
