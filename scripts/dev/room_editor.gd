# room_editor.gd
# res://scripts/dev/room_editor.gd
# Developer tool: place 3D models into a room, adjust transforms, save/load as JSON.
# JSON saved to: res://data/dev/room_configs/<room_id>.json
# Also saves combat_model_config .tres stubs for turn_combat_arena if needed.

extends Control

# ── Scene refs (match room_editor.tscn exactly) ───────────────────────────────
@onready var _room_list:    ItemList       = $VSplit/TopRow/LeftPanel/RoomList
@onready var _model_list:   ItemList       = $VSplit/TopRow/LeftPanel/ModelList
@onready var _viewport:     SubViewport    = $VSplit/TopRow/ViewportContainer/SubViewport
@onready var _camera:       Camera3D       = $VSplit/TopRow/ViewportContainer/SubViewport/Camera3D
@onready var _props_root:   Node3D         = $VSplit/TopRow/ViewportContainer/SubViewport/PropsRoot
@onready var _boundary:     MeshInstance3D = $VSplit/TopRow/ViewportContainer/SubViewport/BoundaryMesh
@onready var _prop_list:    VBoxContainer  = $VSplit/TopRow/RightPanel/ScrollContainer/PropList
@onready var _back_btn:     Button         = $VSplit/BottomBar/BackButton
@onready var _boundary_w:   SpinBox        = $VSplit/BottomBar/BoundaryRow/BoundaryW
@onready var _boundary_d:   SpinBox        = $VSplit/BottomBar/BoundaryRow/BoundaryD
@onready var _status_lbl:   Label          = $VSplit/BottomBar/StatusLabel
@onready var _view_toggle:  Button         = $VSplit/BottomBar/ViewToggle
@onready var _save_btn:     Button         = $VSplit/BottomBar/SaveButton

# ── Config ─────────────────────────────────────────────────────────────────────
const MODEL_DIRS := [
	"res://assets/models/rooms/",
	"res://assets/rooms/"
]
const SAVE_DIR := "res://data/dev/room_configs/"

# Camera presets
const EDITOR_POS := Vector3(0.0, 12.0, 8.0)
const EDITOR_ROT := Vector3(-55.0, 0.0, 0.0)
# Default player/combat view — overridden per-room when saved
var _cam_pos: Vector3 = Vector3(0.0, 4.5, 8.0)
var _cam_rot: Vector3 = Vector3(-28.0, 0.0, 0.0)

# SpinBoxes for camera (built in _ready)
var _cam_spins:  Array = []
var _unit_y_spin:    SpinBox        = null   # unit floor height
var _unit_marker:    MeshInstance3D = null   # green — unit idle position
var _prop_marker:    MeshInstance3D = null   # red — chest/campfire/event position
var _unit_idle_pos:  Vector3        = Vector3(-1.6, 0.0, 0.0)
var _prop_pos:       Vector3        = Vector3( 0.3, 0.0, 0.0)
var _unit_idle_spins: Array         = []   # [x_spin, z_spin]
var _prop_spins:      Array         = []   # [x_spin, z_spin]

# ── Runtime state ─────────────────────────────────────────────────────────────
var _model_paths:   Array  = []
var _placed_props:  Array  = []   # Array of { id, path, node, pos, rot, scale }
var _room_names:    Array  = []
var _selected_room: String = ""
var _next_id:       int    = 0
var _player_view:   bool   = false

# ── Free-cam state ────────────────────────────────────────────────────────────
var _fly_active:    bool    = false   # true while RMB held
var _cam_yaw:       float   = 0.0    # degrees, driven by mouse X
var _cam_pitch:     float   = 0.0    # degrees, driven by mouse Y
const FLY_SPEED:    float   = 8.0    # units/sec (WASD)
const FLY_SHIFT:    float   = 24.0   # units/sec (Shift held)
const MOUSE_SENS:   float   = 0.25   # degrees per pixel

