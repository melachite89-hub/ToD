# weapon_attachment.gd
# Stores how a specific weapon model attaches to a specific unit model.
# One WeaponAttachment per weapon_tag per unit model.
# Configured visually in the Model Preview scene.
#
# class_name so CombatModelConfig can typed-reference it.

class_name WeaponAttachment
extends Resource

@export var weapon_model_path: String   = ""          # res://assets/weapons/<id>.glb
@export var bone_name:         String   = "hand_R"    # skeleton bone to attach to
@export var position_offset:   Vector3  = Vector3.ZERO
@export var rotation_degrees:  Vector3  = Vector3.ZERO
@export var scale:             Vector3  = Vector3.ONE
