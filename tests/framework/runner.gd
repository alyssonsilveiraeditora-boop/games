extends Node
## Discovers and runs unit test suites; prints a report and quits.

const ROOT := "res://tests/unit"

var _suites := 0
var _tests := 0
var _failed: PackedStringArray = []


func _ready() -> void:
	var files: PackedStringArray = []
	_collect(ROOT, files)
	files.sort()
	for path in files:
		_run_suite(path)
	print("")
	print("run_tests: %d suites, %d tests, %d failed" % [_suites, _tests, _failed.size()])
	for f in _failed:
		print("  FAIL ", f)
	get_tree().quit(1 if _failed.size() > 0 else 0)


func _collect(dir_path: String, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for sub in d.get_directories():
		_collect(dir_path.path_join(sub), out)
	for f in d.get_files():
		if f.ends_with("_test.gd"):
			out.append(dir_path.path_join(f))


func _run_suite(path: String) -> void:
	var script := load(path) as GDScript
	if script == null or not script.can_instantiate():
		_failed.append(path + " (does not compile)")
		return
	_suites += 1
	var names: Array = []
	for m: Dictionary in script.get_script_method_list():
		var n := str(m["name"])
		if n.begins_with("test_") and not (n in names):
			names.append(n)
	for n: String in names:
		var suite: Object = script.new()
		_tests += 1
		if suite.has_method("before_test"):
			suite.call("before_test")
		suite.call(n)
		if suite.has_method("after_test"):
			suite.call("after_test")
		var fails: Array = suite.get("failures")
		var count := int(suite.get("assert_count"))
		var label := path.get_file().get_basename() + "." + n
		if count == 0:
			_failed.append(label + ": no assertion ran (test aborted by a script error?)")
			print("FAIL ", label)
		elif not fails.is_empty():
			_failed.append(label + ": " + "; ".join(PackedStringArray(fails)))
			print("FAIL ", label)
		else:
			print("ok   ", label)
		if suite is Node:
			(suite as Node).free()
