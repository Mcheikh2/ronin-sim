class_name RoninLinkedGrid
extends RefCounted
## Uniform grid updated incrementally: each item sits in a doubly linked list of its cell, and moving an
## item only relinks it when it crosses a cell border. Same queries as [RoninGrid].
##
## Items are numbered by the caller and must keep their number while they live: use an entity's stable
## slot ([method RoninEntities.slot_of]) rather than its dense index, which changes on despawn.
## Which strategy is faster depends on how many items cross cells per tick; docs/BENCHMARKS.md has the
## measured numbers. Radius results come in cell order, most recently inserted first within a cell;
## k-nearest results are sorted exactly as [RoninGrid] sorts them.

var origin: Vector2 = Vector2.ZERO
var cell_size: float = 1.0
var cols: int = 1
var rows: int = 1
## Items currently in the grid.
var item_count: int = 0
## Items that changed cell during the last [method update_all].
var relinked_last_update: int = 0

var _inv_cell: float = 1.0
var _head: PackedInt32Array = PackedInt32Array() # cell -> first item or -1
var _counts: PackedInt32Array = PackedInt32Array()
var _next: PackedInt32Array = PackedInt32Array()
var _prev: PackedInt32Array = PackedInt32Array()
var _cell: PackedInt32Array = PackedInt32Array() # item -> cell or -1 when absent
var _pos: PackedVector2Array = PackedVector2Array()
var _best_d: PackedFloat64Array = PackedFloat64Array()
var _best_i: PackedInt32Array = PackedInt32Array()


func _init(bounds: Rect2, cell: float, initial_items: int = 0) -> void:
	# Until 0.2.0 an assert, which release builds strip: there a zero cell made every index infinite.
	if not (cell > 0.0 and bounds.size.x > 0.0 and bounds.size.y > 0.0):
		push_error("RoninLinkedGrid: empty bounds or cell (bounds %s, cell %s); using one cell, so queries stay correct but scan every item" % [bounds, cell])
		bounds = Rect2(bounds.position, Vector2.ONE)
		cell = 1.0
	origin = bounds.position
	cell_size = cell
	_inv_cell = 1.0 / cell
	cols = maxi(1, int(ceil(bounds.size.x / cell)))
	rows = maxi(1, int(ceil(bounds.size.y / cell)))
	_head.resize(cols * rows)
	_head.fill(-1)
	_counts.resize(cols * rows)
	_reserve(initial_items)


func cell_index(p: Vector2) -> int:
	var cx := clampi(int(floor((p.x - origin.x) * _inv_cell)), 0, cols - 1)
	var cy := clampi(int(floor((p.y - origin.y) * _inv_cell)), 0, rows - 1)
	return cy * cols + cx


func contains(item: int) -> bool:
	return item >= 0 and item < _cell.size() and _cell[item] >= 0


## Add an item at [param p]. Re-inserting a present item moves it instead. Negative items are refused
## with an error.
func insert(item: int, p: Vector2) -> void:
	if item < 0:
		push_error("RoninLinkedGrid: negative item %d" % item)
		return
	if item >= _cell.size():
		_reserve(maxi(item + 1, _cell.size() * 2))
	if _cell[item] >= 0:
		move(item, p)
		return
	_pos[item] = p
	_link(item, cell_index(p))
	item_count += 1


func remove(item: int) -> void:
	if not contains(item):
		return
	_unlink(item)
	_cell[item] = -1
	item_count -= 1


## Update an item's position; returns true when it changed cell. An item that is not in the grid (never
## inserted, or removed) is inserted and true is returned, as [method update_all] does.
func move(item: int, p: Vector2) -> bool:
	# Unlinking an absent item would follow its stale (or zero) links and corrupt a cell list, even into a
	# cycle that makes the next query loop forever, so absent items take the insert path.
	if item < 0 or item >= _cell.size() or _cell[item] < 0:
		if item < 0:
			push_error("RoninLinkedGrid: negative item %d" % item)
			return false
		insert(item, p)
		return true
	_pos[item] = p
	# The cell index is computed inline, as in update_all() (see the note there on int() and floor()). In
	# review, calling cell_index() here cost more than the guard above: inlined, move() took 3.1 ms per
	# 10 000 calls against 4.1 ms for the unguarded 0.1.0 version, with identical cell lists.
	var cx := int((p.x - origin.x) * _inv_cell)
	var cy := int((p.y - origin.y) * _inv_cell)
	if cx < 0:
		cx = 0
	elif cx >= cols:
		cx = cols - 1
	if cy < 0:
		cy = 0
	elif cy >= rows:
		cy = rows - 1
	var c := cy * cols + cx
	if c == _cell[item]:
		return false
	_unlink(item)
	_link(item, c)
	return true


## Move items 0..n-1 to points[0..n-1] (inserting those not present) and remove items n and above, so the
## grid holds exactly the first n points, as [method RoninGrid.rebuild] does. Returns how many changed cell
## (removed items not counted). Until 0.2.0 items n and above stayed where they were and queries kept
## returning them (an entity table that shrank left its dead entities in the grid).
func update_all(points: PackedVector2Array, n: int) -> int:
	if n > _cell.size():
		_reserve(n)
	var ox := origin.x
	var oy := origin.y
	var inv := _inv_cell
	var cmax := cols - 1
	var rmax := rows - 1
	var w := cols
	var cell := _cell
	var pos := _pos
	var moved := 0
	for i in n:
		var p := points[i]
		pos[i] = p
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
		var old := cell[i]
		if c == old:
			continue
		if old >= 0:
			_unlink(i)
		else:
			item_count += 1
		_link(i, c)
		moved += 1
	if item_count > n:
		for i in range(n, _cell.size()):
			if _cell[i] >= 0:
				_unlink(i)
				_cell[i] = -1
				item_count -= 1
	relinked_last_update = moved
	return moved


