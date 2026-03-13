# weapon_library.gd
# Autoload as "WeaponLibrary" — depends on Enums.
# No class_name — autoload scripts must not declare class_name.
# Lives in: res://scripts/autoload/weapon_library.gd

extends Node

var _weapons: Dictionary = {}

func _ready() -> void:
	_register_all()

func get_weapon(id: String) -> WeaponData:
	return _weapons.get(id, null)

func get_starter_weapons_for_class(class_tag: String) -> Array:
	var result: Array = []
	for w in _weapons.values():
		if w.tier == 1 and class_tag in w.get_meta("allowed_classes", []):
			result.append(w)
	return result

# id, display_name, tag, weapon_type, description, allowed_classes,
# is_signature, tier, crit_chance, crit_multiplier
func _make(id: String, dname: String, tag: String, wtype: int,
		desc: String, allowed: Array,
		sig: bool = false, tier: int = 1,
		crit_chance: float = 0.05, crit_mult: float = 1.5) -> void:
	var w            := WeaponData.new()
	w.id             = id
	w.display_name   = dname
	w.weapon_tag     = tag
	w.weapon_type    = wtype
	w.description    = desc
	w.is_signature   = sig
	w.tier           = tier
	w.crit_chance    = crit_chance
	w.crit_multiplier = crit_mult
	w.set_meta("allowed_classes", allowed)
	_weapons[id]     = w

func _register_all() -> void:

	# ── Feral signature ───────────────────────────────────────────────────────
	# Claws: raw physical, high crit, uses own HP as resource
	_make("basic_claws",    "Claws",         "claws",   Enums.WeaponType.CLAWS,
		"Raw physical strikes. High crit chance. Uses your own HP as a resource.",
		["feral_class"], true, 1,
		0.10, 1.5)   # 10% crit, 150% damage

	# ── Brute signature ───────────────────────────────────────────────────────
	# Shield: protection and counter — low crit, high reliability
	_make("basic_shield",   "Shield",        "shield",  Enums.WeaponType.SHIELD,
		"Absorb attacks and punish enemies. Brute signature.",
		["brute_class"], true, 1,
		0.03, 1.5)   # 3% crit — shields don't crit often

	# ── Magic signature ───────────────────────────────────────────────────────
	# Orb: arcane projectiles — moderate crit, magic damage type
	_make("basic_orb",      "Orb",           "orb",     Enums.WeaponType.ORB,
		"Arcane projectiles and spell amplification. Magic signature.",
		["magic_class"], true, 1,
		0.07, 1.5)   # 7% crit

	# ── Unlockable weapons (tier 1 — found during runs) ───────────────────────
	_make("basic_dagger",   "Dagger",        "dagger",  Enums.WeaponType.DAGGER,
		"Swift blades that open wounds and stack Bleed.",
		["feral_class", "magic_class"], false, 1,
		0.08, 1.5)   # 8% crit — fast weapon

	_make("basic_axe",      "Axe",           "axe",     Enums.WeaponType.AXE,
		"Heavy swings with punishing impact.",
		["feral_class", "brute_class"], false, 1,
		0.06, 1.75)  # 6% crit but harder hit — 175% crit damage

	_make("basic_knuckles", "Knuckles",      "knuckles", Enums.WeaponType.KNUCKLES,
		"Bare-fist fury. Fast and relentless.",
		["feral_class", "brute_class"], false, 1,
		0.08, 1.5)

	_make("basic_sword",    "Sword",         "sword",   Enums.WeaponType.SWORD,
		"Balanced weapon. Any class can wield it.",
		["feral_class", "brute_class", "magic_class"], false, 1,
		0.07, 1.5)

	_make("basic_mace",     "Mace",          "mace",    Enums.WeaponType.MACE,
		"Crushing blows that ignore part of enemy armour.",
		["brute_class", "magic_class"], false, 1,
		0.04, 1.75)  # Low crit, high multiplier — slow but devastating

	_make("basic_spear",    "Spear",         "spear",   Enums.WeaponType.SPEAR,
		"Reach weapon. Strikes before the enemy can counter.",
		["feral_class"], false, 1,
		0.06, 1.5)

	_make("basic_staff",    "Staff",         "staff",   Enums.WeaponType.STAFF,
		"Channelled spells with wide area potential.",
		["magic_class", "feral_class"], false, 1,
		0.06, 1.5)

	_make("basic_tome",     "Tome",          "tome",    Enums.WeaponType.TOME,
		"Ancient knowledge. High magic damage, Magic class only.",
		["magic_class"], false, 1,
		0.05, 2.0)   # Low crit, but crits deal double — high risk high reward

	# ── Tier 2 — unlocked via loot / merchant ─────────────────────────────────
	_make("poison_dagger",  "Poison Dagger", "poison_dagger", Enums.WeaponType.POISON_DAGGER,
		"Coated blade that builds lethal toxin stacks.",
		["feral_class", "magic_class"], false, 2,
		0.08, 1.5)
