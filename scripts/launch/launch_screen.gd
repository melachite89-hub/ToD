# launch_screen.gd
# Lives in: res://scripts/launch/launch_screen.gd

extends Control

@onready var game_button:      Button = $CenterContainer/GameButton
@onready var developer_button: Button = $CenterContainer/DeveloperButton

func _ready() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	game_button.pressed.connect(_on_game)
	developer_button.pressed.connect(_on_developer)

func _on_game() -> void:
	get_tree().change_scene_to_file("res://scenes/hub/hub_screen.tscn")

func _on_developer() -> void:
	get_tree().change_scene_to_file("res://scenes/dev/developer_hub.tscn")