# ── Ready ──────────────────────────────────────────────────────────────────────
func _ready() -> void:
	_back_btn.pressed.connect(_on_back)
	_save_btn.pressed.connect(_on_save)
	_view_toggle.pressed.connect(_on_view_toggle)
	_boundary_w.value_changed.connect(func(_v): _update_boundary())
	_boundary_d.value_changed.connect(func(_v): _update_boundary())
	_model_list.item_activated.connect(_on_model_double_clicked)
	_room_list.item_selected.connect(_on_room_selected)

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	_setup_boundary_mat()
	_update_boundary()
	_build_unit_marker()
	_scan_models()
	_scan_rooms()
	_build_camera_row()
	_set_status("Select or create a room, then double-click a model to place it")


# ── Free-cam: process (movement) ──────────────────────────────────────────────
func _process(delta: float) -> void:
	# Poll RMB directly — SubViewport eats mouse button events before _unhandled_input
	var rmb_held: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if rmb_held and not _fly_active and _player_view:
		_fly_active = true
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		_cam_pitch = _camera.rotation_degrees.x
		_cam_yaw   = _camera.rotation_degrees.y
	elif not rmb_held and _fly_active:
		_fly_active = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_cam_pos = _camera.position
		_cam_rot = _camera.rotation_degrees
		_sync_cam_spins()

	if not _fly_active:
		return

	# WASD fly movement
	var speed := FLY_SHIFT if Input.is_key_pressed(KEY_SHIFT) else FLY_SPEED
	var move  := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): move -= _camera.global_transform.basis.z
	if Input.is_key_pressed(KEY_S): move += _camera.global_transform.basis.z
	if Input.is_key_pressed(KEY_A): move -= _camera.global_transform.basis.x
	if Input.is_key_pressed(KEY_D): move += _camera.global_transform.basis.x
	if Input.is_key_pressed(KEY_E): move += Vector3.UP
	if Input.is_key_pressed(KEY_Q): move -= Vector3.UP
	if move.length_squared() > 0.0:
		_camera.position += move.normalized() * speed * delta

# ── Free-cam: mouse look (runs as _input to bypass SubViewport consumption) ───
func _input(event: InputEvent) -> void:
	if not _fly_active:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_cam_yaw   -= mm.relative.x * MOUSE_SENS
		_cam_pitch -= mm.relative.y * MOUSE_SENS
		_cam_pitch  = clamp(_cam_pitch, -89.0, 89.0)
		_camera.rotation_degrees = Vector3(_cam_pitch, _cam_yaw, 0.0)
		get_viewport().set_input_as_handled()

# ── Boundary floor visualiser ─────────────────────────────────────────────────
func _setup_boundary_mat() -> void:
	var mat := StandardMaterial3D.new()
	mat.transparency  = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color  = Color(0.4, 0.8, 1.0, 0.12)
	mat.cull_mode     = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode  = BaseMaterial3D.SHADING_MODE_UNSHADED
	_boundary.material_override = mat

func _update_boundary() -> void:
	var w: float = _boundary_w.value
	var d: float = _boundary_d.value
	var mesh := BoxMesh.new()
	mesh.size          = Vector3(w, 0.02, d)
	_boundary.mesh     = mesh
	_boundary.position = Vector3(0.0, -0.01, 0.0)

# ── Scan models ───────────────────────────────────────────────────────────────
func _scan_models() -> void:
	_model_list.clear()
	_model_paths.clear()
	for dir_path in MODEL_DIRS:
		_scan_model_dir(dir_path)

func _scan_model_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if not dir:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if dir.current_is_dir() and not fname.begins_with("."):
			_scan_model_dir(path + fname + "/")
		elif fname.ends_with(".glb") or fname.ends_with(".gltf"):
			_model_paths.append(path + fname)
			# Show subfolder context: "rooms/global/rock.glb" → "global / rock"
			var display := _model_display_name(path + fname)
			_model_list.add_item(display)
		fname = dir.get_next()
	dir.list_dir_end()

func _model_display_name(full_path: String) -> String:
	# Strip known roots for readability
	var p := full_path
	for root in MODEL_DIRS:
		if p.begins_with(root):
			p = p.substr(root.length())
			break
	return p.get_basename()   # "global/dead_tree_01" etc.

