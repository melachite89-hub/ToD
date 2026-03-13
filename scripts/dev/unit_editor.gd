# unit_editor.gd
# Lives in: res://scripts/dev/unit_editor.gd
#
# Saves config to: res://data/dev/unit_configs/<unit_id>.json
#
# Config structure:
# {
#   "unit_id": "feral_hero",
#   "animations": {
#     "idle":    ["Idle_01", "Idle_02"],   <- Array pool, one is picked randomly in-game
#     "attack":  ["Attack_01"],
#     "get_hit":  ["Hit_A", "Hit_B"],
#     "knocked":  ["Knocked_01"],       <- stun/knockback reaction
#     ...
#   },
#   "weapons": {
#     "claws": { "bone": "hand_right", "offset": [0,0,0], "rotation": [0,0,0], "scale": [1,1,1] }
#   }
# }

extends Control

const ACTIONS := ["idle", "walk", "attack", "get_hit", "knocked", "death",
				  "dodge", "roar", "cheer", "cast_spell", "low_hp"]

const WEAPON_DIR := "res://assets/models/weapons/"
# Scanned at runtime — see _scan_available_weapons()
var _available_weapons: Array[Dictionary] = []  # [{id, file, label}]

const SAVE_DIR := "res://data/dev/unit_configs/"

# Layout nodes
@onready var unit_list:         ItemList      = $HSplit/LeftPanel/UnitList
@onready var viewport_3d:       SubViewport   = $HSplit/CenterPanel/ViewportContainer/SubViewport
@onready var viewport_container: Control       = $HSplit/CenterPanel/ViewportContainer
@onready var anim_scroll:       VBoxContainer = $HSplit/RightPanel/TabContainer/Animations/ScrollContainer/AnimList
@onready var weapon_panel:      VBoxContainer = $HSplit/RightPanel/TabContainer/Weapons/ScrollContainer/WeaponList
@onready var status_label:      Label         = $BottomBar/StatusLabel
@onready var save_button:       Button        = $BottomBar/SaveButton
@onready var preview_button:    Button        = $BottomBar/PreviewButton
@onready var back_button:       Button        = $BottomBar/BackButton

var _current_unit_id: String      = ""
var _current_scene: Node3D        = null
var _anim_player: AnimationPlayer = null
var _skeleton: Skeleton3D         = null
var _all_anim_names: Array        = []
var _bone_names: Array            = []

# Config being edited
var _config: Dictionary = {}
var _current_model_path: String = ""   # full res:// path to the loaded .glb/.tscn

# Currently highlighted anim in the browser (used for pool assignment)
var _selected_anim: String = ""
var _anim_btn_refs: Dictionary = {}  # anim_name -> Button

# Live weapon preview: weapon_id -> BoneAttachment3D
var _weapon_attachments: Dictionary = {}
var _active_preview_weapon: String = ""  # only this weapon is shown at a time

# Drag-rotate viewport
var _dragging: bool    = false
var _last_mouse: Vector2

func _ready() -> void:
	save_button.pressed.connect(_on_save)
	preview_button.pressed.connect(_on_preview_animation)
	back_button.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/dev/developer_hub.tscn"))
	unit_list.item_selected.connect(_on_unit_selected)

	_scan_unit_scenes()
	_scan_available_weapons()
	_set_status("Select a unit to begin editing.")

# ── Unit scanning ─────────────────────────────────────────────────────────────

func _scan_unit_scenes() -> void:
	unit_list.clear()
	_scan_dir_recursive("res://assets/models/units/", unit_list, "res://assets/models/units/")
	if unit_list.item_count == 0:
		_set_status("No units found.")

func _scan_dir_recursive(path: String, list: ItemList, base: String) -> void:
	var dir := DirAccess.open(path)
	if not dir: return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if dir.current_is_dir() and not fname.begins_with("."):
			_scan_dir_recursive(path + fname + "/", list, base)
		elif fname.ends_with(".tscn") or fname.ends_with(".glb") or fname.ends_with(".gltf"):
			var rel := (path + fname).trim_prefix(base)
			list.add_item(rel.get_basename())
			list.set_item_metadata(list.item_count - 1, path + fname)
		fname = dir.get_next()
	dir.list_dir_end()

