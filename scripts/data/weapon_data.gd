# weapon_data.gd
# Resource class for a weapon definition.
# Lives in: res://scripts/data/weapon_data.gd

class_name WeaponData
extends Resource

@export var id:              String = ""
@export var display_name:    String = ""
@export var weapon_tag:      String = ""     # matches card pool id
@export var weapon_type:     int    = 0      # Enums.WeaponType value
@export var description:     String = ""
@export var is_signature:    bool   = false  # is this class's default weapon
@export var tier:            int    = 1      # 1 = starter, 2+ = unlockable

# ── Combat stats ──────────────────────────────────────────────────────────────
@export var crit_chance:     float  = 0.05   # base probability a hit crits (0.0–1.0)
@export var crit_multiplier: float  = 1.5    # damage multiplier on crit (1.5 = +50%)
