# hub.gd — res://scripts/hub/hub.gd

extends Control

const ANIM_SHEET_PATHS: Dictionary = {
	"feral": "res://assets/models/units/cavern/sprites/cavern_feral_anim.png",
	"brute": "res://assets/models/units/cavern/sprites/cavern_brute_anim.png",
	"magic": "res://assets/models/units/cavern/sprites/cavern_magic_anim.png",
}
const SHEET_DATA: Dictionary = {
	"feral": [6, 6, 36],
	"brute": [6, 6, 36],
	"magic": [6, 6, 36],
}
const ANIM_FPS := 12.0

# Zone config: each entry defines the flat Button node name, the display label,
# and the Rect2 that draws the highlight outline over the building.
# Tune ZONE_RECTS in the Screen Editor or by eye — these are starting estimates.
const ZONE_CONFIG: Array = [
	{ "node": "AltarZone",    "label": "Altar"    },
	{ "node": "MerchantZone", "label": "Merchant" },
	{ "node": "BarracksZone", "label": "Barracks" },
	{ "node": "WarTableZone", "label": "War Table"},
]

@onready var unit_anim_rect:   TextureRect = $ActiveUnitPanel/AnimRect
@onready var unit_name_label:  Label       = $ActiveUnitPanel/NameLabel
@onready var unit_class_label: Label       = $ActiveUnitPanel/ClassLabel
@onready var weapon_btn:       Button      = $ActiveUnitPanel/WeaponButton
@onready var cards_btn:        Button      = $ActiveUnitPanel/CardsButton
@onready var no_unit_label:    Label       = $ActiveUnitPanel/NoUnitLabel

var _anim_frames:    Array      = []
var _anim_index:     int        = 0
var _anim_timer:     Timer      = null
var _anim_tex_cache: Dictionary = {}

# Hover state
var _hover_label:   Label      = null  # floating word that follows cursor
var _highlights:    Array      = []    # one Panel per zone (border outline)
var _active_zone:   int        = -1   # which zone is currently hovered

func _ready() -> void:
	($Background as TextureRect).stretch_mode = TextureRect.STRETCH_SCALE
	weapon_btn.pressed.connect(_on_weapon)
	cards_btn.pressed.connect(_on_cards)
	RunState.active_unit_changed.connect(_refresh_unit_bar)

	_apply_saved_layout()
	_build_hover_label()
	_build_highlights()
	_wire_zones()

	_anim_timer = Timer.new()
	_anim_timer.wait_time = 1.0 / ANIM_FPS
	_anim_timer.autostart = false
	_anim_timer.timeout.connect(_on_anim_tick)
	add_child(_anim_timer)

	_refresh_unit_bar()

# ── Screen editor layout ──────────────────────────────────────────────────────

const LAYOUT_PATH := "res://data/dev/screen_layouts/hub_screen.json"

const LAYOUT_SKIP := ["Background", "ActiveUnitPanel"]

func _apply_saved_layout() -> void:
	if not FileAccess.file_exists(LAYOUT_PATH):
		return
	var f: FileAccess = FileAccess.open(LAYOUT_PATH, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not parsed is Dictionary:
		return
	var cfg: Dictionary = parsed as Dictionary
	for node_name: String in cfg.keys():
		if node_name in LAYOUT_SKIP:
			continue
		var node: Node = find_child(node_name, true, false)
		if node is Control:
			var d:    Dictionary = cfg[node_name] as Dictionary
			var ctrl: Control    = node as Control
			ctrl.position = Vector2(float(d["x"]), float(d["y"]))
			if d.has("w") and d.has("h"):
				ctrl.size = Vector2(float(d["w"]), float(d["h"]))

# ── Hover system ──────────────────────────────────────────────────────────────

func _build_hover_label() -> void:
	_hover_label = Label.new()
	_hover_label.z_index = 100
	_hover_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_label.visible = false
	_hover_label.add_theme_font_size_override("font_size", 18)
	_hover_label.add_theme_color_override("font_color",         Color(1.0, 0.95, 0.7, 1.0))
	_hover_label.add_theme_color_override("font_shadow_color",  Color(0.0, 0.0, 0.0, 0.9))
	_hover_label.add_theme_constant_override("shadow_offset_x", 2)
	_hover_label.add_theme_constant_override("shadow_offset_y", 2)
	add_child(_hover_label)

func _build_highlights() -> void:
	pass  # Highlights removed — hover label only

func _wire_zones() -> void:
	for i: int in ZONE_CONFIG.size():
		var cfg: Dictionary = ZONE_CONFIG[i] as Dictionary
		var btn: Button = get_node(cfg["node"] as String) as Button
		if btn == null:
			continue
		btn.flat = true
		btn.mouse_entered.connect(_on_zone_enter.bind(i))
		btn.mouse_exited.connect(_on_zone_exit.bind(i))

	(get_node("AltarZone")    as Button).pressed.connect(func(): pass)
	(get_node("MerchantZone") as Button).pressed.connect(func(): pass)
	(get_node("BarracksZone") as Button).pressed.connect(func(): RunManager.go_to_barracks())
	(get_node("WarTableZone") as Button).pressed.connect(func(): RunManager.go_to_destination_select())

func _on_zone_enter(zone_idx: int) -> void:
	_active_zone = zone_idx
	_hover_label.text    = ZONE_CONFIG[zone_idx]["label"] as String
	_hover_label.visible = true

func _on_zone_exit(zone_idx: int) -> void:
	if _active_zone == zone_idx:
		_active_zone = -1
	_hover_label.visible = false

func _process(_delta: float) -> void:
	if _hover_label.visible:
		# Offset slightly up-right so it doesn't cover the cursor
		var mp: Vector2 = get_local_mouse_position()
		_hover_label.position = mp + Vector2(14.0, -28.0)

# ── Button callbacks ──────────────────────────────────────────────────────────

func _on_weapon() -> void:
	RunManager.go_to_weapon_select()

func _on_cards() -> void:
	var u: UnitData = RunState.active_unit
	if u == null:
		return
	Engine.set_meta("pending_unit",  u)
	Engine.set_meta("pending_class", _class_tag_for(u.unit_class))
	RunManager.go_to_deck_builder()

# ── Active unit panel ─────────────────────────────────────────────────────────

func _refresh_unit_bar() -> void:
	_stop_anim()
	if not RunState.has_active_unit():
		no_unit_label.visible    = true
		unit_anim_rect.visible   = false
		unit_name_label.visible  = false
		unit_class_label.visible = false
		weapon_btn.visible       = false
		cards_btn.visible        = false
		return

	no_unit_label.visible    = false
	unit_name_label.visible  = true
	unit_class_label.visible = true
	weapon_btn.visible       = true
	cards_btn.visible        = true

	var u: UnitData = RunState.active_unit
	unit_name_label.text  = u.display_name
	var weapon_str: String = u.equipped_weapon_tag if u.equipped_weapon_tag != "" else "No weapon"
	unit_class_label.text = _class_label(u.unit_class) + "  |  ⚔ " + weapon_str

	if ANIM_SHEET_PATHS.has(u.model_key):
		unit_anim_rect.visible = true
		_start_anim(u.model_key)
	else:
		unit_anim_rect.visible = false

# ── Animation ─────────────────────────────────────────────────────────────────

func _start_anim(model_key: String) -> void:
	_anim_frames = _build_frames(model_key)
	_anim_index  = 0
	if not _anim_frames.is_empty():
		unit_anim_rect.texture = _anim_frames[0] as AtlasTexture
	if _anim_timer.is_stopped():
		_anim_timer.start()

func _stop_anim() -> void:
	_anim_timer.stop()
	_anim_index            = 0
	unit_anim_rect.texture = null

func _on_anim_tick() -> void:
	if _anim_frames.is_empty():
		_anim_timer.stop()
		return
	_anim_index = (_anim_index + 1) % _anim_frames.size()
	unit_anim_rect.texture = _anim_frames[_anim_index] as AtlasTexture

func _build_frames(model_key: String) -> Array:
	if _anim_tex_cache.has(model_key):
		return _anim_tex_cache[model_key] as Array
	var path: String    = ANIM_SHEET_PATHS[model_key] as String
	var tex: Texture2D  = load(path) as Texture2D
	if tex == null:
		push_error("Hub: missing anim sheet: " + path)
		return []
	var data: Array  = SHEET_DATA[model_key] as Array
	var hf: int      = int(data[0]); var vf: int = int(data[1]); var total: int = int(data[2])
	var fw: int      = int(tex.get_width() / hf);  var fh: int = int(tex.get_height() / vf)
	var frames: Array = []
	var count: int   = 0
	for row: int in vf:
		for col: int in hf:
			if count >= total: break
			var at: AtlasTexture = AtlasTexture.new()
			at.atlas  = tex
			at.region = Rect2(col * fw, row * fh, fw, fh)
			frames.append(at)
			count += 1
	_anim_tex_cache[model_key] = frames
	return frames

func _class_label(cls: int) -> String:
	match cls:
		Enums.UnitClass.FERAL: return "Feral"
		Enums.UnitClass.BRUTE: return "Brute"
		Enums.UnitClass.MAGIC: return "Magic"
		_: return "Unknown"

func _class_tag_for(cls: int) -> String:
	match cls:
		Enums.UnitClass.FERAL: return "feral"
		Enums.UnitClass.BRUTE: return "brute"
		Enums.UnitClass.MAGIC: return "magic"
		_: return "feral"
