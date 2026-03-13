# barracks_screen.gd — res://scripts/hub/barracks_screen.gd

extends Control

const LAYOUT_PATH := "res://data/dev/screen_layouts/barracks_screen.json"

# Loaded at runtime so missing files degrade gracefully instead of crashing
const PORTRAIT_PATHS: Dictionary = {
	"feral": "res://assets/models/units/cavern/sprites/cavern_feral.png",
	"brute": "res://assets/models/units/cavern/sprites/cavern_brute.png",
	"magic": "res://assets/models/units/cavern/sprites/cavern_magic.png",
}
var PORTRAITS: Dictionary = {}

# Separate sprite sheet files for animation — distinct from still portraits
const ANIM_SHEET_PATHS: Dictionary = {
	"feral": "res://assets/models/units/cavern/sprites/cavern_feral_anim.png",
	"brute": "res://assets/models/units/cavern/sprites/cavern_brute_anim.png",
	"magic": "res://assets/models/units/cavern/sprites/cavern_magic_anim.png",
}

# [hframes, vframes, total_frames]
const SHEET_DATA: Dictionary = {
	"feral": [6, 6, 36],
	"brute": [6, 6, 36],
	"magic": [6, 6, 36],
}

const SLOT_W_SMALL   := 130.0
const SLOT_H_SMALL   := 175.0
const SLOT_W_BIG     := 260.0
const SLOT_H_BIG     := 340.0
const SLOT_POSITIONS: Array = [Vector2(40.0, 50.0), Vector2(185.0, 50.0), Vector2(330.0, 50.0)]
const SLOT_POS_BIG   := Vector2(510.0, 140.0)
const TWEEN_DUR      := 0.20
const ANIM_FPS       := 12.0

@onready var slots: Array[Panel] = [$Slot0, $Slot1, $Slot2]
@onready var detail_label:   Label  = $DetailPanel/DetailLabel
@onready var set_active_btn: Button = $ButtonRow/SetActiveButton
@onready var back_btn:       Button = $ButtonRow/BackButton

var _selected_index: int = -1
var _portraits:      Array[TextureRect] = []
var _anim_rects:     Array[TextureRect] = []
var _name_labels:    Array[Label]       = []
var _class_labels:   Array[Label]       = []
var _active_labels:  Array[Label]       = []
var _buttons:        Array[Button]      = []

# Animation state
var _anim_frames:    Array              = []
var _anim_index:     Array[int]         = []
var _anim_active:    Array[bool]        = []
var _anim_timer:     Timer              = null
var _anim_tex_cache: Dictionary         = {}

func _ready() -> void:
	# Load portraits at runtime — skips gracefully if files are missing
	for key in PORTRAIT_PATHS:
		var path: String = PORTRAIT_PATHS[key]
		PORTRAITS[key] = load(path) if ResourceLoader.exists(path) else null

	set_active_btn.disabled = true
	back_btn.pressed.connect(func(): RunManager.go_to_hub())
	set_active_btn.pressed.connect(_on_set_active)

	for i: int in slots.size():
		var s: Panel = slots[i]
		_portraits.append(s.get_node("Portrait") as TextureRect)
		_anim_rects.append(s.get_node("AnimRect") as TextureRect)
		_name_labels.append(s.get_node("NameLabel") as Label)
		_class_labels.append(s.get_node("ClassLabel") as Label)
		_active_labels.append(s.get_node("ActiveLabel") as Label)
		var btn: Button = s.get_node("ClickButton") as Button
		_buttons.append(btn)
		btn.pressed.connect(_on_slot_pressed.bind(i))
		_anim_frames.append([])
		_anim_index.append(0)
		_anim_active.append(false)

	_anim_timer = Timer.new()
	_anim_timer.wait_time = 1.0 / ANIM_FPS
	_anim_timer.autostart = false
	_anim_timer.timeout.connect(_on_anim_tick)
	add_child(_anim_timer)

	if RunState.roster.is_empty():
		_seed_starter_units()

	_apply_saved_layout()
	_populate_slots()
	_snap_all_to_default()

