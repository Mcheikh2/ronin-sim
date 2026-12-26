extends RefCounted
## Base class for test suites: methods named test_* are run by tests/run_tests.gd.
## A test fails when a check fails or when it raises a script error (caught by the runner's Logger).

var failures: PackedStringArray = PackedStringArray()
var checks: int = 0
## Fragments of errors the running test raises on purpose (see [method expect_error]). Reset by the runner
## before each test.
var expected_errors: PackedStringArray = PackedStringArray()


## Declares that the running test raises an engine error containing [param fragment] on purpose (a refusal
## under test): the runner then does not fail the test for it, and fails it if no such error came. Each
## call matches one error. Added in wave 3 with the refusals that replaced the asserts.
func expect_error(fragment: String) -> void:
	expected_errors.append(fragment)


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
