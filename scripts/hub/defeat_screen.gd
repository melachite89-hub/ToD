# defeat_screen.gd
# Lives in: res://scripts/hub/defeat_screen.gd

extends Control

@onready var sub_label:     Label  = $VBoxContainer/SubLabel
@onready var return_button: Button = $VBoxContainer/ReturnButton

func _ready() -> void:
	sub_label.text = "Your unit fell in %s.\nReturn to the hub and try again." % RunState.destination_name
	return_button.pressed.connect(_on_return)

func _on_return() -> void:
	RunManager.go_to_hub_from_run()
