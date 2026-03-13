# card_library.gd
# Autoload as "CardLibrary"
# No class_name — autoload scripts must not declare class_name.
# Lives in: res://scripts/autoload/card_library.gd
#
# ── Pool identities ───────────────────────────────────────────────────────────
#   GLOBAL       — utility/sustain, no class/weapon flavour
#   FERAL        — augmentation, setup, timing; never direct damage
#   CLAWS        — raw physical damage, no status
#   DAGGER       — bleed application and bleed synergy
#   BRUTE        — shield, guard, heavy hits
#   SHIELD       — brute weapon: protection + counter damage
#   MAGIC        — magic damage, mana manipulation
#   ORB          — magic weapon: arcane projectiles and spell synergy
#
# ── Rarity rule ───────────────────────────────────────────────────────────────
#   starter   — always available, never drops as loot, altar-locked
#   common    — loot drops (battles, chests, low events); player starts with none
#   uncommon  — mid-tier loot / shop
#   rare      — high-tier loot / shop
#   legendary — unique cards, one copy per deck
#
# ── Deck size ─────────────────────────────────────────────────────────────────
#   Min 10 cards to equip a deck. Max 15.
#   Starters give ~8–10 cards; player loots their way to minimum if short.

extends Node

var _all: Dictionary = {}   # id → CardData

func _ready() -> void:
	_register_globals()
	_register_feral()
	_register_claws()
	_register_dagger()
	_register_brute()
	_register_shield()
	_register_magic()
	_register_orb()

# ── Query ─────────────────────────────────────────────────────────────────────
func get_card(id: String) -> CardData:
	return _all.get(id, null)

func get_pool(pool: String) -> Array[CardData]:
	var result: Array[CardData] = []
	for card in _all.values():
		if card.pool == pool:
			result.append(card)
	return result

func get_loot_pool(pool: String) -> Array[CardData]:
	# Only non-starter cards — used for drops and altar offerings
	var result: Array[CardData] = []
	for card in _all.values():
		if card.pool == pool and not card.is_starter:
			result.append(card)
	return result

func get_pool_by_rarity(pool: String, rarity: String) -> Array[CardData]:
	var result: Array[CardData] = []
	for card in _all.values():
		if card.pool == pool and card.rarity == rarity:
			result.append(card)
	return result

func get_loot_by_rarity(rarity: String) -> Array[CardData]:
	# All non-starter cards of a given rarity across all pools — for loot tables
	var result: Array[CardData] = []
	for card in _all.values():
		if card.rarity == rarity and not card.is_starter:
			result.append(card)
	return result

# ── Internal add helper ───────────────────────────────────────────────────────
func _add(id: String, dname: String, pool: String, cost: int,
		  rarity: String, desc: String,
		  effects: Dictionary = {}, starter: bool = false) -> void:
	var c         := CardData.new()
	c.id          = id
	c.dname       = dname
	c.pool        = pool
	c.cost        = cost
	c.rarity      = rarity
	c.description = desc
	c.effects     = effects
	c.is_starter  = starter
	c.art_path    = "res://assets/cards/%s.png" % id
	_all[id]      = c

# =============================================================================
# GLOBAL — utility, sustain, energy. No class or weapon flavour.
# =============================================================================
func _register_globals() -> void:

	# ── Starters ──────────────────────────────────────────────────────────────
	_add("crude_potion",   "Crude Potion",   "global", 2, "starter",
		"Heal 15 HP.",
		{ "heal": 15 }, true)

	_add("dirty_bandage",  "Dirty Bandage",  "global", 1, "starter",
		"Heal 3 HP per turn for 3 turns.",
		{ "heal_over_time": 3, "duration": 3 }, true)

	_add("rummage",        "Rummage",        "global", 1, "starter",
		"Draw 1 card.",
		{ "draw": 1 }, true)

	_add("catch_breath",   "Catch Breath",   "global", 0, "starter",
		"Gain 1 energy.",
		{ "gain_energy": 1 }, true)

	_add("scrap_shield",   "Scrap Shield",   "global", 1, "starter",
		"Gain 8 Shield.",
		{ "shield": 8 }, true)

	_add("exhaust",        "Exhaust",        "global", 0, "starter",
		"Discard 1 card from your hand. Gain 1 energy.",
		{ "discard": 1, "gain_energy": 1 }, true)

	# ── Commons (loot) ────────────────────────────────────────────────────────
	_add("potion",         "Potion",         "global", 2, "common",
		"Heal 20 HP.",
		{ "heal": 20 })

	_add("bandage",        "Bandage",        "global", 1, "common",
		"Heal 5 HP per turn for 3 turns.",
		{ "heal_over_time": 5, "duration": 3 })

	_add("surge",          "Surge",          "global", 0, "common",
		"Gain 1 energy.",
		{ "gain_energy": 1 })

	_add("blood_price",    "Blood Price",    "global", 0, "common",
		"Take 10 damage. Gain 3 energy.",
		{ "self_damage": 10, "gain_energy": 3 })

	_add("quick_draw",     "Quick Draw",     "global", 0, "common",
		"Draw 1 card.",
		{ "draw": 1 })

	# ── Uncommons (loot) ──────────────────────────────────────────────────────
	_add("feint",          "Feint",          "global", 1, "uncommon",
		"The enemy's next 2 attacks each have a 30% chance to miss.",
		{ "enemy_miss_chance": 0.30, "miss_attacks": 2 })

	_add("cleanse",        "Cleanse",        "global", 1, "uncommon",
		"Remove all negative effects from yourself.",
		{ "cleanse_self": true })

	_add("second_wind",    "Second Wind",    "global", 2, "uncommon",
		"Heal 10 HP. Draw 1 card.",
		{ "heal": 10, "draw": 1 })

	# ── Rares (loot) ──────────────────────────────────────────────────────────
	_add("elixir",         "Elixir",         "global", 3, "rare",
		"Heal 40 HP.",
		{ "heal": 40 })