# ── Seeding ───────────────────────────────────────────────────────────────────

func _seed_starter_units() -> void:
	var feral: UnitData = UnitData.new()
	feral.id = "feral_default";  feral.display_name = "Feral Warrior"
	feral.unit_class = Enums.UnitClass.FERAL;  feral.max_hp = 80
	feral.base_draw = 5;  feral.base_energy = 5
	feral.model_key = "feral";  feral.equipped_weapon_tag = "claws"
	RunState.roster.append(feral)

	var brute: UnitData = UnitData.new()
	brute.id = "brute_default";  brute.display_name = "Brute Champion"
	brute.unit_class = Enums.UnitClass.BRUTE;  brute.max_hp = 110
	brute.base_draw = 4;  brute.base_energy = 5
	brute.model_key = "brute";  brute.equipped_weapon_tag = "shield"
	RunState.roster.append(brute)

	var mage: UnitData = UnitData.new()
	mage.id = "magic_default";  mage.display_name = "Arcane Weaver"
	mage.unit_class = Enums.UnitClass.MAGIC;  mage.max_hp = 65
	mage.base_draw = 6;  mage.base_energy = 5
	mage.model_key = "magic";  mage.equipped_weapon_tag = "orb"
	RunState.roster.append(mage)

# ── Layout ────────────────────────────────────────────────────────────────────

