# run_manager.gd
# Autoload as "RunManager".
# Single place for all scene transitions — nothing else calls change_scene directly.
# No class_name — autoload scripts must not declare class_name.
# Lives in: res://scripts/autoload/run_manager.gd

extends Node

const SCENE_HUB          := "res://scenes/hub/hub_screen.tscn"
const SCENE_CLASS_SELECT := "res://scenes/hub/class_select.tscn"
const SCENE_WEAPON_SELECT:= "res://scenes/hub/weapon_select.tscn"
const SCENE_DECK_BUILDER := "res://scenes/hub/deck_builder.tscn"
const SCENE_DESTINATION  := "res://scenes/hub/destination_select.tscn"
const SCENE_NODE_MAP     := "res://scenes/hub/node_map.tscn"
const SCENE_BARRACKS     := "res://scenes/hub/barracks_screen.tscn"
const SCENE_COMBAT       := "res://scenes/combat/turn_combat_arena.tscn"
const SCENE_ROOM         := "res://scenes/hub/room_scene.tscn"
const SCENE_VICTORY      := "res://scenes/hub/victory_screen.tscn"
const SCENE_DEFEAT       := "res://scenes/hub/defeat_screen.tscn"

func _go(path: String) -> void:
	get_tree().change_scene_to_file(path)

func go_to_hub() -> void:
	_go(SCENE_HUB)

func go_to_class_select() -> void:
	_go(SCENE_CLASS_SELECT)

func go_to_weapon_select() -> void:
	_go(SCENE_WEAPON_SELECT)

func go_to_deck_builder() -> void:
	_go(SCENE_DECK_BUILDER)

func go_to_destination_select() -> void:
	_go(SCENE_DESTINATION)

func go_to_node_map() -> void:
	_go(SCENE_NODE_MAP)

func go_to_barracks() -> void:
	_go(SCENE_BARRACKS)

func go_to_combat(enemy_id: String) -> void:
	Engine.set_meta("pending_enemy", enemy_id)
	_go(SCENE_COMBAT)

func go_to_room(room_type: int) -> void:
	Engine.set_meta("pending_room_type", room_type)
	_go(SCENE_ROOM)

func go_to_victory() -> void:
	RunState.end_run(Enums.RunResult.VICTORY)
	_go(SCENE_VICTORY)

func go_to_defeat() -> void:
	RunState.end_run(Enums.RunResult.DEFEAT)
	_go(SCENE_DEFEAT)

func go_to_hub_from_run() -> void:
	_go(SCENE_HUB)

# ── Node run routing ──────────────────────────────────────────────────────────
func start_node_run(nd: Dictionary) -> void:
	NodeRun.start_node(nd)
	go_to_next_room()

func go_to_next_room() -> void:
	if not NodeRun.rooms_remaining():
		go_to_node_map()
		return

	match NodeRun.get_current_room_type():
		NodeRun.RoomType.BATTLE, NodeRun.RoomType.ELITE, \
		NodeRun.RoomType.MINI_BOSS, NodeRun.RoomType.BOSS:
			var enemy_id: String = NodeRun.pick_enemy_for_current_room()
			go_to_combat(enemy_id)
		NodeRun.RoomType.CAMPFIRE:
			go_to_room(NodeRun.RoomType.CAMPFIRE)
		NodeRun.RoomType.CHEST:
			go_to_room(NodeRun.RoomType.CHEST)
		NodeRun.RoomType.EVENT:
			go_to_room(NodeRun.RoomType.EVENT)
		NodeRun.RoomType.MERCHANT:
			go_to_room(NodeRun.RoomType.MERCHANT)

func finish_room() -> void:
	var more_rooms: bool = NodeRun.advance_room()
	if more_rooms:
		go_to_next_room()
	else:
		# Node complete — mark it and advance the run stage
		RunState.complete_current_node()
		RunState.advance_to_next_stage()
		# Check if the whole run is now finished
		if RunState.is_run_complete():
			go_to_victory()
		else:
			go_to_node_map()
