class_name BuildingGen
extends RefCounted
## Builds explorable buildings into a [MapCanvas]: shell (walls, windows,
## doors, roof), interior room partitions (BSP or hall layouts), furniture
## placed against walls, and containers tagged with loot tables.
##
## Usage:
## [codeblock]
## var bg := BuildingGen.new(world, rng)
## bg.build("house", Rect2i(10, 10, 11, 9), "s")
## [/codeblock]

## Footprint [size_x, size_y] of multi-tile props in rotation 0.
const PROP_FOOT := {
	"sofa": [2, 1], "bed_single": [1, 2], "bed_double": [2, 2], "bathtub": [1, 2],
	"hospital_bed": [1, 2], "dumpster": [2, 1], "bus_stop": [2, 1], "picnic_table": [2, 1],
	"car_lift": [2, 3], "bed_built": [1, 2],
	# v0.3 street, military and safe-zone props
	"concrete_barrier": [2, 1], "military_crate": [2, 1], "tent_army": [2, 2], "tent_camp": [2, 2], "cot": [1, 2],
	"watchtower": [2, 2], "water_tank": [2, 2], "scaffold": [2, 1], "pipe_stack": [2, 1], "market_stall": [2, 1],
	"newsstand": [2, 1], "body_bag": [1, 2], "hesco": [2, 1],
	# v0.4 gathering
	"boulder": [2, 2],
	# v0.5 floors
	"stairs_up": [1, 2], "stairs_down": [1, 2],
	# v0.9 Brazilian regions (favela, metro, feira, beach, padaria, boteco, carnaval)
	"escada_laje": [1, 2], "varal": [1, 2], "barreira_listrada": [2, 1], "barreira_laranja": [2, 1],
	"cobertura_estacao": [2, 1], "placa_metro": [2, 1], "placa_estacao": [2, 1], "bilheteria": [2, 1],
	"banco_estacao": [2, 1], "vitrine_paes": [2, 1], "balcao_padaria": [2, 1], "balcao_boteco": [2, 1],
	"prateleira_garrafas": [2, 1], "hammock_placed": [1, 2],
	"lona": [2, 1], "quiosque_praia": [2, 2], "quiosque_sape": [2, 2],
	"espreguicadeira": [1, 2], "rede_volei": [1, 3], "posto_salva_vidas": [2, 2], "barraca_frutas": [2, 1],
	"barraca_verduras": [2, 1], "barraca_vermelha": [2, 1], "barraca_pastel": [2, 1], "barraca_bebidas": [2, 1],
	"mesa_sinuca": [2, 1], "toldo_padaria": [2, 1], "toldo_boteco": [2, 1],
}

## Container capacity (kg) and flags per prop type.
const CONTAINERS := {
	# v0.9 Brazilian regions
	"bilheteria": {"cap": 8.0}, "estufa_salgados": {"cap": 8.0}, "vitrine_paes": {"cap": 10.0}, "cesto_paes": {"cap": 8.0},
	"balcao_padaria": {"cap": 10.0}, "balcao_boteco": {"cap": 10.0}, "prateleira_garrafas": {"cap": 12.0},
	"geladeira_bebidas": {"cap": 20.0, "cold": true}, "engradado_cerveja": {"cap": 12.0}, "engradado_amarelo": {"cap": 12.0},
	"isopor": {"cap": 10.0}, "quiosque_praia": {"cap": 15.0}, "quiosque_sape": {"cap": 12.0},
	"posto_salva_vidas": {"cap": 8.0}, "barraca_frutas": {"cap": 15.0}, "barraca_verduras": {"cap": 15.0},
	"barraca_vermelha": {"cap": 15.0}, "barraca_pastel": {"cap": 12.0}, "barraca_bebidas": {"cap": 15.0},
	"caixotes_frutas": {"cap": 10.0}, "carrinho_lanche": {"cap": 10.0}, "carrinho_salgados": {"cap": 10.0},
	"carrinho_pipoca": {"cap": 8.0}, "lixeira_verde": {"cap": 4.0}, "lixeira_aramada": {"cap": 3.0},
	"conteiner_lixo": {"cap": 30.0}, "sacos_lixo": {"cap": 5.0},
	"fridge": {"cap": 20.0, "cold": true}, "freezer_chest": {"cap": 25.0, "cold": true},
	"fridge_display": {"cap": 25.0, "cold": true}, "kitchen_counter": {"cap": 10.0},
	"cupboard": {"cap": 15.0}, "kitchen_sink": {"cap": 4.0}, "stove": {"cap": 4.0},
	"wardrobe": {"cap": 20.0}, "dresser": {"cap": 12.0}, "nightstand": {"cap": 4.0},
	"bookshelf": {"cap": 12.0}, "desk": {"cap": 6.0}, "tv_stand": {"cap": 4.0},
	"bathroom_sink": {"cap": 4.0}, "washing_machine": {"cap": 6.0},
	"shelf_store": {"cap": 30.0}, "clothes_rack": {"cap": 30.0}, "shoe_shelf": {"cap": 20.0},
	"accessory_case": {"cap": 10.0}, "checkout_counter": {"cap": 6.0}, "crate_wood": {"cap": 25.0},
	"cardboard_box": {"cap": 10.0}, "metal_locker": {"cap": 10.0}, "filing_cabinet": {"cap": 8.0},
	"office_desk": {"cap": 6.0}, "medical_cabinet": {"cap": 10.0}, "school_desk": {"cap": 3.0},
	"teacher_desk": {"cap": 6.0}, "gun_rack": {"cap": 12.0}, "workbench": {"cap": 10.0},
	"toolbox_cabinet": {"cap": 15.0}, "shelf_metal": {"cap": 30.0}, "trash_can": {"cap": 6.0},
	"dumpster": {"cap": 30.0}, "mailbox": {"cap": 1.0}, "pallet": {"cap": 20.0},
	"ammo_crate": {"cap": 15.0}, "military_crate": {"cap": 40.0}, "supply_crate": {"cap": 30.0},
	"market_stall": {"cap": 15.0}, "newsstand": {"cap": 8.0}, "body_bag": {"cap": 10.0},
	"tent_army": {"cap": 20.0}, "tent_camp": {"cap": 15.0}, "shopping_cart": {"cap": 10.0},
}

## Props the player can draw water from (while the network works or always for wells).
const WATER_SOURCES := ["kitchen_sink", "bathroom_sink", "bathtub", "toilet", "well"]