# ── Scan saved rooms ──────────────────────────────────────────────────────────
func _scan_rooms() -> void:
	_room_list.clear()
	_room_names.clear()
	_room_list.add_item("[ + New Room ]")
	_room_names.append("")
	var dir := DirAccess.open(SAVE_DIR)
	if not dir:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if fname.ends_with(".json"):
			var rid := fname.get_basename()
			_room_list.add_item(rid)
			_room_names.append(rid)
		fname = dir.get_next()
	dir.list_dir_end()

# ── Room selection ────────────────────────────────────────────────────────────
func _on_room_selected(index: int) -> void:
	if index == 0:
		_show_new_room_dialog()
		return
	if index < 0 or index >= _room_names.size():
		return
	_selected_room = _room_names[index]
	_load_room(_selected_room)

func _show_new_room_dialog() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "New Room"
	var vbox := VBoxContainer.new()
	var lbl  := Label.new()
	lbl.text = "Room ID (e.g.  crypt_01,  dungeon_ambush):"
	var input := LineEdit.new()
	input.placeholder_text = "room_id"
	vbox.add_child(lbl)
	vbox.add_child(input)
	dlg.add_child(vbox)
	add_child(dlg)
	dlg.confirmed.connect(func():
		var room_id := input.text.strip_edges().replace(" ", "_")
		if room_id.is_empty():
			dlg.queue_free()
			return
		_selected_room = room_id
		_clear_props()
		_boundary_w.value = 16.0
		_boundary_d.value = 8.0
		_update_boundary()
		_set_status("New room: " + room_id + " — place props then Save")
		dlg.queue_free()
	)
	dlg.canceled.connect(func(): dlg.queue_free())
	dlg.popup_centered(Vector2(360, 130))

# ── Model placement ───────────────────────────────────────────────────────────
func _on_model_double_clicked(index: int) -> void:
	if index < 0 or index >= _model_paths.size():
		return
	if _selected_room.is_empty():
		_set_status("Select or create a room first")
		return
	_place_model(_model_paths[index], Vector3.ZERO)

func _place_model(model_path: String, pos: Vector3) -> void:
	var res := load(model_path)
	if not res:
		_set_status("ERROR: Could not load " + model_path)
		return
	var node := res.instantiate() as Node3D
	if not node:
		_set_status("ERROR: Not a 3D scene: " + model_path)
		return

	node.position = pos
	_props_root.add_child(node)

	_placed_props.append({
		"id":    _next_id,
		"path":  model_path,
		"node":  node,
		"pos":   pos,
		"rot":   Vector3.ZERO,
		"scale": Vector3.ONE
	})
	_next_id += 1
	_rebuild_prop_list()
	_set_status("Placed: " + model_path.get_file().get_basename())

# ── Prop list (right panel) ───────────────────────────────────────────────────
func _rebuild_prop_list() -> void:
	for child in _prop_list.get_children():
		child.queue_free()

	for i in _placed_props.size():
		var prop: Dictionary = _placed_props[i]
		var idx := i   # capture for lambdas

		var panel := PanelContainer.new()
		var vbox  := VBoxContainer.new()

		# ── Header ────────────────────────────────────────────────────────────
		var hrow := HBoxContainer.new()
		var name_lbl := Label.new()
		name_lbl.text = str(prop["id"]) + ": " + (prop["path"] as String).get_file().get_basename()
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_size_override("font_size", 12)
		var del_btn := Button.new()
		del_btn.text = "✕"
		del_btn.custom_minimum_size = Vector2(28, 0)
		del_btn.pressed.connect(func(): _delete_prop(idx))
		hrow.add_child(name_lbl)
		hrow.add_child(del_btn)

		# ── Pos / Rot / Scale rows ────────────────────────────────────────────
		var pos: Vector3   = prop["pos"]
		var rot: Vector3   = prop["rot"]
		var scale: Vector3 = prop["scale"]

		var row_p := _make_xyz_row("P", -50, 50, 0.05,
			[pos.x,   pos.y,   pos.z],
			func(ax, v): _set_prop_axis(idx, "pos",   ax, v))
		var row_r := _make_xyz_row("R", -180, 180, 1.0,
			[rot.x,   rot.y,   rot.z],
			func(ax, v): _set_prop_axis(idx, "rot",   ax, v))
		var row_s := _make_xyz_row("S", 0.001, 20, 0.05,
			[scale.x, scale.y, scale.z],
			func(ax, v): _set_prop_axis(idx, "scale", ax, v))

		vbox.add_child(hrow)
		vbox.add_child(row_p)
		vbox.add_child(row_r)
		vbox.add_child(row_s)
		panel.add_child(vbox)
		_prop_list.add_child(panel)

