# screen_editor.gd — res://scripts/dev/screen_editor.gd
#
# SubViewportContainer has stretch=false so the SubViewport is always exactly
# 1280x720. Mouse coords map 1:1 to viewport coords (no scaling needed).
# All saved positions are in 1280x720 space, matching the game's base resolution.
#
# CONTROLS:
#   Click node in left list       → select it
#   Arrow keys                    → move 1px
#   Shift + Arrow                 → move 10px
#   Ctrl + Arrow                  → resize 5px
#   Ctrl + Shift + Arrow          → resize 20px
#   Drag node body in preview     → move
#   Drag gold corner handles      → resize

extends Control

const SAVE_DIR  := "res://data/dev/screen_layouts/"
const VP_W      := 1280.0
const VP_H      := 720.0
const HANDLE_SZ := 20.0

const SCREENS := {
	"Hub Screen":         "res://scenes/hub/hub_screen.tscn",
	"Destination Select": "res://scenes/hub/destination_select.tscn",
	"Node Map":           "res://scenes/hub/node_map.tscn",
	"Class Select":       "res://scenes/hub/class_select.tscn",
	"Weapon Select":      "res://scenes/hub/weapon_select.tscn",
	"Deck Builder":       "res://scenes/hub/deck_builder.tscn",
	"Card Loot":          "res://scenes/hub/card_loot.tscn",
	"Rest Screen":        "res://scenes/hub/rest_screen.tscn",
}

# Nodes whose position/size is controlled by anchors — never moved by this editor
const LOCKED_NODES := ["Background", "ActiveUnitPanel"]

@onready var screen_list:  ItemList              = $HSplit/LeftPanel/ScreenList
@onready var node_list:    ItemList              = $HSplit/LeftPanel/NodeList
@onready var preview_vp:   SubViewport           = $HSplit/CenterPanel/ViewportContainer/SubViewport
@onready var vp_container: SubViewportContainer  = $HSplit/CenterPanel/ViewportContainer
@onready var status_label: Label                 = $BottomBar/StatusLabel
@onready var save_button:  Button                = $BottomBar/SaveButton
@onready var reset_button: Button                = $BottomBar/ResetButton
@onready var back_button:  Button                = $BottomBar/BackButton
@onready var pos_label:    Label                 = $BottomBar/PosLabel

var _screen_id:    String     = ""
var _scene:        Control    = null
var _controls:     Array      = []   # all non-root Controls in scene
var _selected:     Control    = null
var _config:       Dictionary = {}

# Move drag
var _drag_node:    Control    = null
var _drag_offset:  Vector2

# Resize drag
var _resize_corner:      int     = -1  # 0=TL 1=TR 2=BL 3=BR
var _resize_start_pos:   Vector2
var _resize_start_size:  Vector2
var _resize_mouse_start: Vector2

# Highlight overlay (added as child of scene)
var _highlight:    ColorRect  = null
var _handles:      Array      = []   # 4 corner ColorRects

# ── Ready ─────────────────────────────────────────────────────────────────────

func _ready() -> void:
	# Disable canvas scaling entirely so the editor UI fills the full window.
	# The project uses canvas_items+keep (for the game), but that constrains
	# the editor UI to 1280x720. We override it here and restore on back.
	get_tree().root.content_scale_mode   = Window.CONTENT_SCALE_MODE_DISABLED
	get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
	await get_tree().process_frame
	await get_tree().process_frame
	# SubViewport is always fixed at 1280x720 regardless of window size
	preview_vp.size = Vector2i(int(VP_W), int(VP_H))

	save_button.pressed.connect(_on_save)
	reset_button.pressed.connect(_on_reset)
	back_button.pressed.connect(_on_back)
	screen_list.item_selected.connect(_on_screen_selected)
	node_list.item_selected.connect(_on_node_list_selected)
	for s in SCREENS.keys():
		screen_list.add_item(s)
	_set_status("Select a screen from the list.")

