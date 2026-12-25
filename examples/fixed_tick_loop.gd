extends SceneTree
## Example 1: a fixed 20 Hz simulation driven by uneven frame times.
##
##   "$GODOT" --headless --path . -s res://examples/fixed_tick_loop.gd
##
## The frame times below include a 50 ms hitch and a 400 ms stall. The clock turns them into whole ticks,
## never runs more than 4 in one frame, and drops the rest of the stall instead of freezing to catch up.
## A renderer draws between the last two ticks by alpha, so motion stays smooth at any frame rate.

var ticks_run: int = 0
var x_before: float = 0.0 # position before the last tick
var x: float = 0.0 # position after the last tick
var velocity: float = 3.0 # units per second


func _initialize() -> void:
	var clock := RoninClock.new(20, 4)
	var frames: PackedFloat64Array = [0.016, 0.017, 0.016, 0.050, 0.016, 0.400, 0.016, 0.016, 0.016]
	var wall := 0.0
	print("frame  delta ms  ticks  alpha  dropped s  sim x   drawn x")
	for i in frames.size():
		var ran := clock.advance(frames[i], _step.bind(clock.tick_seconds))
		wall += frames[i]
		var drawn := lerpf(x_before, x, clock.alpha)
		print("%5d  %8.1f  %5d  %5.2f  %9.3f  %5.3f   %5.3f" % [i, frames[i] * 1000.0, ran, clock.alpha,
			clock.dropped_seconds, x, drawn])
	print("ticks run %d (clock.ticks_issued %d): %.2f s simulated in %.3f s of frames, %.2f s dropped" % [ticks_run,
		clock.ticks_issued, clock.ticks_to_seconds(ticks_run), wall, clock.dropped_seconds])
	quit(0)


func _step(dt: float) -> void:
	ticks_run += 1
	x_before = x
	x += velocity * dt
