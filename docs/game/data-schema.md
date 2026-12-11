# DEAD CITY – Data Schemas (v1)

All gameplay values live in `assets/data/*.json` (UTF-8, 2-space indent).
Every player-facing string is bilingual: `{"en": "...", "pt_BR": "..."}`.
Ids are `snake_case`, ASCII, unique per file. The game validates all
cross-references at start-up (`tests/` has a test that fails on any dangling id).

Setting: **Santa Aurora**, a fictional mid-sized inland town (southern
hemisphere, so June–August is winter). The outbreak — locally called
**"Febre Cinza" / "the Grey Fever"** — began in early March 2004; the game
starts on **14 March 2004**, ten days after the military cordon closed the
roads. No real brands, people or places.

---

## items.json

```json
{"items": [ { ...item... } ]}
```

Common fields (all items):

| key | type | notes |
|---|---|---|
| `id` | string | unique |
| `name`, `desc` | i18n | desc ≤ 140 chars, practical, grounded tone |
| `category` | enum | `food, drink, medical, melee, firearm, ammo, clothing, bag, tool, material, book, seed, fuel, fluid_container, electronics, misc, key, memory` |
| `weight` | float kg | realistic |
| `stack` | int | max per stack, 1 = unique (weapons, clothing, bags, tools) |
| `icon` | object | `{"shape": <shape>, "colors": ["#rrggbb", ...]}` (1–3 colours, muted) |
| `tags` | string[] | capability tags used by recipes/actions, see below |
| `value` | int 1–5 | rarity hint (1 common … 5 very rare) |

`icon.shape` ∈ `can, bottle, bottle_small, carton, box, bag_snack, bread,
fruit_round, vegetable_long, leafy, meat, fish, jar, egg, cheese, chocolate_bar,
pill_bottle, blister, bandage_roll, rag, syringe, tube, spray, book, magazine,
paper, photo, letter, cassette, radio, battery, flashlight, lighter, matches,
candle, knife, machete, axe, hammer, crowbar, bat, shovel, pipe, wrench,
screwdriver, saw, spear, plank_nails, frying_pan, pot, bowl, golf_club,
pistol, revolver, shotgun, rifle, ammo_box, shells, magazine_gun, backpack,
duffel, satchel, shirt, jacket, coat, pants, shorts, shoes, boots, hat,
helmet, gloves, vest, plank, log, branch, nails, screws, metal_sheet, rope,
duct_tape, glue, fuel_can, water_bottle, seed_packet, watering_can,
fishing_rod, key, watch, map, tarp, car_battery, tire, spark_plug,
generator_part, cigarettes, coffee_tin, sack, salt_shaker, oil_bottle,
sewing_kit, needle, thread, first_aid_kit, gas_mask, walkie_talkie, toolbox,
bucket, sheet_cloth, stone, berries, mushroom, worm, trap, glass_jar_water`.

Tags (capabilities, item may have several): `hammer, saw, screwdriver,
wrench, can_opener, lighter, knife (cuts), sharp, blunt, shovel, axe (chops
trees), fishing_rod, sewing, needle, lug_wrench, jack, container_water,
cooking_pot, cooking_pan, light_source, radio, pen, tinned (needs can_opener
or knife), cotton (can be ripped into rags), denim, leather, firestarter,
fuel_source, bait, sterile, dirty`.

Category blocks (include the block matching the category):

```json
"food": {"calories": 350, "hunger": 25, "thirst": -5, "spoil_hours": 96,
         "rot_hours": 240, "boredom": 0, "unhappiness": 0, "uses": 1,
         "raw": false, "cooked_id": "", "poison_when_rotten": 0.5,
         "needs_tool": ""}
```
- `hunger` = points of hunger removed (0–100 scale). `thirst` = thirst removed
  (negative = makes thirsty). `spoil_hours` 0 = never spoils (canned/dry).
  `rot_hours` hours after which it is rotten (≥ spoil_hours).
  `raw` true = should be cooked (eating raw risks food poisoning);
  `cooked_id` = item it becomes when cooked. `needs_tool` = tag required to
  open (e.g. `can_opener` for tins). `boredom`/`unhappiness` positive = worse.