func _apply_saved_layout() -> void:
	if not FileAccess.file_exists(LAYOUT_PATH):
		return
	var f: FileAccess = FileAccess.open(LAYOUT_PATH, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not parsed is Dictionary:
		return
	var p: Dictionary = parsed as Dictionary
	_apply_node_layout(p, $DetailPanel as Control, "DetailPanel")
	_apply_node_layout(p, $ButtonRow   as Control, "ButtonRow")

func _apply_node_layout(parsed: Dictionary, node: Control, key: String) -> void:
	if not parsed.has(key):
		return
	var d: Dictionary = parsed[key] as Dictionary
	node.position = Vector2(float(d["x"]), float(d["y"]))
	if d.has("w") and d.has("h"):
		node.size = Vector2(float(d["w"]), float(d["h"]))

# ── Animation timer ───────────────────────────────────────────────────────────

func _on_anim_tick() -> void:
	var any_active: bool = false
	for i: int in slots.size():
		if not _anim_active[i]:
			continue
		any_active = true
		var frames: Array = _anim_frames[i] as Array
		if frames.is_empty():
			continue
		_anim_index[i] = (_anim_index[i] + 1) % frames.size()
		(_anim_rects[i] as TextureRect).texture = frames[_anim_index[i]] as AtlasTexture
	if not any_active:
		_anim_timer.stop()

func _start_anim(i: int, model_key: String, rect: TextureRect) -> void:
	var frames: Array = _build_frames(model_key)
	_anim_frames[i]  = frames
	_anim_index[i]   = 0
	_anim_active[i]  = true
	if not frames.is_empty():
		rect.texture = frames[0] as AtlasTexture
	if _anim_timer.is_stopped():
		_anim_timer.start()

func _stop_anim(i: int) -> void:
	_anim_active[i] = false
	_anim_index[i]  = 0

func _build_frames(model_key: String) -> Array:
	if _anim_tex_cache.has(model_key):
		return _anim_tex_cache[model_key] as Array
	var path: String = ANIM_SHEET_PATHS[model_key] as String
	if not ResourceLoader.exists(path):
		push_warning("Barracks: anim sheet not found: " + path)
		return []
	var tex: Texture2D = load(path) as Texture2D
	if tex == null:
		push_error("Barracks: failed to load anim sheet: " + path)
		return []
	var data: Array = SHEET_DATA[model_key] as Array
	var hf: int     = int(data[0]); var vf: int = int(data[1]); var total: int = int(data[2])
	var fw: int     = int(tex.get_width() / hf); var fh: int = int(tex.get_height() / vf)
	var frames: Array = []
	var count: int = 0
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

# ── Slot positioning ──────────────────────────────────────────────────────────

func _snap_all_to_default() -> void:
	for i: int in slots.size():
		_stop_anim(i)
		_apply_slot_rect(i, SLOT_POSITIONS[i] as Vector2, SLOT_W_SMALL, SLOT_H_SMALL)

func _animate_slots(selected: int) -> void:
	for i: int in slots.size():
		var is_sel:     bool    = (i == selected)
		var target_pos: Vector2 = SLOT_POS_BIG if is_sel else SLOT_POSITIONS[i] as Vector2
		var target_w:   float   = SLOT_W_BIG   if is_sel else SLOT_W_SMALL
		var target_h:   float   = SLOT_H_BIG   if is_sel else SLOT_H_SMALL
		var panel:      Panel   = slots[i]
		var portrait:   TextureRect = _portraits[i]
		panel.z_index = 10 if is_sel else 0

		var pad:        float = 6.0
		var portrait_h: float = target_h * 0.65

		var tw: Tween = create_tween()
		tw.set_parallel(true)
		tw.set_ease(Tween.EASE_OUT)
		tw.set_trans(Tween.TRANS_QUAD)
		tw.tween_property(panel,    "position", target_pos,                  TWEEN_DUR)
		tw.tween_property(panel,    "size",     Vector2(target_w, target_h), TWEEN_DUR)
		tw.tween_property(portrait, "position", Vector2(pad, pad),           TWEEN_DUR)
		tw.tween_property(portrait, "size",     Vector2(target_w - pad * 2.0, portrait_h - pad), TWEEN_DUR)
		tw.chain().tween_callback(_finish_slot_layout.bind(i, target_w, target_h, is_sel))

func _finish_slot_layout(i: int, sw: float, sh: float, show_anim: bool) -> void:
	var pad:        float       = 6.0
	var portrait_h: float       = sh * 0.65
	var portrait:   TextureRect = _portraits[i]
	var anim_rect:  TextureRect = _anim_rects[i]

	_name_labels[i].position  = Vector2(pad, portrait_h + 2.0)
	_name_labels[i].size      = Vector2(sw - pad * 2.0, 20.0)
	_name_labels[i].add_theme_font_size_override("font_size", 14 if show_anim else 11)
	_class_labels[i].position = Vector2(pad, portrait_h + 24.0)
	_class_labels[i].size     = Vector2(sw - pad * 2.0, 18.0)
	_class_labels[i].add_theme_font_size_override("font_size", 13 if show_anim else 10)
	_active_labels[i].position = Vector2(pad, sh - 20.0)
	_active_labels[i].size     = Vector2(sw - pad * 2.0, 18.0)
	_buttons[i].size           = Vector2(sw, sh)

	if show_anim and i < RunState.roster.size():
		var model_key: String = (RunState.roster[i] as UnitData).model_key
		anim_rect.position     = Vector2(pad, pad)
		anim_rect.size         = Vector2(sw - pad * 2.0, portrait_h - pad)
		anim_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		anim_rect.expand_mode  = TextureRect.EXPAND_IGNORE_SIZE
		portrait.visible       = false
		anim_rect.visible      = true
		_start_anim(i, model_key, anim_rect)
	else:
		anim_rect.visible  = false
		portrait.visible   = true
		_stop_anim(i)

func _apply_slot_rect(i: int, pos: Vector2, sw: float, sh: float) -> void:
	var panel:      Panel       = slots[i]
	var portrait:   TextureRect = _portraits[i]
	var anim_rect:  TextureRect = _anim_rects[i]
	var pad:        float       = 6.0
	var portrait_h: float       = sh * 0.65

	panel.position    = pos
	panel.size        = Vector2(sw, sh)
	portrait.position = Vector2(pad, pad)
	portrait.size     = Vector2(sw - pad * 2.0, portrait_h - pad)
	portrait.visible  = true
	anim_rect.visible = false

	_name_labels[i].position  = Vector2(pad, portrait_h + 2.0)
	_name_labels[i].size      = Vector2(sw - pad * 2.0, 20.0)
	_name_labels[i].add_theme_font_size_override("font_size", 11)
	_class_labels[i].position = Vector2(pad, portrait_h + 24.0)
	_class_labels[i].size     = Vector2(sw - pad * 2.0, 18.0)
	_class_labels[i].add_theme_font_size_override("font_size", 10)
	_active_labels[i].position = Vector2(pad, sh - 20.0)
	_active_labels[i].size     = Vector2(sw - pad * 2.0, 18.0)
	_buttons[i].size           = Vector2(sw, sh)

# ── Populate ──────────────────────────────────────────────────────────────────

func _populate_slots() -> void:
	for i: int in slots.size():
		var panel: Panel = slots[i]
		if i >= RunState.roster.size():
			panel.visible = false
			continue
		panel.visible = true

		var u:         UnitData = RunState.roster[i] as UnitData
		var is_active: bool     = RunState.active_unit != null and (RunState.active_unit as UnitData).id == u.id
		var is_sel:    bool     = (i == _selected_index)

		(_portraits[i] as TextureRect).texture = PORTRAITS.get(u.model_key, null) as Texture2D

		_name_labels[i].text  = u.display_name
		_name_labels[i].add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
		_class_labels[i].text = _class_label(u.unit_class)
		_class_labels[i].add_theme_color_override("font_color", Color(0.65, 0.75, 0.9))
		_active_labels[i].text    = "★ ACTIVE"
		_active_labels[i].visible = is_active
		_active_labels[i].add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))

		var style: StyleBoxFlat = StyleBoxFlat.new()
		style.set_corner_radius_all(10)
		if is_sel and is_active:
			style.bg_color = Color(0.18, 0.14, 0.03, 0.95)
			style.border_color = Color(1.0, 0.8, 0.2);  style.set_border_width_all(3)
		elif is_sel:
			style.bg_color = Color(0.07, 0.13, 0.26, 0.95)
			style.border_color = Color(0.4, 0.65, 1.0);  style.set_border_width_all(3)
		elif is_active:
			style.bg_color = Color(0.18, 0.14, 0.03, 0.88)
			style.border_color = Color(1.0, 0.8, 0.2);  style.set_border_width_all(2)
		else:
			style.bg_color = Color(0.06, 0.06, 0.09, 0.85)
			style.border_color = Color(0.28, 0.28, 0.35);  style.set_border_width_all(1)
		panel.add_theme_stylebox_override("panel", style)

