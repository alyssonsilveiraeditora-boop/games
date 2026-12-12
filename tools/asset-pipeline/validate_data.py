#!/usr/bin/env python3
"""Validate DEAD CITY gameplay data against docs/game/data-schema.md (v1).

Checks assets/data/{items,loot,recipes,professions,traits,buildables}.json:
  * every file parses as JSON with the expected top-level shape;
  * required ids (items, loot tables, professions) are present, ids are
    unique snake_case ASCII;
  * every enum value (category, icon shape, tag, medical action, clothing
    slot/visual, bag slot, weapon visual, fluid default, crop, skill, station,
    recipe category, trait effect key) is one the schema allows;
  * every id reference resolves: loot entries, recipe inputs/outputs,
    profession items/traits, firearm ammo, food cooked_id, book skills,
    seed crops (to a crop id AND a harvest item), trait exclusives;
  * tags used by recipes (inputs and tools) and food needs_tool exist on at
    least one item;
  * every buildable has a known kind, real inputs/tools/skills and art in
    the environment atlases (wall material, floor, roof or prop);
  * every bilingual string has non-empty "en" and "pt_BR";
  * numeric ranges and cross-file rules (e.g. every item is obtainable,
    raw food without cooked_id is cooked by some recipe, counts targets).

Problems that break the schema are ERRORS (exit code 1). Things worth a look
but not wrong per the schema are WARNINGS (printed, exit code unaffected).

Usage:
    python3 tools/asset-pipeline/validate_data.py [--data DIR] [--quiet]
"""
from __future__ import annotations

import argparse
import colorsys
import json
import re
import sys
from collections import Counter
from pathlib import Path

PRINTS_DIR = Path(__file__).resolve().parents[2] / "assets" / "sprites" / "prints"

# --------------------------------------------------------------------------- schema enums
CATEGORIES = {
    "food", "drink", "medical", "melee", "firearm", "ammo", "clothing", "bag", "tool",
    "material", "book", "seed", "fuel", "fluid_container", "electronics", "misc", "key",
    "memory",
}
# Categories that carry a data block under a key of the same name.
BLOCK_CATEGORIES = {
    "food", "drink", "medical", "melee", "firearm", "ammo", "clothing", "bag", "book",
    "seed", "fuel", "fluid_container", "tool", "electronics",
}
UNIQUE_CATEGORIES = {"melee", "firearm", "clothing", "bag"}  # stack must be 1 (tools may stack)

ICON_SHAPES = set("""
glasses mask_cloth earring scarf chain belt bandana
can bottle bottle_small carton box bag_snack bread fruit_round vegetable_long leafy meat fish
jar egg cheese chocolate_bar pill_bottle blister bandage_roll rag syringe tube spray book
magazine paper photo letter cassette radio battery flashlight lighter matches candle knife
machete axe hammer crowbar bat shovel pipe wrench screwdriver saw spear plank_nails
frying_pan pot bowl golf_club pistol revolver shotgun rifle ammo_box shells magazine_gun
backpack duffel satchel shirt jacket coat pants shorts shoes boots hat helmet gloves vest
plank log branch nails screws metal_sheet rope duct_tape glue fuel_can water_bottle
seed_packet watering_can fishing_rod key watch map tarp car_battery tire spark_plug
generator_part cigarettes coffee_tin sack salt_shaker oil_bottle sewing_kit needle thread
first_aid_kit gas_mask walkie_talkie toolbox bucket sheet_cloth stone berries mushroom worm
trap glass_jar_water smg crossbow bolts pickaxe
""".split())

TAGS = set("""
hammer saw screwdriver wrench can_opener lighter knife sharp blunt shovel axe fishing_rod
sewing needle lug_wrench jack container_water cooking_pot cooking_pan light_source radio pen
tinned cotton denim leather firestarter fuel_source bait sterile dirty pickaxe
""".split())

MEDICAL_ACTIONS = {
    "bandage", "adhesive_bandage", "rag_bandage", "disinfect", "splint", "suture", "painkiller", "antibiotic",
    "antidepressant", "sleeping_pill", "vitamins", "tweezers", "cold_meds", "charcoal",
    "first_aid_kit",
}
CLOTHING_SLOTS = {"head", "torso", "torso_outer", "legs", "feet", "hands", "eyes", "face", "ears", "neck",
                  "necklace", "vest", "belt"}
CLOTHING_VISUALS = {
    "tshirt", "longsleeve", "jacket", "coat", "vest", "pants", "shorts", "skirt", "shoes",
    "boots", "gloves", "cap", "helmet", "none",
}
BAG_SLOTS = {"back", "hand"}
WEAPON_VISUALS = {  # asset-contract.md section 3.4
    "bat", "axe", "hammer", "crowbar", "knife", "machete", "shovel", "pipe", "spear",
    "plank_nails", "frying_pan", "golf_club", "wrench", "pistol", "revolver", "shotgun",
    "rifle", "hunting_rifle", "flashlight", "smg", "assault_rifle", "crossbow", "pipe_shotgun",
    "spiked_bat", "pickaxe",
}
QUIET_RANGED_VISUALS = {"crossbow"}
FLUID_DEFAULTS = {"empty", "water", "tainted_water", "gasoline"}
CROPS = {"tomato", "potato", "cabbage", "carrot", "corn", "strawberry"}
SKILLS = {
    "carpentry", "mechanics", "medicine", "farming", "cooking", "electrical", "stealth",
    "sprinting", "strength", "aiming", "melee", "fishing", "construction", "survival",
}
STATIONS = {"", "fire", "stove", "workbench"}
RECIPE_CATEGORIES = {
    "medical", "weapons", "tools", "materials", "cooking", "survival", "farming", "fishing",
    "electrical", "mechanics",
}
TRAIT_EFFECTS = {
    "hunger_rate", "thirst_rate", "fatigue_rate", "endurance_regen", "endurance_cost",
    "panic_rate", "stress_rate", "boredom_rate", "melee_damage", "aim_accuracy", "move_speed",
    "carry_capacity", "vision_range", "hearing_range", "stealth_noise", "sleep_need",
    "healing_rate", "wound_infection", "cold_resist", "heat_resist", "xp_all", "food_poison",
    "weight_gain", "reading_speed", "craft_speed", "night_vision", "attack_speed",
    "fall_chance", "bite_chance",
} | {"xp_" + s for s in SKILLS}
ADDITIVE_EFFECTS = {"carry_capacity"}

# --------------------------------------------------------------------------- required ids
REQUIRED_ITEMS = """
water_bottle canned_beans canned_soup canned_tuna bread apple chips chocolate soda juice_box
milk raw_meat cooked_meat raw_fish cooked_fish rice pasta cooked_soup bandage rag
sterile_bandage disinfectant painkillers antibiotics splint suture_kit tweezers baseball_bat
axe hammer crowbar kitchen_knife hunting_knife machete shovel metal_pipe pistol_9mm
revolver_38 shotgun_12 rifle_308 hunting_rifle_308 ammo_9mm ammo_38 shells_12 ammo_308 plank
nails screws log metal_sheet duct_tape rope sheet_rope saw screwdriver wrench can_opener
lighter matches flashlight battery fuel_can backpack_school backpack_hiking duffel_bag tshirt
jeans sneakers leather_jacket winter_coat work_gloves police_vest car_key generator
car_battery tire spark_plug seeds_tomato seeds_potato seeds_cabbage seeds_carrot seeds_corn
seeds_strawberry watering_can fishing_rod worm branch stone berries mushroom_edible
mushroom_poison tarp cooking_pot frying_pan sewing_kit book_carpentry_1 book_mechanics_1
book_medicine_1 book_farming_1 book_cooking_1 book_electrical_1 book_fishing_1
book_survival_1 book_construction_1 magazine_gossip walkie_talkie radio_portable
cassette_blank spear_crafted plank_with_nails stone_axe rain_barrel_kit campfire_kit trap_kit
jar_preserves salt sugar flour coffee cigarettes vitamins sleeping_pills antidepressants
cold_meds charcoal_pills gas_mask riot_helmet hiking_boots wool_sweater raincoat hoodie
cargo_pants
""".split()
REQUIRED_TABLES = """
res_fridge res_freezer res_kitchen_cabinet res_counter res_pantry res_bathroom res_wardrobe
res_dresser res_nightstand res_bookshelf res_desk res_garage res_living market_shelf_food
market_shelf_drinks market_shelf_hygiene market_fridge market_freezer market_counter
market_storage police_locker police_armory police_desk police_evidence hospital_cabinet
hospital_storage hospital_desk pharmacy_shelf pharmacy_storage gas_counter gas_shelf
restaurant_fridge restaurant_kitchen restaurant_freezer mechanic_toolbox mechanic_shelf
warehouse_crate warehouse_shelf school_desk school_locker school_shelf office_desk farm_shed
farm_barn trash dumpster car_trunk car_glovebox zombie_pockets zombie_police zombie_doctor
crate_generic forage_forest forage_field fishing
bakery_display bakery_counter bakery_shelf bakery_kitchen bakery_storage bakery_fridge
hardware_tools hardware_shelf hardware_counter hardware_storage clothing_rack clothing_storage
clothing_counter shoe_rack accessory_rack bar_counter bar_fridge bar_shelf bar_storage church_shelf fire_gear
fire_equipment fire_locker office_shelf motel_drawer surgery_cabinet morgue_drawer lab_cabinet
lab_fridge cafeteria_fridge cafeteria_counter
gun_store_rack gun_store_ammo gun_store_counter gun_store_storage army_locker army_desk army_food
army_electronics military_armory military_ammo military_crate military_medical zombie_soldier
safezone_armory safezone_ammo safezone_medical safezone_food safezone_gear safezone_tools
safezone_materials weapon_cache camp_supplies market_stall newsstand construction_site body_bag
supply_drop quarry_tools
""".split()
PROFESSION_IDS = {
    "doctor", "police", "firefighter", "mechanic", "carpenter", "farmer", "cook",
    "electrician", "teacher", "unemployed",
}
# Items the game code places itself (not via loot/recipes/professions).
CODE_PLACED = {"car_key"}
# Item files owned by code or by the story scripts (skip the loot/recipe rules).
CODE_OWNED_ITEMS = ("items_extra.json", "items_story.json")
# Tables where firearms are expected (schema: "rare outside police/farm/gun cabinets").
FIREARM_TABLES = {
    "police_armory", "police_evidence", "police_locker", "zombie_police", "farm_barn",
    "res_nightstand", "car_glovebox",
    # v0.3: gun stores, military bases, safe zones and hidden caches
    "gun_store_rack", "gun_store_counter", "gun_store_storage", "army_desk", "military_armory",
    "military_crate", "zombie_soldier", "safezone_armory", "weapon_cache", "body_bag",
    # survivor camps keep the homemade pipe shotgun they built
    "camp_supplies",
}

