extends "res://tests/framework/test_case.gd"
## Safe-zone trade (v0.5): prices come from each item's value tier and
## bundle size, worn and spoiled goods are worth less, survivors pay a
## fraction for what you bring, and a swap moves exactly the chosen units.

const NOW := 100.0


## Item definitions every test here uses (installed per test).
func _fixtures() -> void:
	use_items({
		"t_tool": {"category": "tool", "value": 3, "stack": 1, "weight": 1.0},
		"t_ammo": {"category": "ammo", "value": 3, "stack": 30, "weight": 0.01},
		"t_food": {"category": "food", "value": 2, "stack": 5, "weight": 0.3,
			"food": {"spoil_hours": 10, "rot_hours": 20, "hunger": 5}},
		"t_memory": {"category": "memory", "value": 1, "stack": 1, "weight": 0.1},
		"t_cheap": {"category": "misc", "value": 1, "stack": 10, "weight": 0.1},
	})


func _tier(v: int) -> float:
	return float((Data.npcs["trade"]["tier_price"] as Array)[v])


func test_price_is_the_value_tier_divided_by_the_bundle() -> void:
	_fixtures()
	assert_near(Trade.unit_price("t_tool"), _tier(3), 0.001)
	var bundle := float(Data.npcs["trade"]["bundle_by_category"]["ammo"])
	assert_near(Trade.unit_price("t_ammo"), _tier(3) / bundle, 0.001, "ammo is priced per bundle")


func test_worn_tools_are_worth_less() -> void:
	_fixtures()
	var it := Items.make("t_tool")
	it["c"] = 0.5
	var loss := float(Data.npcs["trade"]["wear_loss"])
	assert_near(Trade.item_value(it, 1), _tier(3) * (1.0 - loss * 0.5), 0.001)


func test_stale_food_is_worth_half_and_rotten_food_nothing() -> void:
	_fixtures()
	var fresh := Items.make("t_food", 1, 0.0)
	var stale := Items.make("t_food", 1, 0.0)
	stale["age"] = 15.0
	var rotten := Items.make("t_food", 1, 0.0)
	rotten["age"] = 25.0
	assert_near(Trade.item_value(fresh, 1), _tier(2), 0.001)
	assert_near(Trade.item_value(stale, 1), _tier(2) * float(Data.npcs["trade"]["stale_factor"]), 0.001)
	assert_eq(Trade.item_value(rotten, 1), 0.0)


func test_memories_and_worthless_items_cannot_be_traded() -> void:
	_fixtures()
	assert_false(Trade.tradable(Items.make("t_memory")))
	var rotten := Items.make("t_food")
	rotten["age"] = 25.0
	assert_false(Trade.tradable(rotten))
	assert_true(Trade.tradable(Items.make("t_tool")))


func test_survivors_pay_a_fraction_for_what_you_give() -> void:
	_fixtures()
	var rate := float(Data.npcs["trade"]["buy_rate"])
	var give := [{"it": Items.make("t_tool"), "n": 1}]
	assert_eq(Trade.give_total(give), int(floor(_tier(3) * rate)))
	assert_eq(Trade.take_total([{"it": Items.make("t_cheap", 10), "n": 4}]), int(ceil(_tier(1) * 4)))


func test_a_swap_is_fair_only_when_what_you_give_covers_what_you_take() -> void:
	_fixtures()
	var give := [{"it": Items.make("t_tool"), "n": 1}]
	var worth := Trade.give_total(give)
	var cheap_n := int(floor(float(worth) / _tier(1)))
	assert_true(Trade.is_fair(give, [{"it": Items.make("t_cheap", 10), "n": cheap_n}]))
	assert_false(Trade.is_fair(give, [{"it": Items.make("t_cheap", 10), "n": cheap_n + 1}]))
	assert_false(Trade.is_fair([], []), "an empty trade is not a trade")


func test_swap_moves_exactly_the_chosen_units() -> void:
	_fixtures()
	var mine: Array = [Items.make("t_cheap", 10), Items.make("t_tool")]
	var theirs: Array = [Items.make("t_ammo", 30)]
	var got := Trade.swap([{"it": mine[0], "n": 4}, {"it": mine[1], "n": 1}], mine, [{"it": theirs[0], "n": 12}], theirs)
	assert_eq(int(mine[0]["n"]), 6, "six left in my stack")
	assert_eq(mine.size(), 1, "the tool left my list")
	assert_eq(int(theirs[0]["n"]), 18)
	var ids := {}
	for it: Dictionary in theirs:
		ids[str(it["id"])] = int(ids.get(str(it["id"]), 0)) + int(it["n"])
	assert_eq(int(ids.get("t_cheap", 0)), 4, "they got my four")
	assert_eq(int(ids.get("t_tool", 0)), 1)
	assert_eq(got.size(), 1)
	assert_eq(str(got[0]["id"]), "t_ammo")
	assert_eq(int(got[0]["n"]), 12, "I got twelve rounds")
