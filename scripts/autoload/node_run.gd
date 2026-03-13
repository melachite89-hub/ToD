# node_run.gd
# Autoload as "NodeRun"
# Manages the sequence of rooms inside a single node.
# Flow:
#   NodeMap clicks node → NodeRun.start_node(nd) → rooms generated
#   RunManager.go_to_next_room() → NodeRun picks room type → routes to scene
#   After each room resolves → RunManager.go_to_next_room() again
#   When all rooms done → RunManager.go_to_node_map()
#
# Lives in: res://scripts/autoload/node_run.gd

extends Node

# ── Room types ────────────────────────────────────────────────────────────────
enum RoomType { BATTLE, ELITE, MINI_BOSS, BOSS, EVENT, CHEST, CAMPFIRE, MERCHANT }

# ── Enemy pools ───────────────────────────────────────────────────────────────
const NORMAL_ENEMIES := [
	"skeleton_grunt", "wolf", "brigand", "stone_golem",
	"forest_sprite", "ash_cultist"
]
const ELITE_ENEMIES := [
	"cursed_knight", "stone_colossus", "veil_stalker", "ash_brute"
]
const MINI_BOSS_ENEMIES := [
	"cursed_knight", "stone_colossus"   # reuse elites as mini-bosses for now
]
# Boss keyed by faction
const FACTION_BOSSES := {
	"kingdom_aurens_light": "aurens_light_commander",
	"veilborne_duskveil":   "duskveil_shade",
	"forest_mirewood":      "mirewood_elder",
	"obsidian_ashlands":    "ashlands_herald",
}

# ── State ─────────────────────────────────────────────────────────────────────
var _rooms:        Array  = []   # Array of RoomType
var _room_index:   int    = 0
var _node_data:    Dictionary = {}
var _is_final_node: bool  = false   # true if this is a faction T2/T3 node

signal node_run_complete   # emitted when all rooms finished

# ── Start ─────────────────────────────────────────────────────────────────────
func start_node(nd: Dictionary) -> void:
	_node_data     = nd
	_room_index    = 0
	_rooms         = _generate_rooms(nd)
	_is_final_node = nd.get("is_faction", false) and nd.get("faction_tier", 1) >= 2

func _generate_rooms(nd: Dictionary) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.randomize()

	var room_count: int = rng.randi_range(3, 4)
	var rooms: Array = []

	# Standard rooms (all but last) — varied encounters
	for i in range(room_count - 1):
		rooms.append(_roll_standard_room(rng))

	# Last room — weighted toward difficult battle
	rooms.append(_roll_final_room(nd, rng))

	return rooms

func _roll_standard_room(rng: RandomNumberGenerator) -> RoomType:
	# Standard room weights: 45% battle, 25% event, 20% chest, 10% campfire
	var roll: int = rng.randi_range(0, 99)
	if roll < 45:   return RoomType.BATTLE
	elif roll < 70: return RoomType.EVENT
	elif roll < 90: return RoomType.CHEST
	else:           return RoomType.CAMPFIRE

func _roll_final_room(nd: Dictionary, rng: RandomNumberGenerator) -> RoomType:
	# If this node is a faction boss node, always boss
	if nd.get("is_faction", false):
		match nd.get("faction_tier", 1):
			3: return RoomType.BOSS
			2: return RoomType.MINI_BOSS
			_: return RoomType.ELITE

	# Otherwise: 70% normal, 15% elite, 10% mini-boss, 5% boss
	var roll: int = rng.randi_range(0, 99)
	if roll < 70:   return RoomType.BATTLE
	elif roll < 85: return RoomType.ELITE
	elif roll < 95: return RoomType.MINI_BOSS
	else:           return RoomType.BOSS

# ── Node environment key ──────────────────────────────────────────────────────
# Returns the visual environment type for the current node (e.g. "pass", "crypt").
# Room scenes call this to know which 3D assets to load.
func get_node_key() -> String:
	return _node_data.get("node_key", "dungeon")

# ── Room info ─────────────────────────────────────────────────────────────────
func get_room_count() -> int:
	return _rooms.size()

func get_current_room_index() -> int:
	return _room_index

func get_current_room_type() -> RoomType:
	if _room_index < _rooms.size():
		return _rooms[_room_index]
	return RoomType.BATTLE

func is_last_room() -> bool:
	return _room_index >= _rooms.size() - 1

func rooms_remaining() -> bool:
	return _room_index < _rooms.size()

# ── Advance ───────────────────────────────────────────────────────────────────
# Called by RunManager after each room completes.
# Returns true if there are more rooms, false if node is done.
func advance_room() -> bool:
	_room_index += 1
	return _room_index < _rooms.size()

# ── Enemy picker ──────────────────────────────────────────────────────────────
func pick_enemy_for_current_room() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var room_type := get_current_room_type()

	match room_type:
		RoomType.BOSS:
			var faction: String = RunState.destination_id
			return FACTION_BOSSES.get(faction, NORMAL_ENEMIES[rng.randi() % NORMAL_ENEMIES.size()])
		RoomType.MINI_BOSS:
			return MINI_BOSS_ENEMIES[rng.randi() % MINI_BOSS_ENEMIES.size()]
		RoomType.ELITE:
			return ELITE_ENEMIES[rng.randi() % ELITE_ENEMIES.size()]
		_:
			return NORMAL_ENEMIES[rng.randi() % NORMAL_ENEMIES.size()]

# ── Room label (for UI) ───────────────────────────────────────────────────────
func get_room_label() -> String:
	match get_current_room_type():
		RoomType.BATTLE:    return "⚔ Encounter"
		RoomType.ELITE:     return "💀 Elite Foe"
		RoomType.MINI_BOSS: return "👁 Mini-Boss"
		RoomType.BOSS:      return "👑 Boss"
		RoomType.EVENT:     return "❓ Event"
		RoomType.CHEST:     return "📦 Treasure"
		RoomType.CAMPFIRE:  return "🔥 Campfire"
		RoomType.MERCHANT:  return "🛒 Merchant"
	return "?"

# ── Called by combat/rest/loot scenes when done ───────────────────────────────
func on_combat_ended(victory: bool) -> void:
	if not victory:
		RunManager.go_to_defeat()
		return
	RunManager.finish_room()

func on_rest_done(_card_id: String) -> void:
	RunManager.finish_room()

func on_card_loot_done(_card) -> void:
	if _card != null:
		RunState.add_card(_card)
	RunManager.finish_room()
