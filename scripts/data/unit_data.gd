# unit_data.gd
# Resource class for a unit (player or enemy).
# Lives in: res://scripts/data/unit_data.gd

class_name UnitData
extends Resource

@export var id: String = ""
@export var display_name: String = ""
@export var unit_class: int = 0        # Enums.UnitClass value
@export var max_hp: int = 80
@export var base_draw: int = 5         # cards drawn per turn
@export var base_energy: int = 5       # energy per turn
@export var model_key: String = ""     # res://assets/models/{model_key}.glb
@export var equipped_weapon_tag: String = ""

# Runtime — not exported, set at run start
var current_hp: int = 0

func init_for_run() -> void:
	current_hp = max_hp

func is_alive() -> bool:
	return current_hp > 0

func take_damage(amount: int) -> void:
	current_hp = max(0, current_hp - amount)

func heal(amount: int) -> void:
	current_hp = min(max_hp, current_hp + amount)
