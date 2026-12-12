class_name GroundStyle
extends RefCounted
## Ground palettes per district, so every area of the endless map gets its
## own paving instead of the same concrete everywhere.
##
## A palette maps a ROLE (what the ground is for) to the floor families a
## district may use for it. Each generated area (a sector, or a single lot)
## picks one family per role with a hash of its key, so neighbouring
## downtown blocks can have a stone mosaic, granite slabs or red pavers.
##
## An option is [family, variants] or [family, variants, joint_period].
## With a joint period the [code]_jn/_jw/_jnw[/code] tiles of the family are
## laid on that grid, so saw-cut joints outline big slabs (2 or 4 tiles)
## instead of every 1 m tile. When a family has 3+ variants the last one
## (a crack, a stain, a missing sett) is rare.
##
## Roles:
## - "walk": sidewalks along urban roads
## - "plaza": the open ground of shop lots, squares and forecourts
## - "yard": service, industrial and military yards
## - "shoulder": road shoulders outside the city
## - "lawn": kept grass in parks, gardens and safe zones
##
## Usage:
## [codeblock]
## var style := GroundStyle.for_area("downtown", hash(Vector3i(k.x, k.y, seed)))
## world.set_floor(x, y, GroundStyle.tile(style["walk"], x, y, rng))
## [/codeblock]

## Chance of the last (worn) variant of a family with 3+ variants.
const RARE_CHANCE := 0.07

const PALETTES := {
	"downtown": {
		"walk": [["mosaic_wave", 3], ["slab_light", 3], ["pavers_gray", 3], ["sidewalk", 3, 2]],
		"plaza": [["mosaic_wave", 3], ["mosaic_diamond", 3], ["slab_light", 3], ["slab_dark", 3], ["pavers_red", 3],
			["cobble", 3], ["basket_brick", 3]],
		"yard": [["concrete", 4, 4], ["concrete_stained", 3, 4]],
		"shoulder": [["sidewalk", 3, 2]],
		"lawn": [["lawn", 3]],
	},
	"urban": {
		"walk": [["sidewalk", 3, 2], ["pavers_gray", 3], ["hex_pavers", 3], ["pavers_red", 3]],
		"plaza": [["pavers_gray", 3], ["pavers_red", 3], ["hex_pavers", 3], ["basket_brick", 3], ["sidewalk", 3, 2],
			["concrete", 4, 4], ["terracotta", 3], ["cobble", 3]],
		"yard": [["concrete", 4, 4], ["concrete_stained", 3, 4]],
		"shoulder": [["sidewalk", 3, 2]],
		"lawn": [["lawn", 3], ["grass", 4]],
	},
	"suburb": {
		"walk": [["sidewalk", 3, 2], ["hex_pavers", 3], ["pavers_gray", 3]],
		"plaza": [["hex_pavers", 3], ["terracotta", 3], ["pavers_red", 3], ["basket_brick", 3], ["sidewalk", 3, 2]],
		"yard": [["gravel", 2], ["concrete", 4, 4]],
		"shoulder": [["sidewalk", 3, 2]],
		"lawn": [["lawn", 3]],
	},
	"industrial": {
		"walk": [["concrete", 4, 4], ["concrete_stained", 3, 4], ["sidewalk", 3, 2]],
		"plaza": [["concrete_stained", 3, 4], ["concrete", 4, 4], ["hex_pavers", 3]],
		"yard": [["concrete_stained", 3, 4], ["concrete", 4, 4], ["gravel", 2]],
		"shoulder": [["concrete", 4, 4]],
		"lawn": [["grass_dry", 2]],
	},
	"hospital": {
		"walk": [["slab_light", 3], ["sidewalk", 3, 2]],
		"plaza": [["slab_light", 3], ["pavers_gray", 3], ["hex_pavers", 3]],
		"yard": [["concrete", 4, 4]],
		"shoulder": [["sidewalk", 3, 2]],
		"lawn": [["lawn", 3]],
	},
	"military": {
		"walk": [["concrete", 4, 4]],
		"plaza": [["concrete", 4, 4], ["slab_dark", 3]],
		"yard": [["concrete_stained", 3, 4], ["concrete", 4, 4]],
		"shoulder": [["gravel", 2], ["clay", 2]],
		"lawn": [["grass_dry", 2]],
	},
	"safezone": {
		"walk": [["pavers_gray", 3], ["sidewalk", 3, 2]],
		"plaza": [["hex_pavers", 3], ["slab_light", 3], ["pavers_red", 3]],
		"yard": [["concrete", 4, 4], ["pavers_gray", 3]],
		"shoulder": [["sidewalk", 3, 2]],
		"lawn": [["lawn", 3]],
	},
	"town": {
		"walk": [["sidewalk", 3, 2]],
		"plaza": [["pavers_red", 3], ["mosaic_wave", 3], ["hex_pavers", 3]],
		"yard": [["concrete", 4, 4]],
		"shoulder": [["sidewalk", 3, 2]],
		"lawn": [["lawn", 3]],
	},
	# Brazilian regions (see BrRegions): Portuguese-pavement sidewalks, rough
	# concrete and red brick pavers; the favela's alleys are poured concrete.
	"favela": {
		"walk": [["sidewalk", 3, 2], ["contrapiso", 2]],
		"plaza": [["contrapiso", 2], ["beco", 3]],
		"yard": [["contrapiso", 2], ["dirt", 2]],
		"shoulder": [["sidewalk", 3, 2]],
		"lawn": [["grass_dry", 2], ["dirt", 2]],
	},
	"comercio": {
		"walk": [["mosaic_wave", 3], ["sidewalk", 3, 2], ["pavers_red", 3]],
		"plaza": [["mosaic_wave", 3], ["pavers_red", 3], ["mosaic_diamond", 3], ["hex_pavers", 3]],
		"yard": [["concrete_stained", 3, 4], ["contrapiso", 2]],
		"shoulder": [["sidewalk", 3, 2]],
		"lawn": [["grass_dry", 2], ["lawn", 3]],
	},
	"orla": {
		"walk": [["mosaic_wave", 3], ["sidewalk", 3, 2]],
		"plaza": [["mosaic_wave", 3], ["mosaic_diamond", 3], ["slab_light", 3], ["pavers_red", 3]],
		"yard": [["concrete", 4, 4], ["sand", 1]],
		"shoulder": [["sidewalk", 3, 2]],
		"lawn": [["grass_dry", 2]],
	},
	"rural": {
		"walk": [["gravel", 2], ["clay", 2]],
		"plaza": [["gravel", 2], ["cobble", 3], ["concrete", 4, 4], ["clay", 2]],
		"yard": [["gravel", 2], ["clay", 2], ["dirt", 2], ["concrete", 4, 4]],
		"shoulder": [["gravel", 2], ["clay", 2], ["dirt", 2]],
		"lawn": [["grass", 4]],
	},
}

