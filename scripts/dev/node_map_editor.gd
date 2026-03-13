# node_map_editor.gd
# res://scripts/dev/node_map_editor.gd
#
# Click directly on a floor model to place unit spawn and node slots.
# The game camera angle is always active so what you see = what the player sees.
#
# Saves to: res://data/dev/node_map_layout.json
# {
#   "unit_spawn": [x,y,z],
#   "node_slots": [ {"stage":0, "option":0, "pos":[x,y,z]} ]
# }
#
# Scene (node_map_editor.tscn):
#   NodeMapEditor (Control)
#     VSplit (VSplitContainer)
#       TopRow (HBoxContainer)
#         LeftPanel (VBoxContainer min_w=220)
#           FloorLabel (Label)
#           FloorList (ItemList)
#           Sep1 (HSeparator)
#           ModeLabel (Label)
#           ModeSpawn (Button)
#           ModeNode (Button)
#           Sep2 (HSeparator)
#           SlotControls (VBoxContainer)
#             StageRow (HBoxContainer)
#               StageLabel (Label)
#               StageNum (SpinBox)
#             OptionRow (HBoxContainer)
#               OptionLabel (Label)
#               OptionNum (SpinBox)
#           Sep3 (HSeparator)
#           HintLabel (Label)
#         ViewportContainer (SubViewportContainer SIZE_EXPAND_FILL)
#           SubViewport
#             Camera3D
#             DirectionalLight3D
#             SceneRoot (Node3D)
#               FloorHolder (Node3D)
#               MarkersRoot (Node3D)
#               CollisionBody (StaticBody3D)
#                 CollisionShape3D
#         RightPanel (VBoxContainer min_w=260)
#           RightLabel (Label)
#           ScrollContainer (SIZE_EXPAND_FILL)
#             SlotList (VBoxContainer)
#       BottomBar (HBoxContainer)
#         BackButton (Button)
#         SaveButton (Button)
#         LoadButton (Button)
#         StatusLabel (Label SIZE_EXPAND_FILL)

extends Control

# ── Scene refs ────────────────────────────────────────────────────────────────
@onready var _floor_list:    ItemList             = $VSplit/TopRow/LeftPanel/FloorList
@onready var _mode_spawn:    Button               = $VSplit/TopRow/LeftPanel/ModeSpawn
@onready var _mode_node:     Button               = $VSplit/TopRow/LeftPanel/ModeNode
@onready var _slot_controls: VBoxContainer        = $VSplit/TopRow/LeftPanel/SlotControls
@onready var _stage_num:     SpinBox              = $VSplit/TopRow/LeftPanel/SlotControls/StageRow/StageNum
@onready var _option_num:    SpinBox              = $VSplit/TopRow/LeftPanel/SlotControls/OptionRow/OptionNum
@onready var _hint_label:    Label                = $VSplit/TopRow/LeftPanel/HintLabel
@onready var _viewport_cont: SubViewportContainer = $VSplit/TopRow/ViewportContainer
@onready var _viewport:      SubViewport          = $VSplit/TopRow/ViewportContainer/SubViewport
@onready var _camera:        Camera3D             = $VSplit/TopRow/ViewportContainer/SubViewport/Camera3D
@onready var _floor_holder:  Node3D               = $VSplit/TopRow/ViewportContainer/SubViewport/SceneRoot/FloorHolder
@onready var _markers_root:  Node3D               = $VSplit/TopRow/ViewportContainer/SubViewport/SceneRoot/MarkersRoot
@onready var _col_body:      StaticBody3D         = $VSplit/TopRow/ViewportContainer/SubViewport/SceneRoot/CollisionBody
@onready var _col_shape:     CollisionShape3D     = $VSplit/TopRow/ViewportContainer/SubViewport/SceneRoot/CollisionBody/CollisionShape3D
@onready var _slot_list:     VBoxContainer        = $VSplit/TopRow/RightPanel/ScrollContainer/SlotList
@onready var _back_btn:      Button               = $VSplit/BottomBar/BackButton
@onready var _save_btn:      Button               = $VSplit/BottomBar/SaveButton
@onready var _load_btn:      Button               = $VSplit/BottomBar/LoadButton
@onready var _status_lbl:    Label                = $VSplit/BottomBar/StatusLabel
@onready var _set_cam_btn:   Button               = $VSplit/BottomBar/SetCamButton

