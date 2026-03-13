# class_select.gd
# Attach to ClassSelect node in res://scenes/hub/class_select.tscn
# Lives in: res://scripts/hub/class_select.gd
#
# Scene tree expected:
#   ClassSelect (Control)
#   └── VBoxContainer
#       ├── HeaderLabel   (Label)
#       ├── HBoxContainer
#       │   ├── FeralButton  (Button)
#       │   ├── BruteButton  (Button)
#       │   └── MagicButton  (Button)
#       └── BackButton    (Button)

extends Control

@onready var header_label:  Label  = $VBoxContainer/HeaderLabel
@onready var feral_button:  Button = $VBoxContainer/HBoxContainer/FeralButton
@onready var brute_button:  Button = $VBoxContainer/HBoxContainer/BruteButton
@onready var magic_button:  Button = $VBoxContainer/HBoxContainer/MagicButton
@onready var back_button:   Button = $VBoxContainer/BackButton

func _ready() -> void:
	header_label.text = "Choose Your Class"

	feral_button.text = "Feral"
	brute_button.text = "Brute\n[Coming Soon]"
	magic_button.text = "Magic\n[Coming Soon]"
	back_button.text  = "Back"

	# Only Feral is available for now
	brute_button.disabled = true
	magic_button.disabled = true

	feral_button.pressed.connect(_on_feral)
	back_button.pressed.connect(_on_back)

func _on_feral() -> void:
	# Build the Feral unit and store it for the next screen
	var unit       := UnitData.new()
	unit.id              = "feral"
	unit.display_name    = "Feral"
	unit.unit_class      = Enums.UnitClass.FERAL
	unit.max_hp          = 80
	unit.base_draw       = 5
	unit.base_energy     = 5
	unit.model_key       = "cavern/3d/feral_model"

	Engine.set_meta("pending_unit",  unit)
	Engine.set_meta("pending_class", "feral_class")
	RunManager.go_to_weapon_select()

func _on_back() -> void:
	RunManager.go_to_hub()