```json
"drink": {"thirst": 40, "uses": 3, "tainted": false, "calories": 0, "boredom": 0}
"medical": {"action": "bandage", "power": 1.0, "uses": 1}
```
- `medical.action` ∈ `bandage` (stops bleeding, sterile if tag `sterile`),
  `rag_bandage` (dirty-ish bandage), `disinfect`, `splint`, `suture`,
  `painkiller`, `antibiotic`, `antidepressant`, `sleeping_pill`, `vitamins`,
  `tweezers` (remove glass/bullet), `cold_meds`, `charcoal` (food poisoning),
  `first_aid_kit` (bandage+disinfect in one).

```json
"melee": {"damage": 1.0, "range": 1.2, "arc": 80, "speed": 1.0, "stamina": 5,
          "noise": 6, "durability": 40, "crit": 0.1, "knockback": 0.4,
          "max_hits": 2, "two_handed": false, "blade": false, "visual": "bat"}
"firearm": {"damage": 2.5, "range": 16, "spread": 5.0, "rate": 0.35,
            "noise": 40, "ammo": "ammo_9mm", "mag": 15, "reload": 2.0,
            "pellets": 1, "durability": 300, "two_handed": false,
            "knockback": 0.5, "visual": "pistol"}
"ammo": {"caliber": "9mm", "per_box": 30}
```
- `melee.damage` is in "zombie health units" (an average zombie has 1.6–2.4
  health). `range` metres, `arc` degrees, `speed` = swings per second at
  skill 0, `stamina` = endurance cost per swing (0–100 scale), `noise` =
  hearing radius in metres, `durability` = hits before it breaks (condition
  drops 1/durability per hit), `crit` chance, `knockback` 0–1 chance to
  stagger. `visual` ∈ weapon sprite names in asset-contract §3.4.
- Firearm `rate` = seconds between shots, `spread` = degrees at skill 0,
  `range` metres, `noise` metres (gunshots should be 35–70 m; the crossbow,
  the one quiet ranged weapon, 2–15 m), `ammo` = ammo item id, `mag`
  capacity, `reload` seconds.
- Optional firearm keys (v0.3): `auto` (bool, default false) = keeps firing
  at `rate` while the attack button is held; `sound` = gunshot sound name,
  played as `sfx/gun_<sound>.wav` (default: `visual`). Muzzle flash only for
  `noise` ≥ 20.

```json
"clothing": {"slot": "torso", "insulation": 0.3, "wind": 0.2, "bite": 0.0,
             "scratch": 0.1, "visual": "tshirt", "tint": "#5a5f4a"}
```
- `slot` ∈ `head, torso, torso_outer, legs, feet, hands`. `insulation`,
  `wind` 0–1. `bite`/`scratch` = protection chance 0–1 (leather jacket ~0.3
  scratch, riot armour ~0.6 bite). `visual` ∈ `tshirt, longsleeve, jacket,
  coat, vest, pants, shorts, skirt, shoes, boots, gloves, cap, helmet, none`.

```json
"bag": {"capacity": 15, "reduction": 0.3, "slot": "back"}
```
- `capacity` kg of extra carry, `reduction` fraction of contained weight not
  counted. `slot` ∈ `back, hand`.

```json
"book": {"skill": "carpentry", "mult": 2.0, "max_level": 3, "read_hours": 2, "boredom": -20, "stress": -5}
"seed": {"crop": "tomato", "plants": 1}
"fuel": {"liters": 10.0}
"fluid_container": {"capacity": 1.5, "default": "water"}
"tool": {"durability": 100}
"electronics": {"battery_hours": 12}
```
- `book.skill` must be a skill id (below). Magazines (non-skill) use
  `"skill": ""` and only boredom/stress relief.
- `fluid_container.default` ∈ `empty, water, tainted_water, gasoline`.
- Crop ids: `tomato, potato, cabbage, carrot, corn, strawberry`.