func _make_xyz_row(label: String, min_v: float, max_v: float, step: float,
		defaults: Array, callback: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label
	lbl.custom_minimum_size     = Vector2(16, 0)
	lbl.vertical_alignment      = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 11)
	row.add_child(lbl)
	for ax in 3:
		var sp := SpinBox.new()
		sp.min_value           = min_v
		sp.max_value           = max_v
		sp.step                = step
		sp.value               = defaults[ax]
		sp.custom_minimum_size = Vector2(64, 0)
		sp.allow_lesser        = true
		sp.allow_greater       = true
		var axis := ax   # capture
		sp.value_changed.connect(func(v): callback.call(axis, v))
		row.add_child(sp)
	return row

func _set_prop_axis(index: int, field: String, axis: int, value: float) -> void:
	if index >= _placed_props.size():
		return
	var prop: Dictionary = _placed_props[index]
	var vec: Vector3 = prop[field]
	if   axis == 0: vec.x = value
	elif axis == 1: vec.y = value
	elif axis == 2: vec.z = value
	prop[field] = vec
	var node := prop["node"] as Node3D
	match field:
		"pos":   node.position        = vec
		"rot":   node.rotation_degrees = vec
		"scale": node.scale            = vec

func _delete_prop(index: int) -> void:
	if index < 0 or index >= _placed_props.size():
		return
	(_placed_props[index]["node"] as Node3D).queue_free()
	_placed_props.remove_at(index)
	_rebuild_prop_list()
	_set_status("Prop removed")

# ── View toggle ───────────────────────────────────────────────────────────────
func _on_view_toggle() -> void:
	_player_view = !_player_view
	if _player_view:
		_camera.position         = _cam_pos
		_camera.rotation_degrees = _cam_rot
		_cam_pitch = _cam_rot.x
		_cam_yaw   = _cam_rot.y
		_view_toggle.text = "Editor View"
		_set_status("Player view")
	else:
		_fly_active = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_camera.position         = EDITOR_POS
		_camera.rotation_degrees = EDITOR_ROT
		_view_toggle.text = "Player View"
		_set_status("Editor view")

# ── Camera spinbox row (built in code — no tscn changes needed) ───────────────
func _make_marker(col: Color) -> MeshInstance3D:
	var sphere    := SphereMesh.new()
	sphere.radius = 0.14
	sphere.height = 0.28
	var mat       := StandardMaterial3D.new()
	mat.emission_enabled = true
	mat.emission         = col
	mat.emission_energy  = 3.5
	mat.albedo_color     = col
	mat.shading_mode     = BaseMaterial3D.SHADING_MODE_UNSHADED
	var m := MeshInstance3D.new()
	m.mesh              = sphere
	m.material_override = mat
	_props_root.add_child(m)
	return m

func _build_unit_marker() -> void:
	_unit_marker = _make_marker(Color(0.2, 1.0, 0.4))   # green
	_prop_marker = _make_marker(Color(1.0, 0.2, 0.2))   # red
	_update_markers()

func _update_markers() -> void:
	var y: float = _unit_y_spin.value if _unit_y_spin else 0.0
	if _unit_marker:
		_unit_marker.position = Vector3(_unit_idle_pos.x, y + 0.15, _unit_idle_pos.z)
	if _prop_marker:
		_prop_marker.position = Vector3(_prop_pos.x,      y + 0.15, _prop_pos.z)

