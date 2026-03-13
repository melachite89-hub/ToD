# weapon_select.gd
# Attach to WeaponSelect node in res://scenes/hub/weapon_select.tscn
# Lives in: res://scripts/hub/weapon_select.gd
#
# Scene tree expected:
#   WeaponSelect (Control)
#   └── VBoxContainer
#       ├── HeaderLabel      (Label)
#       ├── HBoxContainer
#       │   └── (weapon buttons added at runtime)
#       ├── SelectedLabel    (Label)
#       ├── ConfirmButton    (Button)
#       └── BackButton       (Button)

extends Control

@onready var header_label:    Label         = $VBoxContainer/HeaderLabel
@onready var weapon_container:HBoxContainer = $VBoxContainer/HBoxContainer
@onready var selected_label:  Label         = $VBoxContainer/SelectedLabel
@onready var confirm_button:  Button        = $VBoxContainer/ConfirmButton
@onready var back_button:     Button        = $VBoxContainer/BackButton

var _selected_weapon: WeaponData = null
var _class_tag: String = ""

func _ready() -> void:
	_class_tag = Engine.get_meta("pending_class", "feral_class")

	header_label.text   = "Equip a Weapon"
	selected_label.text = "No weapon selected"
	confirm_button.text = "Confirm"
	back_button.text    = "Back"
	confirm_button.disabled = true

	_populate_weapons()
	confirm_button.pressed.connect(_on_confirm)
	back_button.pressed.connect(_on_back)

func _populate_weapons() -> void:
	var weapons := WeaponLibrary.get_starter_weapons_for_class(_class_tag)
	for weapon in weapons:
		var btn := Button.new()
		btn.text = "%s\n%s" % [weapon.display_name, weapon.description]
		btn.custom_minimum_size = Vector2(160, 80)
		btn.pressed.connect(_on_weapon_selected.bind(weapon))
		weapon_container.add_child(btn)

func _on_weapon_selected(weapon: WeaponData) -> void:
	_selected_weapon        = weapon
	selected_label.text     = "Selected: %s" % weapon.display_name
	confirm_button.disabled = false

func _on_confirm() -> void:
	if _selected_weapon == null:
		return
	var unit: UnitData = Engine.get_meta("pending_unit")
	unit.equipped_weapon_tag = _selected_weapon.weapon_tag
	Engine.set_meta("pending_unit",   unit)
	Engine.set_meta("pending_weapon", _selected_weapon)
	RunManager.go_to_deck_builder()

func _on_back() -> void:
	RunManager.go_to_class_select()
