# enemy_data.gd
# Resource class for an enemy definition.
# Lives in: res://scripts/data/enemy_data.gd

class_name EnemyData
extends Resource

@export var id:             String = ""
@export var display_name:   String = ""
@export var max_hp:         int    = 50

# Attack sequence — cycled in order each turn
# Each entry: { "name": String, "damage": int, "hits": int, "effects": Dictionary }
@export var attacks:        Array  = []

# 2D spritesheet fields — for UI portraits / future use
@export var sheet_path:     String = ""
@export var frame_w:        int    = 64
@export var frame_h:        int    = 64
@export var sheet_cols:     int    = 4
@export var anim_fps:       float  = 8.0
@export var frames_per_row: int    = 4

@export var is_elite:       bool   = false
@export var is_boss:        bool   = false

# ── Runtime — not exported ────────────────────────────────────────────────────
var current_hp:    int = 0
var _attack_index: int = 0

func init_for_combat() -> void:
	current_hp    = max_hp
	_attack_index = 0
	# Deep-copy the attacks array so this instance never shares data with the
	# library template (duplicate() only does a shallow copy of Array exports)
	attacks = attacks.duplicate(true)

func is_alive() -> bool:
	return current_hp > 0

func take_damage(amount: int) -> void:
	current_hp = max(0, current_hp - amount)

func heal(amount: int) -> void:
	current_hp = min(max_hp, current_hp + amount)

func get_next_attack() -> Dictionary:
	if attacks.is_empty():
		return { "name": "Nothing", "damage": 0, "hits": 1, "effects": {} }
	return attacks[_attack_index % attacks.size()] as Dictionary

func advance_attack() -> void:
	if attacks.is_empty():
		return
	_attack_index = (_attack_index + 1) % attacks.size()
