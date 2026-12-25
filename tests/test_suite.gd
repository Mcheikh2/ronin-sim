extends RefCounted
## Base class for test suites: methods named test_* are run by tests/run_tests.gd.
## A test fails when a check fails or when it raises a script error (caught by the runner's Logger).

var failures: PackedStringArray = PackedStringArray()
var checks: int = 0


func check(condition: bool, what: String) -> bool:
	checks += 1
	if not condition:
		failures.append(what)
	return condition


func check_eq(actual: Variant, expected: Variant, what: String) -> bool:
	checks += 1
	if typeof(actual) != typeof(expected) or actual != expected:
		failures.append("%s: expected %s, got %s" % [what, str(expected), str(actual)])
		return false
	return true


func check_near(actual: float, expected: float, tolerance: float, what: String) -> bool:
	checks += 1
	if absf(actual - expected) > tolerance:
		failures.append("%s: expected %f +- %f, got %f" % [what, expected, tolerance, actual])
		return false
	return true