func _on_unit_selected(index: int) -> void:
	_current_unit_id    = unit_list.get_item_text(index)
	var full_path: String = unit_list.get_item_metadata(index)
	_current_model_path = full_path
	_load_unit_scene_from_path(full_path)
	_load_config(_current_unit_id)
	_rebuild_animation_panel()
	_rebuild_weapon_panel()
	_set_status("Editing: %s" % _current_unit_id)

# ── Scene loading ─────────────────────────────────────────────────────────────

func _load_unit_scene_from_path(path: String) -> void:
	if _current_scene:
		_current_scene.queue_free()
		_current_scene = null
	_anim_player = null
	_skeleton     = null
	_all_anim_names.clear()
	_bone_names.clear()
	_clear_weapon_previews()
	if not ResourceLoader.exists(path):
		_set_status("Scene not found: %s" % path)
		return
	var packed: PackedScene = load(path)
	_current_scene = packed.instantiate()
	viewport_3d.add_child(_current_scene)
	_setup_camera()
	_find_anim_player(_current_scene)
	_find_skeleton(_current_scene)

func _load_unit_scene(unit_id: String) -> void:
	if _current_scene:
		_current_scene.queue_free()
		_current_scene = null
	_anim_player = null
	_skeleton     = null
	_all_anim_names.clear()
	_bone_names.clear()
	_clear_weapon_previews()

	var paths: Array[String] = [
		"res://assets/models/units/%s.tscn" % unit_id,
		"res://assets/models/units/%s.glb"  % unit_id,
	]
	for path in paths:
		if ResourceLoader.exists(path):
			_current_model_path = path
			var packed: PackedScene = load(path)
			_current_scene = packed.instantiate()
			viewport_3d.add_child(_current_scene)
			_setup_camera()
			_find_anim_player(_current_scene)
			_find_skeleton(_current_scene)
			_scan_available_weapons()
			_rebuild_all_weapon_previews()
			return

func _setup_camera() -> void:
	var cam: Camera3D = viewport_3d.get_camera_3d()
	if cam:
		cam.position = Vector3(0, 1.2, 3.0)
		cam.rotation_degrees = Vector3(-10, 0, 0)

func _find_anim_player(node: Node) -> void:
	if node is AnimationPlayer:
		_anim_player = node
		_all_anim_names = Array(_anim_player.get_animation_list())
		return
	for child in node.get_children():
		_find_anim_player(child)

func _find_skeleton(node: Node) -> void:
	if node is Skeleton3D:
		_skeleton = node
		for i in range(_skeleton.get_bone_count()):
			_bone_names.append(_skeleton.get_bone_name(i))
		return
	for child in node.get_children():
		_find_skeleton(child)

# ── Config load/save ──────────────────────────────────────────────────────────

func _load_config(unit_id: String) -> void:
	_config = { "unit_id": unit_id, "animations": {}, "weapons": {} }
	# Preserve model_path if already stored
	if not _current_model_path.is_empty():
		_config["model_path"] = _current_model_path
	var path := SAVE_DIR + "%s.json" % unit_id
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if parsed is Dictionary:
			_config = parsed
			# Migrate old single-string animation values to Arrays
			for action in _config.get("animations", {}).keys():
				var v = _config["animations"][action]
				if v is String and v != "":
					_config["animations"][action] = [v]

func _on_save() -> void:
	if _current_unit_id.is_empty():
		_set_status("No unit selected.")
		return
	# Always write the current model path so combat can find the .glb
	if not _current_model_path.is_empty():
		_config["model_path"] = _current_model_path
	# _current_unit_id may contain subdirs e.g. "cavern/3d/brute_model"
	# so we must ensure the full directory tree exists before writing
	var full_dir: String = SAVE_DIR + _current_unit_id.get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(full_dir))
	var path: String = SAVE_DIR + "%s.json" % _current_unit_id
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_set_status("ERROR: Could not open file for writing: %s" % path)
		return
	f.store_string(JSON.stringify(_config, "\t"))
	f.close()
	_set_status("Saved: %s" % path)