func _build_camera_row() -> void:
	# Inject a camera/unit panel into RightPanel, above the ScrollContainer
	var right_panel: VBoxContainer = $VSplit/TopRow/RightPanel
	var scroll: ScrollContainer    = $VSplit/TopRow/RightPanel/ScrollContainer

	var outer := PanelContainer.new()
	var sty   := StyleBoxFlat.new()
	sty.bg_color = Color(0.12, 0.12, 0.16)
	sty.set_border_width_all(1)
	sty.border_color = Color(0.35, 0.35, 0.45)
	sty.set_content_margin_all(6)
	outer.add_theme_stylebox_override("panel", sty)
	right_panel.add_child(outer)
	right_panel.move_child(outer, 0)   # place above scroll

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	outer.add_child(vbox)

	# ── Header ────────────────────────────────────────────────────────────────
	var hdr := Label.new()
	hdr.text = "Scene Settings"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.75, 0.75, 0.85))
	vbox.add_child(hdr)
	vbox.add_child(HSeparator.new())

	# ── Unit floor Y ──────────────────────────────────────────────────────────
	var unit_row := HBoxContainer.new()
	unit_row.add_theme_constant_override("separation", 6)
	var ulbl := Label.new()
	ulbl.text = "Unit Floor Y"
	ulbl.add_theme_font_size_override("font_size", 11)
	ulbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	unit_row.add_child(ulbl)
	_unit_y_spin = SpinBox.new()
	_unit_y_spin.min_value     = -10.0
	_unit_y_spin.max_value     = 20.0
	_unit_y_spin.step          = 0.05
	_unit_y_spin.allow_lesser  = true
	_unit_y_spin.allow_greater = true
	_unit_y_spin.value         = 0.0
	_unit_y_spin.custom_minimum_size = Vector2(90, 0)
	_unit_y_spin.value_changed.connect(func(_v): _update_markers())
	unit_row.add_child(_unit_y_spin)
	vbox.add_child(unit_row)

	vbox.add_child(HSeparator.new())

	# ── Unit idle position (green orb) X / Z ─────────────────────────────────
	var unit_pos_hdr := Label.new()
	unit_pos_hdr.text = "Unit Idle (green)"
	unit_pos_hdr.add_theme_font_size_override("font_size", 11)
	unit_pos_hdr.add_theme_color_override("font_color", Color(0.3, 0.9, 0.5))
	vbox.add_child(unit_pos_hdr)
	_unit_idle_spins.clear()
	for axis_info in [["X", _unit_idle_pos.x, 0], ["Z", _unit_idle_pos.z, 2]]:
		var row2 := HBoxContainer.new()
		row2.add_theme_constant_override("separation", 6)
		var l2 := Label.new()
		l2.text = axis_info[0]
		l2.add_theme_font_size_override("font_size", 11)
		l2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row2.add_child(l2)
		var sp2 := SpinBox.new()
		sp2.min_value = -20.0; sp2.max_value = 20.0; sp2.step = 0.1
		sp2.allow_lesser = true; sp2.allow_greater = true
		sp2.value = axis_info[1]
		sp2.custom_minimum_size = Vector2(90, 0)
		var ax2: int = axis_info[2]
		sp2.value_changed.connect(func(v):
			if ax2 == 0: _unit_idle_pos.x = v
			else:        _unit_idle_pos.z = v
			_update_markers())
		row2.add_child(sp2)
		vbox.add_child(row2)
		_unit_idle_spins.append(sp2)

	# ── Prop position (red orb) X / Z ────────────────────────────────────────
	var prop_pos_hdr := Label.new()
	prop_pos_hdr.text = "Chest/Event (red)"
	prop_pos_hdr.add_theme_font_size_override("font_size", 11)
	prop_pos_hdr.add_theme_color_override("font_color", Color(1.0, 0.4, 0.4))
	vbox.add_child(prop_pos_hdr)
	_prop_spins.clear()
	for axis_info2 in [["X", _prop_pos.x, 0], ["Z", _prop_pos.z, 2]]:
		var row3 := HBoxContainer.new()
		row3.add_theme_constant_override("separation", 6)
		var l3 := Label.new()
		l3.text = axis_info2[0]
		l3.add_theme_font_size_override("font_size", 11)
		l3.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row3.add_child(l3)
		var sp3 := SpinBox.new()
		sp3.min_value = -20.0; sp3.max_value = 20.0; sp3.step = 0.1
		sp3.allow_lesser = true; sp3.allow_greater = true
		sp3.value = axis_info2[1]
		sp3.custom_minimum_size = Vector2(90, 0)
		var ax3: int = axis_info2[2]
		sp3.value_changed.connect(func(v):
			if ax3 == 0: _prop_pos.x = v
			else:        _prop_pos.z = v
			_update_markers())
		row3.add_child(sp3)
		vbox.add_child(row3)
		_prop_spins.append(sp3)

	vbox.add_child(HSeparator.new())

	# ── Camera pos / rot ──────────────────────────────────────────────────────
	var cam_hdr := Label.new()
	cam_hdr.text = "Camera"
	cam_hdr.add_theme_font_size_override("font_size", 11)
	cam_hdr.add_theme_color_override("font_color", Color(0.65, 0.65, 0.75))
	vbox.add_child(cam_hdr)

	var spin_labels  := ["Pos X", "Pos Y", "Pos Z", "Rot X", "Rot Y", "Rot Z"]
	var spin_defaults := [_cam_pos.x, _cam_pos.y, _cam_pos.z,
						  _cam_rot.x, _cam_rot.y, _cam_rot.z]
	_cam_spins.clear()

	for i in 6:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var lbl := Label.new()
		lbl.text = spin_labels[i]
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var sp := SpinBox.new()
		sp.min_value           = -200.0
		sp.max_value           = 200.0
		sp.step                = 0.1
		sp.allow_lesser        = true
		sp.allow_greater       = true
		sp.value               = spin_defaults[i]
		sp.custom_minimum_size = Vector2(90, 0)
		var idx := i
		sp.value_changed.connect(func(v): _on_cam_spin_changed(idx, v))
		row.add_child(sp)
		vbox.add_child(row)
		_cam_spins.append(sp)

	# ── Player view toggle ────────────────────────────────────────────────────
	# Move _view_toggle from bottom bar into this panel
	var toggle_row := HBoxContainer.new()
	toggle_row.add_theme_constant_override("separation", 6)
	toggle_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view_toggle.get_parent().remove_child(_view_toggle)
	toggle_row.add_child(_view_toggle)
	vbox.add_child(toggle_row)

	# Remove the now-empty separator that was next to view_toggle in bottom bar
	for child in $VSplit/BottomBar.get_children():
		if child is VSeparator:
			child.queue_free()
			break