## Room furnishing rules. Each wall entry: [prop, loot_table or "", required?].
const ROOMS := {
	"living": {"floor": ["wood_floor", 3], "wall": [["sofa", "", true], ["tv_stand", "res_living", true],
		["bookshelf", "res_bookshelf", false], ["armchair", "", false], ["plant_pot", "", false],
		["lamp_floor", "", false], ["coat_rack", "", false]]},
	"kitchen": {"floor": ["tile_kitchen", 1], "wall": [["fridge", "res_fridge", true], ["stove", "", true],
		["kitchen_counter", "res_counter", true], ["kitchen_sink", "res_kitchen_cabinet", true],
		["cupboard", "res_pantry", false], ["kitchen_counter", "res_kitchen_cabinet", false]],
		"center": ["table_wood", "chair"]},
	"bedroom": {"floor": ["carpet_blue", 1, "carpet_red", 1, "wood_floor", 3], "wall": [["bed_double", "", true],
		["wardrobe", "res_wardrobe", true], ["nightstand", "res_nightstand", true],
		["dresser", "res_dresser", false], ["desk", "res_desk", false]]},
	"bedroom_small": {"floor": ["carpet_brown", 1, "wood_floor", 3], "wall": [["bed_single", "", true],
		["wardrobe", "res_wardrobe", true], ["desk", "res_desk", false], ["nightstand", "res_nightstand", false]]},
	"bathroom": {"floor": ["tile_bathroom", 1], "wall": [["toilet", "", true], ["bathroom_sink", "res_bathroom", true],
		["bathtub", "", false], ["washing_machine", "res_dresser", false]]},
	"office": {"floor": ["carpet_brown", 1], "wall": [["desk", "res_desk", true], ["bookshelf", "res_bookshelf", true],
		["filing_cabinet", "office_desk", false]]},
	"garage": {"floor": ["concrete", 2], "wall": [["workbench", "res_garage", true], ["shelf_metal", "res_garage", true],
		["toolbox_cabinet", "res_garage", false], ["oil_barrel", "", false]]},
	"lobby": {"floor": ["linoleum", 1], "wall": [["office_desk", "office_desk", true], ["bench", "", false],
		["plant_pot", "", false], ["filing_cabinet", "office_desk", false]]},
	"police_office": {"floor": ["linoleum", 1], "wall": [["office_desk", "police_desk", true],
		["filing_cabinet", "police_desk", true], ["office_desk", "police_desk", false]]},
	"lockers": {"floor": ["concrete", 2], "wall": [["metal_locker", "police_locker", true],
		["metal_locker", "police_locker", true], ["metal_locker", "police_locker", true], ["bench", "", false]]},
	"armory": {"floor": ["concrete", 2], "wall": [["gun_rack", "police_armory", true], ["metal_locker", "police_armory", true],
		["shelf_metal", "police_armory", false]]},
	"evidence": {"floor": ["concrete", 2], "wall": [["shelf_metal", "police_evidence", true], ["filing_cabinet", "police_evidence", true]]},
	"cells": {"floor": ["concrete", 2], "wall": [["jail_bed", "", true], ["toilet", "", true], ["jail_bed", "", false]]},
	"ward": {"floor": ["tile_hospital", 1], "wall": [["hospital_bed", "", true], ["hospital_bed", "", true],
		["medical_cabinet", "hospital_cabinet", true], ["hospital_bed", "", false], ["nightstand", "hospital_desk", false]]},
	"exam": {"floor": ["tile_hospital", 1], "wall": [["hospital_bed", "", true], ["medical_cabinet", "hospital_cabinet", true],
		["office_desk", "hospital_desk", false], ["bathroom_sink", "hospital_cabinet", false]]},
	"med_storage": {"floor": ["tile_hospital", 1], "wall": [["shelf_metal", "hospital_storage", true],
		["medical_cabinet", "hospital_storage", true], ["shelf_metal", "hospital_storage", false]]},
	"classroom": {"floor": ["linoleum", 1], "wall": [["teacher_desk", "school_desk", true], ["bookshelf", "school_shelf", true]],
		"grid": ["school_desk", "school_desk"]},
	"library": {"floor": ["carpet_red", 1], "wall": [["bookshelf", "school_shelf", true], ["bookshelf", "school_shelf", true],
		["bookshelf", "school_shelf", true], ["office_desk", "school_desk", false]]},
	"hall_lockers": {"floor": ["linoleum", 1], "wall": [["metal_locker", "school_locker", true], ["metal_locker", "school_locker", true],
		["metal_locker", "school_locker", false], ["bench", "", false]]},
	"restroom": {"floor": ["tile_bathroom", 1], "wall": [["toilet", "", true], ["bathroom_sink", "trash", true]]},
	# v0.9 favela houses: a few simple pieces on red burnt cement or screed.
	"sala_favela": {"floor": ["piso_vermelhao", 2, "contrapiso", 1], "wall": [["sofa", "", true], ["tv_stand", "res_living", true],
		["fridge", "res_fridge", true], ["stove", "", true], ["kitchen_sink", "res_kitchen_cabinet", false],
		["cupboard", "res_pantry", false], ["bed_single", "", false], ["plant_pot", "", false]],
		"center": ["mesa_plastico", "cadeira_plastico"]},
	"quarto_favela": {"floor": ["piso_vermelhao", 2, "contrapiso", 1], "wall": [["bed_double", "", true],
		["wardrobe", "res_wardrobe", true], ["bed_single", "", false], ["dresser", "res_dresser", false]]},
	"banheiro_favela": {"floor": ["tile_bathroom", 1, "contrapiso", 1], "wall": [["toilet", "", true],
		["bathroom_sink", "res_bathroom", true]]},
	"storage": {"floor": ["concrete", 2], "wall": [["crate_wood", "crate_generic", true], ["shelf_metal", "crate_generic", true],
		["cardboard_box", "crate_generic", false], ["pallet", "crate_generic", false]]},
	"market_storage": {"floor": ["concrete", 2], "wall": [["crate_wood", "market_storage", true], ["shelf_metal", "market_storage", true],
		["cardboard_box", "market_storage", true], ["pallet", "market_storage", false], ["freezer_chest", "market_freezer", false]]},
	"pharmacy_storage": {"floor": ["tile_store", 1], "wall": [["shelf_metal", "pharmacy_storage", true], ["cardboard_box", "pharmacy_storage", true]]},
	"rest_kitchen": {"floor": ["tile_kitchen", 1], "wall": [["fridge", "restaurant_fridge", true], ["stove", "", true],
		["stove", "", false], ["kitchen_counter", "restaurant_kitchen", true], ["freezer_chest", "restaurant_freezer", true],
		["kitchen_sink", "restaurant_kitchen", true], ["kitchen_counter", "restaurant_kitchen", false]]},
	"dining": {"floor": ["wood_floor", 3], "wall": [["plant_pot", "", false], ["coat_rack", "", false]],
		"grid": ["table_wood", "chair"]},
	"garage_bay": {"floor": ["concrete", 2], "wall": [["toolbox_cabinet", "mechanic_toolbox", true], ["workbench", "mechanic_toolbox", true],
		["shelf_metal", "mechanic_shelf", true], ["tire_stack", "", true], ["shelf_metal", "mechanic_shelf", false],
		["oil_barrel", "", false], ["toolbox_cabinet", "mechanic_toolbox", false]]},
	"barn": {"floor": ["dirt", 2], "wall": [["hay_bale", "", true], ["workbench", "farm_barn", true], ["crate_wood", "farm_barn", true],
		["shelf_metal", "farm_shed", false], ["hay_bale", "", false], ["oil_barrel", "", false]]},
	"gas_shop": {"floor": ["tile_store", 1], "wall": [["fridge_display", "market_fridge", true], ["shelf_store", "gas_shelf", true],
		["shelf_store", "gas_shelf", false]]},
	"bakery_kitchen": {"floor": ["tile_kitchen", 1], "wall": [["stove", "", true], ["kitchen_counter", "bakery_kitchen", true],
		["shelf_metal", "bakery_storage", true], ["fridge", "bakery_fridge", true], ["stove", "", false],
		["kitchen_sink", "bakery_kitchen", false], ["cardboard_box", "bakery_storage", false]]},
	"hardware_storage": {"floor": ["concrete", 2], "wall": [["shelf_metal", "hardware_storage", true], ["crate_wood", "hardware_storage", true],
		["pallet", "hardware_storage", false], ["cardboard_box", "hardware_storage", false]]},
	"clothes_storage": {"floor": ["concrete", 2], "wall": [["cardboard_box", "clothing_storage", true], ["shelf_metal", "clothing_storage", true],
		["wardrobe", "clothing_rack", false]]},
	"bar_storage": {"floor": ["concrete", 2], "wall": [["crate_wood", "bar_storage", true], ["shelf_metal", "bar_storage", true],
		["freezer_chest", "bar_fridge", false], ["cardboard_box", "bar_storage", false]]},
	"sacristy": {"floor": ["wood_floor", 3], "wall": [["wardrobe", "church_shelf", true], ["bookshelf", "church_shelf", true],
		["desk", "church_shelf", false]]},
	"fire_bay": {"floor": ["concrete", 2], "wall": [["metal_locker", "fire_gear", true], ["metal_locker", "fire_gear", true],
		["shelf_metal", "fire_equipment", true], ["toolbox_cabinet", "fire_equipment", true], ["workbench", "mechanic_toolbox", false],
		["oil_barrel", "", false]]},
	"fire_lockers": {"floor": ["concrete", 2], "wall": [["metal_locker", "fire_gear", true], ["metal_locker", "fire_locker", true],
		["metal_locker", "fire_locker", true], ["bench", "", false]]},
	"dorm": {"floor": ["linoleum", 1], "wall": [["bed_single", "", true], ["bed_single", "", true], ["metal_locker", "fire_locker", true],
		["bed_single", "", false], ["nightstand", "res_nightstand", false]]},
	"office_open": {"floor": ["carpet_brown", 1, "carpet_blue", 1], "wall": [["filing_cabinet", "office_desk", true],
		["bookshelf", "office_shelf", false], ["plant_pot", "", false], ["filing_cabinet", "office_desk", false]],
		"grid": ["office_desk", "chair", "office_desk"]},
	"meeting": {"floor": ["carpet_blue", 1], "wall": [["bookshelf", "office_shelf", false], ["plant_pot", "", false],
		["tv_stand", "office_desk", false]], "center": ["table_wood", "chair"]},
	"motel_room": {"floor": ["carpet_red", 1, "carpet_brown", 1], "wall": [["bed_double", "", true], ["nightstand", "motel_drawer", true],
		["dresser", "motel_drawer", true], ["tv_stand", "motel_drawer", false], ["armchair", "", false]]},
	"surgery": {"floor": ["tile_hospital", 1], "wall": [["hospital_bed", "", true], ["medical_cabinet", "surgery_cabinet", true],
		["medical_cabinet", "surgery_cabinet", true], ["bathroom_sink", "hospital_cabinet", false], ["shelf_metal", "hospital_storage", false]]},
	"morgue": {"floor": ["tile_hospital", 1], "wall": [["metal_locker", "morgue_drawer", true], ["metal_locker", "morgue_drawer", true],
		["hospital_bed", "", true], ["metal_locker", "morgue_drawer", false]]},
	"lab": {"floor": ["tile_hospital", 1], "wall": [["kitchen_counter", "lab_cabinet", true], ["medical_cabinet", "lab_cabinet", true],
		["fridge", "lab_fridge", true], ["office_desk", "hospital_desk", false]]},
	"cafeteria": {"floor": ["linoleum", 1], "wall": [["fridge_display", "cafeteria_fridge", true], ["kitchen_counter", "cafeteria_counter", true],
		["stove", "", false], ["kitchen_counter", "cafeteria_counter", false]], "grid": ["table_wood", "chair"]},
	# v0.3 gun store, military bases and safe zones
	"gun_storage": {"floor": ["concrete", 2], "wall": [["gun_rack", "gun_store_storage", true], ["shelf_metal", "gun_store_ammo", true],
		["ammo_crate", "gun_store_ammo", false], ["crate_wood", "gun_store_storage", false]]},
	"army_dorm": {"floor": ["linoleum", 1], "wall": [["cot", "", true], ["cot", "", true], ["metal_locker", "army_locker", true],
		["cot", "", false], ["metal_locker", "army_locker", false], ["ammo_crate", "military_ammo", false]]},
	"army_lockers": {"floor": ["concrete", 2], "wall": [["metal_locker", "army_locker", true], ["metal_locker", "army_locker", true],
		["metal_locker", "army_locker", true], ["bench", "", false]]},
	"mess": {"floor": ["linoleum", 1], "wall": [["fridge", "army_food", true], ["kitchen_counter", "army_food", true], ["stove", "", true],
		["shelf_metal", "army_food", false], ["kitchen_sink", "army_food", false]], "grid": ["table_wood", "chair"]},
	"army_office": {"floor": ["linoleum", 1], "wall": [["office_desk", "army_desk", true], ["filing_cabinet", "army_desk", true],
		["metal_locker", "army_locker", false]]},
	"comms": {"floor": ["linoleum", 1], "wall": [["office_desk", "army_electronics", true], ["shelf_metal", "army_electronics", true],
		["desk", "army_desk", false]]},
	"armory_mil": {"floor": ["concrete", 2], "wall": [["gun_rack", "military_armory", true], ["gun_rack", "military_armory", true],
		["ammo_crate", "military_ammo", true], ["military_crate", "military_crate", false], ["shelf_metal", "military_ammo", false]]},
	"ammo_store": {"floor": ["concrete", 2], "wall": [["ammo_crate", "military_ammo", true], ["ammo_crate", "military_ammo", true],
		["military_crate", "military_crate", true], ["shelf_metal", "military_ammo", false]]},
	"army_med": {"floor": ["tile_hospital", 1], "wall": [["medical_cabinet", "military_medical", true], ["cot", "", true],
		["medical_cabinet", "military_medical", false], ["cot", "", false]]},
	"safe_armory": {"floor": ["concrete", 2], "wall": [["gun_rack", "safezone_armory", true], ["gun_rack", "safezone_armory", true],
		["ammo_crate", "safezone_ammo", true], ["ammo_crate", "safezone_ammo", true], ["military_crate", "safezone_gear", false]]},
	"safe_medical": {"floor": ["tile_hospital", 1], "wall": [["medical_cabinet", "safezone_medical", true],
		["medical_cabinet", "safezone_medical", true], ["hospital_bed", "", true], ["shelf_metal", "safezone_medical", false]]},
	"safe_pantry": {"floor": ["tile_kitchen", 1], "wall": [["shelf_metal", "safezone_food", true], ["shelf_metal", "safezone_food", true],
		["supply_crate", "safezone_food", true], ["kitchen_counter", "safezone_food", false], ["stove", "", false]]},
	"safe_dorm": {"floor": ["carpet_blue", 1, "wood_floor", 3], "wall": [["bed_single", "", true], ["bed_single", "", true],
		["metal_locker", "safezone_gear", true], ["nightstand", "safezone_gear", false], ["cot", "", false]]},
	"safe_workshop": {"floor": ["concrete", 2], "wall": [["workbench", "safezone_tools", true], ["toolbox_cabinet", "safezone_tools", true],
		["shelf_metal", "safezone_materials", true], ["pallet", "safezone_materials", false]]},
}

