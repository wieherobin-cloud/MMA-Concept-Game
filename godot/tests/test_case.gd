class_name TestCase
extends RefCounted
## Base class for headless unit tests (see test_runner.gd). GDScript has no exceptions, so
## assertions record failures instead of throwing; a test keeps running after a failed
## assertion. Script errors raised during a test are caught by the runner and also fail it.

var failures: PackedStringArray = []


func fail(msg: String) -> void:
	failures.append(msg)


func _ctx(msg: String) -> String:
	return "" if msg.is_empty() else " (%s)" % msg


func assert_true(cond: bool, msg: String = "") -> bool:
	if not cond:
		fail("expected true" + _ctx(msg))
	return cond


func assert_false(cond: bool, msg: String = "") -> bool:
	if cond:
		fail("expected false" + _ctx(msg))
	return not cond


func assert_eq(actual: Variant, expected: Variant, msg: String = "") -> bool:
	var ok: bool = typeof(actual) == typeof(expected) and actual == expected
	if not ok and _is_num(actual) and _is_num(expected):
		ok = float(actual) == float(expected)
	if not ok:
		fail("expected %s, got %s%s" % [var_to_str(expected), var_to_str(actual), _ctx(msg)])
	return ok


func assert_ne(actual: Variant, unexpected: Variant, msg: String = "") -> bool:
	var same: bool = typeof(actual) == typeof(unexpected) and actual == unexpected
	if same:
		fail("expected anything but %s%s" % [var_to_str(unexpected), _ctx(msg)])
	return not same


## |actual - expected| <= eps.
func assert_near(actual: float, expected: float, eps: float, msg: String = "") -> bool:
	var ok := absf(actual - expected) <= eps
	if not ok:
		fail("expected %.9f +- %s, got %.9f%s" % [expected, eps, actual, _ctx(msg)])
	return ok


## vitest toBeCloseTo(expected, digits): |actual - expected| < 10^-digits / 2.
func assert_close(actual: float, expected: float, digits: int = 2, msg: String = "") -> bool:
	var eps := pow(10.0, -digits) / 2.0
	var ok := absf(actual - expected) < eps
	if not ok:
		fail("expected %.9f (to %d digits), got %.9f%s" % [expected, digits, actual, _ctx(msg)])
	return ok


func assert_lt(actual: float, bound: float, msg: String = "") -> bool:
	return _cmp(actual < bound, actual, "<", bound, msg)


func assert_le(actual: float, bound: float, msg: String = "") -> bool:
	return _cmp(actual <= bound, actual, "<=", bound, msg)


func assert_gt(actual: float, bound: float, msg: String = "") -> bool:
	return _cmp(actual > bound, actual, ">", bound, msg)


func assert_ge(actual: float, bound: float, msg: String = "") -> bool:
	return _cmp(actual >= bound, actual, ">=", bound, msg)


func _cmp(ok: bool, actual: float, op: String, bound: float, msg: String) -> bool:
	if not ok:
		fail("expected %.9f %s %.9f%s" % [actual, op, bound, _ctx(msg)])
	return ok


static func _is_num(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT
