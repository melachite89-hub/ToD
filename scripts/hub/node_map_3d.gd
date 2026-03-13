# node_map_3d.gd
# res://scripts/hub/node_map_3d.gd
# Attach to: NodeMap3D (Node3D root) — res://scenes/hub/node_map.tscn

extends Node3D

# ── Paths ─────────────────────────────────────────────────────────────────────
const BG_KINGDOM := "res://assets/ui/node backgrounds/node_map_kingdom.png"
const BG_WORLD   := "res://assets/ui/node backgrounds/node_map_world.png"

const NODE_IMAGES := {
	"pass":     "res://assets/ui/node backgrounds/mountain_pass_node.png",
	"crypt":    "res://assets/ui/node backgrounds/crypt_node.png",
	"dungeon":  "res://assets/ui/node backgrounds/dungeon_node.png",
	"farmland": "res://assets/ui/node backgrounds/kingdom_farmlands_node.png",
	"city":     "res://assets/ui/node backgrounds/kingdom_city_node.png",
	"castle":   "res://assets/ui/node backgrounds/kindgom_sanctum_node.png",
}

const NODE_FLAVOUR := {
	"pass":
		"A treacherous mountain pass. The wind howls through narrow ravines, carrying whispers of what came before you.",
	"crypt":
		"An ancient abandoned crypt. An evil aura emanates from within — the dead do not rest easy here.",
	"dungeon":
		"The entrance to a forgotten dungeon. Torchlight flickers in the deep, and something watches from the dark.",
	"farmland":
		"Kingdom farmlands stretch across the valley. Harmless peasants and scattered militia — easy enough to dispatch.",
	"city":
		"A fortified city district, heavily garrisoned. The kingdom's banners fly proudly — they won't fall without a fight.",
	"castle":
		"The stronghold looms against the horizon. Ancient walls, elite guards. The commander awaits inside.",
}

const NONFACTION_POOL := ["pass", "crypt", "dungeon"]

# ── Layout ────────────────────────────────────────────────────────────────────
const STAGE_GAP_X  := 210.0
const BRANCH_GAP_Y := 155.0
const CARD_W       := 150.0
const CARD_H       := 200.0
const ART_H        := 110.0
const START_X      := 190.0
const MAP_Y        := 0.5

# ── Scene refs ────────────────────────────────────────────────────────────────
@onready var bg_rect:    TextureRect = $Background/BgRect
@onready var header_lbl: Label       = $UI/Header
@onready var map_layer:  Control     = $UI/MapLayer

# ── State ─────────────────────────────────────────────────────────────────────
var _node_buttons:    Array   = []
var _unit_marker:     Control = null
var _stage_positions: Array   = []

# ── Ready ─────────────────────────────────────────────────────────────────────
func _ready() -> void:
	_set_background()
	_update_header()
	_build_map()
	_place_unit_marker()

# ── Background — fixed per run type ──────────────────────────────────────────
func _set_background() -> void:
	var is_explore: bool = RunState.destination_id == "explore"
	var path: String = BG_WORLD if is_explore else BG_KINGDOM
	if ResourceLoader.exists(path):
		bg_rect.texture = load(path)

# ── Header ────────────────────────────────────────────────────────────────────
func _update_header() -> void:
	header_lbl.text = "%s  —  HP: %d / %d" % [
		RunState.destination_name,
		RunState.unit.current_hp,
		RunState.unit.max_hp,
	]

# ── Node key ──────────────────────────────────────────────────────────────────
func _node_key(nd: Dictionary, stage_idx: int, opt_idx: int) -> String:
	if nd.get("is_faction", false):
		match nd.get("faction_tier", 1):
			1: return "farmland"
			2: return "city"
			_: return "castle"
	return NONFACTION_POOL[(stage_idx * 3 + opt_idx) % NONFACTION_POOL.size()]

# ── Map building ───────────────────────────────────────────────────────────────
func _build_map() -> void:
	for child in map_layer.get_children():
		child.queue_free()
	_node_buttons.clear()
	_stage_positions.clear()

	var stages:   Array = RunState.map_stages
	var current:  int   = RunState.current_stage_index
	var screen_h: float = get_viewport().get_visible_rect().size.y
	var centre_y: float = screen_h * MAP_Y

	for stage_idx in range(stages.size()):
		var options: Array = stages[stage_idx]["options"]
		var count:   int   = options.size()
		var sx:      float = START_X + stage_idx * STAGE_GAP_X
		var positions: Array = []
		for opt_idx in range(count):
			var y_off: float = 0.0
			if count > 1:
				y_off = -BRANCH_GAP_Y * (count - 1) * 0.5 + opt_idx * BRANCH_GAP_Y
			positions.append(Vector2(sx, centre_y + y_off))
		_stage_positions.append(positions)

	# Connector lines
	var lines := Control.new()
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_layer.add_child(lines)
	var cap_stages = stages; var cap_current = current
	lines.draw.connect(func(): _draw_lines(lines, cap_stages, cap_current))
	lines.queue_redraw()

	# Cards
	for stage_idx in range(stages.size()):
		if stage_idx > current:
			continue
		var stage:      Dictionary = stages[stage_idx]
		var options:    Array      = stage["options"]
		var chosen_idx: int        = stage.get("chosen_index", -1)
		var is_past:    bool       = stage_idx < current
		var is_current: bool       = stage_idx == current

		for opt_idx in range(options.size()):
			var nd:        Dictionary = options[opt_idx]
			var pos:       Vector2    = _stage_positions[stage_idx][opt_idx]
			var rejected:  bool       = is_past and chosen_idx != opt_idx
			var completed: bool       = nd.get("completed", false)
			var clickable: bool       = is_current and chosen_idx == -1
			var key:       String     = _node_key(nd, stage_idx, opt_idx)
			nd["node_key"] = key   # store so NodeRun can read the environment type
			_place_node_card(nd, stage_idx, opt_idx, pos, key, clickable, completed, rejected)

# ── Lines ─────────────────────────────────────────────────────────────────────
func _draw_lines(ctrl: Control, stages: Array, current: int) -> void:
	for stage_idx in range(min(_stage_positions.size() - 1, current)):
		for fp: Vector2 in _stage_positions[stage_idx]:
			for tp: Vector2 in _stage_positions[stage_idx + 1]:
				ctrl.draw_line(
					fp + Vector2(CARD_W * 0.5, CARD_H * 0.5),
					tp + Vector2(0.0, CARD_H * 0.5),
					Color(0.8, 0.65, 0.3, 0.7), 2.5)

# ── Node card ─────────────────────────────────────────────────────────────────
func _place_node_card(nd: Dictionary, stage_idx: int, opt_idx: int,
		pos: Vector2, key: String, clickable: bool, completed: bool, rejected: bool) -> void:

	var border_col := Color(0.72, 0.58, 0.28)
	if rejected:    border_col = Color(0.28, 0.28, 0.28)
	elif completed: border_col = Color(0.35, 0.82, 0.4)

	var panel := PanelContainer.new()
	panel.position = pos - Vector2(CARD_W * 0.5, CARD_H * 0.5)
	panel.custom_minimum_size = Vector2(CARD_W, CARD_H)

	var sbox := StyleBoxFlat.new()
	sbox.bg_color = Color(0.10, 0.08, 0.05, 0.92)
	sbox.border_color = border_col
	sbox.set_border_width_all(2)
	sbox.set_corner_radius_all(5)
	panel.add_theme_stylebox_override("panel", sbox)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", 0)
	panel.add_child(vbox)

	# Node image
	var art := TextureRect.new()
	art.custom_minimum_size = Vector2(CARD_W - 4, ART_H)
	art.expand_mode  = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.clip_contents = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var img_path: String = NODE_IMAGES.get(key, "")
	if img_path != "" and ResourceLoader.exists(img_path):
		art.texture = load(img_path)
	if rejected:   art.modulate = Color(0.45, 0.45, 0.45)
	elif completed: art.modulate = Color(0.7, 1.0, 0.7)
	vbox.add_child(art)

	# Divider
	var sep := HSeparator.new()
	sep.add_theme_color_override("color", border_col)
	sep.add_theme_constant_override("separation", 1)
	vbox.add_child(sep)

	# Flavour text
	var lbl := Label.new()
	lbl.text = NODE_FLAVOUR.get(key, "The path ahead is uncertain.")
	lbl.add_theme_font_size_override("font_size", 9)
	lbl.add_theme_color_override("font_color",
		Color(0.45, 0.45, 0.38) if rejected else Color(0.88, 0.82, 0.68))
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lbl.add_theme_constant_override("line_spacing", 1)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(lbl)

	# Clickable hover overlay
	if clickable:
		var btn := Button.new()
		btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		btn.flat = true
		btn.focus_mode = Control.FOCUS_NONE
		var trans := StyleBoxFlat.new()
		trans.bg_color = Color(0, 0, 0, 0)
		var hov := StyleBoxFlat.new()
		hov.bg_color = Color(1.0, 0.85, 0.3, 0.12)
		hov.border_color = Color(1.0, 0.85, 0.3, 0.85)
		hov.set_border_width_all(2)
		hov.set_corner_radius_all(5)
		btn.add_theme_stylebox_override("normal",  trans)
		btn.add_theme_stylebox_override("hover",   hov)
		btn.add_theme_stylebox_override("pressed", hov)
		var s := stage_idx; var o := opt_idx; var n := nd
		btn.pressed.connect(func(): _on_node_clicked(s, o, n))
		panel.add_child(btn)
	else:
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	if rejected:
		panel.modulate = Color(0.6, 0.6, 0.6, 0.7)

	map_layer.add_child(panel)
	_node_buttons.append({"panel": panel, "stage": stage_idx, "opt": opt_idx})

# ── Unit marker ───────────────────────────────────────────────────────────────
func _place_unit_marker() -> void:
	var current:  int   = RunState.current_stage_index
	var screen_h: float = get_viewport().get_visible_rect().size.y
	var pos: Vector2

	if _stage_positions.is_empty():
		pos = Vector2(START_X - STAGE_GAP_X, screen_h * MAP_Y)
	elif current == 0:
		pos = _stage_positions[0][0] - Vector2(STAGE_GAP_X * 0.7, 0)
	elif current - 1 < _stage_positions.size():
		var prev_stage:  Dictionary = RunState.map_stages[current - 1]
		var prev_chosen: int        = max(prev_stage.get("chosen_index", 0), 0)
		var prev_list:   Array      = _stage_positions[current - 1]
		pos = prev_list[clamp(prev_chosen, 0, prev_list.size() - 1)]
	else:
		pos = Vector2(START_X - STAGE_GAP_X, screen_h * MAP_Y)

	if _unit_marker and is_instance_valid(_unit_marker):
		_unit_marker.queue_free()

	# Gold star marker — simple and readable on parchment
	_unit_marker = Control.new()
	_unit_marker.position = pos - Vector2(20, 20)
	_unit_marker.custom_minimum_size = Vector2(40, 40)
	_unit_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_layer.add_child(_unit_marker)
	_unit_marker.draw.connect(func():
		_unit_marker.draw_circle(Vector2(20, 20), 16, Color(0.15, 0.1, 0.0, 0.85))
		_unit_marker.draw_arc(Vector2(20, 20), 16, 0, TAU, 48, Color(0.95, 0.78, 0.2), 2.5)
		_unit_marker.draw_string(ThemeDB.fallback_font,
			Vector2(6, 25), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0.95, 0.78, 0.2))
	)
	_unit_marker.queue_redraw()

# ── Node click ────────────────────────────────────────────────────────────────
func _on_node_clicked(stage_idx: int, opt_idx: int, nd: Dictionary) -> void:
	RunState.choose_option(opt_idx)
	for item: Dictionary in _node_buttons:
		(item["panel"] as PanelContainer).mouse_filter = Control.MOUSE_FILTER_IGNORE

	var target: Vector2 = _stage_positions[stage_idx][opt_idx]
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_unit_marker, "position", target - Vector2(20, 20), 0.5)
	tween.tween_callback(func():
		await get_tree().create_timer(0.2).timeout
		RunManager.start_node_run(nd)
	)

func _enter_node(nd: Dictionary) -> void:
	RunManager.start_node_run(nd)