TARGET_ITEMS = 160
TARGET_RECIPES = 45
TARGET_TRAITS_EACH = 12
DESC_MAX = 140

# ---- v0.9 Brazilian items (items_br.json, loot_br.json, src/systems/br_items.gd) ----
# Icon shapes drawn in tools/asset-pipeline/icons_br.py.
ICON_SHAPES |= set("""
pao_frances coxinha pao_de_queijo pastel esfiha brigadeiro acai manga abacaxi coco coco_aberto
mandioca pacoca torresmo mortadela pipoca caipirinha copo_plastico caneca botijao rojao apito
pandeiro rede filtro_barro estilingue
""".split())
TAGS |= {"water_filter"}                      # the clay filter (recipe filtrar_agua)
WEAPON_VISUALS |= {"slingshot"}               # gen_characters.py wpn_slingshot
QUIET_RANGED_VISUALS |= {"slingshot"}
LOOSE_AMMO = {"stone"}                        # plain items a firearm may shoot (the slingshot)
TOY_FIREARMS = {"estilingue"}                 # found anywhere, not only in gun cabinets
# Loot tables the Brazilian regions attach to their props (a contract with the map).
REQUIRED_TABLES += """
feira_frutas feira_verduras feira_pastel feira_bebidas quiosque_balcao quiosque_geladeira
isopor_praia salva_vidas_caixa padaria_estufa padaria_vitrine padaria_cesto padaria_balcao
boteco_balcao boteco_prateleira boteco_geladeira boteco_engradado carrinho_lanche
carrinho_salgados carrinho_pipoca banca_jornal bilheteria_metro metro_achados carnaval_isopor
favela_laje
""".split()
REQUIRED_TABLES += ["carnaval_fantasias"]  # carnival costumes (zombies, isopores, carnaval loot)
REQUIRED_TABLES += ["moto_bau"]  # the top box of the delivery motorbike
# Gadgets whose use is written in br_items.gd (no recipe needs them).
BR_CODE_HANDLED = {"botijao_gas", "rojao", "apito", "pandeiro", "rede_dormir"}
# ---- end v0.9 Brazilian items ----

ID_RE = re.compile(r"^[a-z0-9]+(_[a-z0-9]+)*$")
HEX_RE = re.compile(r"^#[0-9a-fA-F]{6}$")


class Report:
    """Collects errors and warnings, keyed by file."""

    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def err(self, where: str, msg: str) -> None:
        self.errors.append(f"[{where}] {msg}")

    def warn(self, where: str, msg: str) -> None:
        self.warnings.append(f"[{where}] {msg}")


