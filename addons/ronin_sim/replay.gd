class_name RoninReplay
extends RefCounted
## A recorded run: the seed (and optionally a starting snapshot), the inputs of every tick that had any,
## and a checksum of the state after recorded ticks, optionally split into named sections.
##
## Re-simulating the seed with the same inputs must give the same checksums; [method verify] does that and
## reports the first tick whose checksum differs, and which sections differ there. Inputs are opaque
## PackedInt32Arrays: encode your commands as integers (fixed-point positions, ids, flags) so they are exact.
##
## Tick convention: [code]tick[/code] counts completed steps. The inputs recorded at tick t are those applied
## by the step that turns state t into state t + 1, and the checksum recorded at tick t + 1 is the state after
## that step.
##
## Recording:
## [codeblock]
## replay.begin(seed)
## # every tick:
## replay.record_inputs(sim.tick, inputs)       # before stepping (skip when empty)
## sim.step(inputs)
## replay.record_checksum(sim.tick, sim.checksum())
## [/codeblock]
## Verifying takes a driver object with the methods
## [code]replay_reset(seed: int, start_state: PackedByteArray)[/code],
## [code]replay_step(tick: int, inputs: PackedInt32Array)[/code],
## [code]replay_checksum() -> int[/code] and, when sections were recorded,
## [code]replay_section_digests() -> PackedInt64Array[/code].

const FORMAT := 1
const DRIVER_METHODS: PackedStringArray = ["replay_reset", "replay_step", "replay_checksum"]

var seed_value: int = 0
## Your own version number for what the inputs and checksums mean.
var schema: int = 0
var start_tick: int = 0
var end_tick: int = 0
## Optional snapshot the run started from (empty: the driver rebuilds the start from the seed).
var start_state: PackedByteArray = PackedByteArray()
## Names of the recorded checksum sections (empty when only whole-state checksums were recorded).
var section_names: PackedStringArray = PackedStringArray()

var _in_ticks: PackedInt64Array = PackedInt64Array()
var _in_offsets: PackedInt32Array = PackedInt32Array([0])
var _in_data: PackedInt32Array = PackedInt32Array()
var _sum_ticks: PackedInt64Array = PackedInt64Array()
var _sums: PackedInt64Array = PackedInt64Array()
var _section_sums: PackedInt64Array = PackedInt64Array()


## Start a new recording.
func begin(seed_in: int, schema_in: int = 0, start_tick_in: int = 0, start_state_in: PackedByteArray = PackedByteArray(), sections: PackedStringArray = PackedStringArray()) -> void:
	seed_value = seed_in
	schema = schema_in
	start_tick = start_tick_in
	end_tick = start_tick_in
	start_state = start_state_in
	section_names = sections
	_in_ticks = PackedInt64Array()
	_in_offsets = PackedInt32Array([0])
	_in_data = PackedInt32Array()
	_sum_ticks = PackedInt64Array()
	_sums = PackedInt64Array()
	_section_sums = PackedInt64Array()


## Record the inputs applied by the step from [param tick] to tick + 1. Ticks must not go backwards;
## a second call for the same tick appends. Inputs for an earlier tick than the last recorded one are
## refused with an error and not recorded (until 0.2.0 an assert, which release builds strip: there they
## were recorded out of order and [method inputs_at] could no longer find them).
func record_inputs(tick: int, inputs: PackedInt32Array) -> void:
	if inputs.is_empty():
		return
	var n := _in_ticks.size()
	if n > 0 and tick < _in_ticks[n - 1]:
		push_error("RoninReplay: inputs for tick %d recorded after tick %d; refused (ticks must not go backwards)" % [tick, _in_ticks[n - 1]])
		return
	if n > 0 and _in_ticks[n - 1] == tick:
		_in_data.append_array(inputs)
		_in_offsets[n] = _in_data.size()
		return
	_in_ticks.append(tick)
	_in_data.append_array(inputs)
	_in_offsets.append(_in_data.size())


## Record the checksum of the state at [param tick] (after the step that produced it). Ticks must
## increase, and [param sections] must hold one digest per name given to [method begin]; otherwise the
## checksum is refused with an error and not recorded (until 0.2.0 asserts, stripped in release builds).
func record_checksum(tick: int, digest: int, sections: PackedInt64Array = PackedInt64Array()) -> void:
	if not _sum_ticks.is_empty() and tick <= _sum_ticks[_sum_ticks.size() - 1]:
		push_error("RoninReplay: checksum for tick %d recorded after tick %d; refused (ticks must increase)" % [tick, _sum_ticks[_sum_ticks.size() - 1]])
		return
	if sections.size() != section_names.size():
		push_error("RoninReplay: %d section digests for %d section names; checksum refused" % [sections.size(), section_names.size()])
		return
	_sum_ticks.append(tick)
	_sums.append(digest)
	_section_sums.append_array(sections)
	end_tick = maxi(end_tick, tick)