Skill ids: `carpentry, mechanics, medicine, farming, cooking, electrical,
stealth, sprinting, strength, aiming, melee, fishing, construction, survival`.

**Required items (ids fixed, the code refers to them):**
`water_bottle, canned_beans, canned_soup, canned_tuna, bread, apple, chips,
chocolate, soda, juice_box, milk, raw_meat, cooked_meat, raw_fish,
cooked_fish, rice, pasta, cooked_soup (bowl), bandage, rag, sterile_bandage,
disinfectant, painkillers, antibiotics, splint, suture_kit, tweezers,
baseball_bat, axe, hammer, crowbar, kitchen_knife, hunting_knife, machete,
shovel, metal_pipe, pistol_9mm, revolver_38, shotgun_12, rifle_308,
hunting_rifle_308, ammo_9mm, ammo_38, shells_12, ammo_308, plank, nails,
screws, log, metal_sheet, duct_tape, rope, sheet_rope, saw, screwdriver,
wrench, can_opener, lighter, matches, flashlight, battery, fuel_can,
backpack_school, backpack_hiking, duffel_bag, tshirt, jeans, sneakers,
leather_jacket, winter_coat, work_gloves, police_vest, car_key, generator,
car_battery, tire, spark_plug, seeds_tomato, seeds_potato, seeds_cabbage,
seeds_carrot, seeds_corn, seeds_strawberry, watering_can, fishing_rod,
worm, branch, stone, berries, mushroom_edible, mushroom_poison, tarp,
cooking_pot, frying_pan, sewing_kit, book_carpentry_1, book_mechanics_1,
book_medicine_1, book_farming_1, book_cooking_1, book_electrical_1,
book_fishing_1, book_survival_1, book_construction_1, magazine_gossip,
walkie_talkie, radio_portable, cassette_blank, spear_crafted,
plank_with_nails, stone_axe, rain_barrel_kit, campfire_kit, trap_kit,
jar_preserves, salt, sugar, flour, coffee, cigarettes, vitamins,
sleeping_pills, antidepressants, cold_meds, charcoal_pills, gas_mask,
riot_helmet, hiking_boots, wool_sweater, raincoat, hoodie, cargo_pants`.
Add more (target **160+** items total) — every item must have a use in at least
one system (eat, drink, heal, fight, wear, carry, build, craft, read, farm,
fish, drive, power, trade-off). No joke or useless items.

---

## loot.json

```json
{"tables": {
  "res_fridge": {"rolls": [0, 4], "entries": [{"id": "milk", "w": 10, "min": 1, "max": 1}, ...]},
  ...}}
```
`rolls` = [min, max] number of picks; each pick chooses an entry by weight
`w` and spawns `min..max` of it. Required table ids:
`res_fridge, res_freezer, res_kitchen_cabinet, res_counter, res_pantry,
res_bathroom, res_wardrobe, res_dresser, res_nightstand, res_bookshelf,
res_desk, res_garage, res_living, market_shelf_food, market_shelf_drinks,
market_shelf_hygiene, market_fridge, market_freezer, market_counter,
market_storage, police_locker, police_armory, police_desk, police_evidence,
hospital_cabinet, hospital_storage, hospital_desk, pharmacy_shelf,
pharmacy_storage, gas_counter, gas_shelf, restaurant_fridge,
restaurant_kitchen, restaurant_freezer, mechanic_toolbox, mechanic_shelf,
warehouse_crate, warehouse_shelf, school_desk, school_locker, school_shelf,
office_desk, farm_shed, farm_barn, trash, dumpster, car_trunk, car_glovebox,
zombie_pockets, zombie_police, zombie_doctor, crate_generic, forage_forest,
forage_field, fishing`, and for the building types added with the endless
map (v0.2): `bakery_display, bakery_counter, bakery_shelf, bakery_kitchen,
bakery_storage, bakery_fridge, hardware_tools, hardware_shelf,
hardware_counter, hardware_storage, clothing_rack, clothing_storage,
clothing_counter, bar_counter, bar_fridge, bar_shelf, bar_storage,
church_shelf, fire_gear, fire_equipment, fire_locker, office_shelf,
motel_drawer, surgery_cabinet, morgue_drawer, lab_cabinet, lab_fridge,
cafeteria_fridge, cafeteria_counter`, and for v0.3 (gun stores, military
bases, safe zones and lot fillers): `gun_store_rack, gun_store_ammo,
gun_store_counter, gun_store_storage, army_locker, army_desk, army_food,
army_electronics, military_armory, military_ammo, military_crate,
military_medical, zombie_soldier, safezone_armory, safezone_ammo,
safezone_medical, safezone_food, safezone_gear, safezone_tools,
safezone_materials, weapon_cache, camp_supplies, market_stall, newsstand,
construction_site, body_bag, supply_drop`, and for v0.4 (abandoned
quarries): `quarry_tools`.
Coherence rules: hospitals → medical, police → weapons/ammo/vests,
supermarket → food/drinks/hygiene, workshops → tools/parts, farms →
seeds/tools, military → rifles/ammo/rations, safe zones → the best of
every kind, etc. Firearms only in the tables listed in `FIREARM_TABLES`
(`tools/asset-pipeline/validate_data.py`): police, farm and gun cabinets,
gun stores, military, safe zones, hidden caches, body bags and survivor
camps.

