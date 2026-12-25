class_name RoninReplayReport
extends RefCounted
## Result of verifying a [RoninReplay].

## True when every recorded checksum matched and the replay ran to its end.
var ok: bool = false
## Ticks re-simulated.
var ticks_run: int = 0
## Recorded checksums in the replay, and how many matched before any divergence.
var checks_total: int = 0
var checks_passed: int = 0
## Last tick whose checksum matched (-1 if none did).
var last_good_tick: int = -1
## First tick whose checksum differed, or -1.
var first_divergent_tick: int = -1
var expected: int = 0
var actual: int = 0
## Names of the state sections whose digests differed at the divergent tick (when sections were recorded).
var diverged_sections: PackedStringArray = PackedStringArray()
## Driver problems (missing methods); empty when none.
var error: String = ""
var end_tick: int = 0
## Wall time spent re-simulating, in microseconds.
var usec: int = 0


## One line for logs and HUDs.
func summary() -> String:
	if not error.is_empty():
		return "replay not verified: " + error
	if first_divergent_tick >= 0:
		var where := (" in " + ", ".join(diverged_sections)) if diverged_sections.size() > 0 else ""
		return "DESYNC at tick %d%s (last good tick %d; expected %s, got %s)" % [first_divergent_tick, where,
			last_good_tick, RoninStateHash.to_hex(expected), RoninStateHash.to_hex(actual)]
	if ok:
		return "replay verified: %d ticks, %d/%d checksums match, %.1f ms" % [ticks_run, checks_passed,
			checks_total, float(usec) / 1000.0]
	return "replay verification in progress: %d ticks" % ticks_run
