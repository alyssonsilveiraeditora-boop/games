extends "res://tests/framework/test_case.gd"
## Items: spoilage states, fridge aging and stack weight.

const MILK := {"t_milk": {"name": "Milk", "category": "food", "weight": 1.0, "stack": 1,
	"food": {"hunger": 10, "spoil_hours": 48.0, "rot_hours": 96.0}}}
const BAG := {"t_bag": {"name": "Bag", "category": "bag", "weight": 0.5, "stack": 1, "bag": {"capacity": 10.0, "reduction": 0.5}}}
const ROCK := {"t_rock": {"name": "Rock", "category": "misc", "weight": 2.0, "stack": 10}}


func before_test() -> void:
	use_items(MILK)
	use_items(BAG)
	use_items(ROCK)


func test_freshness_moves_fresh_stale_rotten_with_age() -> void:
	var it := {"id": "t_milk", "n": 1, "age": 0.0, "ts": 0.0}
	assert_eq(Items.freshness(it), "fresh")
	it["age"] = 50.0
	assert_eq(Items.freshness(it), "stale")
	it["age"] = 100.0
	assert_eq(Items.freshness(it), "rotten")


func test_non_perishable_reports_none() -> void:
	assert_eq(Items.freshness({"id": "t_rock", "n": 1}), "none")


func test_age_to_counts_cold_hours_at_quarter_speed() -> void:
	# Arrange: 40 hours pass, 32 of them refrigerated.
	var it := {"id": "t_milk", "n": 1, "age": 0.0, "ts": 10.0}
	# Act
	Items.age_to(it, 50.0, 32.0)
	# Assert: 8 warm + 32 * 0.25 = 16 hours of aging
	assert_near(float(it["age"]), 16.0, 0.0001, "age")
	assert_near(float(it["ts"]), 50.0, 0.0001, "timestamp moved")


func test_weight_scales_with_count() -> void:
	assert_near(Items.weight({"id": "t_rock", "n": 3}), 6.0)


func test_bag_weight_includes_reduced_contents() -> void:
	var bag := {"id": "t_bag", "n": 1, "inv": [{"id": "t_rock", "n": 2}]}
	# 0.5 bag + 4.0 contents * (1 - 0.5)
	assert_near(Items.weight(bag), 2.5)


func test_can_stack_rejects_different_condition() -> void:
	assert_true(Items.can_stack({"id": "t_rock", "n": 1}, {"id": "t_rock", "n": 1}))
	assert_false(Items.can_stack({"id": "t_rock", "n": 1, "c": 0.5}, {"id": "t_rock", "n": 1, "c": 1.0}))