# --------------------------------------------------------------------------- helpers
def is_num(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def is_int(v) -> bool:
    return isinstance(v, int) and not isinstance(v, bool)


def check_i18n(rep: Report, where: str, value, field: str, max_len: int | None = None) -> None:
    if not isinstance(value, dict):
        rep.err(where, f"'{field}' must be an i18n object {{en, pt_BR}}")
        return
    for lang in ("en", "pt_BR"):
        s = value.get(lang)
        if not isinstance(s, str) or not s.strip():
            rep.err(where, f"'{field}.{lang}' missing or empty")
        elif max_len is not None and len(s) > max_len:
            rep.err(where, f"'{field}.{lang}' is {len(s)} chars (max {max_len})")
    extra = set(value) - {"en", "pt_BR"}
    if extra:
        rep.err(where, f"'{field}' has unexpected language keys {sorted(extra)}")


def walk_i18n(rep: Report, where: str, node, path: str = "") -> None:
    """Every dict that looks like a translation must carry both languages."""
    if isinstance(node, dict):
        if "en" in node or "pt_BR" in node:
            for lang in ("en", "pt_BR"):
                if not isinstance(node.get(lang), str) or not node.get(lang, "").strip():
                    rep.err(where, f"{path or '<root>'}: i18n string lacks '{lang}'")
        for k, v in node.items():
            walk_i18n(rep, where, v, f"{path}.{k}" if path else k)
    elif isinstance(node, list):
        for i, v in enumerate(node):
            walk_i18n(rep, where, v, f"{path}[{i}]")


def vivid(hex_color: str) -> bool:
    """True for saturated, bright colours that break the muted palette."""
    r, g, b = (int(hex_color[i:i + 2], 16) / 255.0 for i in (1, 3, 5))
    _h, s, v = colorsys.rgb_to_hsv(r, g, b)
    return s > 0.8 and v > 0.8


def in_range(rep: Report, where: str, block: dict, key: str, lo: float, hi: float,
             integer: bool = False) -> None:
    v = block.get(key)
    if integer and not is_int(v):
        rep.err(where, f"'{key}' must be an integer (got {v!r})")
        return
    if not is_num(v):
        rep.err(where, f"'{key}' must be a number (got {v!r})")
        return
    if not lo <= v <= hi:
        rep.err(where, f"'{key}'={v} outside [{lo}, {hi}]")


def load(rep: Report, path: Path, top_key: str, top_type: type):
    where = path.name
    if not path.exists():
        rep.err(where, "file missing")
        return None
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        rep.err(where, f"invalid JSON: {e}")
        return None
    if not isinstance(doc, dict) or not isinstance(doc.get(top_key), top_type):
        rep.err(where, f"top level must be {{\"{top_key}\": {top_type.__name__}}}")
        return None
    walk_i18n(rep, where, doc)
    return doc[top_key]


def family_paths(data: Path, base: str, skip=()) -> list:
    """base.json first, then every base_*.json in name order: the same files
    Data.family_files() loads in the game (items_br.json, loot_br.json...)."""
    return [data / f"{base}.json"] + sorted(p for p in data.glob(f"{base}_*.json")
                                            if p.name not in skip)


def load_list_family(rep: Report, data: Path, base: str, key: str, skip=()):
    """Concatenates the `key` arrays of a family; None if the base is broken."""
    paths = family_paths(data, base, skip)
    first = load(rep, paths[0], key, list)
    if first is None:
        return None
    out = list(first)
    for p in paths[1:]:
        part = load(rep, p, key, list)
        if part is not None:
            out += part
    return out


def _read_doc(rep: Report, p: Path):
    try:
        doc = json.loads(p.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        rep.err(p.name, f"invalid JSON: {e}")
        return None
    if not isinstance(doc, dict):
        rep.err(p.name, "top level must be an object")
        return None
    walk_i18n(rep, p.name, doc)
    return doc


def load_loot_family(rep: Report, data: Path):
    """loot.json plus loot_*.json ("tables" adds tables, "extend" appends
    entries to an earlier table), merged like Data._family_loot()."""
    paths = family_paths(data, "loot")
    base = load(rep, paths[0], "tables", dict)
    if base is None:
        return None
    tables = dict(base)
    for p in paths[1:]:
        doc = _read_doc(rep, p)
        if doc is None:
            continue
        for tid, t in (doc.get("tables") or {}).items():
            if tid in tables:
                rep.err(p.name, f"loot table '{tid}' already defined")
                continue
            tables[tid] = t
        for tid, entries in (doc.get("extend") or {}).items():
            if tid not in tables:
                rep.err(p.name, f"extends unknown loot table '{tid}'")
                continue
            if not isinstance(entries, list):
                rep.err(p.name, f"extend '{tid}' must be a list of entries")
                continue
            t = dict(tables[tid])
            t["entries"] = list(t.get("entries", [])) + entries
            tables[tid] = t
    return tables


def load_catalog_family(rep: Report, data: Path):
    """catalog.json plus catalog_*.json, merged like Data._family_catalog()."""
    paths = family_paths(data, "catalog")
    doc = _read_doc(rep, paths[0])
    if doc is None:
        return None
    for p in paths[1:]:
        add = _read_doc(rep, p)
        if add is None:
            continue
        for key in ("places", "methods", "extra_sources", "tag_uses"):
            d = dict(doc.get(key, {}))
            for k, v in (add.get(key) or {}).items():
                if k in d:
                    rep.err(p.name, f"{key} '{k}' already defined")
                else:
                    d[k] = v
            doc[key] = d
        for pid, tabs in (add.get("places_extend") or {}).items():
            place = doc.get("places", {}).get(pid)
            if place is None:
                rep.err(p.name, f"extends unknown place '{pid}'")
                continue
            place = dict(place)
            place["tables"] = list(place.get("tables", [])) + list(tabs)
            doc["places"][pid] = place
        doc["unused_tables"] = list(doc.get("unused_tables", [])) + list(add.get("unused_tables") or [])
    return doc


# --------------------------------------------------------------------------- items
def check_items(rep: Report, items: list) -> dict:
    by_id: dict[str, dict] = {}
    for idx, it in enumerate(items):
        where = f"items.json:{it.get('id', '#' + str(idx))}"
        iid = it.get("id")
        if not isinstance(iid, str) or not ID_RE.match(iid):
            rep.err(where, f"bad id {iid!r} (snake_case ASCII)")
            continue
        if iid in by_id:
            rep.err(where, "duplicate id")
        by_id[iid] = it

        check_i18n(rep, where, it.get("name"), "name")
        check_i18n(rep, where, it.get("desc"), "desc", DESC_MAX)

        cat = it.get("category")
        if cat not in CATEGORIES:
            rep.err(where, f"category {cat!r} not allowed")
        if not is_num(it.get("weight")) or it["weight"] <= 0:
            rep.err(where, "weight must be > 0 kg")
        elif it["weight"] > 60:
            rep.warn(where, f"weight {it['weight']} kg is very heavy")
        st = it.get("stack")
        if not is_int(st) or st < 1:
            rep.err(where, "stack must be an int >= 1")
        elif cat in UNIQUE_CATEGORIES and st != 1:
            rep.err(where, f"{cat} items must have stack 1")
        if not is_int(it.get("value")) or not 1 <= it["value"] <= 5:
            rep.err(where, "value must be an int 1-5")

        icon = it.get("icon")
        if not isinstance(icon, dict):
            rep.err(where, "icon missing")
        else:
            if icon.get("shape") not in ICON_SHAPES:
                rep.err(where, f"icon.shape {icon.get('shape')!r} not allowed")
            cols = icon.get("colors")
            if not isinstance(cols, list) or not 1 <= len(cols) <= 3:
                rep.err(where, "icon.colors must list 1-3 colours")
            else:
                for c in cols:
                    if not isinstance(c, str) or not HEX_RE.match(c):
                        rep.err(where, f"icon colour {c!r} is not #rrggbb")
                    elif vivid(c):
                        rep.warn(where, f"icon colour {c} is not muted")

        tags = it.get("tags")
        if not isinstance(tags, list):
            rep.err(where, "tags must be a list")
        else:
            for t in tags:
                if t not in TAGS:
                    rep.err(where, f"tag {t!r} not in the allowed tag list")
            if len(set(tags)) != len(tags):
                rep.err(where, "duplicate tags")

        if cat in BLOCK_CATEGORIES:
            blk = it.get(cat)
            if not isinstance(blk, dict):
                rep.err(where, f"missing '{cat}' block")
                continue
            check_block(rep, where, cat, blk, it)
        for other in BLOCK_CATEGORIES - {cat}:
            if other in it:
                rep.err(where, f"has a '{other}' block but category is {cat!r}")
    for rid in REQUIRED_ITEMS:
        if rid not in by_id:
            rep.err("items.json", f"required item '{rid}' missing")
    return by_id


def check_block(rep: Report, where: str, cat: str, b: dict, it: dict) -> None:
    if cat == "food":
        for k in ("calories", "hunger", "thirst", "spoil_hours", "rot_hours", "boredom",
                  "unhappiness", "uses", "poison_when_rotten"):
            if not is_num(b.get(k)):
                rep.err(where, f"food.{k} must be a number")
        if not isinstance(b.get("raw"), bool):
            rep.err(where, "food.raw must be a bool")
        for k in ("cooked_id", "needs_tool"):
            if not isinstance(b.get(k), str):
                rep.err(where, f"food.{k} must be a string")
        if is_num(b.get("hunger")) and not -100 <= b["hunger"] <= 100:
            rep.err(where, "food.hunger outside 0-100 scale")
        if is_num(b.get("spoil_hours")) and is_num(b.get("rot_hours")):
            if b["spoil_hours"] < 0 or b["rot_hours"] < b["spoil_hours"]:
                rep.err(where, "food.rot_hours must be >= spoil_hours >= 0")
        if is_int(b.get("uses")) is False or b.get("uses", 0) < 1:
            rep.err(where, "food.uses must be an int >= 1")
        if is_num(b.get("poison_when_rotten")) and not 0 <= b["poison_when_rotten"] <= 1:
            rep.err(where, "food.poison_when_rotten must be 0-1")
        if b.get("needs_tool") and b["needs_tool"] not in TAGS:
            rep.err(where, f"food.needs_tool {b['needs_tool']!r} is not a tag")
    elif cat == "drink":
        in_range(rep, where, b, "thirst", -100, 100)
        in_range(rep, where, b, "uses", 1, 100, integer=True)
        in_range(rep, where, b, "calories", 0, 3000)
        in_range(rep, where, b, "boredom", -100, 100)
        if not isinstance(b.get("tainted"), bool):
            rep.err(where, "drink.tainted must be a bool")
    elif cat == "medical":
        if b.get("action") not in MEDICAL_ACTIONS:
            rep.err(where, f"medical.action {b.get('action')!r} not allowed")
        in_range(rep, where, b, "power", 0.01, 3.0)
        in_range(rep, where, b, "uses", 1, 1000, integer=True)
        if b.get("action") == "bandage" and "sterile" not in it.get("tags", []) and \
                it["id"].startswith("sterile"):
            rep.err(where, "sterile bandage lacks the 'sterile' tag")
    elif cat == "melee":
        in_range(rep, where, b, "damage", 0.1, 5.0)
        in_range(rep, where, b, "range", 0.3, 3.0)
        in_range(rep, where, b, "arc", 5, 180)
        in_range(rep, where, b, "speed", 0.1, 3.0)
        in_range(rep, where, b, "stamina", 0, 30)
        in_range(rep, where, b, "noise", 0, 30)
        in_range(rep, where, b, "durability", 1, 10000, integer=True)
        in_range(rep, where, b, "crit", 0, 1)
        in_range(rep, where, b, "knockback", 0, 1)
        in_range(rep, where, b, "max_hits", 1, 5, integer=True)
        for k in ("two_handed", "blade"):
            if not isinstance(b.get(k), bool):
                rep.err(where, f"melee.{k} must be a bool")
        if b.get("visual") not in WEAPON_VISUALS:
            rep.err(where, f"melee.visual {b.get('visual')!r} is not a weapon sprite")
    elif cat == "firearm":
        in_range(rep, where, b, "damage", 0.1, 10.0)
        in_range(rep, where, b, "range", 1, 100)
        in_range(rep, where, b, "spread", 0, 45)
        in_range(rep, where, b, "rate", 0.05, 5)
        # Bows and crossbows (ammo caliber "bolt") are the one quiet ranged weapon.
        quiet = b.get("visual") in QUIET_RANGED_VISUALS
        in_range(rep, where, b, "noise", 2 if quiet else 35, 15 if quiet else 70)
        in_range(rep, where, b, "mag", 1, 100, integer=True)
        if "auto" in b and not isinstance(b.get("auto"), bool):
            rep.err(where, "firearm.auto must be a bool")
        if "sound" in b and not (isinstance(b.get("sound"), str) and ID_RE.match(b.get("sound"))):
            rep.err(where, "firearm.sound must be a sound id suffix (gun_<sound>)")
        in_range(rep, where, b, "reload", 0.1, 10)
        in_range(rep, where, b, "pellets", 1, 20, integer=True)
        in_range(rep, where, b, "durability", 1, 10000, integer=True)
        in_range(rep, where, b, "knockback", 0, 1)
        if not isinstance(b.get("two_handed"), bool):
            rep.err(where, "firearm.two_handed must be a bool")
        if b.get("visual") not in WEAPON_VISUALS:
            rep.err(where, f"firearm.visual {b.get('visual')!r} is not a weapon sprite")
        if not isinstance(b.get("ammo"), str):
            rep.err(where, "firearm.ammo must be an item id")
    elif cat == "ammo":
        if not isinstance(b.get("caliber"), str) or not b.get("caliber"):
            rep.err(where, "ammo.caliber must be a non-empty string")
        in_range(rep, where, b, "per_box", 1, 500, integer=True)
    elif cat == "clothing":
        if b.get("slot") not in CLOTHING_SLOTS:
            rep.err(where, f"clothing.slot {b.get('slot')!r} not allowed")
        if b.get("visual") not in CLOTHING_VISUALS:
            rep.err(where, f"clothing.visual {b.get('visual')!r} not allowed")
        for k in ("insulation", "wind", "bite", "scratch"):
            in_range(rep, where, b, k, 0, 1)
        if not isinstance(b.get("tint"), str) or not HEX_RE.match(b.get("tint", "")):
            rep.err(where, "clothing.tint must be #rrggbb")
    elif cat == "bag":
        in_range(rep, where, b, "capacity", 0.5, 60)
        in_range(rep, where, b, "reduction", 0, 0.9)
        if b.get("slot") not in BAG_SLOTS:
            rep.err(where, f"bag.slot {b.get('slot')!r} not allowed")
    elif cat == "book":
        sk = b.get("skill")
        if sk != "" and sk not in SKILLS:
            rep.err(where, f"book.skill {sk!r} is not a skill id")
        in_range(rep, where, b, "mult", 1.0, 10.0)
        in_range(rep, where, b, "max_level", 0, 10, integer=True)
        in_range(rep, where, b, "read_hours", 0.1, 48)
        in_range(rep, where, b, "boredom", -100, 100)
        in_range(rep, where, b, "stress", -100, 100)
        if sk and b.get("max_level", 0) < 1:
            rep.err(where, "skill book needs max_level >= 1")
    elif cat == "seed":
        if b.get("crop") not in CROPS:
            rep.err(where, f"seed.crop {b.get('crop')!r} is not a crop id")
        in_range(rep, where, b, "plants", 1, 50, integer=True)
    elif cat == "fuel":
        in_range(rep, where, b, "liters", 0.1, 100)
    elif cat == "fluid_container":
        in_range(rep, where, b, "capacity", 0.1, 200)
        if b.get("default") not in FLUID_DEFAULTS:
            rep.err(where, f"fluid_container.default {b.get('default')!r} not allowed")
    elif cat == "tool":
        in_range(rep, where, b, "durability", 1, 100000, integer=True)
    elif cat == "electronics":
        in_range(rep, where, b, "battery_hours", 0, 100000)


def check_item_refs(rep: Report, items: dict) -> None:
    for iid, it in items.items():
        where = f"items.json:{iid}"
        cat = it.get("category")
        blk = it.get(cat, {}) if isinstance(it.get(cat), dict) else {}
        if cat == "food":
            cid = blk.get("cooked_id", "")
            if cid:
                if cid not in items:
                    rep.err(where, f"cooked_id '{cid}' does not exist")
                elif items[cid].get("category") != "food":
                    rep.err(where, f"cooked_id '{cid}' is not a food item")
                elif cid == iid:
                    rep.err(where, "cooked_id points to itself")
        elif cat == "firearm":
            aid = blk.get("ammo")
            if aid not in items:
                rep.err(where, f"ammo '{aid}' does not exist")
            elif items[aid].get("category") != "ammo" and aid not in LOOSE_AMMO:
                rep.err(where, f"ammo '{aid}' is not an ammo item")
        elif cat == "seed":
            crop = blk.get("crop")
            if crop in CROPS and crop not in items:
                rep.err(where, f"crop '{crop}' has no harvest item with that id")
    used_ammo = {it["firearm"]["ammo"] for it in items.values()
                 if it.get("category") == "firearm" and isinstance(it.get("firearm"), dict)}
    for iid, it in items.items():
        if it.get("category") == "ammo" and iid not in used_ammo:
            rep.warn(f"items.json:{iid}", "ammo not used by any firearm")


# --------------------------------------------------------------------------- loot
def check_loot(rep: Report, tables: dict, items: dict) -> set:
    spawned: set[str] = set()
    for tid in REQUIRED_TABLES:
        if tid not in tables:
            rep.err("loot.json", f"required table '{tid}' missing")
    for tid, tb in tables.items():
        where = f"loot.json:{tid}"
        if not ID_RE.match(tid):
            rep.err(where, "table id must be snake_case")
        if tid not in REQUIRED_TABLES:
            rep.warn(where, "table id is not in the schema's required list")
        rolls = tb.get("rolls")
        if not (isinstance(rolls, list) and len(rolls) == 2 and all(is_int(r) for r in rolls)
                and 0 <= rolls[0] <= rolls[1]):
            rep.err(where, f"rolls must be [min, max] ints, 0 <= min <= max (got {rolls!r})")
        entries = tb.get("entries")
        if not isinstance(entries, list) or not entries:
            rep.err(where, "entries must be a non-empty list")
            continue
        seen = Counter()
        for e in entries:
            eid = e.get("id")
            seen[eid] += 1
            if eid not in items:
                rep.err(where, f"entry id '{eid}' does not exist")
                continue
            spawned.add(eid)
            if items[eid].get("category") == "memory":
                rep.err(where, f"'{eid}' is a memory; memories are placed by code")
            if not is_num(e.get("w")) or e["w"] <= 0:
                rep.err(where, f"'{eid}' weight w must be > 0")
            mn, mx = e.get("min"), e.get("max")
            if not (is_int(mn) and is_int(mx) and 1 <= mn <= mx):
                rep.err(where, f"'{eid}' needs ints 1 <= min <= max")
            if items[eid].get("category") == "firearm" and tid not in FIREARM_TABLES \
                    and eid not in TOY_FIREARMS:
                rep.warn(where, f"firearm '{eid}' outside police/farm/gun-cabinet tables")
        for eid, n in seen.items():
            if n > 1:
                rep.err(where, f"entry '{eid}' listed {n} times")
    return spawned


# --------------------------------------------------------------------------- recipes
def check_recipes(rep: Report, recipes: list, items: dict) -> tuple[set, set, set]:
    tag_index: dict[str, set] = {}
    for iid, it in items.items():
        for t in it.get("tags", []):
            tag_index.setdefault(t, set()).add(iid)
    outputs: set[str] = set()
    input_ids: set[str] = set()
    input_tags: set[str] = set()
    ids = Counter(r.get("id") for r in recipes)
    for r in recipes:
        rid = r.get("id")
        where = f"recipes.json:{rid}"
        if not isinstance(rid, str) or not ID_RE.match(rid):
            rep.err(where, "bad recipe id")
        if ids[rid] > 1:
            rep.err(where, "duplicate recipe id")
        check_i18n(rep, where, r.get("name"), "name")
        cat = r.get("category")
        if cat not in RECIPE_CATEGORIES:
            rep.err(where, f"category {cat!r} not allowed")
        station = r.get("station")
        if station not in STATIONS:
            rep.err(where, f"station {station!r} not allowed")
        if cat == "cooking" and station not in ("fire", "stove"):
            rep.err(where, "cooking recipes must use station 'fire' or 'stove'")
        if not is_num(r.get("minutes")) or r["minutes"] <= 0:
            rep.err(where, "minutes must be > 0")
        for side in ("inputs", "outputs"):
            lst = r.get(side)
            if not isinstance(lst, list) or not lst:
                rep.err(where, f"{side} must be a non-empty list")
                continue
            for e in lst:
                n = e.get("count")
                if not is_int(n) or n < 1:
                    rep.err(where, f"{side} count must be an int >= 1")
                has_id, has_tag = "id" in e, "tag" in e
                if side == "outputs" and not has_id:
                    rep.err(where, "outputs must reference item ids")
                    continue
                if has_id == has_tag:
                    rep.err(where, f"each {side[:-1]} needs exactly one of id/tag")
                    continue
                if has_id:
                    if e["id"] not in items:
                        rep.err(where, f"{side[:-1]} id '{e['id']}' does not exist")
                        continue
                    if items[e["id"]].get("category") == "memory":
                        rep.err(where, f"'{e['id']}' is a memory item")
                    (outputs if side == "outputs" else input_ids).add(e["id"])
                else:
                    t = e["tag"]
                    input_tags.add(t)
                    if t not in TAGS:
                        rep.err(where, f"input tag '{t}' not in the allowed tag list")
                    elif t not in tag_index:
                        rep.err(where, f"input tag '{t}' is on no item")
        tools = r.get("tools")
        if not isinstance(tools, list):
            rep.err(where, "tools must be a list of tags")
        else:
            for t in tools:
                if t not in TAGS:
                    rep.err(where, f"tool tag '{t}' not in the allowed tag list")
                elif t not in tag_index:
                    rep.err(where, f"tool tag '{t}' is on no item")
                input_tags.add(t)
        for field in ("skills", "xp"):
            d = r.get(field)
            if not isinstance(d, dict):
                rep.err(where, f"{field} must be an object")
                continue
            for sk, v in d.items():
                if sk not in SKILLS:
                    rep.err(where, f"{field} skill '{sk}' is not a skill id")
                if not is_num(v) or v < 0 or (field == "skills" and (not is_int(v) or v > 10)):
                    rep.err(where, f"{field}.{sk}={v!r} invalid")
        ins = {e.get("id") for e in r.get("inputs", []) if "id" in e}
        outs = {e.get("id") for e in r.get("outputs", [])}
        if ins & outs:
            rep.warn(where, f"outputs {sorted(ins & outs)} also consumed as inputs")
    if len(recipes) < TARGET_RECIPES:
        rep.err("recipes.json", f"{len(recipes)} recipes, target is {TARGET_RECIPES}+")
    # food needs_tool tags must be satisfiable
    for iid, it in items.items():
        nt = it.get("food", {}).get("needs_tool", "") if it.get("category") == "food" else ""
        if nt and nt not in tag_index:
            rep.err(f"items.json:{iid}", f"needs_tool tag '{nt}' is on no item")
    return outputs, input_ids, input_tags


# --------------------------------------------------------------------------- professions
def check_professions(rep: Report, profs: list, items: dict, trait_ids: set) -> set:
    given: set[str] = set()
    ids = [p.get("id") for p in profs]
    if set(ids) != PROFESSION_IDS or len(ids) != len(PROFESSION_IDS):
        rep.err("professions.json",
                f"profession ids must be exactly {sorted(PROFESSION_IDS)} (got {ids})")
    for p in profs:
        where = f"professions.json:{p.get('id')}"
        check_i18n(rep, where, p.get("name"), "name")
        check_i18n(rep, where, p.get("desc"), "desc")
        for sk, lv in (p.get("skills") or {}).items():
            if sk not in SKILLS:
                rep.err(where, f"skill '{sk}' is not a skill id")
            if not is_int(lv) or not 0 <= lv <= 10:
                rep.err(where, f"skills.{sk} must be an int 0-10")
        for sk, m in (p.get("xp_mult") or {}).items():
            if sk not in SKILLS:
                rep.err(where, f"xp_mult skill '{sk}' is not a skill id")
            if not is_num(m) or m <= 0:
                rep.err(where, f"xp_mult.{sk} must be > 0")
        for iid in p.get("items", []):
            if iid not in items:
                rep.err(where, f"starting item '{iid}' does not exist")
            given.add(iid)
        for tid in p.get("traits", []):
            if tid not in trait_ids:
                rep.err(where, f"granted trait '{tid}' does not exist")
        if not is_int(p.get("points")):
            rep.err(where, "points must be an int")
        cl = p.get("clothing", {})
        for k in ("top", "bottom"):
            if not isinstance(cl.get(k), str) or not HEX_RE.match(cl.get(k, "")):
                rep.err(where, f"clothing.{k} must be #rrggbb")
    pts = {p.get("id"): p.get("points") for p in profs}
    if is_int(pts.get("unemployed")) and any(
            is_int(v) and v > pts["unemployed"] for k, v in pts.items() if k != "unemployed"):
        rep.err("professions.json", "unemployed should grant the most trait points")
    return given


# --------------------------------------------------------------------------- traits
def check_traits(rep: Report, traits: list) -> set:
    by_id = {}
    for t in traits:
        tid = t.get("id")
        where = f"traits.json:{tid}"
        if not isinstance(tid, str) or not ID_RE.match(tid):
            rep.err(where, "bad trait id")
            continue
        if tid in by_id:
            rep.err(where, "duplicate trait id")
        by_id[tid] = t
        check_i18n(rep, where, t.get("name"), "name")
        check_i18n(rep, where, t.get("desc"), "desc")
        if not is_int(t.get("cost")) or t["cost"] == 0:
            rep.err(where, "cost must be a non-zero int")
        eff = t.get("effects")
        if not isinstance(eff, dict) or not eff:
            rep.err(where, "effects must be a non-empty object")
            continue
        for k, v in eff.items():
            if k not in TRAIT_EFFECTS:
                rep.err(where, f"effect key '{k}' not allowed")
            if not is_num(v):
                rep.err(where, f"effect {k} must be a number")
            elif k not in ADDITIVE_EFFECTS and v <= 0:
                rep.err(where, f"multiplier {k}={v} must be > 0")
            elif k not in ADDITIVE_EFFECTS and v == 1.0:
                rep.warn(where, f"multiplier {k}=1.0 has no effect")
    for tid, t in by_id.items():
        where = f"traits.json:{tid}"
        for x in t.get("exclusive", []):
            if x == tid:
                rep.err(where, "trait excludes itself")
            elif x not in by_id:
                rep.err(where, f"exclusive '{x}' does not exist")
            elif tid not in by_id[x].get("exclusive", []):
                rep.err(where, f"exclusivity with '{x}' is not symmetric")
    names_en = Counter(t["name"]["en"] for t in by_id.values() if isinstance(t.get("name"), dict))
    for n, c in names_en.items():
        if c > 1:
            rep.err("traits.json", f"trait name '{n}' used {c} times")
    pos = sum(1 for t in by_id.values() if is_int(t.get("cost")) and t["cost"] > 0)
    neg = sum(1 for t in by_id.values() if is_int(t.get("cost")) and t["cost"] < 0)
    if pos < TARGET_TRAITS_EACH or neg < TARGET_TRAITS_EACH:
        rep.err("traits.json", f"{pos} positive / {neg} negative; need {TARGET_TRAITS_EACH}+ each")
    return set(by_id)


# --------------------------------------------------------------------------- cross-file
# --------------------------------------------------------------------------- buildables
BUILD_KINDS = {"edge", "floor", "roof", "object"}
EDGE_KINDS = {"wall", "door", "window", "fence", "gate"}


def check_buildables(rep: Report, builds: list, items: dict, env: Path) -> tuple[set, set]:
    """Buildables: kinds, item/tag/skill references and atlas art. Returns the
    item ids and tags they consume, which count as uses of a material."""
    tag_index = {t for it in items.values() for t in it.get("tags", [])}
    def frames(name: str, key: str) -> set:
        try:
            return set(json.loads((env / name).read_text(encoding="utf-8"))[key])
        except (OSError, ValueError, KeyError):
            rep.err(f"sprites/env/{name}", "missing or unreadable atlas metadata")
            return set()
    walls = {f.split("_n_")[0] for f in frames("walls.json", "frames") if "_n_" in f}
    floors, roofs, props = frames("floors.json", "frames"), frames("roofs.json", "frames"), frames("props.json", "props")
    used_ids: set[str] = set()
    used_tags: set[str] = set()
    ids = Counter(b.get("id") for b in builds)
    for b in builds:
        bid = b.get("id")
        where = f"buildables.json:{bid}"
        if not isinstance(bid, str) or not ID_RE.match(bid) or ids[bid] > 1:
            rep.err(where, "bad or duplicate buildable id")
        check_i18n(rep, where, b.get("name"), "name")
        kind = b.get("kind")
        if kind not in BUILD_KINDS:
            rep.err(where, f"kind {kind!r} not allowed")
        if "station" in b:
            # Crafting.check reads it as a station needed nearby, not one provided.
            rep.err(where, "a buildable 'station' is a requirement to build it, not what it provides")
        if not is_num(b.get("minutes")) or b["minutes"] <= 0:
            rep.err(where, "minutes must be > 0")
        if kind == "edge":
            if b.get("edge_kind", "wall") not in EDGE_KINDS:
                rep.err(where, f"edge_kind {b.get('edge_kind')!r} not allowed")
            mat = str(b.get("material", ""))
            if mat.removesuffix("_built") not in walls:
                rep.err(where, f"wall material '{mat}' has no frames in walls.json")
        elif kind == "floor":
            name = str(b.get("floor", ""))
            n = b.get("variants", 1)
            names = [name] if not is_int(n) or n <= 1 else [name.removesuffix("_0") + f"_{i}" for i in range(n)]
            for fl in names:
                if fl not in floors:
                    rep.err(where, f"floor '{fl}' is not in floors.json")
        elif kind == "roof":
            if b.get("roof") not in roofs:
                rep.err(where, f"roof '{b.get('roof')}' is not in roofs.json")
        elif kind == "object" and b.get("prop") not in props:
            rep.err(where, f"prop '{b.get('prop')}' is not in props.json")
        for e in b.get("inputs", []):
            if "id" in e:
                if e["id"] not in items:
                    rep.err(where, f"input id '{e['id']}' does not exist")
                used_ids.add(e["id"])
            elif e.get("tag") not in tag_index:
                rep.err(where, f"input tag '{e.get('tag')}' is on no item")
            else:
                used_tags.add(e["tag"])
            if not is_int(e.get("count")) or e["count"] < 1:
                rep.err(where, "input count must be an int >= 1")
        for t in b.get("tools", []):
            if t not in tag_index:
                rep.err(where, f"tool tag '{t}' is on no item")
            used_tags.add(t)
        for sk, v in b.get("skills", {}).items():
            if sk not in SKILLS or not is_int(v) or not 0 <= v <= 10:
                rep.err(where, f"skills.{sk}={v!r} invalid")
    return used_ids, used_tags


def check_cross(rep: Report, items: dict, spawned: set, outputs: set, given: set,
                input_ids: set, input_tags: set, recipes: list) -> None:
    cooked_targets = {it["food"]["cooked_id"] for it in items.values()
                      if it.get("category") == "food" and it.get("food", {}).get("cooked_id")}
    obtainable = spawned | outputs | given | cooked_targets | CODE_PLACED
    for iid in items:
        retired = items[iid].get("retired")
        if retired:
            # A cut item stays defined so old saves keep it, but nothing
            # hands it out any more: it must point at an item that exists.
            if retired not in items or items[retired].get("retired"):
                rep.err(f"items.json:{iid}", f"retired: replacement {retired!r} is not a live item")
            if iid in spawned or iid in outputs or iid in given:
                rep.err(f"items.json:{iid}", "retired item is still handed out")
            continue
        if iid not in obtainable:
            rep.err(f"items.json:{iid}",
                    "unobtainable: in no loot table, recipe output or starting kit")
    cooking_inputs = {e["id"] for r in recipes if r.get("station") in ("fire", "stove")
                      for e in r.get("inputs", []) if "id" in e}
    for iid, it in items.items():
        f = it.get("food") if it.get("category") == "food" else None
        if f and f.get("raw") and not f.get("cooked_id") and iid not in cooking_inputs:
            rep.err(f"items.json:{iid}",
                    "raw food with no cooked_id is not an input of any fire/stove recipe")
    # Materials and misc items have no use of their own: they must feed a recipe,
    # carry a capability tag, or be one of the ids the game code handles directly.
    code_handled = {
        "car_battery", "tire", "spark_plug", "generator_parts", "cigarettes", "town_map",
        "cassette_blank", "soap", "molotov", "trap_kit", "campfire_kit", "rain_barrel_kit",
        "tin_can_alarm", "metal_sheet", "nails", "screws", "plank", "log", "rope",
        "sheet_rope", "purification_tablets",
    } | BR_CODE_HANDLED
    for iid, it in items.items():
        if it.get("category") in ("material", "misc"):
            tagged_use = set(it.get("tags", [])) & (input_tags | {
                "light_source", "fuel_source", "bait", "pen", "firestarter"})
            if iid not in input_ids and not tagged_use and iid not in code_handled:
                rep.warn(f"items.json:{iid}", "material/misc with no recipe use or capability")


# --------------------------------------------------------------------------- main
def check_catalog(rep: Report, cat: dict, tables: dict, item_ids: set, item_tags: set) -> None:
    """catalog.json: every loot table the game rolls belongs to exactly one
    place (or is listed as unused), and every id it names exists."""
    W = "catalog.json"
    placed: dict = {}
    for pid, p in cat.get("places", {}).items():
        check_i18n(rep, f"{W} place {pid}", p.get("name"), "name")
        for t in p.get("tables", []):
            if t not in tables:
                rep.err(W, f"place {pid}: unknown loot table '{t}'")
            if t in placed:
                rep.err(W, f"loot table '{t}' is in places {placed[t]} and {pid}")
            placed[t] = pid
    for t in cat.get("unused_tables", []):
        if t not in tables:
            rep.err(W, f"unused_tables: unknown loot table '{t}'")
        placed.setdefault(t, "(unused)")
    for t in tables:
        if t not in placed:
            rep.err(W, f"loot table '{t}' has no place: add it to a place or to unused_tables")
    methods = cat.get("methods", {})
    for mid, m in methods.items():
        check_i18n(rep, f"{W} method {mid}", m, mid)
    for iid, ms in cat.get("extra_sources", {}).items():
        if iid not in item_ids:
            rep.err(W, f"extra_sources: unknown item '{iid}'")
        for m in ms:
            if m not in methods:
                rep.err(W, f"extra_sources {iid}: unknown method '{m}'")
    for tag, txt in cat.get("tag_uses", {}).items():
        if tag not in item_tags:
            rep.err(W, f"tag_uses: no item has tag '{tag}'")
        check_i18n(rep, f"{W} tag_uses {tag}", txt, tag)
    r = cat.get("rarity", {})
    if not (is_num(r.get("common")) and is_num(r.get("uncommon")) and 0 < r["uncommon"] < r["common"] <= 1):
        rep.err(W, "rarity needs 0 < uncommon < common <= 1")


QUADRANTS = {"hq", "depot", "camp", "market"}
MISSION_TYPES = {"fetch", "kill", "visit"}


def check_npcs(rep: Report, doc: dict, tables: dict, item_ids: set, strings: dict) -> None:
    """npcs.json: every role, loot table, item and building type a survivor
    names exists, every number has the right shape, and each role has its
    strings (npc_role_<role>_f/_m, npc_hello_<role>)."""
    W = "npcs.json"
    t = doc.get("trade", {})
    tp = t.get("tier_price")
    if not (isinstance(tp, list) and len(tp) >= 6 and all(is_num(v) for v in tp)
            and all(a <= b for a, b in zip(tp, tp[1:]))):
        rep.err(W, "trade.tier_price needs 6+ non-decreasing numbers (index = item value 0-5)")
    for k in ("wear_loss", "stale_factor", "buy_rate"):
        if not (is_num(t.get(k)) and 0 <= t[k] <= 1):
            rep.err(W, f"trade.{k} must be a number in [0, 1]")
    for k in ("stock_rolls", "stock_cap", "restock_hours"):
        if not (is_num(t.get(k)) and t[k] > 0):
            rep.err(W, f"trade.{k} must be a positive number")
    for iid in t.get("bundle_by_item", {}):
        if iid not in item_ids:
            rep.err(W, f"trade.bundle_by_item: unknown item '{iid}'")
    m = doc.get("missions", {})
    for k in ("fetch_mult", "per_kill", "visit_value", "reward_rolls", "cooldown_hours"):
        if not (is_num(m.get(k)) and m[k] > 0):
            rep.err(W, f"missions.{k} must be a positive number")
    names = doc.get("names", {})
    for k in ("f", "m", "last"):
        if not (isinstance(names.get(k), list) and len(names[k]) >= 5):
            rep.err(W, f"names.{k} needs at least 5 names")
    roles = doc.get("roles", {})
    order = doc.get("role_order", [])
    if sorted(order) != sorted(roles):
        rep.err(W, "role_order must list every role exactly once")
    for rid, r in roles.items():
        where = f"{W} role {rid}"
        if r.get("quadrant") not in QUADRANTS:
            rep.err(where, f"quadrant must be one of {sorted(QUADRANTS)}")
        a = r.get("anchor", {})
        if not (isinstance(a, dict) and len(a) == 1 and ("building" in a or "prop" in a)):
            rep.err(where, "anchor must be {\"building\": type} or {\"prop\": type}")
        elif "building" in a and "bt_" + str(a["building"]) not in strings:
            rep.err(where, f"anchor: unknown building type '{a['building']}'")
        for k in ("stock", "rewards"):
            if not r.get(k):
                rep.err(where, f"{k} needs at least one loot table")
            for tb in r.get(k, []):
                if tb not in tables:
                    rep.err(where, f"{k}: unknown loot table '{tb}'")
        if not r.get("missions"):
            rep.err(where, "needs at least one mission template")
        for i, mt in enumerate(r.get("missions", [])):
            mw = f"{where} mission {i}"
            ty = mt.get("type")
            if ty not in MISSION_TYPES:
                rep.err(mw, f"type must be one of {sorted(MISSION_TYPES)}")
            if ty == "fetch" and mt.get("id") not in item_ids:
                rep.err(mw, f"unknown item '{mt.get('id')}'")
            if ty == "visit" and "bt_" + str(mt.get("btype")) not in strings:
                rep.err(mw, f"unknown building type '{mt.get('btype')}'")
            if ty in ("fetch", "kill"):
                n = mt.get("n")
                if not (isinstance(n, list) and len(n) == 2 and all(is_int(v) for v in n) and 1 <= n[0] <= n[1]):
                    rep.err(mw, "n must be [min, max] with 1 <= min <= max")
        for g in ("f", "m"):
            if f"npc_role_{rid}_{g}" not in strings:
                rep.err(where, f"missing string npc_role_{rid}_{g}")
        if f"npc_hello_{rid}" not in strings:
            rep.err(where, f"missing string npc_hello_{rid}")


# Highest cover pattern of the palette shader (v0.9: 15 dots, 16 patchwork).
MAX_PATTERN = 16


def check_wardrobe(rep: Report, doc: dict, items: dict, prof_ids: set, chars: dict, npc_doc: dict | None) -> None:
    """wardrobe.json: every slot, garment, accessory and decal is well formed,
    names a real item or overlay sheet (both bodies for torso overlays), and
    every preset, profession look, item mapping and survivor outfit uses
    pieces that exist, in their own slot, with a colour set that exists."""
    W = "wardrobe.json"
    slots = doc.get("slots", {})
    kinds = {"garment": "garments", "accessory": "accessories", "decal": "decals"}
    if not slots or any(v not in kinds for v in slots.values()):
        rep.err(W, f"slots must map each slot to one of {sorted(kinds)}")
    hexre = re.compile(r"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$")
    overlays = chars.get("overlays", {})
    layers = chars.get("layers", {})
    pieces: dict = {}
    for kind, sec in kinds.items():
        for pid, d in doc.get(sec, {}).items():
            where = f"{W} {sec} {pid}"
            if pid in pieces:
                rep.err(where, "id used twice")
            pieces[pid] = d
            check_i18n(rep, where, d.get("name"), "name")
            if slots.get(d.get("slot")) != kind:
                rep.err(where, f"slot '{d.get('slot')}' is not a {kind} slot")
            cols = d.get("variants", d.get("colors", []))
            if not cols:
                rep.err(where, "needs at least one colour set")
            for c in cols:
                for h in (c if isinstance(c, list) else [c]):
                    if h != "none" and not (isinstance(h, str) and hexre.match(h)):
                        rep.err(where, f"bad colour '{h}' (#rrggbb, #rrggbbaa or 'none')")
            if kind == "garment":
                if d.get("item") not in items:
                    rep.err(where, f"unknown item '{d.get('item')}'")
                ncol = min((len(c) for c in cols if isinstance(c, list)), default=1)
                for cv in d.get("cover", []):
                    ok = (isinstance(cv, list) and 3 <= len(cv) <= 8 and all(is_num(v) for v in cv)
                          and 3 <= cv[0] <= 15 and cv[0] != 11 and 0 <= cv[1] <= cv[2] <= 15
                          and (len(cv) < 4 or 0 <= cv[3] <= MAX_PATTERN)
                          and all(0 <= int(i) < max(ncol, 6) for i in cv[6:8]))
                    if not ok:
                        rep.err(where, f"bad cover entry {cv} ([part 3-15 (not 11), v0, v1 <= 15, pattern 0-{MAX_PATTERN}, "
                                       f"param, outer, colour index, colour index 2])")
                if not d.get("cover"):
                    rep.err(where, "cover is empty")
                sh = d.get("shell")
                if sh is not None:
                    if sh not in chars.get("shells", {}):
                        rep.err(where, f"no clothing shell '{sh}' (run gen_characters.py)")
                    elif any(f"shell_{sh}{sx}_{a}" not in layers for sx in ("", "_f") for a in ("stand", "ground")):
                        rep.err(where, f"shell '{sh}' is missing a sheet for one body")
                pid_ = d.get("print")
                if pid_ is not None:
                    if not (PRINTS_DIR / f"{pid_}.png").is_file():
                        rep.err(where, f"no print image '{pid_}' (run gen_prints.py)")
                    if sh is None or f"print_{sh}_stand" not in layers:
                        rep.err(where, f"print '{pid_}' needs a shell with a print map")
                for pr in d.get("prints", []):
                    if not (isinstance(pr, list) and len(pr) >= 2 and is_int(pr[0]) and 3 <= pr[0] <= 10
                            and isinstance(pr[1], list) and len(pr[1]) == 4):
                        rep.err(where, f"bad prints entry {pr} ([part 3-10, [du0, du1, v0, v1], colour index])")
            elif kind == "accessory":
                ov = d.get("overlay")
                if ov not in overlays or f"{ov}_stand" not in layers or f"{ov}_ground" not in layers:
                    rep.err(where, f"no overlay sheet '{ov}' (run gen_characters.py)")
                elif overlays[ov] == "torso" and f"{ov}_f_stand" not in layers:
                    rep.err(where, f"overlay '{ov}' has no female-body sheet")
                pid_ = d.get("print")
                if pid_ is not None:
                    if not (PRINTS_DIR / f"{pid_}.png").is_file():
                        rep.err(where, f"no print image '{pid_}' (run gen_prints.py)")
                    if f"print_{ov}_stand" not in layers:
                        rep.err(where, f"overlay '{ov}' has no print map for '{pid_}'")
                hc = d.get("hair_clip")
                if hc is not None and not (is_num(hc) and 0 <= hc <= 2):
                    rep.err(where, "hair_clip must be a number in [0, 2]")
            else:
                r = d.get("rect")
                if not (is_int(d.get("part")) and 3 <= d["part"] <= 10 and isinstance(r, list) and len(r) == 4
                        and all(is_num(v) for v in r)):
                    rep.err(where, "decal needs part (3-10) and rect [du0, du1, v0, v1]")
    for old, new in doc.get("replaced", {}).items():
        if old in pieces:
            rep.err(f"{W} replaced {old}", "a cut piece is still defined")
        if new not in pieces:
            rep.err(f"{W} replaced {old}", f"replacement {new!r} is not a piece")
    for slot, pal in doc.get("palettes", {}).items():
        if slot not in slots:
            rep.err(f"{W} palettes {slot}", "unknown slot")
        for k in ("main", "second"):
            cols = pal.get(k, [])
            if not cols or any(not hexre.match(str(c)) for c in cols):
                rep.err(f"{W} palettes {slot}.{k}", "needs a list of #rrggbb colours")
    for key in ("hair", "beards"):
        ids = [h.get("id") for h in doc.get(key, [])]
        if len(ids) != len(set(ids)) or not ids:
            rep.err(W, f"{key}: ids must be unique and not empty")
        for h in doc.get(key, []):
            check_i18n(rep, f"{W} {key} {h.get('id')}", h.get("name"), "name")
            hid = h.get("id")
            if hid in ("bald", "none"):
                continue
            base = ("hair_" + hid) if key == "hair" else ("beard" if hid == "short" else "beard_" + hid)
            if f"{base}_stand" not in layers:
                rep.err(f"{W} {key} {hid}", f"no overlay sheet '{base}'")

    def check_refs(where: str, refs: dict, pair: bool) -> None:
        for slot, r in refs.items():
            pid, v = (r[0], r[1]) if pair else (r.get("g"), r.get("v", 0))
            d = pieces.get(pid)
            if d is None:
                rep.err(where, f"{slot}: unknown piece '{pid}'")
                continue
            if d.get("slot") != slot:
                rep.err(where, f"{slot}: '{pid}' belongs in slot '{d.get('slot')}'")
            if not (is_int(v) and 0 <= v < len(d.get("variants", d.get("colors", [])))):
                rep.err(where, f"{slot}: '{pid}' has no colour set {v}")

    for p in doc.get("presets", []):
        check_i18n(rep, f"{W} preset {p.get('id')}", p.get("name"), "name")
        for sx in ("m", "f"):
            check_refs(f"{W} preset {p.get('id')} {sx}", p.get(sx, {}), False)
    for pid, p in doc.get("professions", {}).items():
        if pid not in prof_ids:
            rep.err(W, f"professions: unknown profession '{pid}'")
        for sx in ("m", "f"):
            check_refs(f"{W} profession {pid} {sx}", p.get(sx, {}), False)
    for pid in prof_ids - set(doc.get("professions", {})):
        rep.warn(W, f"profession '{pid}' has no starting look (uses the plain one)")
    for iid, m in doc.get("items", {}).items():
        if iid not in items:
            rep.err(W, f"items: unknown item '{iid}'")
        pid = m.get("g", m.get("a"))
        if pid not in pieces:
            rep.err(W, f"items {iid}: unknown piece '{pid}'")
    for iid, it in items.items():
        c = it.get("clothing")
        if c and c.get("slot") in CLOTHING_SLOTS - {"head"} and iid not in doc.get("items", {}):
            rep.err(W, f"clothing item '{iid}' has no look in 'items'")
    # finds: every look a found item may get exists and belongs to that item.
    for iid, looks in doc.get("finds", {}).items():
        if iid not in items:
            rep.err(W, f"finds: unknown item '{iid}'")
            continue
        if iid not in doc.get("items", {}):
            rep.err(W, f"finds {iid}: item has no default look in 'items'")
        for lid in looks:
            d = doc.get("garments", {}).get(lid) or doc.get("accessories", {}).get(lid)
            if d is None:
                rep.err(W, f"finds {iid}: unknown piece '{lid}'")
            elif d.get("item") != iid:
                rep.err(W, f"finds {iid}: piece '{lid}' belongs to item '{d.get('item')}'")
    if npc_doc:
        for rid, r in npc_doc.get("roles", {}).items():
            o = r.get("outfit")
            if isinstance(o, dict):
                check_refs(f"npcs.json role {rid} outfit", o, True)


def gd_dict_keys(src: str, const: str) -> set:
    """Top-level keys of a `const NAME := { "key": ... }` dictionary in a
    GDScript file: the lines that open an entry one tab in."""
    m = re.search(r"^const " + const + r" := \{\n(.*?)^\}", src, re.S | re.M)
    return set(re.findall(r'^\t"([a-z0-9_]+)":', m.group(1), re.M)) if m else set()


def check_levels(rep: Report, doc: dict, building_gd: Path, strings: dict) -> None:
    """levels.json: the pocket area sits wholly south of the map with a gap
    between slots, every building type and room it names exists in
    building_gen.gd, and the chances and floor counts are in range."""
    W = "levels.json"
    src = building_gd.read_text(encoding="utf-8")
    types, rooms = gd_dict_keys(src, "TYPES"), gd_dict_keys(src, "ROOMS")
    if not types or not rooms:
        rep.err(W, f"could not read TYPES/ROOMS from {building_gd.name}")
        return
    sectors = int(re.search(r"const SECTORS := (\d+)", (building_gd.parent / "world_data.gd")
                            .read_text(encoding="utf-8")).group(1))
    p = doc.get("pocket", {})
    if not all(is_int(p.get(k)) for k in ("row0", "spacing", "columns")):
        rep.err(W, "pocket needs integer row0, spacing and columns")
    else:
        if p["row0"] < sectors + 2:
            rep.err(W, f"pocket.row0 must be >= {sectors + 2}: a pocket's 3x3 load must not reach the map")
        if p["spacing"] < 2:
            rep.err(W, "pocket.spacing must be >= 2 so neighbouring levels never load together")
        if 1 + p["spacing"] * (p["columns"] - 1) >= sectors:
            rep.err(W, f"pocket.columns x spacing must fit in the {sectors} sectors of a row")
    for k in ("visual_max_storeys", "landing_clear_radius"):
        if not (is_num(doc.get(k)) and doc[k] > 0):
            rep.err(W, f"{k} must be a positive number")
    for bt, t in doc.get("types", {}).items():
        where = f"{W} type {bt}"
        if bt not in types:
            rep.err(where, "unknown building type (not in BuildingGen.TYPES)")
        if "bt_" + bt not in strings:
            rep.err(where, f"missing string bt_{bt}")
        for k in ("up_chance", "basement_chance"):
            if k in t and not (is_num(t[k]) and 0 <= t[k] <= 1):
                rep.err(where, f"{k} must be in [0, 1]")
        if t.get("up_chance", 0) > 0:
            up = t.get("up")
            if not (isinstance(up, list) and len(up) == 2 and all(is_int(v) for v in up)
                    and 1 <= up[0] <= up[1] <= 20):
                rep.err(where, "up must be [min, max] with 1 <= min <= max <= 20")
            if "upper" not in t and "upper_layout" not in t:
                rep.err(where, "has floors above but no upper or upper_layout")
        if t.get("basement_chance", 0) > 0 and "basement" not in t:
            rep.err(where, "has a basement chance but no basement layout")
        if t.get("upper_layout") not in (None, "bsp", "apartments"):
            rep.err(where, "upper_layout must be bsp or apartments")
        if t.get("top_layout") not in (None, "laje"):
            rep.err(where, "top_layout must be laje")
        if t.get("top_layout") == "laje" and t.get("basement_chance", 0) > 0:
            rep.err(where, "a laje building has no basement")
        if "min_area" in t and not (is_int(t["min_area"]) and t["min_area"] > 0):
            rep.err(where, "min_area must be a positive integer")
        for part in ("upper", "basement"):
            spec = t.get(part)
            if spec is None:
                continue
            for rid in spec.get("rooms", []):
                if rid not in rooms:
                    rep.err(where, f"{part}: unknown room '{rid}'")
            for k in ("min_room", "max_area", "depth"):
                if k in spec and not (is_int(spec[k]) and spec[k] > 0):
                    rep.err(where, f"{part}.{k} must be a positive integer")


VEHICLE_CONTEXTS = ("rua", "favela", "orla", "carnaval")
VEHICLE_NUMS = ("speed_mult", "accel_mult", "steer_mult", "fuel_l", "fuel_mult", "noise_mult")


def check_gather(rep: Report, data: Path, items: dict) -> set:
    """Trees of balance "gather" (balance.json and balance_*.json, merged):
    every tree with logs is a prop of the atlas and every extra item a tree
    drops (a coconut palm's coconuts) is a known item. Returns those items,
    which are obtainable by felling."""
    gather: dict = {}
    for p in family_paths(data, "balance"):
        doc = json.loads(p.read_text(encoding="utf-8"))
        g = doc.get("gather") if isinstance(doc, dict) else None
        if isinstance(g, dict):
            for k, v in g.items():
                if isinstance(v, dict) and isinstance(gather.get(k), dict):
                    gather[k] = {**gather[k], **v}
                else:
                    gather[k] = v
    props_p = data.parent / "sprites" / "env" / "props.json"
    props = json.loads(props_p.read_text(encoding="utf-8")).get("props", {}) if props_p.exists() else {}
    for tree, r in (gather.get("tree_logs") or {}).items():
        if props and tree not in props:
            rep.err(f"balance gather.tree_logs:{tree}", "not a prop of the atlas")
        if not (isinstance(r, list) and len(r) == 2 and all(is_int(v) for v in r) and r[0] <= r[1]):
            rep.err(f"balance gather.tree_logs:{tree}", f"expects [min, max] whole numbers, got {r!r}")
    dropped: set = set()
    for tree, extra in (gather.get("tree_extra") or {}).items():
        if tree not in (gather.get("tree_logs") or {}):
            rep.err(f"balance gather.tree_extra:{tree}", "drops items but has no tree_logs entry (cannot be felled)")
        for iid, r in (extra or {}).items():
            if items and iid not in items:
                rep.err(f"balance gather.tree_extra:{tree}", f"unknown item {iid!r}")
            if not (isinstance(r, list) and len(r) == 2 and all(is_int(v) for v in r) and r[0] <= r[1]):
                rep.err(f"balance gather.tree_extra:{tree}.{iid}", f"expects [min, max] whole numbers, got {r!r}")
            dropped.add(iid)
    return dropped


def check_vehicle_models(rep: Report, data: Path, loot: dict | None) -> None:
    """vehicle_models.json (v0.9 Brazilian vehicles, VehicleModels): kinds,
    models with sprites and names, positive tuning, loot tables, trio
    settings and the spawn weights of every Brazilian context."""
    p = data / "vehicle_models.json"
    if not p.exists():
        return
    where = p.name
    doc = _read_doc(rep, p)
    if doc is None:
        return
    kinds, models = doc.get("kinds", {}), doc.get("models", {})
    meta_p = data.parent / "sprites" / "env" / "vehicles.json"
    sprites = json.loads(meta_p.read_text(encoding="utf-8")).get("models", {}) if meta_p.exists() else {}
    strings: dict = {}
    for f in sorted((data.parent / "i18n").glob("*.json")):
        strings.update(json.loads(f.read_text(encoding="utf-8")))
    for mid, m in models.items():
        w = f"{where}:{mid}"
        if m.get("kind") not in kinds:
            rep.err(w, f"unknown kind {m.get('kind')!r}")
        if mid not in sprites:
            rep.err(w, "no sprites in sprites/env/vehicles.json")
        check_i18n(rep, w, strings.get("vehicle_" + mid), "vehicle_" + mid)
        for k in VEHICLE_NUMS:
            if k in m and not (is_num(m[k]) and m[k] > 0):
                rep.err(w, f"{k} must be > 0")
        tk = m.get("trunk_kg", 0)
        if not (is_num(tk) and tk >= 0):
            rep.err(w, "trunk_kg must be >= 0")
        tl = m.get("trunk_loot")
        if tl is not None and loot is not None and tl not in loot:
            rep.err(w, f"trunk_loot '{tl}' is not a loot table")
    for k, v in (doc.get("trio") or {}).items():
        if is_num(v) and v <= 0 and k != "off_battery":
            rep.err(f"{where}:trio", f"{k} must be > 0")
    spawn = doc.get("spawn", {})
    for ctx in VEHICLE_CONTEXTS:
        table = spawn.get(ctx)
        if not isinstance(table, dict) or not table:
            rep.err(f"{where}:spawn", f"context '{ctx}' missing")
            continue
        for mid, wgt in table.items():
            if mid not in models:
                rep.err(f"{where}:spawn.{ctx}", f"unknown model '{mid}'")
            if not (is_num(wgt) and wgt >= 0):
                rep.err(f"{where}:spawn.{ctx}", f"weight of '{mid}' must be >= 0")
        if sum(w for w in table.values() if is_num(w)) <= 0:
            rep.err(f"{where}:spawn.{ctx}", "weights sum to 0")
    for mid in doc.get("alley_models", []):
        if models.get(mid, {}).get("kind") != "moto":
            rep.err(f"{where}:alley_models", f"'{mid}' is not a motorbike")


# ---- story mode -------------------------------------------------------------

STORY_TEXT_KEYS = ("obj", "title", "sub", "done_text", "text", "label", "missing", "note", "radio")
STORY_TARGET_KEYS = ("at", "to", "from", "teleport", "marker", "clear", "zombies_near", "down_near", "face")
STORY_CAST_KEYS = ("cast_off", "follow", "stay", "protect", "unprotect", "alive", "dead", "overrun")


def check_story(rep: Report, data: Path, item_ids: set, strings: dict) -> int:
    """Story chapter scripts: every text key, place, person, vehicle, item,
    clue, sound, music track and step jump they name must exist. Returns
    how many chapters were checked."""
    sdir = data / "story"
    if not sdir.exists():
        return 0
    book = json.loads((sdir / "story_book.json").read_text(encoding="utf-8"))
    smap = json.loads((sdir / "story_map.json").read_text(encoding="utf-8"))
    cast_doc = json.loads((sdir / "story_cast.json").read_text(encoding="utf-8"))
    places = set(smap.get("places", {}))
    routes = {k[:-len("_route")] for k in smap if k.endswith("_route")}
    cast_ids = set(cast_doc.get("cast", {}))
    clues = set(book.get("clues", {}))
    audio_p = data.parent / "audio" / "audio.json"
    audio = json.loads(audio_p.read_text(encoding="utf-8")) if audio_p.exists() else {}
    sfx = set(audio.get("sfx", {})) if isinstance(audio.get("sfx"), dict) else set()
    music = {f.stem for f in (data.parent / "audio" / "music").glob("*.wav")} | {"none", ""}
    for cid, c in book.get("clues", {}).items():
        for k in ("title", "text"):
            if c.get(k) not in strings:
                rep.err("story_book.json", f"clue {cid}: missing text {c.get(k)}")
    for kind, e in book.get("endings", {}).items():
        for k in [e.get("title"), e.get("sub")] + [sl.get("text") for sl in e.get("slides", [])]:
            if k and k not in strings:
                rep.err("story_book.json", f"ending {kind}: missing text {k}")
    chapters = book.get("chapters", [])
    for chid in chapters:
        f = sdir / f"story_ch_{chid}.json"
        if not f.exists():
            rep.err("story_book.json", f"chapter {chid} has no file {f.name}")
            continue
        ch = json.loads(f.read_text(encoding="utf-8"))
        where = f.name
        step_ids = {st.get("id") for st in ch.get("steps", [])}
        vehicles: set = set()

        def walk_vehicles(v):
            if isinstance(v, dict):
                if isinstance(v.get("vehicle"), dict):
                    vehicles.add(v["vehicle"].get("id"))
                for x in v.values():
                    walk_vehicles(x)
            elif isinstance(v, list):
                for x in v:
                    walk_vehicles(x)
        walk_vehicles(ch)
        for k in ("title", "subtitle", "done_text"):
            if ch.get(k) and ch[k] not in strings:
                rep.err(where, f"missing text {ch[k]}")
        if ch.get("start", {}).get("place") not in places:
            rep.err(where, f"start place {ch.get('start', {}).get('place')} is not on the story map")

        def target(t, ctx):
            if not isinstance(t, str) or t in ("", "player"):
                return
            base = t.rsplit("+", 1)[0] if "+" in t[1:] else t
            if base in ("player", "deadline"):   # the player; a countdown to the deadline
                return
            kind, _, ident = base.partition(":")
            if not ident:
                kind, ident = "", base
            if kind == "place" and ident not in places:
                rep.err(where, f"{ctx}: unknown place {ident}")
            elif kind == "cast" and ident not in cast_ids:
                rep.err(where, f"{ctx}: unknown person {ident}")
            elif kind == "vehicle" and ident not in vehicles:
                rep.err(where, f"{ctx}: vehicle {ident} is never placed in this chapter")
            elif kind == "route":
                if ident.rsplit(":", 1)[0] not in routes:
                    rep.err(where, f"{ctx}: unknown route {ident}")
            elif kind == "hotspot":
                pass
            elif kind == "" and ident not in places and ident not in cast_ids:
                rep.err(where, f"{ctx}: {ident} is neither a place nor a person")

        def walk(v, ctx):
            if isinstance(v, list):
                for x in v:
                    walk(x, ctx)
                return
            if not isinstance(v, dict):
                return
            ctx = str(v.get("id", ctx)) if "steps" not in v else ctx
            for k, x in v.items():
                if k in STORY_TEXT_KEYS and isinstance(x, str) and x and x not in strings:
                    rep.err(where, f"{ctx}: missing text {x}")
                elif k in STORY_TARGET_KEYS and isinstance(x, str):
                    target(x, ctx)
                elif k == "near" and isinstance(x, list):
                    for t in x:
                        target(t, ctx)
                elif k in ("say",) and isinstance(x, list):
                    for line in x:
                        if line[0] not in cast_ids and line[0] not in ("player", ""):
                            rep.err(where, f"{ctx}: unknown speaker {line[0]}")
                        if line[1] not in strings:
                            rep.err(where, f"{ctx}: missing text {line[1]}")
                elif k == "bark" and isinstance(x, list):
                    if x[1] not in strings:
                        rep.err(where, f"{ctx}: missing text {x[1]}")
                elif k in ("goto", "fail_goto") and isinstance(x, str) and x not in step_ids:
                    rep.err(where, f"{ctx}: jump to unknown step {x}")
                elif k in ("give", "take", "needs", "has") and x:
                    iid = x[0] if isinstance(x, list) else (x.get("item") if isinstance(x, dict) else x)
                    if iid not in item_ids:
                        rep.err(where, f"{ctx}: unknown item {iid}")
                elif k == "clue" and isinstance(x, str) and x not in clues:
                    rep.err(where, f"{ctx}: clue {x} is not in story_book.json")
                elif k == "sfx" and sfx and x not in sfx:
                    rep.err(where, f"{ctx}: unknown sound {x}")
                elif k == "music" and isinstance(x, str) and x not in music:
                    rep.err(where, f"{ctx}: unknown music {x}")
                elif k in STORY_CAST_KEYS and isinstance(x, str) and x not in cast_ids:
                    rep.err(where, f"{ctx}: unknown person {x}")
                elif k in ("cast", "kill") and isinstance(x, (dict, str)):
                    pid = x.get("id") if isinstance(x, dict) else x
                    if pid not in cast_ids:
                        rep.err(where, f"{ctx}: unknown person {pid}")
                if k == "who" and x not in cast_ids:
                    rep.err(where, f"{ctx}: unknown person {x}")
                walk(x, ctx)
        walk(ch.get("init", []), "init")
        walk(ch.get("steps", []), "steps")
    return len(chapters)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--data", default=str(Path(__file__).resolve().parents[2] / "assets" / "data"),
                    help="directory holding the JSON files (default: assets/data)")
    ap.add_argument("--quiet", action="store_true", help="hide warnings")
    args = ap.parse_args()
    data = Path(args.data)
    rep = Report()

    # items_extra.json holds code-owned memory items and items_story.json the
    # story mode's quest items: no loot, no recipes, so they skip the item
    # rules but count as known ids below (check_story checks the story ones).
    items_l = load_list_family(rep, data, "items", "items", skip=CODE_OWNED_ITEMS)
    loot = load_loot_family(rep, data)
    recipes = load_list_family(rep, data, "recipes", "recipes")
    profs = load(rep, data / "professions.json", "professions", list)
    traits = load(rep, data / "traits.json", "traits", list)
    builds = load_list_family(rep, data, "buildables", "buildables")

    items = check_items(rep, items_l) if items_l is not None else {}
    if items:
        check_item_refs(rep, items)
        if len(items) < TARGET_ITEMS:
            rep.err("items.json", f"{len(items)} items, target is {TARGET_ITEMS}+")
    spawned = check_loot(rep, loot, items) if loot is not None else set()
    outputs, input_ids, input_tags = (check_recipes(rep, recipes, items)
                                      if recipes is not None else (set(), set(), set()))
    if builds is not None and items:
        b_ids, b_tags = check_buildables(rep, builds, items, data.parent / "sprites" / "env")
        input_ids |= b_ids
        input_tags |= b_tags
    trait_ids = check_traits(rep, traits) if traits is not None else set()
    given = check_professions(rep, profs, items, trait_ids) if profs is not None else set()
    cat_doc = load_catalog_family(rep, data)
    catalog = cat_doc.get("places") if cat_doc is not None else None
    if not isinstance(catalog, dict):
        if cat_doc is not None:
            rep.err("catalog.json", 'top level must be {"places": dict}')
        catalog = None
    if catalog is not None and loot is not None:
        all_items = list(items_l or [])
        for extra_name in CODE_OWNED_ITEMS:
            extra_p = data / extra_name
            if extra_p.exists():
                all_items += json.loads(extra_p.read_text(encoding="utf-8")).get("items", [])
        check_catalog(rep, cat_doc, loot, {i.get("id") for i in all_items},
                      {t for i in all_items for t in i.get("tags", [])})
    npcs = load(rep, data / "npcs.json", "roles", dict)
    if npcs is not None and loot is not None:
        npc_doc = json.loads((data / "npcs.json").read_text(encoding="utf-8"))
        strings: dict = {}
        for f in sorted((data.parent / "i18n").glob("*.json")):
            strings.update(json.loads(f.read_text(encoding="utf-8")))
        all_ids = {i.get("id") for i in (items_l or [])}
        for extra_name in CODE_OWNED_ITEMS:
            extra_p = data / extra_name
            if extra_p.exists():
                all_ids |= {i.get("id") for i in json.loads(extra_p.read_text(encoding="utf-8")).get("items", [])}
        check_npcs(rep, npc_doc, loot, all_ids, strings)
    levels = load(rep, data / "levels.json", "types", dict)
    if levels is not None:
        lv_strings: dict = {}
        for f in sorted((data.parent / "i18n").glob("*.json")):
            lv_strings.update(json.loads(f.read_text(encoding="utf-8")))
        check_levels(rep, json.loads((data / "levels.json").read_text(encoding="utf-8")),
                     data.parents[1] / "src" / "world" / "building_gen.gd", lv_strings)
    wardrobe = load(rep, data / "wardrobe.json", "garments", dict)
    if wardrobe is not None and items:
        chars_p = data.parent / "sprites" / "characters" / "characters.json"
        chars = json.loads(chars_p.read_text(encoding="utf-8")) if chars_p.exists() else {}
        npc_doc2 = json.loads((data / "npcs.json").read_text(encoding="utf-8")) if (data / "npcs.json").exists() else None
        check_wardrobe(rep, json.loads((data / "wardrobe.json").read_text(encoding="utf-8")), items,
                       {p.get("id") for p in (profs or [])}, chars, npc_doc2)
    check_vehicle_models(rep, data, loot)
    st_strings: dict = {}
    for f in sorted((data.parent / "i18n").glob("*.json")):
        st_strings.update(json.loads(f.read_text(encoding="utf-8")))
    st_items = {i.get("id") for i in (items_l or [])}
    for extra_name in CODE_OWNED_ITEMS:
        if (data / extra_name).exists():
            st_items |= {i.get("id") for i in json.loads((data / extra_name).read_text(encoding="utf-8")).get("items", [])}
    n_story = check_story(rep, data, st_items, st_strings)
    given |= check_gather(rep, data, items)
    if items and None not in (loot, recipes, profs):
        check_cross(rep, items, spawned, outputs, given, input_ids, input_tags, recipes)

    # ---- summary
    print("DEAD CITY data validation —", data)
    if items:
        cats = Counter(it.get("category") for it in items.values())
        print(f"  items:       {len(items)}  (" +
              ", ".join(f"{c} {n}" for c, n in sorted(cats.items())) + ")")
    if loot is not None:
        n_entries = sum(len(t.get("entries", [])) for t in loot.values())
        print(f"  loot tables: {len(loot)}  ({n_entries} entries)")
    if recipes is not None:
        rc = Counter(r.get("category") for r in recipes)
        print(f"  recipes:     {len(recipes)}  (" +
              ", ".join(f"{c} {n}" for c, n in sorted(rc.items())) + ")")
    if builds is not None:
        bk = Counter(b.get("kind") for b in builds)
        print(f"  buildables:  {len(builds)}  (" +
              ", ".join(f"{c} {n}" for c, n in sorted(bk.items())) + ")")
    if catalog is not None:
        print(f"  catalog:     {len(catalog)} places")
    if npcs is not None:
        print(f"  survivors:   {len(npcs)} roles per safe zone")
    if levels is not None:
        print(f"  levels:      {len(levels)} building types with floors or basements")
    if wardrobe is not None:
        print(f"  wardrobe:    {len(wardrobe)} garments")
    if n_story:
        print(f"  story:       {n_story} chapters")
    if profs is not None:
        print(f"  professions: {len(profs)}")
    if traits is not None:
        pos = sum(1 for t in traits if is_int(t.get("cost")) and t["cost"] > 0)
        neg = sum(1 for t in traits if is_int(t.get("cost")) and t["cost"] < 0)
        print(f"  traits:      {len(traits)}  ({pos} positive, {neg} negative)")

    if rep.warnings and not args.quiet:
        print(f"\nWARNINGS ({len(rep.warnings)}):")
        for w in rep.warnings:
            print("  -", w)
    if rep.errors:
        print(f"\nERRORS ({len(rep.errors)}):")
        for e in rep.errors:
            print("  -", e)
        print(f"\nFAIL: {len(rep.errors)} error(s), {len(rep.warnings)} warning(s)")
        return 1
    print(f"\nOK: 0 errors, {len(rep.warnings)} warning(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
