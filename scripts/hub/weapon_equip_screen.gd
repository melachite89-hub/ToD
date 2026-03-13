# weapon_equip_screen.gd — res://scripts/hub/weapon_equip_screen.gd
# Scene: res://scenes/hub/weapon_select.tscn (reuses existing RunManager path)
#
# Layout:
#   WeaponEquipScreen (Control)
#   ├── Background (TextureRect)
#   ├── TitleLabel
#   ├── UnitLabel
#   ├── WeaponGrid (GridContainer)  ← slots added at runtime
#   ├── DetailPanel
#   │   ├── DetailName
#   │   ├── DetailDesc
#   │   └── DetailLocked
#   ├── EquipButton
#   └── BackButton

extends Control

const WEAPON_ART_PATHS: Dictionary = {
	"claws":         "res://assets/ui/weapons/claws.png",
	"dagger":        "res://assets/ui/weapons/dagger.png",
	"axe":           "res://assets/ui/weapons/axe.png",
	"sword":         "res://assets/ui/weapons/sword.png",
	"shield":        "res://assets/ui/weapons/shield.png",
	"mace":          "res://assets/ui/weapons/mace.png",
	"spear":         "res://assets/ui/weapons/spear.png",
	"orb":           "res://assets/ui/weapons/orb.png",
	"staff":         "res://assets/ui/weapons/staff.png",
	"tome":          "res://assets/ui/weapons/tome.png",
	"knuckles":      "res://assets/ui/weapons/knuckles.png",
	"poison_dagger": "res://assets/ui/weapons/poison_dagger.png",
}

# Colours
const COL_LOCKED:    Color = Color(0.20, 0.20, 0.22, 1.0)
const COL_UNLOCKED:  Color = Color(0.10, 0.15, 0.28, 1.0)
const COL_EQUIPPED:  Color = Color(0.14, 0.20, 0.08, 1.0)
const COL_SELECTED:  Color = Color(0.08, 0.18, 0.35, 1.0)
const COL_SIGNATURE: Color = Color(0.22, 0.16, 0.04, 1.0)

const SLOT_SIZE := Vector2(140.0, 160.0)

@onready var title_label:   Label         = $TitleLabel
@onready var unit_label:    Label         = $UnitLabel
@onready var weapon_grid:   GridContainer = $ScrollContainer/WeaponGrid
@onready var detail_panel:  Panel         = $DetailPanel
@onready var detail_name:   Label         = $DetailPanel/DetailName
@onready var detail_desc:   Label         = $DetailPanel/DetailDesc
@onready var detail_locked: Label         = $DetailPanel/DetailLocked
@onready var equip_button:  Button        = $EquipButton
@onready var back_button:   Button        = $BackButton

var _unit:             UnitData           = null
var _selected_weapon:  WeaponData         = null
var _slot_panels:      Array[Panel]       = []
var _slot_weapons:     Array              = []   # WeaponData or null per slot

func _ready() -> void:
	equip_button.disabled = true
	equip_button.pressed.connect(_on_equip)
	back_button.pressed.connect(func(): RunManager.go_to_hub())

	if not RunState.has_active_unit():
		title_label.text = "No unit selected"
		return

	_unit = RunState.active_unit
	title_label.text = "Equip Weapon"
	unit_label.text  = _unit.display_name + "  —  " + _class_label(_unit.unit_class)

	_populate_grid()
	_clear_detail()

func _populate_grid() -> void:
	# Clear any existing children
	for child in weapon_grid.get_children():
		child.queue_free()
	_slot_panels.clear()
	_slot_weapons.clear()

	var weapons: Array = RunState.get_weapons_for_unit(_unit)

	# Sort: signature first, then alphabetical
	weapons.sort_custom(func(a: WeaponData, b: WeaponData) -> bool:
		if a.is_signature != b.is_signature:
			return a.is_signature
		return a.display_name < b.display_name
	)

	for w: WeaponData in weapons:
		var unlocked: bool = RunState.is_weapon_unlocked(_unit, w)
		var is_equipped: bool = (_unit.equipped_weapon_tag == w.weapon_tag)
		var slot: Panel = _make_slot(w, unlocked, is_equipped)
		weapon_grid.add_child(slot)
		_slot_panels.append(slot)
		_slot_weapons.append(w)