# ── Constants ─────────────────────────────────────────────────────────────────
const FLOOR_MODEL_DIR := "res://assets/models/nodemap/"
const SAVE_PATH       := "res://data/dev/node_map_layout.json"
const SLOT_COLORS     := [
	Color(1.0, 0.3, 0.3), Color(1.0, 0.7, 0.2), Color(0.3, 1.0, 0.3),
	Color(0.3, 0.7, 1.0), Color(0.8, 0.3, 1.0), Color(1.0, 0.5, 0.8),
	Color(0.5, 1.0, 0.9), Color(1.0, 0.9, 0.3),
]

# ── State ─────────────────────────────────────────────────────────────────────
enum Mode { SPAWN, NODE }
var _mode:         Mode    = Mode.SPAWN
var _floor_paths:  Array   = []
var _unit_spawn:   Vector3 = Vector3.ZERO
var _spawn_marker: MeshInstance3D = null
var _node_slots:   Array   = []   # [{stage, option, pos:Vector3, marker:Node3D}]
var _floor_node:   Node3D  = null
var _selected_slot_idx: int = -1   # -1 = spawn selected, >=0 = slot index
var _spawn_spinboxes: Array = []   # [SpinBox x, y, z]

# Camera — free fly (right-drag look, WASD move)
var _cam_pivot:  Vector3 = Vector3.ZERO
var _cam_dist:   float   = 14.0
var _cam_yaw:    float   = 0.0
var _cam_pitch:  float   = -30.0
var _dragging:   bool    = false
var _last_mouse: Vector2
var _saved_cam_pos: Vector3 = Vector3.ZERO
var _saved_cam_rot: Vector3 = Vector3.ZERO
var _saved_cam_valid: bool  = false

# ── Ready ─────────────────────────────────────────────────────────────────────
func _ready() -> void:
	_back_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/dev/developer_hub.tscn"))
	_save_btn.pressed.connect(_on_save)
	_load_btn.pressed.connect(_on_load)
	_mode_spawn.pressed.connect(func(): _set_mode(Mode.SPAWN))
	_mode_node.pressed.connect(func():  _set_mode(Mode.NODE))
	_floor_list.item_selected.connect(_on_floor_selected)
	_set_cam_btn.pressed.connect(_on_set_game_camera)

	_scan_floor_models()
	_setup_spawn_marker()
	_build_transform_panel()
	_set_mode(Mode.SPAWN)
	_on_load()
	_set_status("Pick a floor model → click its surface to place spawn / node slots. Right-drag: orbit  |  Scroll: zoom")

# ── Floor scanning ────────────────────────────────────────────────────────────
func _scan_floor_models() -> void:
	_floor_list.clear()
	_floor_paths.clear()
	var dir := DirAccess.open(FLOOR_MODEL_DIR)
	if not dir:
		_set_status("WARNING: " + FLOOR_MODEL_DIR + " not found")
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if fname.begins_with("node_floor") and (fname.ends_with(".glb") or fname.ends_with(".gltf")):
			_floor_paths.append(FLOOR_MODEL_DIR + fname)
			_floor_list.add_item(fname.get_basename())
		fname = dir.get_next()
	dir.list_dir_end()
	if not _floor_paths.is_empty():
		_floor_list.select(0)
		_load_floor(_floor_paths[0])

func _on_floor_selected(index: int) -> void:
	if index < _floor_paths.size():
		_load_floor(_floor_paths[index])

func _load_floor(path: String) -> void:
	if _floor_node:
		_floor_node.queue_free()
		_floor_node = null
	if not ResourceLoader.exists(path):
		_set_status("Model not found: " + path)
		return
	_floor_node = (load(path) as PackedScene).instantiate()
	_floor_node.scale = Vector3(10.0, 10.0, 10.0)
	_floor_holder.add_child(_floor_node)
	_rebuild_collision()

	# Aim camera at the floor centre
	var aabb       := _get_floor_aabb()
	# Pivot at the TOP surface of the floor so camera sits above it
	_cam_pivot     = Vector3(aabb.get_center().x, aabb.end.y, aabb.get_center().z)
	_cam_dist      = max(aabb.size.x, aabb.size.z) * 1.2
	_cam_pitch     = -40.0
	_apply_orbit_camera()
	_set_status("Floor loaded — click surface to place. Right-drag: orbit  |  Scroll: zoom")