# ── Animation panel ───────────────────────────────────────────────────────────
# Layout inside anim_scroll (VBoxContainer):
#   HSplitContainer
#     Left VBox  — "All Animations" browser (click to preview, highlights selection)
#     Right VBox — "Action Pools" (add selected / remove individual entries)

func _rebuild_animation_panel() -> void:
	for child in anim_scroll.get_children():
		child.queue_free()
	_anim_btn_refs.clear()
	_selected_anim = ""

	if _all_anim_names.is_empty():
		var lbl := Label.new()
		lbl.text = "No AnimationPlayer found in this unit scene."
		anim_scroll.add_child(lbl)
		return

	var split := HSplitContainer.new()
	split.split_offset = 160
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	anim_scroll.add_child(split)

	# ── LEFT: animation browser ──────────────────────────────────────────────
	var left_vbox := VBoxContainer.new()
	left_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(left_vbox)

	var browser_lbl := Label.new()
	browser_lbl.text = "All Animations"
	browser_lbl.add_theme_color_override("font_color", Color(0.7, 0.9, 0.7))
	left_vbox.add_child(browser_lbl)

	var browser_scroll := ScrollContainer.new()
	browser_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	browser_scroll.custom_minimum_size = Vector2(0, 420)
	left_vbox.add_child(browser_scroll)

	var browser_list := VBoxContainer.new()
	browser_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	browser_scroll.add_child(browser_list)

	for anim_name: String in _all_anim_names:
		var btn := Button.new()
		btn.text = anim_name
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.toggle_mode = true
		btn.add_theme_font_size_override("font_size", 13)
		btn.pressed.connect(_on_anim_browser_clicked.bind(anim_name, btn))
		browser_list.add_child(btn)
		_anim_btn_refs[anim_name] = btn

	# ── RIGHT: action pools ──────────────────────────────────────────────────
	var right_vbox := VBoxContainer.new()
	right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right_vbox)

	var pools_lbl := Label.new()
	pools_lbl.text = "Action Pools"
	pools_lbl.add_theme_color_override("font_color", Color(0.9, 0.8, 0.5))
	right_vbox.add_child(pools_lbl)

	var pools_scroll := ScrollContainer.new()
	pools_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pools_scroll.custom_minimum_size = Vector2(0, 420)
	right_vbox.add_child(pools_scroll)

	var pools_list := VBoxContainer.new()
	pools_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pools_scroll.add_child(pools_list)

	for action: String in ACTIONS:
		_build_action_pool_row(pools_list, action)

func _build_action_pool_row(parent: VBoxContainer, action: String) -> void:
	var section := VBoxContainer.new()
	section.name = "Action_" + action
	parent.add_child(section)

	# Header row: label + Add button
	var header_row := HBoxContainer.new()
	section.add_child(header_row)

	var action_lbl := Label.new()
	action_lbl.text = action.replace("_", " ").to_upper()
	action_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	action_lbl.add_theme_font_size_override("font_size", 13)
	header_row.add_child(action_lbl)

	var add_btn := Button.new()
	add_btn.text = "+ Add"
	add_btn.custom_minimum_size = Vector2(60, 0)
	add_btn.add_theme_font_size_override("font_size", 12)
	add_btn.tooltip_text = "Add the selected animation (highlighted left) to this pool"
	add_btn.pressed.connect(_on_add_to_pool.bind(action, section))
	header_row.add_child(add_btn)

	# Pool chips container
	var chips_flow := HFlowContainer.new()
	chips_flow.name = "Chips"
	chips_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_child(chips_flow)

	# Populate saved pool
	var pool: Array = _config["animations"].get(action, [])
	for anim_name: String in pool:
		_add_pool_chip(chips_flow, action, anim_name, section)

	var sep := HSeparator.new()
	section.add_child(sep)