func _make_slot(w: WeaponData, unlocked: bool, is_equipped: bool) -> Panel:
	var slot: Panel = Panel.new()
	slot.custom_minimum_size = SLOT_SIZE

	# Background colour
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.set_corner_radius_all(8)
	style.set_border_width_all(2)
	if is_equipped:
		style.bg_color     = COL_EQUIPPED
		style.border_color = Color(0.5, 0.9, 0.3)
	elif w.is_signature:
		style.bg_color     = COL_SIGNATURE
		style.border_color = Color(1.0, 0.75, 0.2)
	elif unlocked:
		style.bg_color     = COL_UNLOCKED
		style.border_color = Color(0.35, 0.55, 0.9)
	else:
		style.bg_color     = COL_LOCKED
		style.border_color = Color(0.28, 0.28, 0.32)
	slot.add_theme_stylebox_override("panel", style)
	slot.set_meta("weapon_data", w)
	slot.set_meta("unlocked", unlocked)

	# Weapon image or locked icon
	var img: TextureRect = TextureRect.new()
	img.layout_mode = 0
	img.position    = Vector2(10.0, 10.0)
	img.size        = Vector2(SLOT_SIZE.x - 20.0, SLOT_SIZE.y - 50.0)
	img.stretch_mode  = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.expand_mode   = TextureRect.EXPAND_IGNORE_SIZE
	slot.add_child(img)

	if unlocked:
		var art_path: String = WEAPON_ART_PATHS.get(w.weapon_tag, "") as String
		if art_path != "" and FileAccess.file_exists(art_path):
			img.texture = load(art_path) as Texture2D
		else:
			# No art yet — draw the weapon name large in the slot
			img.queue_free()
			var name_fill: Label = Label.new()
			name_fill.layout_mode = 0
			name_fill.position    = Vector2(6.0, 14.0)
			name_fill.size        = Vector2(SLOT_SIZE.x - 12.0, SLOT_SIZE.y - 52.0)
			name_fill.text                = w.display_name
			name_fill.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			name_fill.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
			name_fill.autowrap_mode        = TextServer.AUTOWRAP_WORD
			name_fill.add_theme_font_size_override("font_size", 15)
			name_fill.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
			slot.add_child(name_fill)
	else:
		# Locked — grey question mark
		img.queue_free()
		var q: Label = Label.new()
		q.layout_mode = 0
		q.position    = Vector2(0.0, 8.0)
		q.size        = Vector2(SLOT_SIZE.x, SLOT_SIZE.y - 48.0)
		q.text                = "?"
		q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		q.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
		q.add_theme_font_size_override("font_size", 48)
		q.add_theme_color_override("font_color", Color(0.4, 0.4, 0.45))
		slot.add_child(q)

	# Weapon name label at bottom of slot
	var name_lbl: Label = Label.new()
	name_lbl.layout_mode = 0
	name_lbl.position    = Vector2(4.0, SLOT_SIZE.y - 42.0)
	name_lbl.size        = Vector2(SLOT_SIZE.x - 8.0, 20.0)
	name_lbl.text                = w.display_name if unlocked else "???"
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 12)
	name_lbl.add_theme_color_override("font_color",
		Color(1.0, 0.85, 0.3) if w.is_signature else Color(0.85, 0.85, 0.85))
	slot.add_child(name_lbl)

	# Tier / sig badge
	if unlocked:
		var badge: Label = Label.new()
		badge.layout_mode = 0
		badge.position    = Vector2(4.0, SLOT_SIZE.y - 22.0)
		badge.size        = Vector2(SLOT_SIZE.x - 8.0, 18.0)
		if is_equipped:
			badge.text = "✓ Equipped"
			badge.add_theme_color_override("font_color", Color(0.5, 1.0, 0.4))
		elif w.is_signature:
			badge.text = "★ Signature"
			badge.add_theme_color_override("font_color", Color(1.0, 0.75, 0.2))
		else:
			badge.text = "Tier %d" % w.tier
			badge.add_theme_color_override("font_color", Color(0.6, 0.7, 0.9))
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.add_theme_font_size_override("font_size", 11)
		slot.add_child(badge)

	# Click button (transparent overlay)
	var btn: Button = Button.new()
	btn.layout_mode = 0
	btn.position    = Vector2(0.0, 0.0)
	btn.size        = SLOT_SIZE
	btn.flat        = true
	btn.pressed.connect(_on_slot_pressed.bind(w, unlocked))
	slot.add_child(btn)

	return slot