---

## catalog.json

Extras of the item catalog (`src/systems/catalog.gd`, key L in game).

- `places`: `{place_id: {"name": {en, pt_BR}, "tables": [loot table ids]}}`.
  Groups loot tables under one readable place ("Casas", "Farmácias"...).
  Every loot table must be in exactly one place or in `unused_tables`
  (checked by `validate_data.py`).
- `unused_tables`: loot tables the game never rolls, so the catalog does
  not offer them as places.
- `methods`: `{method_id: {en, pt_BR}}`, ways to get items that live in code
  (felling trees, mining, fishing, traps, removing barricades...).
- `extra_sources`: `{item_id: [method_id]}`.
- `tag_uses`: `{tag: {en, pt_BR}}`, what an item with that tag is for
  outside recipes (an axe fells trees, a can opener opens tins...).
- `rarity`: `{"common": 0.25, "uncommon": 0.08}`, chance per container
  above which a place is shown as common or uncommon (otherwise rare).

The chance per container follows `LootSystem.roll_table`: for a whole
number of rolls `n` between `rolls[0]` and `rolls[1]`, each picking one
entry by weight, it is the average of `1 - (1 - w/W)^n`.

---

## npcs.json

Survivors of the safe zones (`src/systems/npc_system.gd`). Each safe zone
has one survivor per role, placed in a quadrant of the zone.

- `trade`: prices for bartering (`src/systems/trade.gd`).
  - `tier_price`: points per unit by item `value` (index 0-5).
  - `bundle_by_category` / `bundle_by_item`: how many units share one price
    (ammo, nails, seeds... are cheap one by one).
  - `no_trade_categories`: categories survivors never take (keys, memories).
  - `wear_loss`: share of the price lost by a fully worn item (price ×
    `1 - wear_loss × (1 - condition)`).
  - `stale_factor`: price multiplier for stale food (rotten food is worth 0).
  - `buy_rate`: what a survivor pays for your items, as a share of their
    own price. A trade is fair when `floor(give × buy_rate) >= ceil(take)`.
  - `stock_rolls`: loot rolls per stock table; `stock_cap`: most stacks in
    stock; `restock_hours`: game hours before the stock is rolled again.
- `missions`: `fetch_mult` and `fetch_bonus` (reward target for a fetch
  mission = item price × n × `fetch_mult` + `fetch_bonus`), `per_kill`
  (points per zombie), `visit_value` (points for a visit), `reward_rolls`
  (most loot rolls to fill the reward) and `cooldown_hours` (rest between
  two missions of the same survivor).