func _get_floor_aabb() -> AABB:
	if _floor_node == null:
		return AABB(Vector3.ZERO, Vector3.ONE * 10.0)
	var aabb  := AABB()
	var first := true
	for child in _floor_node.get_children():
		if child is MeshInstance3D:
			var m          := child as MeshInstance3D
			var local_aabb := m.get_aabb()
			var world_aabb := m.global_transform * local_aabb
			aabb  = world_aabb if first else aabb.merge(world_aabb)
			first = false
	if first:
		aabb = AABB(_floor_node.global_position - Vector3(5, 0, 5), Vector3(10, 2, 10))
	return aabb

func _rebuild_collision() -> void:
	# Fit a box collider to the floor AABB so raycasts land on the model
	var aabb       := _get_floor_aabb()
	var box        := BoxShape3D.new()
	box.size        = aabb.size + Vector3(0, 0.4, 0)
	_col_shape.shape   = box
	_col_body.position = aabb.get_center()

# ── Camera ────────────────────────────────────────────────────────────────────
func _apply_orbit_camera() -> void:
	var yr := deg_to_rad(_cam_yaw)
	var pr := deg_to_rad(_cam_pitch)
	var offset := Vector3(
		sin(yr) * cos(pr),
		sin(pr),
		cos(yr) * cos(pr)
	) * _cam_dist
	_camera.position = _cam_pivot + offset
	_camera.look_at(_cam_pivot, Vector3.UP)

func _on_set_game_camera() -> void:
	_saved_cam_pos   = _camera.position
	_saved_cam_rot   = _camera.rotation_degrees
	_saved_cam_valid = true
	_set_status("Game camera set at (%.1f, %.1f, %.1f) — remember to Save!" % [
		_camera.position.x, _camera.position.y, _camera.position.z])
	# Flash button gold briefly
	_set_cam_btn.modulate = Color(1.4, 1.2, 0.3)
	var t := create_tween()
	t.tween_property(_set_cam_btn, "modulate", Color(1,1,1), 1.2)

# ── Mode ──────────────────────────────────────────────────────────────────────
func _set_mode(m: Mode) -> void:
	_mode = m
	_mode_spawn.modulate   = Color(1.4, 1.2, 0.3) if m == Mode.SPAWN else Color(1, 1, 1)
	_mode_node.modulate    = Color(1.4, 1.2, 0.3) if m == Mode.NODE  else Color(1, 1, 1)
	_slot_controls.visible = (m == Mode.NODE)
	match m:
		Mode.SPAWN: _hint_label.text = "Click floor surface\nto set unit spawn"
		Mode.NODE:  _hint_label.text = "Click floor surface\nto place node slot"