func _on_cam_spin_changed(index: int, value: float) -> void:
	match index:
		0: _cam_pos.x = value
		1: _cam_pos.y = value
		2: _cam_pos.z = value
		3: _cam_rot.x = value
		4: _cam_rot.y = value
		5: _cam_rot.z = value
	# Live-update the camera if in player view
	if _player_view:
		_camera.position         = _cam_pos
		_camera.rotation_degrees = _cam_rot

func _sync_cam_spins() -> void:
	if _cam_spins.size() < 6:
		return
	(_cam_spins[0] as SpinBox).value = _cam_pos.x
	(_cam_spins[1] as SpinBox).value = _cam_pos.y
	(_cam_spins[2] as SpinBox).value = _cam_pos.z
	(_cam_spins[3] as SpinBox).value = _cam_rot.x
	(_cam_spins[4] as SpinBox).value = _cam_rot.y
	(_cam_spins[5] as SpinBox).value = _cam_rot.z

# ── Load / Save ───────────────────────────────────────────────────────────────
func _load_room(room_id: String) -> void:
	_clear_props()
	var path := SAVE_DIR + room_id + ".json"
	if not FileAccess.file_exists(path):
		_set_status("Room '" + room_id + "' is new — add props and save")
		return

	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		_set_status("ERROR: Could not open " + path)
		return
	var data = JSON.parse_string(file.get_as_text())
	file.close()
	if not data is Dictionary:
		_set_status("ERROR: Malformed JSON in " + path)
		return

	_boundary_w.value = data.get("boundary_w", 16.0)
	_boundary_d.value = data.get("boundary_d", 8.0)
	if _unit_y_spin:
		_unit_y_spin.value = data.get("unit_floor_y", 0.0)
	var uip: Array = data.get("unit_idle_pos", [-1.6, 0.0])
	var pp:  Array = data.get("prop_pos",      [ 0.3, 0.0])
	_unit_idle_pos = Vector3(uip[0], 0.0, uip[1])
	_prop_pos      = Vector3(pp[0],  0.0, pp[1])
	if _unit_idle_spins.size() >= 2:
		(_unit_idle_spins[0] as SpinBox).value = _unit_idle_pos.x
		(_unit_idle_spins[1] as SpinBox).value = _unit_idle_pos.z
	if _prop_spins.size() >= 2:
		(_prop_spins[0] as SpinBox).value = _prop_pos.x
		(_prop_spins[1] as SpinBox).value = _prop_pos.z
	_update_markers()
	_update_boundary()

	var cp: Array = data.get("camera_pos", [0.0, 4.5, 8.0])
	var cr: Array = data.get("camera_rot", [-28.0, 0.0, 0.0])
	_cam_pos = Vector3(cp[0], cp[1], cp[2])
	_cam_rot = Vector3(cr[0], cr[1], cr[2])
	_sync_cam_spins()
	# Also move the live viewport camera so it matches the loaded room's saved view
	if _player_view:
		_camera.position         = _cam_pos
		_camera.rotation_degrees = _cam_rot
		_cam_pitch = _cam_rot.x
		_cam_yaw   = _cam_rot.y

	var props: Array = data.get("props", [])
	for pd in props:
		var pa: Array = pd.get("pos",   [0.0, 0.0, 0.0])
		var ra: Array = pd.get("rot",   [0.0, 0.0, 0.0])
		var sa: Array = pd.get("scale", [1.0, 1.0, 1.0])
		var p_pos   := Vector3(pa[0], pa[1], pa[2])
		var p_rot   := Vector3(ra[0], ra[1], ra[2])
		var p_scale := Vector3(sa[0], sa[1], sa[2])
		_place_model(pd.get("path", ""), p_pos)
		if not _placed_props.is_empty():
			var last: Dictionary = _placed_props.back()
			last["rot"]   = p_rot
			last["scale"] = p_scale
			(last["node"] as Node3D).rotation_degrees = p_rot
			(last["node"] as Node3D).scale            = p_scale

	_rebuild_prop_list()
	_set_status("Loaded: " + room_id + " (" + str(_placed_props.size()) + " props)")