# ── Callbacks ─────────────────────────────────────────────────────────────────

func _on_slot_pressed(index: int) -> void:
	if _selected_index == index:
		_selected_index = -1
		set_active_btn.disabled = true
		detail_label.text = "Select a unit to see details"
		_populate_slots()
		_snap_all_to_default()
		return

	_selected_index         = index
	set_active_btn.disabled = false
	set_active_btn.text     = "Set as Active Unit"
	var u: UnitData = RunState.roster[index] as UnitData
	detail_label.text = "%s  —  %s  |  ❤ %d HP  |  🃏 Draw %d  |  ⚡ %d Energy" % [
		u.display_name, _class_label(u.unit_class), u.max_hp,
		u.base_draw, u.base_energy,
	]
	_populate_slots()
	_animate_slots(index)

func _on_set_active() -> void:
	if _selected_index < 0 or _selected_index >= RunState.roster.size():
		return
	RunState.set_active_unit(RunState.roster[_selected_index] as UnitData)
	set_active_btn.text     = "✓  Active Unit Set"
	set_active_btn.disabled = true
	_populate_slots()

# ── Helpers ───────────────────────────────────────────────────────────────────

func _class_label(cls: int) -> String:
	match cls:
		Enums.UnitClass.FERAL: return "Feral"
		Enums.UnitClass.BRUTE: return "Brute"
		Enums.UnitClass.MAGIC: return "Magic"
		_: return "Unknown"
