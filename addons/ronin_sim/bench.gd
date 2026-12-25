class_name RoninBench
extends RefCounted
## Timing helpers: [method measure] for benchmarks and a rolling window of samples for live HUDs.
##
## [codeblock]
## var r := RoninBench.measure(func(): grid.rebuild(pos, n), 20, 3)
## print("rebuild median %.3f ms" % (r.median_usec / 1000.0))
##
## var tick_times := RoninBench.new(240)    # rolling window
## tick_times.push(usec)
## hud.text = "%.2f ms" % (tick_times.mean() / 1000.0)
## [/codeblock]

## Window length of a rolling instance.
var capacity: int = 120

var _samples: PackedFloat64Array = PackedFloat64Array()
var _next: int = 0
var _filled: int = 0


func _init(window: int = 120) -> void:
	capacity = maxi(1, window)
	_samples.resize(capacity)


## Add one sample (any unit) to the rolling window.
func push(value: float) -> void:
	_samples[_next] = value
	_next = (_next + 1) % capacity
	_filled = mini(_filled + 1, capacity)


func size() -> int:
	return _filled


func mean() -> float:
	if _filled == 0:
		return 0.0
	var total := 0.0
	for i in _filled:
		total += _samples[i]
	return total / float(_filled)


func maximum() -> float:
	var m := 0.0
	for i in _filled:
		m = maxf(m, _samples[i])
	return m


## Samples oldest first.
func ordered() -> PackedFloat64Array:
	if _filled < capacity:
		return _samples.slice(0, _filled)
	var out := _samples.slice(_next)
	out.append_array(_samples.slice(0, _next))
	return out


func latest() -> float:
	return _samples[(_next - 1 + capacity) % capacity] if _filled > 0 else 0.0


## Run [param fn] [param warmup] times untimed, then [param reps] times timed.
## Returns {"median_usec", "min_usec", "max_usec", "mean_usec", "reps"} (floats, microseconds).
static func measure(fn: Callable, reps: int = 10, warmup: int = 1) -> Dictionary:
	for i in warmup:
		fn.call()
	var times := PackedFloat64Array()
	for i in reps:
		var t0 := Time.get_ticks_usec()
		fn.call()
		times.append(float(Time.get_ticks_usec() - t0))
	return stats(times)


## Summary statistics of a list of samples.
static func stats(samples: PackedFloat64Array) -> Dictionary:
	var n := samples.size()
	if n == 0:
		return {"median_usec": 0.0, "min_usec": 0.0, "max_usec": 0.0, "mean_usec": 0.0, "reps": 0}
	var s := samples.duplicate()
	s.sort()
	var total := 0.0
	for v in s:
		total += v
	var median := s[n >> 1] if n % 2 == 1 else (s[(n >> 1) - 1] + s[n >> 1]) * 0.5
	return {"median_usec": median, "min_usec": s[0], "max_usec": s[n - 1], "mean_usec": total / float(n), "reps": n}