func _on_back() -> void:
	# Restore the game's canvas scaling before leaving the editor
	get_tree().root.content_scale_mode   = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	get_tree().change_scene_to_file("res://scenes/dev/developer_hub.tscn")

# ── Screen load ───────────────────────────────────────────────────────────────

func _on_screen_selected(idx: int) -> void:
	_screen_id = screen_list.get_item_text(idx)
	_load_screen(_screen_id)

func _load_screen(screen_name: String) -> void:
	_clear_scene()
	var path: String = SCREENS.get(screen_name, "")
	if path.is_empty() or not ResourceLoader.exists(path):
		_set_status("Scene not found: %s" % path)
		return
	_scene = (load(path) as PackedScene).instantiate() as Control
	_disable_scripts(_scene)
	preview_vp.add_child(_scene)
	await get_tree().process_frame  # let layout settle so sizes are correct
	_collect_controls(_scene)
	_load_config(screen_name)
	_apply_saved_positions()
	_set_status("Loaded: %s" % screen_name)

func _clear_scene() -> void:
	if is_instance_valid(_scene):
		_scene.queue_free()
	_scene      = null
	_selected   = null
	_drag_node  = null
	_resize_corner = -1
	_highlight  = null
	_handles.clear()
	_controls.clear()
	node_list.clear()

func _disable_scripts(node: Node) -> void:
	if node.get_script():
		node.set_script(null)
	for child in node.get_children():
		_disable_scripts(child)

func _collect_controls(node: Node) -> void:
	if node is Control and node != _scene and not node.name.begins_with("@"):
		_controls.append(node)
		node_list.add_item(node.name)
	for child in node.get_children():
		_collect_controls(child)

# ── Selection ─────────────────────────────────────────────────────────────────

func _on_node_list_selected(idx: int) -> void:
	if idx < _controls.size():
		_select(_controls[idx])

func _select(ctrl: Control) -> void:
	_selected = ctrl
	for i in _controls.size():
		if _controls[i] == ctrl:
			node_list.select(i)
			break
	_rebuild_highlight()
	_update_pos_label()
	var locked: String = " [LOCKED - use keyboard only]" if ctrl.name in LOCKED_NODES else ""
	_set_status("Selected: %s%s" % [ctrl.name, locked])

# ── Highlight + handles ───────────────────────────────────────────────────────

func _rebuild_highlight() -> void:
	if is_instance_valid(_highlight):
		_highlight.queue_free()
	_highlight = null
	_handles.clear()
	if _selected == null or not is_instance_valid(_scene):
		return

	# Semi-transparent fill
	_highlight              = ColorRect.new()
	_highlight.color        = Color(1.0, 0.85, 0.1, 0.15)
	_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_highlight.z_index      = 100
	_scene.add_child(_highlight)

	# 4 border lines + 4 corner handles as children of highlight
	for _i in 4:
		var b: ColorRect    = ColorRect.new()
		b.color             = Color(1.0, 0.85, 0.1, 1.0)
		b.mouse_filter      = Control.MOUSE_FILTER_IGNORE
		b.z_index           = 101
		_highlight.add_child(b)

	for _i in 4:
		var h: ColorRect    = ColorRect.new()
		h.color             = Color(1.0, 0.85, 0.1, 1.0)
		h.size              = Vector2(HANDLE_SZ, HANDLE_SZ)
		h.mouse_filter      = Control.MOUSE_FILTER_IGNORE
		h.z_index           = 102
		_highlight.add_child(h)
		_handles.append(h)

	_sync_highlight()