# =============================================================================
# FERAL — augmentation only; amplifies weapon cards, never deals direct damage
# =============================================================================
func _register_feral() -> void:

	# ── Starters ──────────────────────────────────────────────────────────────
	_add("feral_instinct", "Feral Instinct", "feral", 1, "starter",
		"Draw 2 cards.",
		{ "draw": 2 }, true)

	_add("dodge",          "Dodge",          "feral", 2, "starter",
		"Negate the next enemy attack entirely.",
		{ "dodge_next": true }, true)

	_add("focus",          "Focus",          "feral", 1, "starter",
		"Your next card gains +20% crit chance. Fizzles if that card has no numeric application.",
		{ "next_crit_bonus": 0.20 }, true)

	# ── Commons (loot) ────────────────────────────────────────────────────────
	_add("prepare",        "Prepare",        "feral", 2, "common",
		"Your next card is played twice.",
		{ "next_card_double": true })

	_add("weapon_coat",    "Weapon Coat",    "feral", 1, "common",
		"Next status application gains +3 extra stacks.",
		{ "bonus_stacks": 3 })

	_add("predatory_eye",  "Predatory Eye",  "feral", 1, "common",
		"Your next attack deals +6 damage.",
		{ "next_attack_bonus": 6 })

	_add("wild_sense",     "Wild Sense",     "feral", 1, "common",
		"Draw 1 card. If the enemy has any status, draw 1 more.",
		{ "draw": 1, "conditional_draw": 1, "condition_any_status": true })

	# ── Uncommons (loot) ──────────────────────────────────────────────────────
	_add("exploit",        "Exploit",        "feral", 0, "uncommon",
		"If enemy has 5 or more status stacks, draw 2 cards.",
		{ "conditional_draw": 2, "condition_stacks": 5 })

	_add("in_the_zone",    "In The Zone",    "feral", 2, "uncommon",
		"Each card played this turn costs 1 less energy.",
		{ "cost_reduction_this_turn": 1 })

# =============================================================================
# CLAWS — raw physical damage; no status, no bleed
# Identity: uses the unit's own HP as a resource — self-damage is the playstyle
# =============================================================================
func _register_claws() -> void:

	# ── Starters ──────────────────────────────────────────────────────────────
	_add("rake",            "Rake",            "claws", 1, "starter",
		"Deal 6 damage.",
		{ "damage": 6 }, true)

	_add("tear",            "Tear",            "claws", 2, "starter",
		"Deal 11 damage.",
		{ "damage": 11 }, true)

	_add("pounce",          "Pounce",          "claws", 3, "starter",
		"Deal 16 damage.",
		{ "damage": 16 }, true)

	_add("glancing_blow",   "Glancing Blow",   "claws", 1, "starter",
		"Deal 4 damage. Draw 1 card.",
		{ "damage": 4, "draw": 1 }, true)

	_add("reckless_swipe",  "Reckless Swipe",  "claws", 2, "starter",
		"Deal 18 damage. Take 5 damage.",
		{ "damage": 18, "self_damage": 5 }, true)

	_add("wild_flurry",     "Wild Flurry",     "claws", 3, "starter",
		"Deal 3 damage three times.",
		{ "damage": 3, "hits": 3 }, true)

	# ── Commons (loot) ────────────────────────────────────────────────────────
	_add("lunge",           "Lunge",           "claws", 1, "common",
		"Deal 5 damage. Draw 1 card.",
		{ "damage": 5, "draw": 1 })

	_add("claw_storm",      "Claw Storm",      "claws", 3, "common",
		"Deal 4 damage three times.",
		{ "damage": 4, "hits": 3 })

	_add("savage_blow",     "Savage Blow",     "claws", 3, "common",
		"Deal 20 damage. Take 4 damage.",
		{ "damage": 20, "self_damage": 4 })

	_add("brutal_swipe",    "Brutal Swipe",    "claws", 2, "common",
		"Deal 9 damage.",
		{ "damage": 9 })