func _add_pool_chip(chips_flow: HFlowContainer, action: String, anim_name: String, section: VBoxContainer) -> void:
	var chip := HBoxContainer.new()
	chip.name = "Chip_" + anim_name

	var lbl := Button.new()
	lbl.text = anim_name
	lbl.flat = true
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.7, 1.0, 0.7))
	lbl.pressed.connect(func(): _preview_anim(anim_name))
	chip.add_child(lbl)

	var remove_btn := Button.new()
	remove_btn.text = "×"
	remove_btn.flat = true
	remove_btn.add_theme_font_size_override("font_size", 12)
	remove_btn.add_theme_color_override("font_color", Color(1.0, 0.4, 0.4))
	remove_btn.pressed.connect(_on_remove_from_pool.bind(action, anim_name, section))
	chip.add_child(remove_btn)

	chips_flow.add_child(chip)

func _on_anim_browser_clicked(anim_name: String, btn: Button) -> void:
	# Deselect all other buttons
	for other_name: String in _anim_btn_refs:
		if other_name != anim_name:
			(_anim_btn_refs[other_name] as Button).button_pressed = false
	_selected_anim = anim_name if btn.button_pressed else ""
	_preview_anim(anim_name)

func _preview_anim(anim_name: String) -> void:
	if _anim_player and not anim_name.is_empty():
		_anim_player.play(anim_name)
		_set_status("Playing: %s" % anim_name)

func _on_add_to_pool(action: String, section: VBoxContainer) -> void:
	if _selected_anim.is_empty():
		_set_status("Select an animation on the left first.")
		return
	if not _config["animations"].has(action):
		_config["animations"][action] = []
	var pool: Array = _config["animations"][action]
	if _selected_anim in pool:
		_set_status("'%s' is already in the %s pool." % [_selected_anim, action])
		return
	pool.append(_selected_anim)
	var chips_flow: HFlowContainer = section.get_node("Chips") as HFlowContainer
	_add_pool_chip(chips_flow, action, _selected_anim, section)
	_set_status("Added '%s' → %s pool." % [_selected_anim, action])

func _on_remove_from_pool(action: String, anim_name: String, section: VBoxContainer) -> void:
	if _config["animations"].has(action):
		(_config["animations"][action] as Array).erase(anim_name)
	var chips_flow: HFlowContainer = section.get_node("Chips") as HFlowContainer
	for child in chips_flow.get_children():
		if child.name == "Chip_" + anim_name:
			child.queue_free()
			break
	_set_status("Removed '%s' from %s pool." % [anim_name, action])

func _on_play_action(action: String) -> void:
	var pool: Array = _config["animations"].get(action, [])
	if _anim_player and not pool.is_empty():
		var anim_name: String = pool[randi() % pool.size()]
		_preview_anim(anim_name)
		_set_status("Playing: %s → %s" % [action, anim_name])
	else:
		_set_status("No animations in pool for: %s" % action)

func _on_preview_animation() -> void:
	_on_play_action("idle")

# ── Weapon panel ──────────────────────────────────────────────────────────────