func _on_save() -> void:
	if _selected_room.is_empty():
		_set_status("No room selected — create or select one first")
		return
	# Always flush live camera position before writing — catches mid-fly saves
	if _player_view:
		_cam_pos = _camera.position
		_cam_rot = _camera.rotation_degrees
		_sync_cam_spins()

	var props_out := []
	for prop in _placed_props:
		var p: Vector3 = prop["pos"]
		var r: Vector3 = prop["rot"]
		var s: Vector3 = prop["scale"]
		props_out.append({
			"path":  prop["path"],
			"pos":   [p.x, p.y, p.z],
			"rot":   [r.x, r.y, r.z],
			"scale": [s.x, s.y, s.z]
		})

	var data := {
		"room_id":    _selected_room,
		"boundary_w":    _boundary_w.value,
		"boundary_d":    _boundary_d.value,
		"unit_floor_y":  _unit_y_spin.value if _unit_y_spin else 0.0,
		"unit_idle_pos": [_unit_idle_pos.x, _unit_idle_pos.z],
		"prop_pos":      [_prop_pos.x,      _prop_pos.z],
		"camera_pos": [_cam_pos.x, _cam_pos.y, _cam_pos.z],
		"camera_rot": [_cam_rot.x, _cam_rot.y, _cam_rot.z],
		"props":      props_out
	}

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	var save_path := SAVE_DIR + _selected_room + ".json"
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data, "\t"))
		file.close()
		_set_status("Saved → " + save_path)
		_scan_rooms()
	else:
		_set_status("ERROR: Could not write " + save_path)

func _clear_props() -> void:
	for prop in _placed_props:
		(prop["node"] as Node3D).queue_free()
	_placed_props.clear()
	_next_id = 0
	_rebuild_prop_list()

# ── Misc ──────────────────────────────────────────────────────────────────────
func _set_status(msg: String) -> void:
	_status_lbl.text = msg

func _on_back() -> void:
	get_tree().change_scene_to_file("res://scenes/dev/developer_hub.tscn")