# ── Spawn marker ──────────────────────────────────────────────────────────────
func _setup_spawn_marker() -> void:
	_spawn_marker              = MeshInstance3D.new()
	var cyl                    := CylinderMesh.new()
	var aabb                   := _get_floor_aabb()
	var r: float               = max(aabb.size.x, aabb.size.z) * 0.03
	cyl.top_radius             = r
	cyl.bottom_radius          = r
	cyl.height                 = r * 0.3
	_spawn_marker.mesh         = cyl
	var mat                    := StandardMaterial3D.new()
	mat.albedo_color           = Color(0.2, 1.0, 0.4, 0.9)
	mat.flags_unshaded         = true
	mat.transparency           = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spawn_marker.material_override = mat
	var lbl       := Label3D.new()
	lbl.text      = "SPAWN"
	lbl.font_size = 28
	var aabb2  := _get_floor_aabb()
	var lh: float = max(aabb2.size.x, aabb2.size.z) * 0.05
	lbl.position  = Vector3(0, lh, 0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.modulate  = Color(0.2, 1.0, 0.4)
	_spawn_marker.add_child(lbl)
	_spawn_marker.visible = false
	_markers_root.add_child(_spawn_marker)

func _update_spawn_marker() -> void:
	if _spawn_marker:
		_spawn_marker.position = _unit_spawn + Vector3(0, 0.1, 0)
		_spawn_marker.visible  = true

# ── Input ─────────────────────────────────────────────────────────────────────
func _process(delta: float) -> void:
	# WASD fly while right-dragging in the viewport
	if not _dragging:
		return
	var aabb  := _get_floor_aabb()
	var floor_scale: float = max(aabb.size.x, aabb.size.z)
	var speed: float = floor_scale * 0.4 * delta
	var fwd   := -_camera.global_transform.basis.z
	var right :=  _camera.global_transform.basis.x
	fwd.y = 0.0; fwd   = fwd.normalized()
	right.y = 0.0; right = right.normalized()
	if Input.is_key_pressed(KEY_W): _camera.position += fwd   * speed
	if Input.is_key_pressed(KEY_S): _camera.position -= fwd   * speed
	if Input.is_key_pressed(KEY_A): _camera.position -= right * speed
	if Input.is_key_pressed(KEY_D): _camera.position += right * speed
	if Input.is_key_pressed(KEY_Q): _camera.position.y -= speed
	if Input.is_key_pressed(KEY_E): _camera.position.y += speed

func _input(event: InputEvent) -> void:
	var vp_rect: Rect2 = _viewport_cont.get_global_rect()

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not vp_rect.has_point(mb.global_position):
			return
		match mb.button_index:
			MOUSE_BUTTON_RIGHT:
				_dragging   = mb.pressed
				_last_mouse = mb.global_position
				if _dragging:
					Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
				else:
					Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					var fl_aabb := _get_floor_aabb()
					var step: float = max(fl_aabb.size.x, fl_aabb.size.z) * 0.05
					_camera.position += -_camera.global_transform.basis.z * step
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					var fl_aabb2 := _get_floor_aabb()
					var step2: float = max(fl_aabb2.size.x, fl_aabb2.size.z) * 0.05
					_camera.position -= -_camera.global_transform.basis.z * step2
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_raycast_place(mb.global_position, vp_rect)

	elif event is InputEventMouseMotion and _dragging:
		var delta2: Vector2 = (event as InputEventMouseMotion).relative
		_camera.rotate_y(deg_to_rad(-delta2.x * 0.3))
		_camera.rotate_object_local(Vector3.RIGHT, deg_to_rad(-delta2.y * 0.3))

# ── Raycast ───────────────────────────────────────────────────────────────────
func _raycast_place(global_pos: Vector2, vp_rect: Rect2) -> void:
	var local_pos  := global_pos - vp_rect.position
	var norm       := local_pos / vp_rect.size
	var screen_pos := norm * Vector2(_viewport.size)

	var space  := _viewport.find_world_3d().direct_space_state
	var origin := _camera.project_ray_origin(screen_pos)
	var dir    := _camera.project_ray_normal(screen_pos)
	var query  := PhysicsRayQueryParameters3D.create(origin, origin + dir * 200.0)
	var hit    := space.intersect_ray(query)

	if hit.is_empty():
		_set_status("Missed — click directly on the floor model surface")
		return

	var pos: Vector3 = hit["position"]

	match _mode:
		Mode.SPAWN:
			_unit_spawn = pos
			_update_spawn_marker()
			_select_spawn()
			_set_status("Spawn placed at (%.2f, %.2f, %.2f)" % [pos.x, pos.y, pos.z])

		Mode.NODE:
			var stage:  int = int(_stage_num.value)
			var option: int = int(_option_num.value)
			for s in _node_slots:
				if s["stage"] == stage and s["option"] == option:
					_set_status("S%d-O%d already exists — delete it first" % [stage, option])
					return
			_add_slot_marker(stage, option, pos)
			_rebuild_slot_list()
			_select_slot(_node_slots.size() - 1)
			_set_status("Node S%d-O%d placed at (%.2f, %.2f, %.2f)" % [stage, option, pos.x, pos.y, pos.z])
			# Auto-advance option number for fast multi-placement
			_option_num.value = option + 1

# ── Slot markers ──────────────────────────────────────────────────────────────
func _add_slot_marker(stage: int, option: int, pos: Vector3) -> void:
	var col: Color = SLOT_COLORS[stage % SLOT_COLORS.size()]
	var marker := MeshInstance3D.new()
	var cyl    := CylinderMesh.new()
	var aabb   := _get_floor_aabb()
	var r: float = max(aabb.size.x, aabb.size.z) * 0.025
	cyl.top_radius    = r
	cyl.bottom_radius = r
	cyl.height        = r * 0.3
	marker.mesh       = cyl
	var mat           := StandardMaterial3D.new()
	mat.albedo_color   = Color(col.r, col.g, col.b, 0.9)
	mat.flags_unshaded = true
	mat.transparency   = BaseMaterial3D.TRANSPARENCY_ALPHA
	marker.material_override = mat
	var lbl       := Label3D.new()
	lbl.text      = "S%d-O%d" % [stage, option]
	var aabb3  := _get_floor_aabb()
	var lh2: float = max(aabb3.size.x, aabb3.size.z) * 0.05
	lbl.font_size = 24
	lbl.position  = Vector3(0, lh2, 0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.modulate  = col
	marker.add_child(lbl)
	marker.position = pos + Vector3(0, 0.1, 0)
	_markers_root.add_child(marker)
	_node_slots.append({ "stage": stage, "option": option, "pos": pos, "marker": marker })

# ── Slot list ─────────────────────────────────────────────────────────────────
func _rebuild_slot_list() -> void:
	for ch in _slot_list.get_children():
		ch.queue_free()
	for i in _node_slots.size():
		var slot: Dictionary = _node_slots[i]
		var col: Color = SLOT_COLORS[slot["stage"] % SLOT_COLORS.size()]
		var p: Vector3 = slot["pos"]
		var row   := HBoxContainer.new()
		var lbl   := Label.new()
		lbl.text  = "S%d-O%d  (%.1f, %.1f, %.1f)" % [slot["stage"], slot["option"], p.x, p.y, p.z]
		lbl.add_theme_color_override("font_color", col)
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sel_btn := Button.new()
		sel_btn.text = "◎"
		sel_btn.custom_minimum_size = Vector2(26, 0)
		var sidx := i
		sel_btn.pressed.connect(func(): _select_slot(sidx); _set_status("Selected S%d-O%d — adjust XYZ on right" % [slot["stage"], slot["option"]]))
		var del   := Button.new()
		del.text  = "✕"
		del.custom_minimum_size = Vector2(26, 0)
		var idx   := i
		del.pressed.connect(func(): _delete_slot(idx))
		row.add_child(lbl)
		row.add_child(sel_btn)
		row.add_child(del)
		_slot_list.add_child(row)

func _delete_slot(index: int) -> void:
	if index >= _node_slots.size(): return
	(_node_slots[index]["marker"] as Node3D).queue_free()
	_node_slots.remove_at(index)
	_rebuild_slot_list()

# ── Save / Load ───────────────────────────────────────────────────────────────
func _on_save() -> void:
	var slots_out := []
	for sl in _node_slots:
		var p: Vector3 = sl["pos"]
		slots_out.append({ "stage": sl["stage"], "option": sl["option"], "pos": [p.x, p.y, p.z] })
	var data: Dictionary = {
		"unit_spawn": [_unit_spawn.x, _unit_spawn.y, _unit_spawn.z],
		"node_slots": slots_out,
	}
	if _saved_cam_valid:
		data["camera_pos"] = [_saved_cam_pos.x, _saved_cam_pos.y, _saved_cam_pos.z]
		data["camera_rot"] = [_saved_cam_rot.x, _saved_cam_rot.y, _saved_cam_rot.z]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://data/dev/"))
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		_set_status("ERROR: could not write " + SAVE_PATH)
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	_set_status("Saved — spawn + %d node slots → %s" % [_node_slots.size(), SAVE_PATH])

func _on_load() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f    := FileAccess.open(SAVE_PATH, FileAccess.READ)
	var data  = JSON.parse_string(f.get_as_text())
	f.close()
	if not data is Dictionary: return
	for sl in _node_slots:
		(sl["marker"] as Node3D).queue_free()
	_node_slots.clear()
	var us: Array = data.get("unit_spawn", [0, 0, 0])
	_unit_spawn   = Vector3(us[0], us[1], us[2])
	_update_spawn_marker()
	for sd in data.get("node_slots", []):
		var pa: Array = sd.get("pos", [0, 0, 0])
		_add_slot_marker(int(sd["stage"]), int(sd["option"]), Vector3(pa[0], pa[1], pa[2]))
	if data.has("camera_pos"):
		var cp: Array = data["camera_pos"]
		var cr: Array = data.get("camera_rot", [0.0, 0.0, 0.0])
		_camera.position         = Vector3(cp[0], cp[1], cp[2])
		_camera.rotation_degrees = Vector3(cr[0], cr[1], cr[2])
		_saved_cam_pos   = _camera.position
		_saved_cam_rot   = _camera.rotation_degrees
		_saved_cam_valid = true
	_rebuild_slot_list()
	_set_status("Loaded: spawn + %d node slots" % _node_slots.size())

# ── Right panel transform controls ────────────────────────────────────────────
func _build_transform_panel() -> void:
	# Add a separator and XYZ controls below the slot list
	var sep := HSeparator.new()
	_slot_list.get_parent().get_parent().add_child(sep)   # add to RightPanel

	var rp: VBoxContainer = _slot_list.get_parent().get_parent() as VBoxContainer

	var sel_lbl := Label.new()
	sel_lbl.text = "Selected Position"
	sel_lbl.add_theme_font_size_override("font_size", 12)
	rp.add_child(sel_lbl)

	var axes := ["X", "Y", "Z"]
	for i in 3:
		var row := HBoxContainer.new()
		var lbl := Label.new()
		lbl.text = axes[i]
		lbl.custom_minimum_size = Vector2(16, 0)
		var sp := SpinBox.new()
		sp.min_value = -500.0
		sp.max_value =  500.0
		sp.step      =  0.01
		sp.allow_lesser  = true
		sp.allow_greater = true
		sp.custom_minimum_size = Vector2(140, 0)
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var axis := i
		sp.value_changed.connect(func(v: float): _on_transform_changed(axis, v))
		row.add_child(lbl)
		row.add_child(sp)
		rp.add_child(row)
		_spawn_spinboxes.append(sp)

func _select_spawn() -> void:
	_selected_slot_idx = -1
	_refresh_transform_panel()

func _select_slot(idx: int) -> void:
	_selected_slot_idx = idx
	_refresh_transform_panel()

func _refresh_transform_panel() -> void:
	if _spawn_spinboxes.is_empty():
		return
	var pos: Vector3
	if _selected_slot_idx == -1:
		pos = _unit_spawn
	else:
		if _selected_slot_idx >= _node_slots.size():
			return
		pos = _node_slots[_selected_slot_idx]["pos"]
	# Block signals while setting values to avoid feedback loop
	(_spawn_spinboxes[0] as SpinBox).set_value_no_signal(pos.x)
	(_spawn_spinboxes[1] as SpinBox).set_value_no_signal(pos.y)
	(_spawn_spinboxes[2] as SpinBox).set_value_no_signal(pos.z)

func _on_transform_changed(axis: int, value: float) -> void:
	if _selected_slot_idx == -1:
		# Moving spawn
		match axis:
			0: _unit_spawn.x = value
			1: _unit_spawn.y = value
			2: _unit_spawn.z = value
		_update_spawn_marker()
	else:
		if _selected_slot_idx >= _node_slots.size():
			return
		var slot: Dictionary = _node_slots[_selected_slot_idx]
		var pos: Vector3 = slot["pos"]
		match axis:
			0: pos.x = value
			1: pos.y = value
			2: pos.z = value
		slot["pos"] = pos
		(slot["marker"] as Node3D).position = pos + Vector3(0, 0.1, 0)

func _set_status(msg: String) -> void:
	_status_lbl.text = msg