func _scan_available_weapons() -> void:
	# Scan res://assets/models/weapons/ for any .glb or .tscn files.
	# Each file becomes one entry: { id, file, label }
	# "id" is the weapon type key (shield, claws, etc.) stripped of prefix.
	# "file" is the full bare filename without extension (e.g. "basic_shield").
	# "label" is what shows in the UI header.
	_available_weapons.clear()
	var dir := DirAccess.open(WEAPON_DIR)
	if dir == null:
		_set_status("Weapons folder not found: " + WEAPON_DIR)
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir():
			var ext := fname.get_extension().to_lower()
			if ext == "glb" or ext == "tscn":
				var bare: String = fname.get_basename()   # e.g. "basic_shield"
				# Derive the weapon type id: strip known prefixes then match known types
				var type_id: String = _weapon_type_from_filename(bare)
				_available_weapons.append({
					"id":    type_id,   # "shield"
					"file":  bare,      # "basic_shield"
					"label": bare,      # shown in UI exactly as filename
					"path":  WEAPON_DIR + fname
				})
		fname = dir.get_next()
	dir.list_dir_end()
	# Sort alphabetically by label
	_available_weapons.sort_custom(func(a, b): return a["label"] < b["label"])
	print("[WeaponScan] Found %d weapon files: %s" % [
		_available_weapons.size(),
		_available_weapons.map(func(w): return w["label"])
	])

func _weapon_type_from_filename(bare: String) -> String:
	# Strip common prefixes (basic_, enhanced_, superior_, etc.)
	var stripped := bare
	for prefix in ["superior_", "enhanced_", "basic_"]:
		if stripped.begins_with(prefix):
			stripped = stripped.substr(prefix.length())
			break
	# Return the stripped name as the type id (e.g. "shield", "poison_dagger")
	return stripped

func _rebuild_weapon_panel() -> void:
	for child in weapon_panel.get_children():
		child.queue_free()

	if _bone_names.is_empty():
		var lbl := Label.new()
		lbl.text = "No Skeleton3D found — add one to attach weapons to bones."
		weapon_panel.add_child(lbl)
		return

	if _available_weapons.is_empty():
		var lbl := Label.new()
		lbl.text = "No weapon models found in:\n" + WEAPON_DIR
		weapon_panel.add_child(lbl)
		return

	for wentry: Dictionary in _available_weapons:
		var weapon_file: String = wentry["file"]   # e.g. "basic_shield"
		var weapon_label: String = wentry["label"] # shown in header

		var section := PanelContainer.new()
		section.custom_minimum_size = Vector2(0, 180)
		var vbox := VBoxContainer.new()
		section.add_child(vbox)

		# Header row — filename + preview toggle button
		var header_row := HBoxContainer.new()
		var header := Label.new()
		header.text = weapon_label
		header.add_theme_font_size_override("font_size", 15)
		header.add_theme_color_override("font_color", Color(0.9, 0.85, 0.5))
		header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header_row.add_child(header)
		var prev_btn := Button.new()
		prev_btn.text = "👁 Preview"
		prev_btn.add_theme_font_size_override("font_size", 12)
		prev_btn.tooltip_text = "Show only this weapon in the 3D view"
		prev_btn.pressed.connect(func(): _set_active_preview_weapon(weapon_file))
		header_row.add_child(prev_btn)
		vbox.add_child(header_row)

		# Config is keyed by the file basename (e.g. "basic_shield") not the type
		if not _config["weapons"].has(weapon_file):
			_config["weapons"][weapon_file] = {
				"bone": "", "offset": [0.0, 0.0, 0.0],
				"rotation": [0.0, 0.0, 0.0], "scale": [1.0, 1.0, 1.0]
			}
		var wdata: Dictionary = _config["weapons"][weapon_file]

		# Bone selector
		var bone_row := HBoxContainer.new()
		var bone_lbl := Label.new()
		bone_lbl.text = "Bone:"
		bone_lbl.custom_minimum_size = Vector2(70, 0)
		bone_row.add_child(bone_lbl)
		var bone_drop := OptionButton.new()
		bone_drop.custom_minimum_size = Vector2(180, 0)
		bone_drop.add_item("-- none --")
		var saved_bone: String = wdata.get("bone", "")
		for i in range(_bone_names.size()):
			bone_drop.add_item(_bone_names[i])
			if _bone_names[i] == saved_bone:
				bone_drop.select(i + 1)
		bone_drop.item_selected.connect(func(idx): _set_weapon_bone(weapon_file, idx, bone_drop))
		bone_row.add_child(bone_drop)
		vbox.add_child(bone_row)

		# Offset / Rotation / Scale spinboxes
		vbox.add_child(_make_vec3_row("Offset",   weapon_file, "offset",   wdata.get("offset",   [0.0,0.0,0.0])))
		vbox.add_child(_make_vec3_row("Rotation", weapon_file, "rotation", wdata.get("rotation", [0.0,0.0,0.0])))
		vbox.add_child(_make_vec3_row("Scale",    weapon_file, "scale",    wdata.get("scale",    [1.0,1.0,1.0])))

		weapon_panel.add_child(section)

