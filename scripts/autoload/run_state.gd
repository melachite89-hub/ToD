# run_state.gd
# Autoload as "RunState"
# No class_name — autoload scripts must not declare class_name.
# Lives in: res://scripts/autoload/run_state.gd
#
# Map is stored as stages. Each stage has 1 or 2 node options.
# Player must choose one option per stage. Unchosen options are locked off.
#
# map_stages structure:
# [
#   {
#     "options": [
#       { "type": int, "id": String, "completed": bool, "is_faction": bool, "faction_tier": int }
#     ],
#     "chosen_index": int   # -1 = not chosen yet, 0 or 1 = chosen option index
#   },
#   ...
# ]

extends Node

# ── Persistent hub data ──────────────────────────────────────────────────────
var roster: Array           = []   # Array[UnitData] — persists between runs
var active_unit: UnitData   = null # unit currently assigned for next run
var unlocked_weapons: Dictionary = {}  # { "unit_id": Array[String] }
var unlocked_cards:   Dictionary = {}  # { "unit_id": Array[String] } — permanent card collection per unit

# ── Run data ─────────────────────────────────────────────────────────────────
var unit: UnitData          = null
var deck: Array             = []
var destination_id: String  = ""
var destination_name: String= ""
var map_stages: Array       = []
var current_stage_index: int= 0
var run_active: bool        = false
var gold: int               = 0

# ── Signals ──────────────────────────────────────────────────────────────────
signal active_unit_changed
signal run_started
signal run_ended(result: int)
signal deck_updated
signal map_updated

# ── Roster / Active unit ─────────────────────────────────────────────────────
func set_active_unit(u: UnitData) -> void:
	active_unit = u
	active_unit_changed.emit()

func has_active_unit() -> bool:
	return active_unit != null

# ── Weapon unlocks ────────────────────────────────────────────────────────────
func unlock_weapon_for_unit(unit_id: String, weapon_id: String) -> void:
	if not unlocked_weapons.has(unit_id):
		unlocked_weapons[unit_id] = []
	var arr: Array = unlocked_weapons[unit_id] as Array
	if not arr.has(weapon_id):
		arr.append(weapon_id)

func is_weapon_unlocked(u: UnitData, weapon: WeaponData) -> bool:
	# Signature weapons are always available — they're the class default
	# Every other weapon (including tier-1) must be explicitly unlocked
	if weapon.is_signature:
		return true
	if not unlocked_weapons.has(u.id):
		return false
	return (unlocked_weapons[u.id] as Array).has(weapon.id)

func get_weapons_for_unit(u: UnitData) -> Array:
	var class_tag: String = _unit_class_tag(u.unit_class)
	var result: Array = []
	for w: WeaponData in WeaponLibrary._weapons.values():
		var allowed: Array = w.get_meta("allowed_classes", []) as Array
		if class_tag in allowed:
			result.append(w)
	return result

func _unit_class_tag(cls: int) -> String:
	match cls:
		Enums.UnitClass.FERAL:       return "feral_class"
		Enums.UnitClass.BRUTE:       return "brute_class"
		Enums.UnitClass.MAGIC:       return "magic_class"
		Enums.UnitClass.BERSERKER:   return "feral_class"   # Feral > Brute hybrid: feral weapon pools
		Enums.UnitClass.HEXBLADE:    return "feral_class"   # Feral > Magic hybrid: feral weapon pools
		Enums.UnitClass.SAVAGE:      return "brute_class"   # Brute > Feral hybrid: brute weapon pools
		Enums.UnitClass.SPELLBREAKER:return "brute_class"   # Brute > Magic hybrid: brute weapon pools
		Enums.UnitClass.SPELLBLADE:  return "magic_class"   # Magic > Feral hybrid: magic weapon pools
		Enums.UnitClass.BATTLEMAGE:  return "magic_class"   # Magic > Brute hybrid: magic weapon pools
		_: return "feral_class"

# ── Card unlocks (permanent collection) ──────────────────────────────────────
func unlock_card_for_unit(u: UnitData, card_id: String) -> void:
	if not unlocked_cards.has(u.id):
		unlocked_cards[u.id] = []
	var arr: Array = unlocked_cards[u.id] as Array
	if not arr.has(card_id):
		arr.append(card_id)

func is_card_unlocked(u: UnitData, card_id: String) -> bool:
	if not unlocked_cards.has(u.id):
		return false
	return (unlocked_cards[u.id] as Array).has(card_id)

func get_unlocked_card_ids(u: UnitData) -> Array:
	return unlocked_cards.get(u.id, []) as Array

# ── Start / End ───────────────────────────────────────────────────────────────
func start_run(p_unit: UnitData, p_deck: Array,
			   p_dest_id: String, p_dest_name: String,
			   p_stages: Array) -> void:
	unit                = p_unit
	deck                = p_deck
	destination_id      = p_dest_id
	destination_name    = p_dest_name
	map_stages          = p_stages
	current_stage_index = 0
	run_active          = true
	gold                = 0
	unit.init_for_run()
	run_started.emit()

func end_run(result: int) -> void:
	run_active = false
	run_ended.emit(result)

# ── Current stage/node ────────────────────────────────────────────────────────
func get_current_stage() -> Dictionary:
	if current_stage_index < map_stages.size():
		return map_stages[current_stage_index]
	return {}

func get_current_node() -> Dictionary:
	var stage := get_current_stage()
	if stage.is_empty():
		return {}
	var idx: int = stage.get("chosen_index", -1)
	if idx == -1:
		# Stage not chosen yet — if only 1 option it's auto-chosen
		if stage["options"].size() == 1:
			return stage["options"][0]
		return {}
	return stage["options"][idx]

func choose_option(option_index: int) -> void:
	if current_stage_index >= map_stages.size():
		return
	map_stages[current_stage_index]["chosen_index"] = option_index
	map_updated.emit()

func complete_current_node() -> void:
	var stage := get_current_stage()
	if stage.is_empty():
		return
	var idx: int = stage.get("chosen_index", 0)
	map_stages[current_stage_index]["options"][idx]["completed"] = true

func advance_to_next_stage() -> void:
	current_stage_index += 1
	map_updated.emit()

func is_run_complete() -> bool:
	return current_stage_index >= map_stages.size()

# ── Deck ──────────────────────────────────────────────────────────────────────
func add_card(card: CardData) -> void:
	deck.append(card)
	deck_updated.emit()

func remove_card(card_id: String) -> bool:
	for i in range(deck.size()):
		if deck[i].id == card_id:
			deck.remove_at(i)
			deck_updated.emit()
			return true
	return false

# ── Unit ──────────────────────────────────────────────────────────────────────
func heal_unit(amount: int) -> void:
	if unit:
		unit.heal(amount)
