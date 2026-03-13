# victory_screen.gd
# Lives in: res://scripts/hub/victory_screen.gd

extends Control

@onready var sub_label:     Label  = $VBoxContainer/SubLabel
@onready var return_button: Button = $VBoxContainer/ReturnButton

func _ready() -> void:
	sub_label.text = "You conquered %s!" % RunState.destination_name
	return_button.pressed.connect(_on_return)

func _on_return() -> void:
	RunManager.go_to_hub_from_run()