func _make_vec3_row(label_text: String, weapon_id: String,
					field: String, values: Array) -> VBoxContainer:
	# Ranges per field type
	var slider_min: float
	var slider_max: float
	var slider_step: float
	match field:
		"rotation":
			slider_min  = -360.0
			slider_max  =  360.0
			slider_step =  1.0
		"scale":
			slider_min  =  0.01
			slider_max  =  25.0
			slider_step =  0.05
		_: # offset
			slider_min  = -50.0
			slider_max  =  50.0
			slider_step =  0.01

	var axes  := ["X", "Y", "Z"]
	var colors := [Color(1.0, 0.4, 0.4), Color(0.4, 1.0, 0.4), Color(0.5, 0.7, 1.0)]
	var vbox  := VBoxContainer.new()

	var header := Label.new()
	header.text = label_text + ":"
	header.add_theme_font_size_override("font_size", 12)
	header.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	vbox.add_child(header)

	for i in range(3):
		var hbox := HBoxContainer.new()
		hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		# Axis label
		var axis_lbl := Label.new()
		axis_lbl.text = axes[i]
		axis_lbl.custom_minimum_size = Vector2(14, 0)
		axis_lbl.add_theme_color_override("font_color", colors[i])
		axis_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hbox.add_child(axis_lbl)

		# Slider
		var slider := HSlider.new()
		slider.min_value = slider_min
		slider.max_value = slider_max
		slider.step      = slider_step
		slider.value     = float(values[i]) if values.size() > i else 0.0
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		# Value readout label (updates live)
		var val_lbl := Label.new()
		var init_val: float = float(values[i]) if values.size() > i else 0.0
		val_lbl.text = "%.2f" % init_val
		val_lbl.custom_minimum_size = Vector2(46, 0)
		val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val_lbl.add_theme_font_size_override("font_size", 12)

		slider.value_changed.connect(func(v: float) -> void:
			val_lbl.text = "%.2f" % v
			_set_weapon_vec3(weapon_id, field, i, v)
		)
		hbox.add_child(slider)
		hbox.add_child(val_lbl)
		vbox.add_child(hbox)

	return vbox

func _set_weapon_bone(weapon_id: String, idx: int, _dropdown: OptionButton) -> void:
	_config["weapons"][weapon_id]["bone"] = "" if idx == 0 else _bone_names[idx - 1]
	_set_active_preview_weapon(weapon_id)

func _set_weapon_vec3(weapon_id: String, field: String, axis: int, value: float) -> void:
	_config["weapons"][weapon_id][field][axis] = value
	_set_active_preview_weapon(weapon_id)

# ── Weapon preview ─────────────────────────────────────────────────────────────

func _set_active_preview_weapon(weapon_id: String) -> void:
	# Hide all current previews then show only this one
	_clear_weapon_previews()
	_active_preview_weapon = weapon_id
	if weapon_id != "":
		_refresh_weapon_preview(weapon_id)

func _clear_weapon_previews() -> void:
	for key in _weapon_attachments:
		var entry = _weapon_attachments[key]
		if entry is Dictionary:
			var n = entry.get("node")
			if n and is_instance_valid(n):
				n.queue_free()
		elif is_instance_valid(entry):
			entry.queue_free()
	_weapon_attachments.clear()

func _rebuild_all_weapon_previews() -> void:
	_clear_weapon_previews()
	# Only show the active weapon — others are invisible until selected
	if _active_preview_weapon != "":
		_refresh_weapon_preview(_active_preview_weapon)