func query_radius(center: Vector2, radius: float, out: PackedInt32Array) -> int:
	out.resize(0)
	var r2 := radius * radius
	var x0 := clampi(int(floor((center.x - radius - origin.x) * _inv_cell)), 0, cols - 1)
	var x1 := clampi(int(floor((center.x + radius - origin.x) * _inv_cell)), 0, cols - 1)
	var y0 := clampi(int(floor((center.y - radius - origin.y) * _inv_cell)), 0, rows - 1)
	var y1 := clampi(int(floor((center.y + radius - origin.y) * _inv_cell)), 0, rows - 1)
	var cx := center.x
	var cy := center.y
	var head := _head
	var nxt := _next
	var pos := _pos
	for gy in range(y0, y1 + 1):
		for gx in range(x0, x1 + 1):
			var it := head[gy * cols + gx]
			while it >= 0:
				var p := pos[it]
				var dx := p.x - cx
				var dy := p.y - cy
				if dx * dx + dy * dy <= r2:
					out.append(it)
				it = nxt[it]
	return out.size()


## Number of items within [param radius] of [param center] (edges inclusive), without building a list.
## Until 0.2.0 it filled a new array on every call (query_radius into a temporary).
func count_radius(center: Vector2, radius: float) -> int:
	var r2 := radius * radius
	var x0 := clampi(int(floor((center.x - radius - origin.x) * _inv_cell)), 0, cols - 1)
	var x1 := clampi(int(floor((center.x + radius - origin.x) * _inv_cell)), 0, cols - 1)
	var y0 := clampi(int(floor((center.y - radius - origin.y) * _inv_cell)), 0, rows - 1)
	var y1 := clampi(int(floor((center.y + radius - origin.y) * _inv_cell)), 0, rows - 1)
	var cx := center.x
	var cy := center.y
	var head := _head
	var nxt := _next
	var pos := _pos
	var found := 0
	for gy in range(y0, y1 + 1):
		for gx in range(x0, x1 + 1):
			var it := head[gy * cols + gx]
			while it >= 0:
				var p := pos[it]
				var dx := p.x - cx
				var dy := p.y - cy
				if dx * dx + dy * dy <= r2:
					found += 1
				it = nxt[it]
	return found


func query_rect(rect: Rect2, out: PackedInt32Array) -> int:
	out.resize(0)
	var a := rect.position
	var b := rect.end
	var x0 := clampi(int(floor((a.x - origin.x) * _inv_cell)), 0, cols - 1)
	var x1 := clampi(int(floor((b.x - origin.x) * _inv_cell)), 0, cols - 1)
	var y0 := clampi(int(floor((a.y - origin.y) * _inv_cell)), 0, rows - 1)
	var y1 := clampi(int(floor((b.y - origin.y) * _inv_cell)), 0, rows - 1)
	for gy in range(y0, y1 + 1):
		for gx in range(x0, x1 + 1):
			var it := _head[gy * cols + gx]
			while it >= 0:
				var p := _pos[it]
				if p.x >= a.x and p.x <= b.x and p.y >= a.y and p.y <= b.y:
					out.append(it)
				it = _next[it]
	return out.size()


## Same contract as [method RoninGrid.query_knn].
func query_knn(center: Vector2, k: int, out: PackedInt32Array, out_d2: PackedFloat64Array = PackedFloat64Array(), max_radius: float = INF) -> int:
	out.resize(0)
	out_d2.resize(0)
	if k <= 0 or item_count == 0:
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


func nearest(center: Vector2, max_radius: float = INF) -> int:
	var one := PackedInt32Array()
	return one[0] if query_knn(center, 1, one, PackedFloat64Array(), max_radius) > 0 else -1


## Items per cell (a live array: do not modify).
func cell_counts() -> PackedInt32Array:
	return _counts


func _knn_cell(c: int, center: Vector2, k: int, found: int, limit2: float) -> int:
	var cx := center.x
	var cy := center.y
	var it := _head[c]
	while it >= 0:
		var p := _pos[it]
		var dx := p.x - cx
		var dy := p.y - cy
		var d2 := dx * dx + dy * dy
		var idx := it
		it = _next[it]
		if d2 > limit2:
			continue
		if found == k:
			var last_d := _best_d[k - 1]
			if d2 > last_d or (d2 == last_d and idx > _best_i[k - 1]):
				continue
			found -= 1
		var j := found
		while j > 0 and (_best_d[j - 1] > d2 or (_best_d[j - 1] == d2 and _best_i[j - 1] > idx)):
			_best_d[j] = _best_d[j - 1]
			_best_i[j] = _best_i[j - 1]
			j -= 1
		_best_d[j] = d2
		_best_i[j] = idx
		found += 1
	return found


func _link(item: int, c: int) -> void:
	var h := _head[c]
	_next[item] = h
	_prev[item] = -1
	if h >= 0:
		_prev[h] = item
	_head[c] = item
	_cell[item] = c
	_counts[c] += 1


func _unlink(item: int) -> void:
	var c := _cell[item]
	var p := _prev[item]
	var n := _next[item]
	if p >= 0:
		_next[p] = n
	else:
		_head[c] = n
	if n >= 0:
		_prev[n] = p
	_counts[c] -= 1


func _reserve(n: int) -> void:
	var old := _cell.size()
	if n <= old:
		return
	_next.resize(n)
	_prev.resize(n)
	_cell.resize(n)
	_pos.resize(n)
	for i in range(old, n):
		_cell[i] = -1
