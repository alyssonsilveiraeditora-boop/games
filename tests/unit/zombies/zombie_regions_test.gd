extends "res://tests/framework/test_case.gd"
## Zombies in the Brazilian regions: the carnival streets are the most
## crowded and the most costumed, and the rest of the map keeps its numbers
## and outfits.


func test_carnival_streets_are_the_most_crowded() -> void:
	# Arrange
	var roles: Array = BrRegions.BAIRRO_ROLES.duplicate()
	roles.append(BrRegions.ORLA)
	var busiest := ""
	var top := 0.0
	# Act
	for role: String in roles:
		if ZombieManager.region_density(role) > top:
			top = ZombieManager.region_density(role)
			busiest = role
	# Assert
	assert_eq(busiest, "carnaval", "busiest region")
	assert_gt(top, 1.5, "carnival horde clearly denser")


func test_outside_the_regions_nothing_changes() -> void:
	# Arrange
	var role := ""
	# Act
	var density := ZombieManager.region_density(role)
	var costumes := ZombieManager.carnival_share(role)
	# Assert
	assert_eq(density, 1.0, "density outside the regions")
	assert_eq(costumes, 0.0, "costumes outside the regions")


func test_most_carnival_zombies_wear_costumes() -> void:
	# Arrange
	var roles: Array = BrRegions.BAIRRO_ROLES.duplicate()
	roles.append(BrRegions.ORLA)
	var others: Array = []
	# Act
	var carnaval := ZombieManager.carnival_share("carnaval")
	for role: String in roles:
		if role != "carnaval" and ZombieManager.carnival_share(role) >= carnaval:
			others.append(role)
	# Assert
	assert_gt(carnaval, 0.5, "most of the carnival dead in costume")
	assert_eq(others, [], "regions with as many costumes as the carnival")