# =============================================================================
# DAGGER — bleed weapon; applies and exploits bleed stacks
# =============================================================================
func _register_dagger() -> void:

	# ── Starters ──────────────────────────────────────────────────────────────
	_add("nick",           "Nick",           "dagger", 1, "starter",
		"Deal 3 damage. Apply 1 Bleed.",
		{ "damage": 3, "bleed": 1 }, true)

	_add("gash",           "Gash",           "dagger", 2, "starter",
		"Deal 6 damage. Apply 2 Bleed.",
		{ "damage": 6, "bleed": 2 }, true)

	# ── Commons (loot) ────────────────────────────────────────────────────────
	_add("lacerate",       "Lacerate",       "dagger", 2, "common",
		"Deal 5 damage. Apply 3 Bleed.",
		{ "damage": 5, "bleed": 3 })

	_add("bleed_out",      "Bleed Out",      "dagger", 2, "common",
		"Apply 5 Bleed.",
		{ "bleed": 5 })

	_add("serrated_slash", "Serrated Slash", "dagger", 2, "common",
		"Deal 10 damage. Apply 2 Bleed. Take 3 damage.",
		{ "damage": 10, "bleed": 2, "self_damage": 3 })

	_add("deep_cut",       "Deep Cut",       "dagger", 2, "common",
		"Deal 3 damage. Apply 2 Bleed. Draw 1 card.",
		{ "damage": 3, "bleed": 2, "draw": 1 })

# =============================================================================
# BRUTE — heavy defence and guard; class cards never deal direct damage alone
# =============================================================================
func _register_brute() -> void:

	# ── Starters ──────────────────────────────────────────────────────────────
	_add("guard",          "Guard",          "brute", 1, "starter",
		"Reduce the next physical hit taken by 40%.",
		{ "guard_percent": 40 }, true)

	_add("iron_hide",      "Iron Hide",      "brute", 2, "starter",
		"Reduce all damage taken by 20% for 2 turns.",
		{ "damage_reduction_percent": 20, "duration": 2 }, true)

	# ── Commons (loot) ────────────────────────────────────────────────────────
	_add("brace",          "Brace",          "brute", 1, "common",
		"Reduce the next physical hit taken by 25%. Draw 1 card.",
		{ "guard_percent": 25, "draw": 1 })

	_add("endure",         "Endure",         "brute", 0, "common",
		"Take 5 damage. Reduce next hit taken by 50%.",
		{ "self_damage": 5, "guard_percent": 50 })

# =============================================================================
# SHIELD — brute starter weapon; protection and counter damage
# =============================================================================
func _register_shield() -> void:

	# ── Starters ──────────────────────────────────────────────────────────────
	_add("raise_shield",   "Raise Shield",   "shield", 1, "starter",
		"Gain 15 Shield.",
		{ "shield": 15 }, true)

	_add("shield_bash",    "Shield Bash",    "shield", 2, "starter",
		"Deal 6 damage. Gain 10 Shield.",
		{ "damage": 6, "shield": 10 }, true)

	# ── Commons (loot) ────────────────────────────────────────────────────────
	_add("bulwark",        "Bulwark",        "shield", 2, "common",
		"Gain 20 Shield.",
		{ "shield": 20 })

	_add("counter_stance", "Counter Stance", "shield", 2, "common",
		"Gain 12 Shield. Deal 4 damage.",
		{ "shield": 12, "damage": 4 })

# =============================================================================
# MAGIC — arcane amplification; class cards shape spells, not raw hits
# =============================================================================
func _register_magic() -> void:

	# ── Starters ──────────────────────────────────────────────────────────────
	_add("magic_shield",   "Magic Shield",   "magic", 1, "starter",
		"Gain 15 Arcane Shield.",
		{ "magic_shield": 15 }, true)

	_add("arcane_focus",   "Arcane Focus",   "magic", 1, "starter",
		"Your next spell deals +6 damage.",
		{ "next_spell_bonus": 6 }, true)

	# ── Commons (loot) ────────────────────────────────────────────────────────
	_add("mana_tap",       "Mana Tap",       "magic", 0, "common",
		"Gain 1 energy. Your next card costs 1 more.",
		{ "gain_energy": 1, "next_card_cost_increase": 1 })

	_add("blink",          "Blink",          "magic", 1, "common",
		"Negate the next enemy attack. Draw 1 card.",
		{ "dodge_next": true, "draw": 1 })

# =============================================================================
# ORB — magic starter weapon; arcane projectiles and spell combos
# =============================================================================
func _register_orb() -> void:

	# ── Starters ──────────────────────────────────────────────────────────────
	_add("orb_strike",     "Orb Strike",     "orb", 2, "starter",
		"Deal 10 magic damage.",
		{ "magic_damage": 10 }, true)

	_add("arcane_bolt",    "Arcane Bolt",    "orb", 1, "starter",
		"Deal 6 magic damage. Draw 1 card.",
		{ "magic_damage": 6, "draw": 1 }, true)

	# ── Commons (loot) ────────────────────────────────────────────────────────
	_add("void_pulse",     "Void Pulse",     "orb", 2, "common",
		"Deal 8 magic damage.",
		{ "magic_damage": 8 })

	_add("spark",          "Spark",          "orb", 1, "common",
		"Deal 4 magic damage twice.",
		{ "magic_damage": 4, "hits": 2 })