## Building styles. layout: bsp | hall | apartments.
const TYPES := {
	"house": {"ext": ["brick_red", "siding_white", "siding_blue", "siding_green", "siding_yellow", "brick_gray"],
		"int": ["plaster_beige", "plaster_white", "plaster_green"], "roof": ["roof_shingle_red", "roof_shingle_gray", "roof_shingle_brown"],
		"layout": "bsp", "rooms": ["living", "kitchen", "bedroom", "bathroom", "bedroom_small", "office"],
		"min_room": 3, "max_area": 26, "door": ["wood", "white"], "locked": 0.45, "zone": 1},
	"apartments": {"ext": ["brick_gray", "concrete"], "int": ["plaster_white", "plaster_beige"], "roof": ["roof_flat_concrete", "roof_tar"],
		"layout": "apartments", "door": ["white", "wood"], "locked": 0.6, "zone": 1},
	"supermarket": {"ext": ["metal_shop", "concrete"], "int": ["plaster_white"], "roof": ["roof_metal", "roof_flat_concrete"],
		"layout": "hall", "hall_kind": "market", "back": ["market_storage", "office", "restroom"], "door": ["glass"], "locked": 0.0, "zone": 2},
	"pharmacy": {"ext": ["brick_gray", "plaster_white"], "int": ["plaster_white"], "roof": ["roof_flat_concrete"],
		"layout": "hall", "hall_kind": "pharmacy", "back": ["pharmacy_storage", "restroom"], "door": ["glass"], "locked": 0.3, "zone": 2},
	"restaurant": {"ext": ["brick_red", "plaster_beige"], "int": ["plaster_beige"], "roof": ["roof_tar"],
		"layout": "hall", "hall_kind": "dining", "back": ["rest_kitchen", "restroom"], "door": ["glass", "wood"], "locked": 0.3, "zone": 2},
	"gas_station": {"ext": ["plaster_white", "metal_shop"], "int": ["plaster_white"], "roof": ["roof_metal"],
		"layout": "hall", "hall_kind": "gas", "back": ["storage", "restroom"], "door": ["glass"], "locked": 0.2, "zone": 2},
	"police": {"ext": ["brick_gray", "concrete"], "int": ["plaster_white"], "roof": ["roof_flat_concrete"],
		"layout": "bsp", "rooms": ["lobby", "police_office", "lockers", "armory", "cells", "evidence", "police_office", "restroom"],
		"min_room": 3, "max_area": 30, "door": ["metal", "wood"], "locked": 0.5, "zone": 4, "locked_rooms": ["armory", "evidence"]},
	"clinic": {"ext": ["plaster_white", "brick_gray"], "int": ["plaster_white", "plaster_green"], "roof": ["roof_flat_concrete"],
		"layout": "bsp", "rooms": ["ward", "lobby", "exam", "exam", "med_storage", "office", "restroom", "exam"],
		"min_room": 3, "max_area": 32, "door": ["white", "glass"], "locked": 0.2, "zone": 4},
	"school": {"ext": ["brick_red", "brick_gray"], "int": ["plaster_beige", "plaster_green"], "roof": ["roof_shingle_gray", "roof_flat_concrete"],
		"layout": "bsp", "rooms": ["classroom", "classroom", "hall_lockers", "classroom", "library", "office", "restroom", "classroom"],
		"min_room": 4, "max_area": 42, "door": ["wood", "white"], "locked": 0.3, "zone": 4},
	"mechanic": {"ext": ["metal_shop", "concrete"], "int": ["concrete"], "roof": ["roof_metal"],
		"layout": "hall", "hall_kind": "garage", "back": ["office", "restroom"], "door": ["metal"], "locked": 0.4, "zone": 3},
	"warehouse": {"ext": ["metal_shop", "concrete"], "int": ["concrete"], "roof": ["roof_metal"],
		"layout": "hall", "hall_kind": "warehouse", "back": ["office", "storage"], "door": ["metal"], "locked": 0.5, "zone": 3},
	"barn": {"ext": ["plank"], "int": ["plank"], "roof": ["roof_metal"],
		"layout": "hall", "hall_kind": "barn", "back": [], "door": ["plank"], "locked": 0.0, "zone": 5},
	"bakery": {"ext": ["plaster_beige", "brick_red", "plaster_white"], "int": ["plaster_white", "plaster_beige"],
		"roof": ["roof_tar", "roof_flat_concrete"], "layout": "hall", "hall_kind": "bakery", "back": ["bakery_kitchen", "restroom"],
		"door": ["glass", "wood"], "locked": 0.3, "zone": 2},
	"hardware": {"ext": ["metal_shop", "brick_gray"], "int": ["plaster_white", "concrete"], "roof": ["roof_metal", "roof_flat_concrete"],
		"layout": "hall", "hall_kind": "hardware", "back": ["hardware_storage", "office"], "door": ["glass", "metal"], "locked": 0.35, "zone": 2},
	"clothing": {"ext": ["plaster_white", "brick_red", "siding_white"], "int": ["plaster_white", "plaster_beige"],
		"roof": ["roof_tar", "roof_flat_concrete"], "layout": "hall", "hall_kind": "clothing", "back": ["clothes_storage", "restroom"],
		"door": ["glass"], "locked": 0.3, "zone": 2},
	"bar": {"ext": ["brick_red", "plank", "plaster_green"], "int": ["plaster_beige", "plank"], "roof": ["roof_tar", "roof_shingle_brown"],
		"layout": "hall", "hall_kind": "bar", "back": ["bar_storage", "restroom"], "door": ["wood", "glass"], "locked": 0.35, "zone": 2},
	# v0.9 Brazilian regions (see BrGen): only built inside them.
	"casa_favela": {"ext": ["tijolo_baiano", "tijolo_baiano", "reboco_amarelo", "reboco_azul", "reboco_rosa", "reboco_verde_agua"],
		"int": ["plaster_white", "plaster_beige", "plaster_green"], "roof": ["laje", "laje", "laje", "fibrocimento", "zinco"],
		"layout": "bsp", "rooms": ["sala_favela", "quarto_favela", "banheiro_favela", "quarto_favela"],
		"wet": "banheiro_favela", "back_door": 0.0,
		"min_room": 3, "max_area": 14, "door": ["wood", "metal", "plank"], "locked": 0.3, "zone": 1},
	"padaria": {"ext": ["reboco_amarelo", "reboco_azul", "plaster_white", "tijolo_baiano"], "int": ["plaster_white", "plaster_beige"],
		"roof": ["laje", "roof_flat_concrete", "fibrocimento"], "layout": "hall", "hall_kind": "padaria",
		"back": ["bakery_kitchen", "restroom"], "door": ["glass", "metal"], "locked": 0.3, "zone": 2},
	"boteco": {"ext": ["reboco_rosa", "reboco_verde_agua", "reboco_amarelo", "tijolo_baiano"], "int": ["plaster_beige", "plaster_green"],
		"roof": ["laje", "fibrocimento", "zinco"], "layout": "hall", "hall_kind": "boteco", "back": ["bar_storage", "restroom"],
		"door": ["metal", "wood"], "locked": 0.3, "zone": 2},
	"estacao_metro": {"ext": ["concrete"], "int": ["plaster_white"], "roof": ["roof_flat_concrete"], "layout": "hall",
		"hall_kind": "estacao", "back": [], "door": ["glass"], "locked": 0.0, "zone": 4},
	"vagao_metro": {"ext": ["trem"], "int": ["trem"], "roof": ["trem_teto"], "layout": "hall", "hall_kind": "vagao", "back": [],
		"door": ["glass"], "locked": 0.0, "zone": 4},
	"church": {"ext": ["plaster_white", "brick_gray"], "int": ["plaster_white", "plaster_beige"], "roof": ["roof_shingle_gray", "roof_shingle_red"],
		"layout": "hall", "hall_kind": "church", "back": ["sacristy", "storage"], "door": ["wood"], "locked": 0.15, "zone": 4},
	"fire_station": {"ext": ["brick_red", "concrete"], "int": ["plaster_white", "concrete"], "roof": ["roof_flat_concrete", "roof_metal"],
		"layout": "bsp", "rooms": ["fire_bay", "fire_lockers", "dorm", "kitchen", "office", "restroom", "storage"],
		"min_room": 4, "max_area": 40, "door": ["metal", "white"], "locked": 0.3, "zone": 4},
	"office": {"ext": ["concrete", "brick_gray", "plaster_white"], "int": ["plaster_white"], "roof": ["roof_flat_concrete", "roof_tar"],
		"layout": "bsp", "rooms": ["office_open", "lobby", "office", "meeting", "office_open", "office", "restroom", "storage"],
		"min_room": 4, "max_area": 36, "door": ["glass", "white"], "locked": 0.4, "zone": 2},
	"motel": {"ext": ["plaster_beige", "siding_white", "brick_red"], "int": ["plaster_beige", "plaster_white"],
		"roof": ["roof_shingle_brown", "roof_tar"], "layout": "motel", "door": ["wood", "white"], "locked": 0.5, "zone": 2},
	"hospital": {"ext": ["plaster_white", "concrete"], "int": ["plaster_white", "plaster_green"], "roof": ["roof_flat_concrete"],
		"layout": "bsp", "rooms": ["lobby", "ward", "ward", "surgery", "cafeteria", "exam", "med_storage", "ward", "morgue", "lab",
		"office", "exam", "ward", "med_storage", "ward", "exam", "restroom", "restroom"], "depth": 5,
		"min_room": 4, "max_area": 44, "door": ["white", "glass"], "locked": 0.15, "zone": 4, "abandoned": true,
		"locked_rooms": ["med_storage"]},
	# v0.3
	"gun_store": {"ext": ["brick_gray", "concrete", "metal_shop"], "int": ["plaster_white", "concrete"],
		"roof": ["roof_flat_concrete", "roof_metal"], "layout": "hall", "hall_kind": "gun_store", "back": ["gun_storage", "office"],
		"door": ["metal", "glass"], "locked": 0.55, "zone": 2},
	"barracks": {"ext": ["concrete", "brick_gray"], "int": ["plaster_green", "plaster_white"], "roof": ["roof_metal", "roof_flat_concrete"],
		"layout": "bsp", "rooms": ["army_dorm", "army_dorm", "army_lockers", "mess", "army_dorm", "restroom", "army_office"],
		"min_room": 4, "max_area": 40, "door": ["metal", "white"], "locked": 0.2, "zone": 4},
	"armory": {"ext": ["concrete"], "int": ["concrete"], "roof": ["roof_flat_concrete"],
		"layout": "bsp", "rooms": ["armory_mil", "ammo_store", "army_office", "armory_mil"],
		"min_room": 4, "max_area": 36, "door": ["metal"], "locked": 0.6, "zone": 4, "locked_rooms": ["armory_mil", "ammo_store"]},
	"command": {"ext": ["concrete", "brick_gray"], "int": ["plaster_white", "plaster_green"], "roof": ["roof_flat_concrete"],
		"layout": "bsp", "rooms": ["army_office", "comms", "army_med", "meeting", "restroom", "army_office"],
		"min_room": 4, "max_area": 34, "door": ["metal", "glass"], "locked": 0.4, "zone": 4},
	"safehouse": {"ext": ["concrete", "brick_gray"], "int": ["plaster_white", "plaster_beige"], "roof": ["roof_flat_concrete"],
		"layout": "bsp", "rooms": ["lobby", "safe_armory", "safe_medical", "safe_pantry", "safe_dorm", "safe_workshop", "safe_dorm",
		"restroom", "safe_pantry"], "min_room": 4, "max_area": 40, "door": ["metal", "white"], "locked": 0.0, "zone": 4},
	"depot": {"ext": ["metal_shop", "concrete"], "int": ["concrete"], "roof": ["roof_metal"],
		"layout": "hall", "hall_kind": "depot", "back": ["safe_armory", "safe_medical"], "door": ["metal"], "locked": 0.0, "zone": 3},
	# v0.5: tall buildings downtown (their upper floors come from levels.json)
	"tower_office": {"ext": ["concrete", "brick_gray"], "int": ["plaster_white"], "roof": ["roof_flat_concrete", "roof_tar"],
		"layout": "bsp", "rooms": ["lobby", "office_open", "office", "meeting", "office", "storage", "restroom"],
		"min_room": 4, "max_area": 38, "door": ["glass", "white"], "locked": 0.35, "zone": 2},
	"tower_apartments": {"ext": ["brick_gray", "concrete", "brick_red"], "int": ["plaster_white", "plaster_beige"],
		"roof": ["roof_flat_concrete", "roof_tar"], "layout": "apartments", "door": ["white", "wood"], "locked": 0.55, "zone": 1},
}

## Building types placed by [SectorGen] beyond the starting town.
const SECTOR_TYPES := ["house", "apartments", "supermarket", "pharmacy", "restaurant", "gas_station", "police", "clinic",
	"school", "mechanic", "warehouse", "barn", "bakery", "hardware", "clothing", "bar", "church", "fire_station", "office",
	"motel", "hospital", "gun_store", "barracks", "armory", "command", "safehouse", "depot", "tower_office", "tower_apartments"]

