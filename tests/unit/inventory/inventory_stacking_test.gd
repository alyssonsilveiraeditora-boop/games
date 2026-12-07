extends "res://tests/framework/test_case.gd"
## Inventory: stacking, capacity, take and split.

const NAILS := {"t_nails": {"name": "Nails", "category": "material", "weight": 0.01, "stack": 50, "tags": ["fastener"]}}
const PLANK := {"t_plank": {"name": "Plank", "category": "material", "weight": 1.0, "stack": 1, "tags": ["wood"]}}


func before_test() -> void:
	use_items(NAILS)
	use_items(PLANK)


func test_add_merges_into_existing_stack_up_to_max() -> void:
	# Arrange
	var inv := Inventory.new([], 10.0)
	inv.add({"id": "t_nails", "n": 30})
	# Act
	inv.add({"id": "t_nails", "n": 30})
	# Assert: 50 + 10, never above the stack max
	assert_eq(inv.items.size(), 2, "stack count")
	assert_eq(int(inv.items[0]["n"]), 50, "first stack full")
	assert_eq(int(inv.items[1]["n"]), 10, "overflow stack")
	assert_eq(inv.count_of("t_nails"), 60, "total")


func test_unstackable_items_stay_separate() -> void:
	var inv := Inventory.new([], 10.0)
	inv.add({"id": "t_plank", "n": 1})
	inv.add({"id": "t_plank", "n": 1})
	assert_eq(inv.items.size(), 2)


func test_can_fit_respects_capacity() -> void:
	var inv := Inventory.new([], 2.5)
	inv.add({"id": "t_plank", "n": 1})
	inv.add({"id": "t_plank", "n": 1})
	assert_near(inv.total_weight(), 2.0, 0.0001, "weight")
	assert_false(inv.can_fit({"id": "t_plank", "n": 1}), "third plank exceeds 2.5 kg")
	assert_true(inv.can_fit({"id": "t_nails", "n": 50}), "0.5 kg of nails fits exactly")


func test_take_consumes_across_stacks_and_reports_count() -> void:
	var inv := Inventory.new([], 10.0)
	inv.add({"id": "t_nails", "n": 60})
	var got := inv.take("t_nails", 55)
	assert_eq(got, 55, "taken")
	assert_eq(inv.count_of("t_nails"), 5, "left")


func test_take_more_than_available_returns_available() -> void:
	var inv := Inventory.new([], 10.0)
	inv.add({"id": "t_nails", "n": 4})
	assert_eq(inv.take("t_nails", 10), 4)
	assert_true(inv.items.is_empty(), "stack removed")


func test_split_moves_units_into_new_instance() -> void:
	var inv := Inventory.new([], 10.0)
	inv.add({"id": "t_nails", "n": 20})
	var part := inv.split(0, 5)
	assert_eq(int(part["n"]), 5, "split part")
	assert_eq(int(inv.items[0]["n"]), 15, "remaining")
	assert_false(is_same(part, inv.items[0]), "new instance")


func test_remove_uses_identity_not_equality() -> void:
	var inv := Inventory.new([], 10.0)
	var a := {"id": "t_plank", "n": 1}
	var b := {"id": "t_plank", "n": 1}
	inv.items.append(a)
	inv.items.append(b)
	assert_true(inv.remove(b), "removed")
	assert_true(is_same(inv.items[0], a), "the other instance stays")