# ── Slot press ────────────────────────────────────────────────────────────────

func _on_slot_pressed(w: WeaponData, unlocked: bool) -> void:
	_selected_weapon      = w
	equip_button.disabled = not unlocked or _unit.equipped_weapon_tag == w.weapon_tag

	# Update detail panel
	detail_name.text = w.display_name
	detail_desc.text = w.description
	if not unlocked:
		detail_locked.text    = "🔒  Locked — find or buy this weapon to unlock it"
		detail_locked.visible = true
	else:
		detail_locked.text    = ""
		detail_locked.visible = false

	if _unit.equipped_weapon_tag == w.weapon_tag:
		equip_button.text = "✓  Already Equipped"
	else:
		equip_button.text = "Equip  " + w.display_name

	# Highlight selected slot, reset others
	for i: int in _slot_panels.size():
		var sw: WeaponData = _slot_weapons[i] as WeaponData
		var is_sel:      bool = (sw.id == w.id)
		var is_equipped: bool = (_unit.equipped_weapon_tag == sw.weapon_tag)
		var is_unlocked: bool = RunState.is_weapon_unlocked(_unit, sw)
		var style: StyleBoxFlat = StyleBoxFlat.new()
		style.set_corner_radius_all(8)
		style.set_border_width_all(is_sel and 3 or 2)
		if is_sel:
			style.bg_color     = COL_SELECTED
			style.border_color = Color(0.6, 0.85, 1.0)
		elif is_equipped:
			style.bg_color     = COL_EQUIPPED
			style.border_color = Color(0.5, 0.9, 0.3)
		elif sw.is_signature:
			style.bg_color     = COL_SIGNATURE
			style.border_color = Color(1.0, 0.75, 0.2)
		elif is_unlocked:
			style.bg_color     = COL_UNLOCKED
			style.border_color = Color(0.35, 0.55, 0.9)
		else:
			style.bg_color     = COL_LOCKED
			style.border_color = Color(0.28, 0.28, 0.32)
		_slot_panels[i].add_theme_stylebox_override("panel", style)

# ── Equip ─────────────────────────────────────────────────────────────────────

func _on_equip() -> void:
	if _selected_weapon == null or _unit == null:
		return
	if not RunState.is_weapon_unlocked(_unit, _selected_weapon):
		return
	_unit.equipped_weapon_tag = _selected_weapon.weapon_tag
	RunState.active_unit_changed.emit()
	# Rebuild grid to update equipped state
	_populate_grid()
	equip_button.disabled = true
	equip_button.text     = "✓  Equipped"

# ── Helpers ───────────────────────────────────────────────────────────────────

func _clear_detail() -> void:
	detail_name.text      = "Select a weapon"
	detail_desc.text      = ""
	detail_locked.visible = false

func _class_label(cls: int) -> String:
	match cls:
		Enums.UnitClass.FERAL: return "Feral"
		Enums.UnitClass.BRUTE: return "Brute"
		Enums.UnitClass.MAGIC: return "Magic"
		_: return "Unknown"
