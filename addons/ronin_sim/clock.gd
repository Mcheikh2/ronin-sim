class_name RoninClock
extends RefCounted
## Fixed-tick clock: turns variable frame time into whole simulation ticks.
##
## The simulation only ever sees whole ticks of [member tick_seconds], so its results do not depend on the
## frame rate. Each frame the clock adds the frame's time to an accumulator and reports how many ticks are
## due. Two guards stop a slow machine from spiralling: at most [member max_steps_per_frame] ticks run in one
## frame, and an optional CPU [member budget_usec] stops issuing ticks once that much time is spent. Time that
## does not fit is dropped, so the simulation runs slower than real time instead of stuttering.
## [member alpha] is the fraction of a tick left in the accumulator, for interpolating what is drawn.
##
## [codeblock]
## var clock := RoninClock.new(30)
## func _process(delta: float) -> void:
##     clock.advance(delta, sim.step)          # runs 0..max_steps_per_frame ticks
##     view.draw_interpolated(clock.alpha)
## [/codeblock]

## Accumulated time is compared in ticks with this tolerance, so a frame of exactly one tick's length
## always yields one tick despite binary rounding of 1/60 or 1/30.
const EPSILON_TICKS := 1e-6

## Simulation rate. Changing it keeps the accumulated fraction of a tick.
var ticks_per_second: int = 30:
	set(value):
		ticks_per_second = maxi(1, value)
		tick_seconds = 1.0 / float(ticks_per_second)

## Length of one tick in seconds; use it as the simulation's constant dt.
var tick_seconds: float = 1.0 / 30.0

## Upper bound on ticks issued in one frame (the catch-up cap).
var max_steps_per_frame: int = 4

## CPU time budget per frame in microseconds for [method advance]; 0 disables the budget.
var budget_usec: int = 0

## Scales frame time before it is accumulated (2.0 runs the simulation twice as fast).
var time_scale: float = 1.0

## While paused no time accumulates and no ticks are issued.
var paused: bool = false

## Fraction of a tick waiting in the accumulator after the last call, in [0, 1).
var alpha: float = 0.0

## Ticks issued since creation or the last [method reset].
var ticks_issued: int = 0

## Ticks issued by the last call to [method consume] or [method advance].
var steps_last_frame: int = 0

## Seconds of simulation time dropped by the catch-up cap or the budget since the last reset.
var dropped_seconds: float = 0.0

## Frames in which the cap or the budget dropped time.
var frames_limited: int = 0

var _acc_ticks: float = 0.0


func _init(rate: int = 30, max_steps: int = 4) -> void:
	ticks_per_second = rate
	max_steps_per_frame = maxi(1, max_steps)


## Clear the accumulator and the statistics.
func reset() -> void:
	_acc_ticks = 0.0
	alpha = 0.0
	ticks_issued = 0
	steps_last_frame = 0
	dropped_seconds = 0.0
	frames_limited = 0


## Accumulate [param delta] seconds and return how many ticks are due now (at most
## [member max_steps_per_frame]). The caller runs that many ticks. Excess whole ticks are dropped.
## Frame times that are not positive and finite (after [member time_scale]) are ignored.
func consume(delta: float) -> int:
	var add := delta * time_scale * float(ticks_per_second)
	# Only a positive, finite amount of time is accumulated: a single NaN or infinite frame time or time
	# scale would otherwise poison the accumulator for good.
	if paused or not (add > 0.0) or not is_finite(add):
		steps_last_frame = 0
		return 0
	_acc_ticks += add
	# Whole ticks are counted as a float, so a huge backlog cannot overflow the conversion to int.
	var whole := floorf(_acc_ticks + EPSILON_TICKS)
	_acc_ticks = maxf(0.0, _acc_ticks - whole)
	var due: int
	if whole > float(max_steps_per_frame):
		dropped_seconds += (whole - float(max_steps_per_frame)) * tick_seconds
		frames_limited += 1
		due = max_steps_per_frame
	else:
		due = int(whole)
	alpha = clampf(_acc_ticks, 0.0, 1.0 - EPSILON_TICKS)
	ticks_issued += due
	steps_last_frame = due
	return due


## Accumulate [param delta] and call [param step] (no arguments) once per due tick. Stops early when
## [member budget_usec] is set and spent; the unrun ticks are dropped. Returns the ticks actually run.
func advance(delta: float, step: Callable) -> int:
	var due := consume(delta)
	if due == 0:
		return 0
	var start := Time.get_ticks_usec()
	var ran := 0
	while ran < due:
		step.call()
		ran += 1
		if budget_usec > 0 and ran < due and Time.get_ticks_usec() - start >= budget_usec:
			var unrun := due - ran
			dropped_seconds += float(unrun) * tick_seconds
			ticks_issued -= unrun
			frames_limited += 1
			break
	steps_last_frame = ran
	return ran


## Seconds of simulated time represented by [param ticks].
func ticks_to_seconds(ticks: int) -> float:
	return float(ticks) * tick_seconds


## Whole ticks covering [param seconds], rounded to the nearest tick.
func seconds_to_ticks(seconds: float) -> int:
	return int(round(seconds * float(ticks_per_second)))