func _sync_highlight() -> void:
	if not is_instance_valid(_highlight) or _selected == null:
		return
	var p: Vector2  = _selected.position
	var s: Vector2  = _selected.size
	var bw: float   = 2.0
	var hs: float   = HANDLE_SZ
	_highlight.position = p
	_highlight.size     = s

	var ch: Array = _highlight.get_children()
	# borders: top, bottom, left, right
	(ch[0] as ColorRect).position = Vector2(0, 0);          (ch[0] as ColorRect).size = Vector2(s.x, bw)
	(ch[1] as ColorRect).position = Vector2(0, s.y - bw);   (ch[1] as ColorRect).size = Vector2(s.x, bw)
	(ch[2] as ColorRect).position = Vector2(0, 0);          (ch[2] as ColorRect).size = Vector2(bw, s.y)
	(ch[3] as ColorRect).position = Vector2(s.x - bw, 0);   (ch[3] as ColorRect).size = Vector2(bw, s.y)
	# corner handles: TL, TR, BL, BR
	(_handles[0] as ColorRect).position = Vector2(0,      0)
	(_handles[1] as ColorRect).position = Vector2(s.x - hs, 0)
	(_handles[2] as ColorRect).position = Vector2(0,      s.y - hs)
	(_handles[3] as ColorRect).position = Vector2(s.x - hs, s.y - hs)

func _update_pos_label() -> void:
	if _selected:
		pos_label.text = "%s  pos(%d,%d)  size(%d,%d)" % [
			_selected.name,
			int(_selected.position.x), int(_selected.position.y),
			int(_selected.size.x),     int(_selected.size.y)
		]
	else:
		pos_label.text = ""

# ── Mouse helpers ─────────────────────────────────────────────────────────────
# stretch=false means SubViewport is displayed at its own pixel size (1280x720).
# The container may be larger — the viewport sits in the top-left corner.
# So container mouse pos = viewport pos directly (no scale needed).

func _vp_mouse() -> Vector2:
	return vp_container.get_local_mouse_position()

func _in_viewport() -> bool:
	var mp: Vector2 = vp_container.get_local_mouse_position()
	return mp.x >= 0.0 and mp.y >= 0.0 and mp.x <= VP_W and mp.y <= VP_H

func _corner_at(vp_pos: Vector2) -> int:
	if _selected == null:
		return -1
	var hit: float  = HANDLE_SZ * 2.5
	var p: Vector2  = _selected.position
	var s: Vector2  = _selected.size
	var rects: Array = [
		Rect2(p,                          Vector2(hit, hit)),  # TL
		Rect2(p + Vector2(s.x - hit, 0),  Vector2(hit, hit)),  # TR
		Rect2(p + Vector2(0, s.y - hit),  Vector2(hit, hit)),  # BL
		Rect2(p + Vector2(s.x - hit, s.y - hit), Vector2(hit, hit)), # BR
	]
	for i in rects.size():
		if (rects[i] as Rect2).has_point(vp_pos):
			return i
	return -1

func _hit_test(vp_pos: Vector2) -> Control:
	for i in range(_controls.size() - 1, -1, -1):
		var c: Control = _controls[i]
		if c.name in LOCKED_NODES:
			continue
		if Rect2(c.position, c.size).has_point(vp_pos):
			return c
	return null