func _refresh_weapon_preview(weapon_id: String) -> void:
	if _skeleton == null:
		return
	# Remove old attachment for this weapon
	if _weapon_attachments.has(weapon_id):
		var old_entry = _weapon_attachments[weapon_id]
		var old_node: Node3D = old_entry.get("node") if old_entry is Dictionary else old_entry
		if is_instance_valid(old_node):
			old_node.queue_free()
		_weapon_attachments.erase(weapon_id)

	var wdata: Dictionary = _config["weapons"].get(weapon_id, {})
	var bone_name: String  = wdata.get("bone", "")
	if bone_name == "":
		return
	var bone_idx: int = _skeleton.find_bone(bone_name)
	if bone_idx == -1:
		_set_status("Bone '%s' not found in skeleton for %s" % [bone_name, weapon_id])
		return

	# weapon_id is now the exact file basename (e.g. "basic_shield")
	var candidates: Array[String] = [
		WEAPON_DIR + "%s.glb"  % weapon_id,
		WEAPON_DIR + "%s.tscn" % weapon_id,
	]
	var weapon_scene: Node3D = null
	var loaded_from: String = ""
	for candidate: String in candidates:
		if ResourceLoader.exists(candidate):
			weapon_scene = (load(candidate) as PackedScene).instantiate()
			loaded_from = candidate
			break

	# ── Build a wrapper Node3D parented to the scene root (not the skeleton) ──
	# Parenting to the skeleton/bone causes transform inheritance issues with
	# some rigs. Instead we track the bone transform manually each frame.
	var wrapper := Node3D.new()
	wrapper.name = "WeaponPreview_" + weapon_id
	# Parent to viewport root so unit rotation does not drag the weapon.
	# _process tracks the bone in world space each frame.
	viewport_3d.add_child(wrapper)
	# The scene lights are under _current_scene so the wrapper misses them.
	# Add a small omni light inside the wrapper so the weapon is always lit.
	var wlight := OmniLight3D.new()
	wlight.name = "WeaponLight"
	wlight.omni_range   = 3.0
	wlight.light_energy = 1.2
	wlight.position     = Vector3(0, 0.5, 0.5)  # slightly above+front
	wrapper.add_child(wlight)

	if weapon_scene == null:
		# Bright magenta box — impossible to miss, shows bone attachment point
		var mi  := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.35, 0.55, 0.12)
		mi.mesh  = box
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.0, 1.0)
		mat.flags_unshaded = true
		mi.material_override = mat
		wrapper.add_child(mi)
		_set_status("No model for '%s' (tried basic_%s.glb) — magenta box = bone position" % [weapon_id, weapon_id])
	else:
		# Auto-normalise: some GLBs export in cm (scale ~100×) or mm (1000×).
		# We add the weapon as-is then check if it has a reasonable visual size.
		wrapper.add_child(weapon_scene)
		_set_status("Loaded %s → '%s' on bone '%s'" % [loaded_from.get_file(), weapon_id, bone_name])

	# Apply config offset / rotation / scale to the wrapper
	var off: Array = wdata.get("offset",   [0.0, 0.0, 0.0])
	var rot: Array = wdata.get("rotation", [0.0, 0.0, 0.0])
	var scl: Array = wdata.get("scale",    [1.0, 1.0, 1.0])
	wrapper.position         = Vector3(off[0], off[1], off[2])
	wrapper.rotation_degrees = Vector3(rot[0], rot[1], rot[2])
	wrapper.scale            = Vector3(scl[0], scl[1], scl[2])

	# Store {wrapper, bone_idx} so _process can track the bone each frame
	_weapon_attachments[weapon_id] = {"node": wrapper, "bone_idx": bone_idx}

	# Snap immediately so there's no 1-frame delay
	_snap_weapon_to_bone(weapon_id)

	var dbg := "[WeaponPreview] %s  bone_idx:%d  loaded:%s  wrapper_scale:%s"
	print(dbg % [weapon_id, bone_idx, loaded_from.get_file() if loaded_from else "PLACEHOLDER", wrapper.scale])