## Inputs recorded for [param tick] (empty when none).
func inputs_at(tick: int) -> PackedInt32Array:
	var k := _in_ticks.bsearch(tick)
	if k < _in_ticks.size() and _in_ticks[k] == tick:
		return _in_data.slice(_in_offsets[k], _in_offsets[k + 1])
	return PackedInt32Array()


## Number of ticks that carry inputs.
func input_tick_count() -> int:
	return _in_ticks.size()


## Number of recorded checksums.
func checksum_count() -> int:
	return _sums.size()


## Recorded checksum at [param tick], or -1 when that tick has none.
func checksum_at(tick: int) -> int:
	var k := _sum_ticks.bsearch(tick)
	return _sums[k] if k < _sum_ticks.size() and _sum_ticks[k] == tick else -1


## Serialise the replay (a [RoninSnapshot] buffer, so it carries its own checksum).
func to_bytes() -> PackedByteArray:
	var w := RoninSnapshotWriter.new()
	w.put_int(&"replay.format", FORMAT)
	w.put_int(&"replay.seed", seed_value)
	w.put_int(&"replay.start_tick", start_tick)
	w.put_int(&"replay.end_tick", end_tick)
	w.put_bytes(&"replay.start_state", start_state)
	w.put_string(&"replay.sections", "\n".join(section_names))
	w.put_i64(&"replay.in_ticks", _in_ticks)
	w.put_i32(&"replay.in_offsets", _in_offsets)
	w.put_i32(&"replay.in_data", _in_data)
	w.put_i64(&"replay.sum_ticks", _sum_ticks)
	w.put_i64(&"replay.sums", _sums)
	w.put_i64(&"replay.section_sums", _section_sums)
	return w.finish(schema, end_tick)


## Load a replay written by [method to_bytes]; returns null when the buffer is damaged or inconsistent.
static func from_bytes(bytes: PackedByteArray) -> RoninReplay:
	var snap := RoninSnapshot.from_bytes(bytes)
	if snap.error != OK or snap.get_int(&"replay.format", -1) != FORMAT:
		return null
	var r := RoninReplay.new()
	r.schema = snap.schema
	r.seed_value = snap.get_int(&"replay.seed")
	r.start_tick = snap.get_int(&"replay.start_tick")
	r.end_tick = snap.get_int(&"replay.end_tick")
	r.start_state = snap.get_bytes(&"replay.start_state")
	var names_text := snap.get_string(&"replay.sections")
	r.section_names = PackedStringArray() if names_text.is_empty() else names_text.split("\n")
	r._in_ticks = snap.get_i64(&"replay.in_ticks")
	r._in_offsets = snap.get_i32(&"replay.in_offsets")
	r._in_data = snap.get_i32(&"replay.in_data")
	r._sum_ticks = snap.get_i64(&"replay.sum_ticks")
	r._sums = snap.get_i64(&"replay.sums")
	r._section_sums = snap.get_i64(&"replay.section_sums")
	if r._in_offsets.size() != r._in_ticks.size() + 1 or r._sums.size() != r._sum_ticks.size() \
			or r._section_sums.size() != r._sums.size() * r.section_names.size() \
			or (r._in_offsets.size() > 0 and r._in_offsets[r._in_offsets.size() - 1] != r._in_data.size()):
		return null
	# What record_inputs and record_checksum guarantee: offsets start at 0 and never go back, input and
	# checksum ticks strictly increase. Until 0.2.0 a buffer with a valid checksum but out-of-order ticks or
	# offsets was accepted (slices with a negative length, ticks bsearch could not find).
	if r._in_offsets[0] != 0:
		return null
	for k in range(1, r._in_offsets.size()):
		if r._in_offsets[k] < r._in_offsets[k - 1]:
			return null
	for k in range(1, r._in_ticks.size()):
		if r._in_ticks[k] <= r._in_ticks[k - 1]:
			return null
	for k in range(1, r._sum_ticks.size()):
		if r._sum_ticks[k] <= r._sum_ticks[k - 1]:
			return null
	return r


## Re-simulate the whole replay with [param driver] and compare every recorded checksum.
func verify(driver: Object) -> RoninReplayReport:
	var v := RoninReplayVerifier.new(self, driver)
	while not v.done:
		v.run(1 << 30)
	return v.report


## An incremental verifier, for spreading verification over frames.
func verifier(driver: Object) -> RoninReplayVerifier:
	return RoninReplayVerifier.new(self, driver)


## Recorded section digests at checksum index [param k].
func _section_sums_at(k: int) -> PackedInt64Array:
	var n := section_names.size()
	return _section_sums.slice(k * n, (k + 1) * n)


func _sum_tick_at(k: int) -> int:
	return _sum_ticks[k]


func _sum_at(k: int) -> int:
	return _sums[k]


## Index into the input table of the first tick >= [param tick].
func _input_cursor(tick: int) -> int:
	return _in_ticks.bsearch(tick)


func _input_tick_at(k: int) -> int:
	return _in_ticks[k] if k < _in_ticks.size() else -1


func _inputs_by_index(k: int) -> PackedInt32Array:
	return _in_data.slice(_in_offsets[k], _in_offsets[k + 1])
