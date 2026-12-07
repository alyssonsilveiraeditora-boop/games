extends SceneTree
## Loads every GDScript under res://src and reports the ones that fail to
## compile. Exit code 1 on any failure. Run:
##   godot --headless --path . -s res://tests/tools/parse_check.gd

var failures: PackedStringArray = []
var checked := 0


func _initialize() -> void:
	# Autoload singletons are registered once the tree starts; scan after that.
	await process_frame
	_scan("res://src")
	print("parse_check: %d scripts, %d failed" % [checked, failures.size()])
	for f in failures:
		print("  FAIL ", f)
	quit(1 if failures.size() > 0 else 0)


func _scan(dir_path: String) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for sub in d.get_directories():
		_scan(dir_path.path_join(sub))
	for f in d.get_files():
		if f.ends_with(".gd"):
			checked += 1
			var path := dir_path.path_join(f)
			var s := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as GDScript
			if s == null or not s.can_instantiate():
				failures.append(path)
