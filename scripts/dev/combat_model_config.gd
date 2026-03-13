# combat_model_config.gd
# Resource that maps a model (unit or enemy) to:
#   - Animation pools per action (idle, attack, hurt, death)
#   - Weapon attachments (bone, offset, rotation, scale) per weapon tag
#
# One .tres file per model, stored at:
#   res://data/combat_configs/<model_key>.tres
#
# Configured via the Model Preview scene (next session).
# class_name so it can be @export typed in other scripts.

class_name CombatModelConfig
extends Resource

# ── Model path ────────────────────────────────────────────────────────────────
@export var model_path: String = ""   # res://assets/models/<model_key>.glb

# ── Animation pools ───────────────────────────────────────────────────────────
# Each pool is an Array[String] of animation names baked into the model.
# Combat picks randomly from the pool each time that action fires.
# Leave a pool empty to skip that action silently.
@export var anims_idle:   Array[String] = []
@export var anims_walk:   Array[String] = []
@export var anims_attack: Array[String] = []
@export var anims_hurt:   Array[String] = []
@export var anims_death:  Array[String] = []

# ── Weapon attachments ────────────────────────────────────────────────────────
# Key   = weapon_tag string (e.g. "claws", "shield", "orb", "dagger")
# Value = WeaponAttachment resource
@export var weapon_attachments: Dictionary = {}

# ── Helpers ───────────────────────────────────────────────────────────────────
func pick_anim(pool: Array[String]) -> String:
	if pool.is_empty():
		return ""
	return pool[randi() % pool.size()]

func pick_idle()   -> String: return pick_anim(anims_idle)
func pick_walk()   -> String: return pick_anim(anims_walk)
func pick_attack() -> String: return pick_anim(anims_attack)
func pick_hurt()   -> String: return pick_anim(anims_hurt)
func pick_death()  -> String: return pick_anim(anims_death)

func get_weapon_attachment(weapon_tag: String) -> WeaponAttachment:
	return weapon_attachments.get(weapon_tag, null) as WeaponAttachment