## Districts that share the "rural" palette.
const RURAL := ["country", "farm", "forest", "lake", "coast"]

## Floor-name prefixes of natural, diggable ground (farm plots, trees).
const SOFT := ["grass", "lawn", "dirt", "soil", "forest", "mud", "clay"]


## Districts of a bairro that share the "comercio" palette.
const BAIRRO_STREETS := ["metro", "feira", "carnaval"]


## The palette for [param district] (rural districts share one).
static func palette(district: String) -> Dictionary:
	if PALETTES.has(district):
		return PALETTES[district]
	if district in BAIRRO_STREETS:
		return PALETTES["comercio"]
	return PALETTES["rural"]


## One option per role for an area whose key hashes to [param h].
static func for_area(district: String, h: int) -> Dictionary:
	var pal := palette(district)
	var out := {}
	var salt := 0
	for role: String in pal.keys():
		out[role] = choose(district, role, h + salt * 7919)
		salt += 1
	return out


## Deterministic option for [param role] in [param district] from hash [param h].
static func choose(district: String, role: String, h: int) -> Array:
	var opts: Array = palette(district).get(role, PALETTES["rural"]["yard"])
	return opts[posmod(_mix(h), opts.size())]


## Floor name for one tile at (x, y) using [param opt]: a joint tile on the
## slab grid, otherwise a variant (the last of 3+ is rare).
static func tile(opt: Array, x: int, y: int, rng: RandomNumberGenerator) -> String:
	var fam := str(opt[0])
	var n := int(opt[1])
	var period := int(opt[2]) if opt.size() > 2 else 0
	if period > 0:
		var jn := posmod(y, period) == 0
		var jw := posmod(x, period) == 0
		if jn or jw:
			return "%s_j%s%s" % [fam, "n" if jn else "", "w" if jw else ""]
	if n >= 3:
		if rng.randf() < RARE_CHANCE:
			return "%s_%d" % [fam, n - 1]
		return "%s_%d" % [fam, rng.randi() % (n - 1)]
	return "%s_%d" % [fam, rng.randi() % maxi(n, 1)]


## Every floor name an option can produce (for validation and tests).
static func names_of(opt: Array) -> Array:
	var out: Array = []
	var fam := str(opt[0])
	for i in int(opt[1]):
		out.append("%s_%d" % [fam, i])
	if opt.size() > 2 and int(opt[2]) > 0:
		for j in ["n", "w", "nw"]:
			out.append("%s_j%s" % [fam, j])
	return out


## True for natural ground (grass, lawn, dirt, soil, forest floor, mud, clay).
static func is_soft(floor_name: String) -> bool:
	for p: String in SOFT:
		if floor_name.begins_with(p):
			return true
	return false


static func _mix(h: int) -> int:
	var v := h * 0x45d9f3b + 0x2545F491
	v = (v ^ (v >> 15)) * 0x2c1b3c6d
	return (v ^ (v >> 13)) & 0x7fffffff
