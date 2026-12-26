class_name RoninGrid
extends RefCounted
## Uniform grid over a rectangle, rebuilt from scratch each tick by a counting sort.
##
## [method rebuild] buckets N points into cells in two linear passes and copies them into cell order, so a
## query walks contiguous runs of the sorted arrays. Cost is O(N + cells) whatever moved. Points outside
## the rectangle are kept in the border cells, so queries stay exact; only their speed suffers.
## Query results are point indices (the index into the array given to [method rebuild], e.g. an entity's
## dense index). See [RoninLinkedGrid] for the incremental alternative with the same queries.
##
## [codeblock]
## var grid := RoninGrid.new(Rect2(0, 0, 1200, 900), 16.0)
## grid.rebuild(pos, agents.count)
## var near := PackedInt32Array()
## grid.query_radius(Vector2(600, 450), 48.0, near)
## [/codeblock]

var origin: Vector2 = Vector2.ZERO
var cell_size: float = 1.0
var cols: int = 1
var rows: int = 1
## Number of points indexed by the last [method rebuild].
var point_count: int = 0

var _inv_cell: float = 1.0
var _counts: PackedInt32Array = PackedInt32Array()
var _start: PackedInt32Array = PackedInt32Array() # cols * rows + 1 prefix sums
var _cursor: PackedInt32Array = PackedInt32Array()
var _cell_of: PackedInt32Array = PackedInt32Array() # point -> cell
var _items: PackedInt32Array = PackedInt32Array() # sorted position -> point index
var _sorted: PackedVector2Array = PackedVector2Array() # sorted position -> point
var _best_d: PackedFloat64Array = PackedFloat64Array()
var _best_i: PackedInt32Array = PackedInt32Array()


func _init(bounds: Rect2, cell: float) -> void:
	# Until 0.2.0 an assert, which release builds strip: there a zero cell made every index infinite.
	if not (cell > 0.0 and bounds.size.x > 0.0 and bounds.size.y > 0.0):
		push_error("RoninGrid: empty bounds or cell (bounds %s, cell %s); using one cell, so queries stay correct but scan every item" % [bounds, cell])
		bounds = Rect2(bounds.position, Vector2.ONE)
		cell = 1.0
	origin = bounds.position
	cell_size = cell
	_inv_cell = 1.0 / cell
	cols = maxi(1, int(ceil(bounds.size.x / cell)))
	rows = maxi(1, int(ceil(bounds.size.y / cell)))
	_counts.resize(cols * rows)
	_start.resize(cols * rows + 1)


## Cell index of a point (clamped to the grid).
func cell_index(p: Vector2) -> int:
	var cx := clampi(int(floor((p.x - origin.x) * _inv_cell)), 0, cols - 1)
	var cy := clampi(int(floor((p.y - origin.y) * _inv_cell)), 0, rows - 1)
	return cy * cols + cx


## Bucket the first [param n] points. O(n + cells).
func rebuild(points: PackedVector2Array, n: int) -> void:
	point_count = n
	if _cell_of.size() < n:
		_cell_of.resize(n)
		_items.resize(n)
		_sorted.resize(n)
	_counts.fill(0)
	var ox := origin.x
	var oy := origin.y
	var inv := _inv_cell
	var cmax := cols - 1
	var rmax := rows - 1
	var w := cols
	var counts := _counts
	var cell_of := _cell_of
	for i in n:
		var p := points[i]
		# int() truncates toward zero; values in (-1, 0) become 0, which the clamp below would give anyway,
		# so it equals floor() here and saves two calls per point.
		var cx := int((p.x - ox) * inv)
		var cy := int((p.y - oy) * inv)
		if cx < 0:
			cx = 0
		elif cx > cmax:
			cx = cmax
		if cy < 0:
			cy = 0
		elif cy > rmax:
			cy = rmax
		var c := cy * w + cx
		cell_of[i] = c
		counts[c] += 1
	var start := _start
	var run := 0
	var cells := counts.size()
	for c in cells:
		start[c] = run
		run += counts[c]
	start[cells] = run
	_cursor = start.slice(0, cells)
	var cursor := _cursor
	var items := _items
	var sorted := _sorted
	for i in n:
		var c := cell_of[i]
		var k := cursor[c]
		cursor[c] = k + 1
		items[k] = i
		sorted[k] = points[i]


## Indices of points within [param radius] of [param center] (distance <= radius), written to [param out]
## (cleared first) in cell order, ascending index within a cell. Returns the count.
func query_radius(center: Vector2, radius: float, out: PackedInt32Array) -> int:
	out.resize(0)
	var r2 := radius * radius
	var x0 := clampi(int(floor((center.x - radius - origin.x) * _inv_cell)), 0, cols - 1)
	var x1 := clampi(int(floor((center.x + radius - origin.x) * _inv_cell)), 0, cols - 1)
	var y0 := clampi(int(floor((center.y - radius - origin.y) * _inv_cell)), 0, rows - 1)
	var y1 := clampi(int(floor((center.y + radius - origin.y) * _inv_cell)), 0, rows - 1)
	var cx := center.x
	var cy := center.y
	var start := _start
	var items := _items
	var sorted := _sorted
	for gy in range(y0, y1 + 1):
		var row := gy * cols
		for k in range(start[row + x0], start[row + x1 + 1]):
			var p := sorted[k]
			var dx := p.x - cx
			var dy := p.y - cy
			if dx * dx + dy * dy <= r2:
				out.append(items[k])
	return out.size()