# ── Input ─────────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if _scene == null:
		return

	# Keyboard — works even if mouse is outside viewport
	if event is InputEventKey and event.pressed and _selected:
		var big: bool   = event.shift_pressed
		if event.ctrl_pressed:
			var step: float = 20.0 if big else 5.0
			match event.keycode:
				KEY_LEFT:  _do_resize(Vector2(-step, 0))
				KEY_RIGHT: _do_resize(Vector2( step, 0))
				KEY_UP:    _do_resize(Vector2(0, -step))
				KEY_DOWN:  _do_resize(Vector2(0,  step))
		else:
			var step: float = 10.0 if big else 1.0
			match event.keycode:
				KEY_LEFT:  _do_move(Vector2(-step, 0))
				KEY_RIGHT: _do_move(Vector2( step, 0))
				KEY_UP:    _do_move(Vector2(0, -step))
				KEY_DOWN:  _do_move(Vector2(0,  step))
		return

	if not _in_viewport():
		_drag_node     = null
		_resize_corner = -1
		return

	var vp: Vector2 = _vp_mouse()

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			# Corner handle check first
			var corner: int = _corner_at(vp)
			if corner != -1:
				_resize_corner      = corner
				_resize_start_pos   = _selected.position
				_resize_start_size  = _selected.size
				_resize_mouse_start = vp
				return
			# Hit test for move
			var hit: Control = _hit_test(vp)
			if hit:
				_select(hit)
				_drag_node   = hit
				_drag_offset = hit.position - vp
		else:
			if _drag_node:
				_save(_drag_node)
				_drag_node = null
			if _resize_corner != -1:
				_save(_selected)
				_resize_corner = -1

	elif event is InputEventMouseMotion:
		if _drag_node:
			_drag_node.position = vp + _drag_offset
			_save(_drag_node)
			_sync_highlight()
			_update_pos_label()
		elif _resize_corner != -1 and _selected:
			var d: Vector2    = vp - _resize_mouse_start
			var np: Vector2   = _resize_start_pos
			var ns: Vector2   = _resize_start_size
			match _resize_corner:
				0: np = _resize_start_pos + d;       ns = _resize_start_size - d
				1: np.y += d.y; ns.x += d.x; ns.y -= d.y
				2: np.x += d.x; ns.x -= d.x; ns.y += d.y
				3: ns = _resize_start_size + d
			ns.x = max(10.0, ns.x)
			ns.y = max(10.0, ns.y)
			_apply_size(_selected, np, ns)
			_sync_highlight()
			_update_pos_label()

func _do_move(delta: Vector2) -> void:
	if _selected == null or _selected.name in LOCKED_NODES:
		return
	_selected.position += delta
	_save(_selected)
	_sync_highlight()
	_update_pos_label()

func _do_resize(delta: Vector2) -> void:
	if _selected == null or _selected.name in LOCKED_NODES:
		return
	var ns: Vector2 = _selected.size + delta
	ns.x = max(10.0, ns.x)
	ns.y = max(10.0, ns.y)
	_apply_size(_selected, _selected.position, ns)
	_save(_selected)
	_sync_highlight()
	_update_pos_label()

func _apply_size(ctrl: Control, pos: Vector2, sz: Vector2) -> void:
	# Zero custom_minimum_size so Godot doesn't clamp our resize
	ctrl.custom_minimum_size = Vector2.ZERO
	ctrl.position = pos
	ctrl.size     = sz

# ── Config ────────────────────────────────────────────────────────────────────

func _save(ctrl: Control) -> void:
	_config[ctrl.name] = {
		"x": ctrl.position.x, "y": ctrl.position.y,
		"w": ctrl.size.x,     "h": ctrl.size.y
	}

func _load_config(screen_name: String) -> void:
	_config    = {}
	var path: String = SAVE_DIR + screen_name.replace(" ", "_").to_lower() + ".json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		_config = parsed as Dictionary

func _apply_saved_positions() -> void:
	for ctrl: Control in _controls:
		if not _config.has(ctrl.name):
			continue
		if ctrl.name in LOCKED_NODES:
			continue
		var d: Dictionary = _config[ctrl.name] as Dictionary
		_apply_size(ctrl,
			Vector2(float(d["x"]), float(d["y"])),
			Vector2(float(d.get("w", ctrl.size.x)), float(d.get("h", ctrl.size.y)))
		)

func _on_reset() -> void:
	_load_screen(_screen_id)
	_set_status("Reset.")

func _on_save() -> void:
	if _screen_id.is_empty():
		_set_status("No screen selected.")
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	var path: String = SAVE_DIR + _screen_id.replace(" ", "_").to_lower() + ".json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(_config, "\t"))
	f.close()
	_set_status("Saved: %s" % path)

func _set_status(msg: String) -> void:
	status_label.text = msg