- `names`: `{"f": [...], "m": [...], "last": [...]}`, name pools.
- `roles`: `{role_id: {...}}`:
  - `quadrant`: `hq`, `depot`, `camp` or `market` (see `SafeZoneGen`).
  - `anchor`: `{"building": type}` (stands inside it) or `{"prop": type}`
    (stands next to the prop nearest the quadrant's centre).
  - `outfit`: an `Appearance.OUTFITS` name or a dict of colours (`"#rrggbb"`)
    and styles.
  - `stock`: loot tables rolled for the stock (repeat one to weigh it).
  - `rewards`: loot tables mission rewards come from.
  - `missions`: templates, one is picked at random:
    `{"type": "fetch", "id": item, "n": [min, max]}`,
    `{"type": "kill", "n": [min, max]}` or `{"type": "visit", "btype": building type}`.
- `role_order`: order of the roles when the roster is made (names and looks
  come from the world seed, so a seed always gives the same survivors).

Each role needs the strings `npc_role_<role>_f`, `npc_role_<role>_m` and
`npc_hello_<role>` (in `assets/i18n/strings_npc.json`). `validate_data.py`
checks the tables, items, building types and strings.

## levels.json

Upper floors and basements (`src/world/levels.gd`, `BuildingGen.build_level`,
`src/systems/stairs.gd`).

- `pocket`: where the floors live. Each floor or basement is its own sector
  south of the map, a "pocket": slot `n` is sector
  `(1 + spacing × (n % columns), row0 + spacing × (n / columns))`.
  - `row0`: first pocket row of sectors. It must be at least 2 past the
    last map row (256), so a pocket's 3×3 load never reaches the map.
  - `spacing`: sectors between two pockets (2 or more, so two floors never
    load together).
  - `columns`: pockets per row (`1 + spacing × (columns - 1)` must stay
    under 256).
- `visual_max_storeys`: most storeys drawn above the street floor, seen
  from outside (a 6-floor tower is drawn 4 storeys high).
- `landing_clear_radius`: tiles around the stairs kept free of zombies when
  a floor is first loaded.
- `types`: `{building_type: {...}}`. A type not listed has no floors.
  - `up_chance`: chance that a building of this type has floors above.
  - `up`: `[min, max]` floors above, when it has them.
  - `basement_chance`: chance of a basement.
  - `upper`: layout of the floors above, the same keys as `BuildingGen.TYPES`
    (`rooms`, `min_room`, `max_area`, `depth`). Missing keys come from the
    building's type.
  - `upper_layout`: `"apartments"` lays the floors above out as flats
    around a corridor, like the street floor of an apartment block.
  - `basement`: layout of the basement (same keys as `upper`). Basements
    have no windows, concrete walls and a concrete floor.

The stairs of every level sit at the same place inside the building (a
2×3 hall cut into the rooms). A floor is generated the first time you
climb to it, then kept in the save like any other sector. `validate_data.py`
checks the pocket area, that every building type and room exists in
`building_gen.gd` and that every type has its `bt_` string.

## recipes.json

```json
{"recipes": [{
  "id": "rip_clothing", "name": {...}, "category": "medical",
  "inputs": [{"tag": "cotton", "count": 1}],   // or {"id": "plank", "count": 2}
  "tools": ["knife"],                          // tags, not consumed; [] if none
  "skills": {"medicine": 0},                   // minimum levels
  "station": "",                               // "" | "fire" | "stove" | "workbench"
  "minutes": 5,                                // in-game minutes
  "outputs": [{"id": "rag", "count": 3}],
  "xp": {"medicine": 2}
}]}
```
`category` ∈ `medical, weapons, tools, materials, cooking, survival,
farming, fishing, electrical, mechanics`. Target **45+** recipes. Cooking recipes
use station `fire` or `stove`. Include: rags, sheet rope, spear, plank with
nails, stone axe, campfire kit, rain barrel kit, trap kit, splint (plank+rag),
boil water (tainted→clean, needs cooking_pot + fire), cook meat/fish, soup,
stew, jam/preserves, saw logs into planks, bandage sterilise (boil), fishing
bait, makeshift fishing rod, reload shells? (no), molotov (bottle+rag+fuel),
noise maker (alarm clock + battery), etc.

---

## professions.json

```json
{"professions": [{"id": "doctor", "name": {...}, "desc": {...},
  "skills": {"medicine": 3}, "xp_mult": {"medicine": 1.3},
  "items": ["sterile_bandage"], "traits": [], "points": 0,
  "clothing": {"top": "#d9d9d0", "bottom": "#3c4048"}}]}
```
Ids (exactly these 10): `doctor, police, firefighter, mechanic, carpenter,
farmer, cook, electrician, teacher, unemployed`. `points` = extra trait points
granted (unemployed gets the most, e.g. 8; strong professions 0..−2).

## traits.json

```json
{"traits": [{"id": "athletic", "name": {...}, "desc": {...}, "cost": 6,
  "effects": {"move_speed": 1.1, "endurance_regen": 1.2}, "exclusive": ["out_of_shape"]}]}
```
`cost` > 0 positive trait (costs points), `cost` < 0 negative (gives points).
Effect keys (multipliers unless noted): `hunger_rate, thirst_rate,
fatigue_rate, endurance_regen, endurance_cost, panic_rate, stress_rate,
boredom_rate, melee_damage, aim_accuracy, move_speed, carry_capacity
(additive kg), vision_range, hearing_range, stealth_noise, sleep_need,
healing_rate, wound_infection, cold_resist, heat_resist, xp_all, xp_<skill>,
food_poison, weight_gain, reading_speed, craft_speed, night_vision,
attack_speed, fall_chance, bite_chance`. Target 12+ positive, 12+ negative.

---

## memories.json (Memórias da Cidade)

```json
{"arcs": [{"id": "arc_lighthouse_family", "title": {...}, "reward": "mental",
  "fragments": [{"id": "mem_lf_1", "order": 1, "type": "letter",
    "title": {...}, "text": {...}, "where": ["residential"],
    "date": "2004-03-02"}]}]}
```
`type` ∈ `letter, photo, diary, radio, document, note`. `where` ∈
`residential, market, police, hospital, pharmacy, school, gas_station,
mechanic, warehouse, farm, restaurant, office, street, any`.
`photo` fragments need a vivid `text` describing the photo and the
handwriting on its back. `radio` fragments are transcripts of broadcasts or
tapes (timestamps, static `[estática]`/`[static]`).

---

## wardrobe.json (roupas, acessórios e visuais prontos)

- `slots`: cada parte do visual e o tipo dela: `garment` (pintada no corpo:
  `torso`, `torso_outer`, `legs`, `feet`, `hands`), `accessory` (folha por
  cima do corpo: `head`, `eyes`, `face`, `ears`, `neck`, `necklace`, `vest`,
  `belt`) ou `decal` (desenho numa parte do corpo: `arm_upper`, `arm_lower`).
- `garments.<id>`: `slot`, `name`, `item` (o item que o sobrevivente recebe
  ao começar vestindo a peça; os números vêm dele), `cover` (lista de
  `[parte, v inicial, v final, estampa, parâmetro, externa?, cores trocadas?]`,
  partes e estampas em `asset-contract.md` §3.2) e `variants` (pares de cores
  `#rrggbb`; `none` deixa ver o que está por baixo).
- `accessories.<id>`: `slot`, `overlay` (folha de `characters.json`),
  `colors` (cores por subparte: principal, segunda, detalhe, metal;
  `#rrggbbaa` para lentes), `hair_clip` (esconde o cabelo acima dessa altura)
  e `hide_beard`.
- `decals.<id>`: `slot`, `part`, `rect`, `skin` (só na pele), `ink`
  (desenho de tatuagem) e `colors`.
- `hair`, `beards`: estilos com nome; `bald` e `none` não têm folha.
- `items.<item>`: como uma roupa achada no mundo aparece (`g` peça ou `a`
  acessório, `v` conjunto de cores; sem `v`, a cor principal é o `tint` do
  item). Toda roupa de corpo de `items.json` precisa estar aqui.
- `presets`: combinações prontas (`m` e `f`: `{slot: {"g", "v"}}`).
- `professions.<id>`: uniforme de cada profissão, para `m` e `f`.

Um item vestido pode ter `look` (`{"g": peça, "c": [cores]}`): a peça e as
cores escolhidas na criação. O visual salvo no perfil (`appearance`) tem
`sex`, `skin`, `hair`, `hair_color`, `beard`, `beard_color`, `underwear` e
`wear` (`{slot: {"g", "c"}}`); visuais salvos antes da 0.7 são convertidos
ao carregar (`Appearance.normalize`).

## modes.json, balance.json, buildables.json
Owned by the gameplay code team (see `src/` and docs/game/architecture.md).
v0.3 adds `balance.zombie.military_soldier_chance` (0.75): share of the
zombies spawned on a military base that wear the soldier outfit.

v0.4 adds:

- `balance.gather`: gathering from nature (`src/systems/gathering.gd`).
  `chop_minutes`, `mine_minutes`, `branch_minutes`, `stone_minutes` and
  `stump_minutes` are game minutes before tool and skill speed;
  `tree_logs` maps each tree prop to a `[min, max]` log roll;
  `tree_branches`, `hand_branches`, `rock_stones`, `rock_hand_stones`,
  `boulder_stones` and `stump_firewood` are `[min, max]` rolls;
  `boulder_charges` is how many times a boulder can be mined;
  `hand_branch_cooldown_h` is the wait before a tree or bush gives branches
  again; `tool_wear_hits` is the durability one job costs (in melee hits);
  `skill_speed` is the time saved per skill level (clamped to 0.4–1);
  `stamina_*`, `noise_*` and `xp_*` set effort, noise radius and XP;
  `tool_slow` multiplies job time for weaker tools (missing = 1.0).
- `balance.build`: `roof_span` (a roof must be within this many roofed tiles
  of a wall), `dismantle_refund` (share of inputs given back) and
  `dismantle_seconds` (real seconds to take a piece down).
- `buildables.json` entries take a `kind`:
  - `edge`: an `edge_kind` (`wall`, `door`, `window`, `fence`, `gate`) and a
    wall `material`. Player-built walls use materials ending in `_built`
    (`plank_built`, `log_built`, `stone_built`, `fence_wood_built`); the
    renderer draws them with the art of the name without the suffix, and the
    suffix is what marks them as dismantlable. Doors and windows take the
    material of a built wall beside them.
  - `floor`: a `floor` tile name; with `"variants": n` and a name ending in
    `_0`, one of `name_0 .. name_(n-1)` is picked per tile.
  - `roof`: a `roof` frame name from `roofs.json`.
  - `object`: a `prop` from `props.json`.

  `tools/asset-pipeline/validate_data.py` checks the kind, the inputs, tools
  and skills, and that every buildable has art in the environment atlases.

v0.5 adds the death rule (`src/systems/respawn.gd`):

- `modes.json` world option `death_mode`: `permadeath` (the run ends and
  the save is deleted), `keep`, `drop` or `lose` (respawn at the last bed
  slept in, or the world spawn, keeping the inventory, leaving it on the
  ground where the survivor died, or losing it). Every fixed mode sets
  `permadeath`; a missing or unknown value is read as `permadeath`, so older
  saves keep permanent death. The player picks it on the new game screen
  for any mode.
- `modes.json` `death_modes`: the choices shown there, in order, each with
  `id`, `label` and `desc` (localized). The ids must match
  `Respawn.MODES` (a unit test checks it).
- `balance.respawn`: `hunger` and `thirst` on respawn, `overlay_delay_s`
  (seconds before the "You died" panel), `clear_radius` (zombies within it
  of the respawn spot are removed) and `death_spot_clear_dist` (the skull
  marking the dropped items on the map goes once the player passes this
  close; the items stay on the ground).
- Saves: the survivor gains `spawn_bed` (`{x, y, type, map: [x, y]}`) and
  `death_spot` (`{x, y, map: [x, y]}`), both `{}` when unset, and
  `stats.deaths`.