var world: MapCanvas
var rng: RandomNumberGenerator
var _next_bid := 1
## Exterior wall materials used instead of a type's own for the types in
## [constant FACADE_TYPES]; empty (the default) keeps every type's own.
## Set by [BrGen] for the sectors of a Brazilian region.
var facade_pool: Array = []
## Street types whose facades follow [member facade_pool].
const FACADE_TYPES := ["pharmacy", "clothing", "supermarket", "restaurant", "apartments", "house", "church", "bakery",
	"bar", "gun_store", "hardware", "tower_apartments"]


func _init(w: MapCanvas, r: RandomNumberGenerator) -> void:
	world = w
	rng = r
	_next_bid = w.buildings.size() + 1


func _pick(arr: Array) -> Variant:
	return arr[rng.randi() % arr.size()]


## Weighted floor pick from a ROOMS "floor" list [name, variants, name, variants...].
func _room_floor(spec: Array) -> String:
	var names: Array = []
	for i in range(0, spec.size(), 2):
		names.append([spec[i], int(spec[i + 1])])
	var choice: Array = _pick(names)
	return "%s_%d" % [choice[0], rng.randi() % int(choice[1])]


## Builds a building of [param btype] inside [param r]. [param door_side] is the
## side facing the street ("n", "s", "e", "w"). Returns the building id.
func build(btype: String, r: Rect2i, door_side: String) -> int:
	var t: Dictionary = TYPES[btype]
	var bid := _next_bid
	_next_bid += 1
	var ext: String = _pick(facade_pool if not facade_pool.is_empty() and btype in FACADE_TYPES else t["ext"])
	var inn: String = _pick(t["int"])
	var roof_name: String = _pick(t["roof"])
	var door_style: String = _pick(t["door"])
	world.buildings.append({"id": bid, "type": btype, "rect": [r.position.x, r.position.y, r.size.x, r.size.y],
		"alarm": rng.randf() < 0.12, "alarm_done": false, "ext": ext, "int": inn, "roof": roof_name})
	# Footprint: floors, building id, roof, zone.
	var rid := world.roof_id(roof_name)
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var i := world.idx(x, y)
			world.building[i] = bid
			world.roof[i] = rid
			world.zone[i] = int(t.get("zone", 1))
	_shell(r, ext, inn)
	match str(t["layout"]):
		"bsp":
			_layout_bsp(bid, r, t, inn, ext, door_side, door_style)
		"hall":
			_layout_hall(bid, r, t, inn, ext, door_side, door_style)
		"apartments":
			_layout_apartments(bid, r, t, inn, ext, door_side, door_style)
		"motel":
			_layout_motel(bid, r, t, inn, ext, door_side, door_style)
	if bool(t.get("abandoned", false)):
		_abandon(r)
	_add_levels(bid, btype, r)
	return bid


# --- Floors and basements ---------------------------------------------------

## Extra things on a laje ([prop, loot, solid, chance]); a water tank and a
## clothesline are always there.
const LAJE_PROPS := [["antena_parabolica", "", true, 0.5], ["plant_pot", "", true, 0.6], ["cadeira_plastico", "", true, 0.6],
	["mesa_plastico", "", true, 0.35], ["isopor", "favela_laje", true, 0.5], ["tijolos_pilha", "", true, 0.3],
	["caixa_dagua_suporte", "", true, 0.25]]

## Plans the upper floors and basement of a new [param btype] building from
## levels.json and, when it has any, carves a stair hall and places the
## stairs. Uses its own RNG (seeded by position) so the rest of the
## generation does not shift.
func _add_levels(bid: int, btype: String, r: Rect2i) -> void:
	var lt: Dictionary = (Data.levels.get("types", {}) as Dictionary).get(btype, {})
	if r.get_area() < int(lt.get("min_area", 0)):
		return
	var lrng := RandomNumberGenerator.new()
	lrng.seed = hash(Vector3i(r.position.x, r.position.y, int(rng.seed & 0x7FFFFFFF)))
	var plan := Levels.plan(btype, lrng)
	if int(plan["floors"]) <= 0 and not bool(plan["basement"]):
		return
	var spot := _stair_spot(r, lrng)
	if spot.x < 0:
		return
	var b: Dictionary = world.buildings[bid - 1]
	b["floors"] = int(plan["floors"])
	b["basement"] = bool(plan["basement"])
	b["stair"] = [spot.x - r.position.x, spot.y - r.position.y]
	# The top floor is an open rooftop terrace (laje), not a storey.
	if int(plan["floors"]) > 0 and str(lt.get("top_layout", "")) == "laje":
		b["laje"] = true
	_stair_hall(spot, 0, int(plan["floors"]), bool(plan["basement"]))


## Top-left tile of the best stair block in [param r] (see [method
## _stair_hall]), or (-1, -1) when the building is too small.
func _stair_spot(r: Rect2i, lrng: RandomNumberGenerator) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score := INF
	var c := Vector2(r.get_center())
	for y in range(r.position.y + 1, r.end.y - 3):
		for x in range(r.position.x + 1, r.end.x - 2):
			var hall := Levels.hall_rect(Vector2i(x, y))
			var score := 0.0
			for yy in range(hall.position.y, hall.end.y):
				for xx in range(hall.position.x, hall.end.x):
					score += 10.0 * (world.obj_at.get(world.idx(xx, yy), []) as Array).size()
					if xx > hall.position.x and world.has_edge(WorldData.Side.W, xx, yy):
						score += 4.0
					if yy > hall.position.y and world.has_edge(WorldData.Side.N, xx, yy):
						score += 4.0
			score += Vector2(x, y).distance_to(c) * 0.3 + lrng.randf() * 0.5
			if score < best_score:
				best_score = score
				best = Vector2i(x, y)
	return best


## Clears the stair hall at [param spot] (furniture and inner walls) and puts
## the stairs of level [param level] in it (see [method Levels.stairs_on]).
func _stair_hall(spot: Vector2i, level: int, floors: int, basement: bool) -> void:
	var hall := Levels.hall_rect(spot)
	var gone := {}
	for yy in range(hall.position.y, hall.end.y):
		for xx in range(hall.position.x, hall.end.x):
			for o: Dictionary in world.objects_at(xx, yy):
				gone[int(o["oid"])] = true
			if xx > hall.position.x:
				world.set_edge(WorldData.Side.W, xx, yy, "")
			if yy > hall.position.y:
				world.set_edge(WorldData.Side.N, xx, yy, "")
	for oid: int in gone:
		world.remove_object(oid)
	var st := Levels.stairs_on(level, floors, basement)
	if int(st["up"]) >= 0:
		place_prop("stairs_up", spot.x + int(st["up"]), spot.y, 0)
	if int(st["down"]) >= 0:
		place_prop("stairs_down", spot.x + int(st["down"]), spot.y, 0)


## Builds level [param level] (1 and up, or -1 for the basement) of the
## building described by [param ground] (its building record) inside
## [param r], a rect of the same size in the pocket area. The level gets its
## own building record (same type, "level" and "base" set) and the stairs at
## the same place as on the ground floor. Returns its building id.
func build_level(ground: Dictionary, level: int, r: Rect2i, base_bid: int) -> int:
	var btype := str(ground["type"])
	var lt: Dictionary = (Data.levels.get("types", {}) as Dictionary).get(btype, {})
	var t: Dictionary = TYPES.get(btype, TYPES["house"])
	var spec: Dictionary = lt.get("basement" if level < 0 else "upper", {})
	var layout := "bsp"
	if level > 0 and lt.has("upper_layout"):
		layout = str(lt["upper_layout"])
	var lay := t.duplicate()
	if not spec.is_empty():
		for k in spec.keys():
			lay[k] = spec[k]
	var ext := str(ground.get("ext", (t["ext"] as Array)[0]))
	var inn := str(ground.get("int", (t["int"] as Array)[0]))
	if level < 0:
		inn = "concrete"
	var laje := level > 0 and level == int(ground.get("floors", 0)) and bool(ground.get("laje", false))
	var bid := _next_bid
	_next_bid += 1
	world.buildings.append({"id": bid, "type": btype, "rect": [r.position.x, r.position.y, r.size.x, r.size.y],
		"alarm": false, "alarm_done": true, "level": level, "base": base_bid, "ext": ext, "int": inn, "laje": laje,
		"floors": int(ground.get("floors", 0)), "basement": bool(ground.get("basement", false)),
		"stair": (ground.get("stair", [1, 1]) as Array).duplicate()})
	# A laje is open to the sky: no roof, so the game treats it as outdoors.
	var rid := 0 if laje else world.roof_id(str(ground.get("roof", "roof_flat_concrete")))
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var i := world.idx(x, y)
			world.building[i] = bid
			world.roof[i] = rid
			world.zone[i] = int(t.get("zone", 1))
	var st0: Array = ground.get("stair", [1, 1])
	if laje:
		_layout_laje(r, Levels.hall_rect(r.position + Vector2i(int(st0[0]), int(st0[1]))))
	else:
		_shell(r, ext, inn)
		var door_style: String = _pick(t["door"])
		match layout:
			"apartments":
				_layout_apartments(bid, r, lay, inn, ext, "", door_style)
			_:
				_layout_bsp(bid, r, lay, inn, ext, "", door_style)
	if level < 0:
		_seal_windows(r, ext, inn)
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				if world.floor_name_at(x, y).begins_with("carpet") or world.floor_name_at(x, y).begins_with("wood"):
					world.set_floor(x, y, "concrete_%d" % (rng.randi() % 2))
	var st: Array = ground.get("stair", [1, 1])
	_stair_hall(r.position + Vector2i(int(st[0]), int(st[1])), level, int(ground.get("floors", 0)), bool(ground.get("basement", false)))
	return bid


