# developer_hub.gd
# Lives in: res://scripts/dev/developer_hub.gd

extends Control

func _ready() -> void:
	# Use find_child to avoid fragile deep paths through PanelContainers
	var back_btn := find_child("BackButton", true, false)
	if back_btn:
		back_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/launch/launch_screen.tscn"))

	# Find all OpenButtons by their parent card name
	var unit_btn   := _find_open_button("UnitEditorCard")
	var room_btn   := _find_open_button("RoomEditorCard")
	var screen_btn   := _find_open_button("ScreenEditorCard")
	var nodemap_btn  := _find_open_button("NodeMapEditorCard")

	if unit_btn:
		unit_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/dev/unit_editor.tscn"))
	if room_btn:
		room_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/dev/room_editor.tscn"))
	if screen_btn:
		screen_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/dev/screen_editor.tscn"))
	if nodemap_btn:
		nodemap_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/dev/node_map_editor.tscn"))

func _find_open_button(card_name: String) -> Button:
	var card := find_child(card_name, true, false)
	if card == null:
		return null
	return card.find_child("OpenButton", true, false) as Button