## Number of points within [param radius] of [param center], without building a list.
func count_radius(center: Vector2, radius: float) -> int:
	var r2 := radius * radius
	var x0 := clampi(int(floor((center.x - radius - origin.x) * _inv_cell)), 0, cols - 1)
	var x1 := clampi(int(floor((center.x + radius - origin.x) * _inv_cell)), 0, cols - 1)
	var y0 := clampi(int(floor((center.y - radius - origin.y) * _inv_cell)), 0, rows - 1)
	var y1 := clampi(int(floor((center.y + radius - origin.y) * _inv_cell)), 0, rows - 1)
	var cx := center.x
	var cy := center.y
	var found := 0
	var start := _start
	var sorted := _sorted
	for gy in range(y0, y1 + 1):
		var row := gy * cols
		for k in range(start[row + x0], start[row + x1 + 1]):
			var p := sorted[k]
			var dx := p.x - cx
			var dy := p.y - cy
			if dx * dx + dy * dy <= r2:
				found += 1
	return found


## Indices of points inside [param rect] (edges inclusive), in cell order. Returns the count.
func query_rect(rect: Rect2, out: PackedInt32Array) -> int:
	out.resize(0)
	var a := rect.position
	var b := rect.end
	var x0 := clampi(int(floor((a.x - origin.x) * _inv_cell)), 0, cols - 1)
	var x1 := clampi(int(floor((b.x - origin.x) * _inv_cell)), 0, cols - 1)
	var y0 := clampi(int(floor((a.y - origin.y) * _inv_cell)), 0, rows - 1)
	var y1 := clampi(int(floor((b.y - origin.y) * _inv_cell)), 0, rows - 1)
	for gy in range(y0, y1 + 1):
		var row := gy * cols
		for k in range(_start[row + x0], _start[row + x1 + 1]):
			var p := _sorted[k]
			if p.x >= a.x and p.x <= b.x and p.y >= a.y and p.y <= b.y:
				out.append(_items[k])
	return out.size()


## The [param k] nearest points to [param center], nearest first; ties broken by lower index, so the
## result is deterministic. Writes indices to [param out] and squared distances to [param out_d2] (both
## cleared first). Only points within [param max_radius] are considered. Returns the count (<= k).
func query_knn(center: Vector2, k: int, out: PackedInt32Array, out_d2: PackedFloat64Array = PackedFloat64Array(), max_radius: float = INF) -> int:
	out.resize(0)
	out_d2.resize(0)
	if k <= 0 or point_count == 0:
		return 0
	_best_d.resize(k)
	_best_i.resize(k)
	var found := 0
	var limit2 := max_radius * max_radius
	var qx := clampi(int(floor((center.x - origin.x) * _inv_cell)), 0, cols - 1)
	var qy := clampi(int(floor((center.y - origin.y) * _inv_cell)), 0, rows - 1)
	var max_ring := maxi(maxi(qx, cols - 1 - qx), maxi(qy, rows - 1 - qy))
	var ring := 0
	while ring <= max_ring:
		# Every point in ring r lies at least (r - 1) cells away along one axis.
		var bound := float(ring - 1) * cell_size
		if ring > 0 and bound > 0.0:
			var bound2 := bound * bound
			if bound2 > limit2 or (found == k and bound2 > _best_d[k - 1]):
				break
		var gy0 := qy - ring
		var gy1 := qy + ring
		for gy in range(maxi(gy0, 0), mini(gy1, rows - 1) + 1):
			var edge_row := gy == gy0 or gy == gy1
			var step := 1 if edge_row else 2 * ring
			var gx := qx - ring
			while gx <= qx + ring:
				if gx >= 0 and gx < cols:
					found = _knn_cell(gy * cols + gx, center, k, found, limit2)
				if step == 0:
					break
				gx += step
		ring += 1
	for j in found:
		out.append(_best_i[j])
		out_d2.append(_best_d[j])
	return found


## Index of the nearest point within [param max_radius], or -1.
func nearest(center: Vector2, max_radius: float = INF) -> int:
	var one := PackedInt32Array()
	return one[0] if query_knn(center, 1, one, PackedFloat64Array(), max_radius) > 0 else -1


## Points per cell after the last rebuild (a live array: do not modify). Useful as a density field.
func cell_counts() -> PackedInt32Array:
	return _counts


## Cell of each point after the last rebuild (a live array: do not modify).
func point_cells() -> PackedInt32Array:
	return _cell_of


## For custom hot loops: the points of cell c are sorted_points()[cell_start()[c] .. cell_start()[c + 1]),
## with their indices in sorted_items() at the same positions. Live arrays: do not modify.
func cell_start() -> PackedInt32Array:
	return _start


func sorted_items() -> PackedInt32Array:
	return _items


func sorted_points() -> PackedVector2Array:
	return _sorted


func _knn_cell(c: int, center: Vector2, k: int, found: int, limit2: float) -> int:
	var cx := center.x
	var cy := center.y
	for s in range(_start[c], _start[c + 1]):
		var p := _sorted[s]
		var dx := p.x - cx
		var dy := p.y - cy
		var d2 := dx * dx + dy * dy
		if d2 > limit2:
			continue
		var idx := _items[s]
		if found == k:
			var last_d := _best_d[k - 1]
			if d2 > last_d or (d2 == last_d and idx > _best_i[k - 1]):
				continue
			found -= 1
		# Insertion into the sorted buffer, ordered by (distance, index).
		var j := found
		while j > 0 and (_best_d[j - 1] > d2 or (_best_d[j - 1] == d2 and _best_i[j - 1] > idx)):
			_best_d[j] = _best_d[j - 1]
			_best_i[j] = _best_i[j - 1]
			j -= 1
		_best_d[j] = d2
		_best_i[j] = idx
		found += 1
	return found
