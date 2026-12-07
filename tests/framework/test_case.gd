extends RefCounted
## Minimal assertion base for unit tests (see tests/run_tests.gd).
## Failures are recorded, not thrown, so one test cannot stop the suite.
##
## Item-definition fixtures: [method use_items] installs definitions into
## Data.items for the duration of one test and [method after_test] removes
## them, so tests do not depend on the shipped content JSON.

var failures: Array = []
var assert_count := 0
var _fixture_ids: Array = []
var _saved_defs: Dictionary = {}


func after_test() -> void:
	for id: String in _fixture_ids:
		if _saved_defs.has(id):
			Data.items[id] = _saved_defs[id]
		else:
			Data.items.erase(id)
	_fixture_ids.clear()
	_saved_defs.clear()


## Installs item definitions {id: def} for this test only.
func use_items(defs: Dictionary) -> void:
	for id: String in defs.keys():
		if Data.items.has(id) and not _saved_defs.has(id):
			_saved_defs[id] = Data.items[id]
		var def: Dictionary = (defs[id] as Dictionary).duplicate(true)
		def["id"] = id
		Data.items[id] = def
		_fixture_ids.append(id)


func assert_true(cond: bool, msg: String = "expected true") -> void:
	assert_count += 1
	if not cond:
		failures.append(msg)


func assert_false(cond: bool, msg: String = "expected false") -> void:
	assert_true(not cond, msg)


func assert_eq(actual: Variant, expected: Variant, msg: String = "") -> void:
	assert_count += 1
	if typeof(actual) != typeof(expected) or actual != expected:
		failures.append("%s expected <%s> got <%s>" % [msg, str(expected), str(actual)])


func assert_near(actual: float, expected: float, eps: float = 0.0001, msg: String = "") -> void:
	assert_count += 1
	if absf(actual - expected) > eps:
		failures.append("%s expected %.5f±%.5f got %.5f" % [msg, expected, eps, actual])


func assert_gt(actual: float, bound: float, msg: String = "") -> void:
	assert_count += 1
	if not (actual > bound):
		failures.append("%s expected > %.5f got %.5f" % [msg, bound, actual])


func assert_lt(actual: float, bound: float, msg: String = "") -> void:
	assert_count += 1
	if not (actual < bound):
		failures.append("%s expected < %.5f got %.5f" % [msg, bound, actual])