## Rooftop terrace (laje) over [param r]: rough concrete, an iron railing
## all round, and what people keep up there (a water tank, a clothesline,
## a satellite dish, plants, plastic chairs, an icebox), kept out of the
## stair hall [param hall].
func _layout_laje(r: Rect2i, hall: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			world.set_floor(x, y, "contrapiso_%d" % (rng.randi() % 2))
	for x in range(r.position.x, r.end.x):
		world.set_edge(WorldData.Side.N, x, r.position.y, "grade_ferro", WorldData.Kind.FENCE)
		world.set_edge(WorldData.Side.N, x, r.end.y, "grade_ferro", WorldData.Kind.FENCE)
	for y in range(r.position.y, r.end.y):
		world.set_edge(WorldData.Side.W, r.position.x, y, "grade_ferro", WorldData.Kind.FENCE)
		world.set_edge(WorldData.Side.W, r.end.x, y, "grade_ferro", WorldData.Kind.FENCE)
	var want: Array = [["caixa_dagua", "", true], ["varal", "", false]]
	for p: Array in LAJE_PROPS:
		if rng.randf() < float(p[3]):
			want.append(p)
	for p: Array in want:
		for t in 12:
			var x := rng.randi_range(r.position.x, r.end.x - 1)
			var y := rng.randi_range(r.position.y, r.end.y - 1)
			var f := foot(str(p[0]), 0)
			var ok := true
			for yy in range(y, y + f.y):
				for xx in range(x, x + f.x):
					if not r.has_point(Vector2i(xx, yy)) or hall.has_point(Vector2i(xx, yy)) \
							or not (world.obj_at.get(world.idx(xx, yy), []) as Array).is_empty():
						ok = false
			if ok:
				place_prop(str(p[0]), x, y, 0, str(p[1]), bool(p[2]))
				break


## Turns every window of the perimeter of [param r] back into wall (basements).
func _seal_windows(r: Rect2i, ext: String, inn: String) -> void:
	for x in range(r.position.x, r.end.x):
		for e: Array in [[x, r.position.y, inn], [x, r.end.y, ext]]:
			if world.edge_kind(WorldData.Side.N, int(e[0]), int(e[1])) == WorldData.Kind.WINDOW:
				world.set_edge(WorldData.Side.N, int(e[0]), int(e[1]), str(e[2]))
	for y in range(r.position.y, r.end.y):
		for e2: Array in [[r.position.x, y, inn], [r.end.x, y, ext]]:
			if world.edge_kind(WorldData.Side.W, int(e2[0]), int(e2[1])) == WorldData.Kind.WINDOW:
				world.set_edge(WorldData.Side.W, int(e2[0]), int(e2[1]), str(e2[2]))


# --- Shell -----------------------------------------------------------------

## Perimeter walls. North/west perimeter edges show their interior face to the
## camera, south/east edges their exterior face (see asset contract §1).
func _shell(r: Rect2i, ext: String, inn: String) -> void:
	for x in range(r.position.x, r.end.x):
		world.set_edge(WorldData.Side.N, x, r.position.y, inn)
		world.set_edge(WorldData.Side.N, x, r.end.y, ext)
	for y in range(r.position.y, r.end.y):
		world.set_edge(WorldData.Side.W, r.position.x, y, inn)
		world.set_edge(WorldData.Side.W, r.end.x, y, ext)


## Adds windows along the perimeter, skipping door edges and corners.
func _windows(r: Rect2i, ext: String, inn: String, spacing: int) -> void:
	for x in range(r.position.x + 1, r.end.x - 1):
		if (x - r.position.x) % spacing == 1:
			if world.edge_kind(WorldData.Side.N, x, r.end.y) == WorldData.Kind.WALL and _no_partition_at(WorldData.Side.N, x, r.end.y):
				world.add_window(WorldData.Side.N, x, r.end.y, ext)
			if world.edge_kind(WorldData.Side.N, x, r.position.y) == WorldData.Kind.WALL and _no_partition_at(WorldData.Side.N, x, r.position.y):
				world.add_window(WorldData.Side.N, x, r.position.y, inn)
	for y in range(r.position.y + 1, r.end.y - 1):
		if (y - r.position.y) % spacing == 1:
			if world.edge_kind(WorldData.Side.W, r.end.x, y) == WorldData.Kind.WALL and _no_partition_at(WorldData.Side.W, r.end.x, y):
				world.add_window(WorldData.Side.W, r.end.x, y, ext)
			if world.edge_kind(WorldData.Side.W, r.position.x, y) == WorldData.Kind.WALL and _no_partition_at(WorldData.Side.W, r.position.x, y):
				world.add_window(WorldData.Side.W, r.position.x, y, inn)


## True if no interior partition touches either end of this perimeter edge.
func _no_partition_at(side: int, x: int, y: int) -> bool:
	if side == WorldData.Side.N:
		# Partitions are W edges at x or x+1 touching row y-1 or y.
		for yy in [y - 1, y]:
			for xx in [x, x + 1]:
				if world.in_bounds(xx, yy) and world.has_edge(WorldData.Side.W, xx, yy) and world.building_at(xx, yy) != 0 and world.building_at(xx - 1, yy) != 0:
					return false
	else:
		for xx in [x - 1, x]:
			for yy in [y, y + 1]:
				if world.in_bounds(xx, yy) and world.has_edge(WorldData.Side.N, xx, yy) and world.building_at(xx, yy) != 0 and world.building_at(xx, yy - 1) != 0:
					return false
	return true


## Places the exterior door on [param side] of rect [param r] near [param along] (0-1).
func _exterior_door(r: Rect2i, side: String, along: float, ext: String, inn: String, style: String, locked: bool) -> Vector3i:
	var e := Vector3i.ZERO
	match side:
		"s":
			var x := clampi(r.position.x + int(r.size.x * along), r.position.x + 1, r.end.x - 2)
			e = Vector3i(x, r.end.y, WorldData.Side.N)
			world.add_door(WorldData.Side.N, x, r.end.y, ext, style, locked)
		"n":
			var x2 := clampi(r.position.x + int(r.size.x * along), r.position.x + 1, r.end.x - 2)
			e = Vector3i(x2, r.position.y, WorldData.Side.N)
			world.add_door(WorldData.Side.N, x2, r.position.y, inn, style, locked)
		"e":
			var y := clampi(r.position.y + int(r.size.y * along), r.position.y + 1, r.end.y - 2)
			e = Vector3i(r.end.x, y, WorldData.Side.W)
			world.add_door(WorldData.Side.W, r.end.x, y, ext, style, locked)
		"w":
			var y2 := clampi(r.position.y + int(r.size.y * along), r.position.y + 1, r.end.y - 2)
			e = Vector3i(r.position.x, y2, WorldData.Side.W)
			world.add_door(WorldData.Side.W, r.position.x, y2, inn, style, locked)
	return e


# --- BSP layout ------------------------------------------------------------

func _bsp(r: Rect2i, min_size: int, max_area: int, depth: int, rooms: Array, splits: Array) -> void:
	var can_v := r.size.x >= min_size * 2
	var can_h := r.size.y >= min_size * 2
	if depth <= 0 or r.size.x * r.size.y <= max_area or (not can_v and not can_h):
		rooms.append(r)
		return
	var vertical := can_v and (not can_h or r.size.x > r.size.y or (r.size.x == r.size.y and rng.randf() < 0.5))
	if vertical:
		var sx := rng.randi_range(r.position.x + min_size, r.end.x - min_size)
		splits.append({"side": WorldData.Side.W, "at": sx, "from": r.position.y, "to": r.end.y})
		_bsp(Rect2i(r.position.x, r.position.y, sx - r.position.x, r.size.y), min_size, max_area, depth - 1, rooms, splits)
		_bsp(Rect2i(sx, r.position.y, r.end.x - sx, r.size.y), min_size, max_area, depth - 1, rooms, splits)
	else:
		var sy := rng.randi_range(r.position.y + min_size, r.end.y - min_size)
		splits.append({"side": WorldData.Side.N, "at": sy, "from": r.position.x, "to": r.end.x})
		_bsp(Rect2i(r.position.x, r.position.y, r.size.x, sy - r.position.y), min_size, max_area, depth - 1, rooms, splits)
		_bsp(Rect2i(r.position.x, sy, r.size.x, r.end.y - sy), min_size, max_area, depth - 1, rooms, splits)


func _apply_splits(splits: Array, inn: String, door_style: String) -> void:
	# Walls first, then one door per split (BSP guarantees connectivity).
	for s in splits:
		for t in range(int(s["from"]), int(s["to"])):
			if int(s["side"]) == WorldData.Side.W:
				world.set_edge(WorldData.Side.W, int(s["at"]), t, inn)
			else:
				world.set_edge(WorldData.Side.N, t, int(s["at"]), inn)
	for s in splits:
		var lo := int(s["from"]) + 1
		var hi := int(s["to"]) - 2
		if hi < lo:
			hi = lo
		var t2 := rng.randi_range(lo, hi)
		# Avoid placing a door where another partition meets this wall.
		for attempt in 6:
			if _door_spot_clear(int(s["side"]), int(s["at"]), t2):
				break
			t2 = rng.randi_range(lo, hi)
		if rng.randf() < 0.25:
			if int(s["side"]) == WorldData.Side.W:
				world.set_edge(WorldData.Side.W, int(s["at"]), t2, inn, WorldData.Kind.DOORWAY)
			else:
				world.set_edge(WorldData.Side.N, t2, int(s["at"]), inn, WorldData.Kind.DOORWAY)
		else:
			if int(s["side"]) == WorldData.Side.W:
				world.add_door(WorldData.Side.W, int(s["at"]), t2, inn, door_style if door_style != "glass" else "white", false, 40.0)
			else:
				world.add_door(WorldData.Side.N, t2, int(s["at"]), inn, door_style if door_style != "glass" else "white", false, 40.0)


func _door_spot_clear(side: int, at: int, t: int) -> bool:
	if side == WorldData.Side.W:
		# W edge (at, t): perpendicular N edges at rows t and t+1 touching x = at-1 / at.
		return not (world.has_edge(WorldData.Side.N, at - 1, t) or world.has_edge(WorldData.Side.N, at, t)
			or world.has_edge(WorldData.Side.N, at - 1, t + 1) or world.has_edge(WorldData.Side.N, at, t + 1))
	return not (world.has_edge(WorldData.Side.W, t, at - 1) or world.has_edge(WorldData.Side.W, t, at)
		or world.has_edge(WorldData.Side.W, t + 1, at - 1) or world.has_edge(WorldData.Side.W, t + 1, at))


func _layout_bsp(bid: int, r: Rect2i, t: Dictionary, inn: String, ext: String, door_side: String, door_style: String) -> void:
	var rooms: Array = []
	var splits: Array = []
	_bsp(r, int(t.get("min_room", 3)), int(t.get("max_area", 26)), int(t.get("depth", 4)), rooms, splits)
	_apply_splits(splits, inn, door_style)
	# Room types by area: largest first; smallest gets the last type if it is a bathroom/restroom.
	rooms.sort_custom(func(a: Rect2i, b: Rect2i): return a.get_area() > b.get_area())
	var types: Array = t["rooms"]
	var assigned: Array = []
	for i in rooms.size():
		assigned.append(types[mini(i, types.size() - 1)] if i < types.size() else types[types.size() - 1])
	var wet: String = t.get("wet", "bathroom" if "bathroom" in types else "restroom")
	if rooms.size() >= 3 and wet in types:
		var cur := assigned.find(wet)
		if cur != -1 and cur != rooms.size() - 1:
			assigned[cur] = assigned[rooms.size() - 1]
			assigned[rooms.size() - 1] = wet
	var locked := rng.randf() < float(t.get("locked", 0.3))
	if door_side == "":
		# A level above or below the street: no doors out, only the stairs.
		_windows(r, ext, inn, 3)
		for j in rooms.size():
			_furnish(rooms[j], assigned[j])
		return
	# Exterior door into the largest room that touches the street side.
	var front_room: Rect2i = rooms[0]
	for rr in rooms:
		if _touches_side(rr, r, door_side):
			front_room = rr
			break
	var along := 0.5
	if door_side in ["s", "n"]:
		along = (float(front_room.position.x - r.position.x) + front_room.size.x * 0.5) / r.size.x
	else:
		along = (float(front_room.position.y - r.position.y) + front_room.size.y * 0.5) / r.size.y
	_exterior_door(r, door_side, along, ext, inn, door_style, locked)
	# Back door on the opposite side for houses.
	if rng.randf() < float(t.get("back_door", 0.6)):
		var opp := {"s": "n", "n": "s", "e": "w", "w": "e"}[door_side] as String
		var back_room: Rect2i = rooms[rooms.size() - 1]
		for rr in rooms:
			if _touches_side(rr, r, opp):
				back_room = rr
				break
		var al2 := 0.5
		if opp in ["s", "n"]:
			al2 = (float(back_room.position.x - r.position.x) + back_room.size.x * 0.5) / r.size.x
		else:
			al2 = (float(back_room.position.y - r.position.y) + back_room.size.y * 0.5) / r.size.y
		_exterior_door(r, opp, al2, ext, inn, door_style if door_style != "glass" else "metal", locked)
	_windows(r, ext, inn, 3)
	var locked_rooms: Array = t.get("locked_rooms", [])
	for i in rooms.size():
		var room_type: String = assigned[i]
		if room_type in locked_rooms:
			_lock_room_doors(rooms[i])
		_furnish(rooms[i], room_type)


func _touches_side(room: Rect2i, r: Rect2i, side: String) -> bool:
	match side:
		"s": return room.end.y == r.end.y
		"n": return room.position.y == r.position.y
		"e": return room.end.x == r.end.x
		"w": return room.position.x == r.position.x
	return false


func _lock_room_doors(room: Rect2i) -> void:
	for e in _room_door_edges(room):
		var k := world.edge_key(e.z, e.x, e.y)
		if world.doors.has(k):
			world.doors[k]["locked"] = true
			world.doors[k]["hp"] = 90.0
			world.doors[k]["max_hp"] = 90.0
			world.doors[k]["style"] = "metal"


## Door/doorway edges on a room's boundary as Vector3i(x, y, side).
func _room_door_edges(room: Rect2i) -> Array:
	var out: Array = []
	for x in range(room.position.x, room.end.x):
		for y in [room.position.y, room.end.y]:
			var k := world.edge_kind(WorldData.Side.N, x, y)
			if world.has_edge(WorldData.Side.N, x, y) and (k == WorldData.Kind.DOOR or k == WorldData.Kind.DOORWAY):
				out.append(Vector3i(x, y, WorldData.Side.N))
	for y in range(room.position.y, room.end.y):
		for x in [room.position.x, room.end.x]:
			var k2 := world.edge_kind(WorldData.Side.W, x, y)
			if world.has_edge(WorldData.Side.W, x, y) and (k2 == WorldData.Kind.DOOR or k2 == WorldData.Kind.DOORWAY):
				out.append(Vector3i(x, y, WorldData.Side.W))
	return out


## Cells inside the room adjacent to its doors (must stay free).
func _door_cells(room: Rect2i) -> Array:
	var cells: Array = []
	for e in _room_door_edges(room):
		var a := Vector2i(e.x, e.y)
		var b := Vector2i(e.x, e.y - 1) if e.z == WorldData.Side.N else Vector2i(e.x - 1, e.y)
		for c in [a, b]:
			if room.has_point(c):
				cells.append(c)
	return cells


# --- Furniture -------------------------------------------------------------

## Footprint for [param prop] in rotation [param rot].
func foot(prop: String, rot: int) -> Vector2i:
	var f: Array = PROP_FOOT.get(prop, [1, 1])
	if rot % 2 == 1:
		return Vector2i(f[1], f[0])
	return Vector2i(f[0], f[1])


## Places a prop object (with container/loot when the prop stores items).
func place_prop(prop: String, x: int, y: int, rot: int, loot: String = "", solid: bool = true) -> int:
	var f := foot(prop, rot)
	var def := {"type": prop, "x": x, "y": y, "rot": rot, "fw": f.x, "fh": f.y, "solid": solid}
	if CONTAINERS.has(prop):
		var c: Dictionary = CONTAINERS[prop]
		def["cont"] = {"loot": loot, "gen": loot == "", "items": [], "cap": float(c["cap"]), "cold": bool(c.get("cold", false))}
	if prop in WATER_SOURCES:
		def["water"] = 20.0 if prop == "toilet" else (200.0 if prop == "bathtub" else 0.0)
	return world.add_object(def)


## True when every tile of the [param w]x[param h] block at [param x],[param y]
## is inside the world, outside buildings and roads, dry and empty.
func area_free(x: int, y: int, w: int, h: int) -> bool:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			if not world.in_bounds(xx, yy):
				return false
			var i := world.idx(xx, yy)
			if world.building[i] != 0 or world.solid[i] != 0 or world.zone[i] == WorldData.Zone.ROAD \
					or world.is_water(xx, yy) or not (world.obj_at.get(i, []) as Array).is_empty():
				return false
	return true


## Places a natural rock at [param x],[param y]: a 2x2 boulder on about one tile
## in three (picked by position, so no extra random draws) when there is room,
## otherwise a small rock.
func place_rock(x: int, y: int) -> int:
	if posmod(x * 7 + y * 13, 3) == 0 and area_free(x, y, 2, 2):
		return place_prop("boulder", x, y, 0)
	return place_prop("rock", x, y, 0)


func _cell_free(c: Vector2i, room: Rect2i, blocked: Dictionary) -> bool:
	return room.has_point(c) and not blocked.has(c) and world.solid[world.idx(c.x, c.y)] == 0


func _furnish(room: Rect2i, room_type: String) -> void:
	var spec: Dictionary = ROOMS.get(room_type, {})
	if spec.is_empty():
		return
	var fl := _room_floor(spec["floor"])
	world.fill_floor(room, fl)
	var blocked := {}
	var door_cells := _door_cells(room)
	for c in door_cells:
		blocked[c] = true
		# Keep the cell straight in front of the door free too.
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if room.has_point(c + d) and rng.randf() < 0.5:
				blocked[c + d] = true
	# Wall slots: north wall (rot 0), west (rot 1), east (rot 3), south (rot 2).
	var slots: Array = []
	for x in range(room.position.x, room.end.x):
		slots.append([Vector2i(x, room.position.y), 0])
	for y in range(room.position.y + 1, room.end.y):
		slots.append([Vector2i(room.position.x, y), 1])
	for y in range(room.position.y + 1, room.end.y):
		slots.append([Vector2i(room.end.x - 1, y), 3])
	for x in range(room.position.x + 1, room.end.x - 1):
		slots.append([Vector2i(x, room.end.y - 1), 2])
	var placed: Array = []
	for entry in spec["wall"]:
		var prop: String = entry[0]
		var loot: String = entry[1]
		var required: bool = entry[2]
		if not required and rng.randf() < 0.45:
			continue
		var order := range(slots.size())
		order.shuffle()
		# Prefer north/west walls (front faces the camera).
		order.sort_custom(func(a, b): return int(slots[a][1]) < int(slots[b][1]) if int(slots[a][1]) != int(slots[b][1]) else a < b)
		var start := rng.randi() % maxi(1, mini(order.size(), room.size.x))
		for k in order.size():
			var s: Array = slots[order[(k + start) % order.size()]]
			var cell: Vector2i = s[0]
			var rot: int = s[1]
			var f := foot(prop, rot)
			var origin := cell
			# Anchor multi-tile props so they extend into the room.
			if rot == 3:
				origin = Vector2i(cell.x - f.x + 1, cell.y)
			elif rot == 2:
				origin = Vector2i(cell.x, cell.y - f.y + 1)
			var ok := true
			for yy in range(origin.y, origin.y + f.y):
				for xx in range(origin.x, origin.x + f.x):
					if not _cell_free(Vector2i(xx, yy), room, blocked):
						ok = false
			if not ok:
				continue
			var oid := place_prop(prop, origin.x, origin.y, rot, loot)
			if not _room_connected(room, door_cells):
				world.remove_object(oid)
				continue
			placed.append(oid)
			break
	# Center furniture (table + chairs) or desk grids.
	if spec.has("center") and room.size.x >= 4 and room.size.y >= 4:
		var cx := room.position.x + room.size.x / 2
		var cy := room.position.y + room.size.y / 2
		if _cell_free(Vector2i(cx, cy), room, blocked):
			var oid2 := place_prop(spec["center"][0], cx, cy, 0)
			if not _room_connected(room, door_cells):
				world.remove_object(oid2)
			elif _cell_free(Vector2i(cx, cy + 1), room, blocked):
				var oid3 := place_prop(spec["center"][1], cx, cy + 1, 2)
				if not _room_connected(room, door_cells):
					world.remove_object(oid3)
	if spec.has("grid"):
		_furnish_grid(room, spec["grid"], blocked, door_cells)


func _furnish_grid(room: Rect2i, grid: Array, blocked: Dictionary, door_cells: Array) -> void:
	for y in range(room.position.y + 2, room.end.y - 1, 2):
		for x in range(room.position.x + 1, room.end.x - 1, 2):
			var c := Vector2i(x, y)
			if not _cell_free(c, room, blocked):
				continue
			var loot: String = str(grid[2]) if grid.size() > 2 else ("school_desk" if grid[0] == "school_desk" else "")
			var oid := place_prop(grid[0], x, y, 0, loot)
			if not _room_connected(room, door_cells):
				world.remove_object(oid)
			elif grid[1] == "chair" and _cell_free(Vector2i(x, y + 1), room, blocked) and y + 1 < room.end.y - 1:
				var oid2 := place_prop("chair", x, y + 1, 2, "", false)
				if not _room_connected(room, door_cells):
					world.remove_object(oid2)


## BFS inside the room: every door cell must reach every other door cell and
## at least half of the free cells must stay reachable.
func _room_connected(room: Rect2i, door_cells: Array) -> bool:
	var start := Vector2i(-1, -1)
	if door_cells.size() > 0:
		start = door_cells[0]
	else:
		for y in range(room.position.y, room.end.y):
			for x in range(room.position.x, room.end.x):
				if world.solid[world.idx(x, y)] == 0:
					start = Vector2i(x, y)
					break
			if start.x >= 0:
				break
	if start.x < 0:
		return false
	var seen := {start: true}
	var queue: Array = [start]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if not room.has_point(n) or seen.has(n):
				continue
			if world.solid[world.idx(n.x, n.y)] != 0:
				continue
			if not world.can_step(c.x, c.y, d.x, d.y):
				continue
			seen[n] = true
			queue.append(n)
	for dc in door_cells:
		if not seen.has(dc):
			return false
	var free := 0
	for y in range(room.position.y, room.end.y):
		for x in range(room.position.x, room.end.x):
			if world.solid[world.idx(x, y)] == 0:
				free += 1
	return seen.size() * 2 >= free


# --- Hall layout (shops, garages, warehouses) ------------------------------

func _layout_hall(bid: int, r: Rect2i, t: Dictionary, inn: String, ext: String, door_side: String, door_style: String) -> void:
	var back: Array = t.get("back", [])
	var hall := r
	var back_strip := Rect2i()
	var depth := 4 if r.size.y >= 12 else 3
	if back.size() > 0:
		# Back rooms along the side opposite the entrance (north if door is south).
		if door_side == "s":
			back_strip = Rect2i(r.position.x, r.position.y, r.size.x, depth)
			hall = Rect2i(r.position.x, r.position.y + depth, r.size.x, r.size.y - depth)
			for x in range(r.position.x, r.end.x):
				world.set_edge(WorldData.Side.N, x, hall.position.y, inn)
		else:
			back_strip = Rect2i(r.position.x, r.end.y - depth, r.size.x, depth)
			hall = Rect2i(r.position.x, r.position.y, r.size.x, r.size.y - depth)
			for x in range(r.position.x, r.end.x):
				world.set_edge(WorldData.Side.N, x, back_strip.position.y, inn)
		# Split the back strip into rooms.
		var widths: Array = []
		var remaining := back_strip.size.x
		for i in back.size():
			var wdt := remaining if i == back.size() - 1 else maxi(3, int(back_strip.size.x * (0.5 if i == 0 else 0.3)))
			wdt = mini(wdt, remaining - 3 * (back.size() - 1 - i))
			widths.append(wdt)
			remaining -= wdt
		var x0 := back_strip.position.x
		for i in back.size():
			var room := Rect2i(x0, back_strip.position.y, widths[i], back_strip.size.y)
			if i > 0:
				for y in range(room.position.y, room.end.y):
					world.set_edge(WorldData.Side.W, x0, y, inn)
			# Door from hall into this back room.
			var dx := room.position.x + room.size.x / 2
			var dy := hall.position.y if door_side == "s" else back_strip.position.y
			var dstyle := door_style if door_style != "glass" else "white"
			world.add_door(WorldData.Side.N, dx, dy, inn, dstyle, false, 40.0)
			_furnish(room, back[i])
			x0 += widths[i]
	var big_door := str(t.get("hall_kind", "")) in ["garage", "warehouse", "barn"]
	_exterior_door(r, door_side, 0.5, ext, inn, door_style, rng.randf() < float(t.get("locked", 0.2)))
	if big_door:
		# Wide opening (double door) next to the main door.
		_exterior_door(r, door_side, 0.5 + 1.0 / r.size.x, ext, inn, door_style, false)
	_windows(r, ext, inn, 2 if str(t.get("hall_kind", "")) in ["market", "pharmacy", "dining", "gas", "bakery", "clothing", "bar"] else 4)
	_furnish_hall(hall, str(t.get("hall_kind", "")), door_side)


func _furnish_hall(hall: Rect2i, kind: String, door_side: String) -> void:
	var front_y := hall.end.y - 1 if door_side == "s" else hall.position.y
	match kind:
		"market":
			world.fill_floor(hall, "tile_store_0")
			# Coolers on the back wall, aisles of shelves, checkouts near the entrance.
			var back_y := hall.position.y if door_side == "s" else hall.end.y - 1
			for x in range(hall.position.x + 1, hall.end.x - 1):
				if x % 4 == 0:
					continue
				place_prop("fridge_display", x, back_y, 0 if door_side == "s" else 2, "market_fridge")
			var tables := ["market_shelf_food", "market_shelf_drinks", "market_shelf_hygiene", "market_shelf_food"]
			var row := 0
			for y in range(hall.position.y + 3, hall.end.y - 4, 3):
				for x in range(hall.position.x + 2, hall.end.x - 2):
					if (x - hall.position.x) % 7 == 0:
						continue
					place_prop("shelf_store", x, y, 0, tables[row % tables.size()])
				row += 1
			for x in range(hall.position.x + 2, hall.end.x - 3, 4):
				place_prop("checkout_counter", x, hall.end.y - 3 if door_side == "s" else hall.position.y + 2, 0, "market_counter")
		"pharmacy":
			world.fill_floor(hall, "tile_store_0")
			for y in range(hall.position.y + 2, hall.end.y - 2, 3):
				for x in range(hall.position.x + 2, hall.end.x - 2):
					place_prop("shelf_store", x, y, 0, "pharmacy_shelf")
			place_prop("checkout_counter", hall.position.x + 1, front_y - (1 if door_side == "s" else -1), 1, "pharmacy_shelf")
		"dining":
			_furnish(hall, "dining")
		"gas":
			_furnish(hall, "gas_shop")
			place_prop("checkout_counter", hall.end.x - 2, hall.position.y + 1, 3, "gas_counter")
		"garage":
			_furnish(hall, "garage_bay")
			if hall.size.x >= 6 and hall.size.y >= 6:
				var lx := hall.position.x + hall.size.x / 2 - 1
				var ly := hall.position.y + 2
				if world.solid[world.idx(lx, ly)] == 0:
					place_prop("car_lift", lx, ly, 0, "", false)
		"warehouse":
			world.fill_floor(hall, "concrete_0")
			for y in range(hall.position.y + 2, hall.end.y - 2, 3):
				for x in range(hall.position.x + 2, hall.end.x - 2):
					if (x - hall.position.x) % 6 == 0:
						continue
					if rng.randf() < 0.75:
						place_prop("shelf_metal" if rng.randf() < 0.6 else "crate_wood", x, y, 0, "warehouse_shelf" if rng.randf() < 0.6 else "warehouse_crate")
		"barn":
			_furnish(hall, "barn")
		"bakery":
			world.fill_floor(hall, "tile_store_0")
			var back_b := hall.position.y if door_side == "s" else hall.end.y - 1
			for x in range(hall.position.x + 1, hall.end.x - 1):
				if (x - hall.position.x) % 3 != 0:
					place_prop("fridge_display", x, back_b, 0 if door_side == "s" else 2, "bakery_display")
			var cy := hall.position.y + hall.size.y / 2
			for x in range(hall.position.x + 2, hall.end.x - 3):
				place_prop("checkout_counter", x, cy, 0, "bakery_counter" if x % 2 == 0 else "bakery_shelf")
			for y in range(hall.position.y + 2, hall.end.y - 2):
				if (y - hall.position.y) % 2 == 0:
					place_prop("shelf_store", hall.end.x - 2, y, 3, "bakery_shelf")
		"padaria":
			_furnish_padaria(hall, door_side)
		"boteco":
			_furnish_boteco(hall, door_side)
		"estacao":
			_furnish_estacao(hall, door_side)
		"vagao":
			world.fill_floor(hall, "linoleum_0")
		"gun_store":
			world.fill_floor(hall, "tile_store_0")
			# Gun racks on the back wall, a counter of ammo and knives, shelves of ammo boxes.
			var back_g := hall.position.y if door_side == "s" else hall.end.y - 1
			for x in range(hall.position.x + 1, hall.end.x - 1):
				if (x - hall.position.x) % 3 != 0:
					place_prop("gun_rack", x, back_g, 0 if door_side == "s" else 2, "gun_store_rack")
			var cy_g := hall.position.y + hall.size.y / 2
			for x in range(hall.position.x + 2, hall.end.x - 3):
				place_prop("checkout_counter", x, cy_g, 0, "gun_store_counter" if x % 2 == 0 else "gun_store_ammo")
			for y in range(hall.position.y + 2, hall.end.y - 2):
				if (y - hall.position.y) % 2 == 0:
					place_prop("shelf_metal", hall.end.x - 2, y, 3, "gun_store_ammo")
		"depot":
			world.fill_floor(hall, "concrete_0")
			# Safe-zone supply depot: rows of shelves and crates with the best supplies.
			var tables := ["safezone_food", "safezone_materials", "safezone_gear", "safezone_tools", "safezone_food", "safezone_medical"]
			var row_d := 0
			for y in range(hall.position.y + 2, hall.end.y - 2, 3):
				for x in range(hall.position.x + 2, hall.end.x - 2):
					if (x - hall.position.x) % 6 == 0 or rng.randf() > 0.6:
						continue
					place_prop("shelf_metal" if rng.randf() < 0.6 else "supply_crate", x, y, 0, tables[row_d % tables.size()])
				row_d += 1
		"hardware":
			world.fill_floor(hall, "concrete_0")
			var row_h := 0
			for y in range(hall.position.y + 2, hall.end.y - 3, 3):
				for x in range(hall.position.x + 2, hall.end.x - 2):
					if (x - hall.position.x) % 6 == 0:
						continue
					place_prop("shelf_metal", x, y, 0, "hardware_tools" if row_h % 2 == 0 else "hardware_shelf")
				row_h += 1
			place_prop("checkout_counter", hall.position.x + 1, front_y - (1 if door_side == "s" else -1), 1, "hardware_counter")
		"clothing":
			world.fill_floor(hall, "wood_floor_%d" % (rng.randi() % 3))
			# Shelf runs of clothes, accessories and shoes, so even a one-row
			# store stocks all three.
			var stock := ["clothing_rack", "accessory_rack", "shoe_rack"]
			var stand := {"clothing_rack": "clothes_rack", "accessory_rack": "accessory_case", "shoe_rack": "shoe_shelf"}
			var row_c := 0
			for y in range(hall.position.y + 2, hall.end.y - 3, 3):
				for x in range(hall.position.x + 2, hall.end.x - 2):
					if (x - hall.position.x) % 5 == 0:
						continue
					var block := (x - hall.position.x) / 5
					var table: String = stock[(row_c + block) % stock.size()]
					place_prop(stand[table], x, y, 0, table)
				row_c += 1
			var back_c := hall.position.y if door_side == "s" else hall.end.y - 1
			# Back wall: clothes and shoes in turn.
			var back_i := 0
			for x in range(hall.position.x + 1, hall.end.x - 1, 3):
				if back_i % 2 == 1:
					place_prop("shoe_shelf", x, back_c, 0 if door_side == "s" else 2, "shoe_rack")
				else:
					place_prop("wardrobe", x, back_c, 0 if door_side == "s" else 2, "clothing_rack")
				back_i += 1
			place_prop("checkout_counter", hall.end.x - 2, front_y - (1 if door_side == "s" else -1), 3, "clothing_counter")
		"bar":
			world.fill_floor(hall, "wood_floor_%d" % (rng.randi() % 3))
			var back_r := hall.position.y if door_side == "s" else hall.end.y - 1
			var bar_y := back_r + (2 if door_side == "s" else -2)
			for x in range(hall.position.x + 1, hall.end.x - 1):
				if (x - hall.position.x) % 4 == 1:
					place_prop("fridge_display", x, back_r, 0 if door_side == "s" else 2, "bar_fridge")
				elif (x - hall.position.x) % 4 == 3:
					place_prop("shelf_store", x, back_r, 0 if door_side == "s" else 2, "bar_shelf")
			for x in range(hall.position.x + 1, hall.end.x - 2):
				place_prop("checkout_counter", x, bar_y, 0, "bar_counter")
			var tables := Rect2i(hall.position.x, mini(bar_y, hall.end.y - 1) + 1, hall.size.x, hall.end.y - bar_y - 1) if door_side == "s" else Rect2i(hall.position.x, hall.position.y, hall.size.x, bar_y - hall.position.y)
			if tables.size.y >= 4:
				_furnish_grid(tables, ["table_wood", "chair"], {}, _door_cells(tables))
		"church":
			world.fill_floor(hall, "wood_floor_%d" % (rng.randi() % 3))
			var altar_y := hall.position.y + 1 if door_side == "s" else hall.end.y - 2
			var mid := hall.position.x + hall.size.x / 2
			place_prop("table_wood", mid, altar_y, 0)
			place_prop("bookshelf", hall.position.x + 1, altar_y - (1 if door_side == "s" else -1), 0 if door_side == "s" else 2, "church_shelf")
			place_prop("plant_pot", hall.end.x - 2, altar_y, 0)
			var y_from := altar_y + 3 if door_side == "s" else hall.position.y + 1
			var y_to := hall.end.y - 2 if door_side == "s" else altar_y - 2
			for y in range(y_from, y_to, 2):
				for x in range(hall.position.x + 1, hall.end.x - 1):
					if absi(x - mid) <= 1:
						continue
					place_prop("bench", x, y, 0, "", true)


## Damage and decay for abandoned buildings: broken windows, open doors,
## blood stains and the bodies of staff and patients.
## Padaria: bread baskets and a drinks fridge on the back wall, a counter of
## glass bread displays and a heated case of salgados across the room, a
## till, and a couple of stools for coffee at the end of the counter.
func _furnish_padaria(hall: Rect2i, door_side: String) -> void:
	world.fill_floor(hall, "tile_store_0")
	var back := hall.position.y if door_side == "s" else hall.end.y - 1
	var back_rot := 0 if door_side == "s" else 2
	for x in range(hall.position.x + 1, hall.end.x - 1):
		var k := (x - hall.position.x) % 4
		if k == 0:
			continue
		if k == 3 and x == hall.end.x - 2:
			place_prop("geladeira_bebidas", x, back, back_rot, "boteco_geladeira")
		else:
			place_prop("cesto_paes", x, back, back_rot, "padaria_cesto")
	var cy := hall.position.y + hall.size.y / 2
	var loots := {"vitrine_paes": "padaria_vitrine", "estufa_salgados": "padaria_estufa", "balcao_padaria": "padaria_balcao"}
	var px := hall.position.x + 2
	var k2 := 0
	while px < hall.end.x - 3:
		var prop: String = ["vitrine_paes", "estufa_salgados", "balcao_padaria"][k2 % 3]
		if px + foot(prop, 0).x > hall.end.x - 3:
			prop = "estufa_salgados"
		place_prop(prop, px, cy, 0 if door_side == "s" else 2, str(loots[prop]))
		px += foot(prop, 0).x
		k2 += 1
	var sx := hall.end.x - 2
	for y in [cy - 1, cy + 1]:
		if world.in_bounds(sx, y) and world.solid[world.idx(sx, y)] == 0:
			place_prop("banqueta", sx, y, 0, "")


## Boteco: a bar counter with stools and bottle shelves behind it, drinks
## fridges, plastic tables in front, a pool table when there is room and
## crates of empties in a corner.
func _furnish_boteco(hall: Rect2i, door_side: String) -> void:
	for y in range(hall.position.y, hall.end.y):
		for x in range(hall.position.x, hall.end.x):
			world.set_floor(x, y, "piso_vermelhao_%d" % (rng.randi() % 2))
	var back := hall.position.y if door_side == "s" else hall.end.y - 1
	var back_rot := 0 if door_side == "s" else 2
	var step := 1 if door_side == "s" else -1
	# Keep the way in clear: the tile inside the door and the one behind it.
	var door := Vector2i(clampi(hall.position.x + int(hall.size.x * 0.5), hall.position.x + 1, hall.end.x - 2),
		hall.end.y - 1 if door_side == "s" else hall.position.y)
	var keep := [door, door - Vector2i(0, step)]
	var bx := hall.position.x + 1
	var shelf := false
	while bx < hall.end.x - 1:
		if shelf and bx + 1 < hall.end.x - 1:
			place_prop("prateleira_garrafas", bx, back, back_rot, "boteco_prateleira")
			bx += 2
		else:
			place_prop("geladeira_bebidas", bx, back, back_rot, "boteco_geladeira")
			bx += 1
		shelf = not shelf
	var counter_y := back + 2 * step
	var kx := hall.position.x + 1
	while kx + 1 < hall.end.x - 3:
		var a := Vector2i(kx, counter_y)
		var b := Vector2i(kx + 1, counter_y)
		if not hall.has_point(a) or not hall.has_point(b) or a in keep or b in keep:
			kx += 1
			continue
		place_prop("balcao_boteco", kx, counter_y, back_rot, "boteco_balcao")
		var st := Vector2i(kx, counter_y + step)
		if hall.has_point(st) and not st in keep and world.solid[world.idx(st.x, st.y)] == 0:
			place_prop("banqueta", st.x, st.y, back_rot, "")
		kx += 2
	var tables_y := counter_y + 3 * step
	for x in range(hall.position.x + 1, hall.end.x - 1, 2):
		var tp := Vector2i(x, tables_y)
		if hall.has_point(tp) and not tp in keep and world.solid[world.idx(x, tables_y)] == 0:
			place_prop("mesa_plastico" if rng.randf() < 0.7 else "mesa_plastico_vermelha", x, tables_y, 0, "")
	var pool_y := tables_y + 2 * step
	var p0 := Vector2i(hall.position.x + 2, pool_y)
	var p1 := Vector2i(hall.position.x + 3, pool_y)
	if hall.size.x >= 8 and hall.has_point(p0) and hall.has_point(p1) and not p0 in keep and not p1 in keep:
		place_prop("mesa_sinuca", p0.x, p0.y, 0, "")
	var cx := hall.end.x - 2
	var cy := hall.position.y + 1 if door_side == "n" else hall.end.y - 2
	if world.solid[world.idx(cx, cy)] == 0:
		place_prop("engradado_cerveja", cx, cy, 0, "boteco_engradado")
	if world.solid[world.idx(cx, back + step)] == 0:
		place_prop("barril_chope", cx, back + step, 0, "")


## Metro station hall: a ticket booth by the wall, a line of turnstiles
## across the hall (with gaps to walk through), benches and a bin.
func _furnish_estacao(hall: Rect2i, door_side: String) -> void:
	world.fill_floor(hall, "slab_light_0")
	place_prop("bilheteria", hall.position.x + 1, hall.position.y + 1, 0, "bilheteria_metro")
	var ty := hall.position.y + hall.size.y / 2
	for x in range(hall.position.x + 4, hall.end.x - 1):
		if (x - hall.position.x) % 2 == 0:
			place_prop("catraca", x, ty, 0, "")
	var by := hall.end.y - 2 if door_side == "n" else hall.position.y + 1
	place_prop("banco_estacao", hall.end.x - 4, by, 0 if door_side == "n" else 2, "")
	place_prop("lixeira_aramada", hall.end.x - 2, hall.position.y + 1, 0, "trash")


func _abandon(r: Rect2i) -> void:
	for k in world.windows.keys():
		var e := world.key_to_edge(k)
		if r.grow(1).has_point(Vector2i(e.x, e.y)) and rng.randf() < 0.45:
			world.windows[k]["state"] = "broken"
	for k in world.doors.keys():
		var e2 := world.key_to_edge(k)
		if r.grow(1).has_point(Vector2i(e2.x, e2.y)) and rng.randf() < 0.35:
			world.doors[k]["open"] = true
			world.doors[k]["locked"] = false
	for i in r.get_area() / 30:
		var x := rng.randi_range(r.position.x, r.end.x - 1)
		var y := rng.randi_range(r.position.y, r.end.y - 1)
		world.add_decal(x, y, "blood" if rng.randf() < 0.7 else "trail", rng.randi() % (6 if rng.randf() < 0.7 else 2))
	for i in rng.randi_range(2, 3 + r.get_area() / 200):
		var x2 := rng.randi_range(r.position.x + 1, r.end.x - 2)
		var y2 := rng.randi_range(r.position.y + 1, r.end.y - 2)
		if world.solid[world.idx(x2, y2)] != 0:
			continue
		world.corpses.append({"x": x2 + 0.5, "y": y2 + 0.5, "seed": rng.randi(), "outfit": ["doctor", "nurse", "", ""][rng.randi() % 4],
			"gore": rng.randf_range(0.3, 0.9), "dir": rng.randi() % 8, "t": -float(rng.randi_range(24, 240)),
			"cont": {"loot": "zombie_doctor" if rng.randf() < 0.4 else "zombie_pockets", "gen": false, "items": [], "cap": 10.0, "cold": false}})


# --- Motel -----------------------------------------------------------------

## A row of rooms, each with its own exterior door on [param door_side]
## ("n" or "s") and a small bathroom at the back; the office is the first unit.
func _layout_motel(bid: int, r: Rect2i, t: Dictionary, inn: String, ext: String, door_side: String, door_style: String) -> void:
	var front_s := door_side != "n"
	var unit_w := 5 if r.size.x % 5 <= r.size.x % 6 else 6
	var x0 := r.position.x
	var n := 0
	while x0 < r.end.x:
		var uw := mini(unit_w, r.end.x - x0)
		if r.end.x - (x0 + uw) < 4:
			uw = r.end.x - x0
		var unit := Rect2i(x0, r.position.y, uw, r.size.y)
		if x0 > r.position.x:
			for y in range(r.position.y, r.end.y):
				world.set_edge(WorldData.Side.W, x0, y, inn)
		var dx := x0 + uw / 2
		if front_s:
			world.add_door(WorldData.Side.N, dx, r.end.y, ext, door_style, n > 0 and rng.randf() < float(t.get("locked", 0.5)), 50.0)
		else:
			world.add_door(WorldData.Side.N, dx, r.position.y, inn, door_style, n > 0 and rng.randf() < float(t.get("locked", 0.5)), 50.0)
		if n == 0:
			_furnish(unit, "lobby")
		else:
			# Bathroom in the back-left corner.
			var by := r.position.y if front_s else r.end.y - 3
			var bath := Rect2i(x0, by, 3, 3)
			var wall_y := by + 3 if front_s else by
			for x in range(x0, x0 + 3):
				world.set_edge(WorldData.Side.N, x, wall_y, inn)
			for y in range(by, by + 3):
				world.set_edge(WorldData.Side.W, x0 + 3, y, inn)
			world.add_door(WorldData.Side.N, x0 + 1, wall_y, inn, "white", false, 30.0)
			_furnish(bath, "bathroom")
			var bed_r := Rect2i(x0, by + 3, uw, r.size.y - 3) if front_s else Rect2i(x0, r.position.y, uw, r.size.y - 3)
			_furnish(bed_r, "motel_room")
			world.fill_floor(Rect2i(x0 + 3, by, uw - 3, 3), world.floor_name_at(bed_r.position.x, bed_r.position.y))
		x0 += uw
		n += 1
	_windows(r, ext, inn, 3)


# --- Apartments ------------------------------------------------------------

func _layout_apartments(bid: int, r: Rect2i, t: Dictionary, inn: String, ext: String, door_side: String, door_style: String) -> void:
	# A 2-wide corridor across the middle, units on both sides.
	var cy := r.position.y + r.size.y / 2 - 1
	var corridor := Rect2i(r.position.x, cy, r.size.x, 2)
	world.fill_floor(corridor, "linoleum_0")
	for x in range(r.position.x, r.end.x):
		world.set_edge(WorldData.Side.N, x, cy, inn)
		world.set_edge(WorldData.Side.N, x, cy + 2, inn)
	var units: Array = []
	var unit_w := maxi(5, r.size.x / 2)
	for side in [0, 1]:
		var uy := r.position.y if side == 0 else cy + 2
		var uh := cy - r.position.y if side == 0 else r.end.y - (cy + 2)
		var x0 := r.position.x
		while x0 < r.end.x:
			var uw := mini(unit_w, r.end.x - x0)
			if r.end.x - (x0 + uw) < 4:
				uw = r.end.x - x0
			var unit := Rect2i(x0, uy, uw, uh)
			units.append([unit, side])
			if x0 > r.position.x:
				for y in range(uy, uy + uh):
					world.set_edge(WorldData.Side.W, x0, y, inn)
			x0 += uw
	for u in units:
		var unit: Rect2i = u[0]
		var rooms: Array = []
		var splits: Array = []
		_bsp(unit, 3, 18, 2, rooms, splits)
		_apply_splits(splits, inn, door_style)
		# Unit door into the corridor.
		var dx := unit.position.x + unit.size.x / 2
		var dy := cy if int(u[1]) == 0 else cy + 2
		world.add_door(WorldData.Side.N, dx, dy, inn, door_style, rng.randf() < float(t.get("locked", 0.5)), 50.0)
		rooms.sort_custom(func(a: Rect2i, b: Rect2i): return a.get_area() > b.get_area())
		var seq := ["living", "bedroom", "kitchen", "bathroom"]
		for i in rooms.size():
			var rt: String = seq[mini(i, seq.size() - 1)]
			if i == rooms.size() - 1 and rooms.size() >= 3:
				rt = "bathroom"
			_furnish(rooms[i], rt)
	# Entrance to the corridor from the street side and the far end
	# (none on the floors above, reached by the stairs).
	if door_side != "":
		_exterior_door(r, "w", float(cy - r.position.y + 1) / r.size.y, ext, inn, "glass", false)
		_exterior_door(r, "e", float(cy - r.position.y + 1) / r.size.y, ext, inn, "metal", true)
	_windows(r, ext, inn, 3)