func _snap_weapon_to_bone(weapon_id: String) -> void:
	if not _weapon_attachments.has(weapon_id):
		return
	var entry: Dictionary = _weapon_attachments[weapon_id]
	var wrapper: Node3D   = entry["node"]
	var bone_idx: int     = entry.get("bone_idx", -1)
	if not is_instance_valid(wrapper) or _skeleton == null:
		return
	# Get bone global transform then convert to _current_scene local space
	var bone_global: Transform3D = _skeleton.get_bone_global_pose(bone_idx)
	var skel_global: Transform3D = _skeleton.global_transform
	wrapper.global_transform     = skel_global * bone_global
	# Re-apply config offset / rotation / scale on top
	var wdata: Dictionary = _config["weapons"].get(weapon_id, {})
	var off: Array = wdata.get("offset",   [0.0, 0.0, 0.0])
	var rot: Array = wdata.get("rotation", [0.0, 0.0, 0.0])
	var scl: Array = wdata.get("scale",    [1.0, 1.0, 1.0])
	wrapper.global_transform = wrapper.global_transform.translated_local(Vector3(off[0], off[1], off[2]))
	wrapper.rotation_degrees += Vector3(rot[0], rot[1], rot[2])
	wrapper.scale = Vector3(scl[0], scl[1], scl[2])

# ── Per-frame bone tracking ───────────────────────────────────────────────────

func _process(_delta: float) -> void:
	if _skeleton == null or _weapon_attachments.is_empty():
		return
	for weapon_id: String in _weapon_attachments:
		var entry = _weapon_attachments[weapon_id]
		if not entry is Dictionary:
			continue
		var wrapper: Node3D = entry.get("node")
		var bone_idx: int   = entry.get("bone_idx", -1)
		if not is_instance_valid(wrapper) or bone_idx == -1:
			continue
		var wdata: Dictionary = _config["weapons"].get(weapon_id, {})
		var off: Array = wdata.get("offset",   [0.0, 0.0, 0.0])
		var rot: Array = wdata.get("rotation", [0.0, 0.0, 0.0])
		var scl: Array = wdata.get("scale",    [1.0, 1.0, 1.0])
		# Build world transform from bone: skeleton_global * bone_global_pose
		var bone_global: Transform3D = _skeleton.get_bone_global_pose(bone_idx)
		var base_xform: Transform3D  = _skeleton.global_transform * bone_global
		# Position: bone world pos + world-space offset (so X/Y/Z mean what you see)
		# Offset in bone-local space: bone_transform * point keeps it glued to the bone
		wrapper.global_position = base_xform * Vector3(off[0], off[1], off[2])
		# Rotation: bone rotation + user euler on top
		var bone_basis: Basis = base_xform.basis
		var user_basis: Basis = Basis.from_euler(Vector3(
			deg_to_rad(rot[0]), deg_to_rad(rot[1]), deg_to_rad(rot[2])	
		))
		wrapper.global_basis = bone_basis * user_basis
		# Scale applied last (global_basis assignment clears it)
		wrapper.scale = Vector3(scl[0], scl[1], scl[2])

# ── Viewport rotation drag ────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			# Only start rotating when the click is actually inside the 3D preview panel
			var vp_rect: Rect2 = viewport_container.get_global_rect()
			if event.pressed and vp_rect.has_point(event.global_position):
				_dragging = true
				_last_mouse = event.position
			else:
				_dragging = false
	elif event is InputEventMouseMotion and _dragging:
		var delta: Vector2 = (event as InputEventMouseMotion).position - _last_mouse
		_last_mouse = event.position
		if _current_scene:
			_current_scene.rotate_y(delta.x * 0.01)

# ── Status ────────────────────────────────────────────────────────────────────

func _set_status(msg: String) -> void:
	status_label.text = msg
