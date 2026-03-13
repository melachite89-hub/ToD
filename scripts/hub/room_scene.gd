# room_scene.gd
# Node3D root — res://scenes/hub/room_scene.tscn
# Handles non-combat rooms: CHEST, CAMPFIRE, EVENT (merchant stub)
#
# Flow:
#   1. Load 3D room environment from matching room config JSON
#   2. Walk unit in from left → idle → walk to prop
#   3. Show UI overlay for interaction
#   4. Unit walks off screen right → NodeRun callback → next room
#
# Lives in: res://scripts/hub/room_scene.gd

extends Node3D

# ── Dirs & maps ───────────────────────────────────────────────────────────────
const ROOM_CONFIG_DIR := "res://data/dev/room_configs/"
const UNIT_CONFIG_DIR := "res://data/dev/unit_configs/"

const NODE_KEY_PREFIX := {
	"pass":     "mountain_pass_",
	"crypt":    "crypt_",
	"dungeon":  "dungeon_",
	"farmland": "farmland_",
	"city":     "city_",
	"castle":   "castle_",
}

# ── Chest loot rarity weights by stage tier ───────────────────────────────────
# stage_tier 0 = stages 0-2 (early), 1 = stages 3-4 (mid), 2 = stages 5+ (late)
# Weights: [common, uncommon, rare, legendary]
const CARD_WEIGHTS := [
	[65, 28, 6, 1],
	[40, 42, 15, 3],
	[20, 40, 30, 10],
]
# Weights: [tier1, tier2]
const WEAPON_WEIGHTS := [
	[85, 15],
	[55, 45],
	[25, 75],
]

# ── Positions ─────────────────────────────────────────────────────────────────
const CAM_POSITION:   Vector3 = Vector3(0.0,  4.5, 8.0)   # fallback only
const CAM_ROT_DEG:    Vector3 = Vector3(-28.0, 0.0, 0.0)  # fallback only
const UNIT_ENTRY_POS: Vector3 = Vector3(-6.5,  0.0, 0.0)
const UNIT_IDLE_POS:  Vector3 = Vector3(-1.6,  0.0, 0.0)
const PROP_POS:       Vector3 = Vector3( 0.3,  0.0, 0.0)
const UNIT_EXIT_POS:  Vector3 = Vector3( 6.5,  0.0, 0.0)

# ── Runtime state ─────────────────────────────────────────────────────────────
var _room_type:   int               = -1
var _unit_model:  Node3D            = null
var _unit_anim:   AnimationPlayer   = null
var _unit_config: CombatModelConfig = null
var _ui_layer:    CanvasLayer       = null
var _unit_floor_y:  float   = 0.0              # read from room JSON
var _unit_idle_pos: Vector3 = Vector3(-1.6, 0.0, 0.0)   # from room JSON
var _prop_pos_3d:   Vector3 = Vector3( 0.3, 0.0, 0.0)   # from room JSON

# ── Ready ─────────────────────────────────────────────────────────────────────
func _ready() -> void:
	_room_type = Engine.get_meta("pending_room_type", NodeRun.RoomType.CHEST)
	_load_room_environment()   # sets up camera + props from JSON
	_load_unit_model()

# ── Camera & lighting ─────────────────────────────────────────────────────────
func _setup_camera(pos: Vector3, rot: Vector3) -> void:
	var cam := Camera3D.new()
	cam.position         = pos
	cam.rotation_degrees = rot
	cam.current          = true
	add_child(cam)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45.0, -30.0, 0.0)
	light.light_energy     = 1.2
	add_child(light)
	var ambient := WorldEnvironment.new()
	var env     := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color  = Color(0.25, 0.20, 0.30)
	env.ambient_light_energy = 0.6
	ambient.environment      = env
	add_child(ambient)

# ── Room environment ──────────────────────────────────────────────────────────
func _load_room_environment() -> void:
	var node_key: String = NodeRun.get_node_key()
	var prefix: String   = NODE_KEY_PREFIX.get(node_key, node_key + "_")
	var matches: Array   = []
	var dir := DirAccess.open(ROOM_CONFIG_DIR)
	if dir:
		dir.list_dir_begin()
		var fname := dir.get_next()
		while fname != "":
			if fname.ends_with(".json") and fname.begins_with(prefix):
				matches.append(ROOM_CONFIG_DIR + fname)
			fname = dir.get_next()
		dir.list_dir_end()
	if matches.is_empty():
		_setup_camera(CAM_POSITION, CAM_ROT_DEG)
		_build_fallback_room()
		return
	var chosen: String = matches[randi() % matches.size()]
	var f := FileAccess.open(chosen, FileAccess.READ)
	if not f:
		_setup_camera(CAM_POSITION, CAM_ROT_DEG)
		_build_fallback_room()
		return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if not data is Dictionary:
		_setup_camera(CAM_POSITION, CAM_ROT_DEG)
		_build_fallback_room()
		return
	var cp: Array = data.get("camera_pos", [CAM_POSITION.x, CAM_POSITION.y, CAM_POSITION.z])
	var cr: Array = data.get("camera_rot", [CAM_ROT_DEG.x,  CAM_ROT_DEG.y,  CAM_ROT_DEG.z])
	_unit_floor_y = float(data.get("unit_floor_y", 0.0))
	var uip: Array = data.get("unit_idle_pos", [-1.6, 0.0])
	var ppa: Array = data.get("prop_pos",      [ 0.3, 0.0])
	_unit_idle_pos = Vector3(uip[0], _unit_floor_y, uip[1])
	_prop_pos_3d   = Vector3(ppa[0], _unit_floor_y, ppa[1])
	_setup_camera(Vector3(cp[0], cp[1], cp[2]), Vector3(cr[0], cr[1], cr[2]))
	_spawn_props_from_data(data)

func _spawn_props_from_data(data: Dictionary) -> void:
	var props_root := Node3D.new()
	add_child(props_root)
	for pd in data.get("props", []):
		var model_path: String = pd.get("path", "")
		if model_path.is_empty() or not ResourceLoader.exists(model_path):
			continue
		var packed: PackedScene = load(model_path)
		if packed == null:
			continue
		var node := packed.instantiate() as Node3D
		var pa: Array = pd.get("pos",   [0.0, 0.0, 0.0])
		var ra: Array = pd.get("rot",   [0.0, 0.0, 0.0])
		var sa: Array = pd.get("scale", [1.0, 1.0, 1.0])
		node.position         = Vector3(pa[0], pa[1], pa[2])
		node.rotation_degrees = Vector3(ra[0], ra[1], ra[2])
		node.scale            = Vector3(sa[0], sa[1], sa[2])
		props_root.add_child(node)

func _build_fallback_room() -> void:
	var ground  := MeshInstance3D.new()
	var mesh    := PlaneMesh.new()
	mesh.size   = Vector2(14.0, 10.0)
	ground.mesh = mesh
	var mat     := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14, 0.11, 0.10)
	mat.roughness    = 0.9
	ground.material_override = mat
	add_child(ground)

# ── Unit loading & walk-in ────────────────────────────────────────────────────
func _load_unit_model() -> void:
	var unit: UnitData = RunState.unit
	_unit_config = _load_config_from_json(unit.model_key)

	# Try paths in priority order — first hit wins
	var candidates: Array[String] = []
	if _unit_config and _unit_config.model_path != "":
		candidates.append(_unit_config.model_path)
	candidates.append("res://assets/models/units/%s.glb"  % unit.model_key)
	candidates.append("res://assets/models/units/%s.tscn" % unit.model_key)

	var model_path: String = ""
	for candidate in candidates:
		if ResourceLoader.exists(candidate):
			model_path = candidate
			break

	if model_path.is_empty():
		push_error("[room_scene] Unit model not found. Tried: %s" % ", ".join(candidates))
		_on_unit_at_prop()
		return
	var packed: PackedScene = load(model_path)
	if packed == null:
		push_error("[room_scene] Failed to load PackedScene: %s" % model_path)
		_on_unit_at_prop()
		return
	_unit_model          = packed.instantiate() as Node3D
	_unit_model.position = Vector3(UNIT_ENTRY_POS.x, _unit_floor_y, UNIT_ENTRY_POS.z)
	add_child(_unit_model)
	_unit_anim = _find_anim_player(_unit_model)
	_play_walk()
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_unit_model, "position", Vector3(_unit_idle_pos.x, _unit_floor_y, _unit_idle_pos.z), 1.1)
	tween.tween_callback(_on_unit_at_idle)

func _on_unit_at_idle() -> void:
	_play_idle()
	await get_tree().create_timer(0.35).timeout
	_play_walk()
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_unit_model, "position", Vector3(_prop_pos_3d.x, _unit_floor_y, _prop_pos_3d.z), 0.65)
	tween.tween_callback(_on_unit_at_prop)

func _on_unit_at_prop() -> void:
	_play_idle()
	_build_ui()

func _walk_unit_out_then(callback: Callable) -> void:
	if _unit_model == null:
		callback.call()
		return
	_play_walk()
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_unit_model, "position", Vector3(UNIT_EXIT_POS.x, _unit_floor_y, UNIT_EXIT_POS.z), 1.0)
	tween.tween_callback(callback)

# ── UI router ─────────────────────────────────────────────────────────────────
func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	add_child(_ui_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_layer.add_child(root)
	match _room_type:
		NodeRun.RoomType.CHEST:    _build_chest_ui(root)
		NodeRun.RoomType.EVENT:    _build_merchant_ui(root)
		NodeRun.RoomType.MERCHANT: _build_merchant_ui(root)
		NodeRun.RoomType.CAMPFIRE: _build_campfire_ui(root)

# ─────────────────────────────────────────────────────────────────────────────
# CHEST — RNG 2 items from card + weapon pools, stage-weighted
# ─────────────────────────────────────────────────────────────────────────────
func _get_stage_tier() -> int:
	var s: int = RunState.current_stage_index
	if s <= 2: return 0
	if s <= 4: return 1
	return 2

func _roll_chest_items() -> Array:
	var tier: int  = _get_stage_tier()
	var items: Array = []
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for _i in 2:
		if rng.randf() < 0.60:
			var card = _roll_card(tier, rng)
			if card:
				items.append(card)
		else:
			var weapon = _roll_weapon(tier, rng)
			if weapon:
				items.append(weapon)
	return items

func _roll_card(tier: int, rng: RandomNumberGenerator) -> CardData:
	var weights: Array  = CARD_WEIGHTS[tier]
	var rarities: Array = ["common", "uncommon", "rare", "legendary"]
	var rarity: String  = rarities[_weighted_roll(weights, rng)]
	var ctag: String    = _class_tag()
	var wtag: String    = RunState.unit.equipped_weapon_tag
	var pool: Array     = []
	for pid in [ctag, wtag, "global"]:
		for card in CardLibrary.get_pool(pid):
			if card.rarity == rarity:
				pool.append(card)
	if pool.is_empty():
		for pid in [ctag, wtag, "global"]:
			for card in CardLibrary.get_pool(pid):
				if card.rarity == "common":
					pool.append(card)
	if pool.is_empty():
		return null
	return pool[rng.randi() % pool.size()]

func _roll_weapon(tier: int, rng: RandomNumberGenerator) -> WeaponData:
	var weights: Array   = WEAPON_WEIGHTS[tier]
	var weapon_tier: int = _weighted_roll(weights, rng) + 1
	var ctag: String     = _class_tag()
	var pool: Array      = []
	for w: WeaponData in WeaponLibrary._weapons.values():
		if w.tier == weapon_tier and ctag in w.get_meta("allowed_classes", []) \
				and not w.is_signature:
			pool.append(w)
	if pool.is_empty():
		return null
	return pool[rng.randi() % pool.size()]

func _weighted_roll(weights: Array, rng: RandomNumberGenerator) -> int:
	var total: int = 0
	for w in weights:
		total += w
	var roll: int = rng.randi_range(0, total - 1)
	var acc:  int = 0
	for i in weights.size():
		acc += weights[i]
		if roll < acc:
			return i
	return weights.size() - 1

func _build_chest_ui(root: Control) -> void:
	var items: Array = _roll_chest_items()
	var panel := _make_panel(root, 0.08, 0.92, 0.56, 0.97, Color(0.72, 0.58, 0.28))
	var vbox  := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var header := Label.new()
	header.text = "✦  Chest Opened  ✦"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 17)
	header.add_theme_color_override("font_color", Color(0.95, 0.82, 0.50))
	vbox.add_child(header)

	if items.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "The chest was empty..."
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_color_override("font_color", Color(0.55, 0.55, 0.55))
		vbox.add_child(empty_lbl)
	else:
		var grid := HBoxContainer.new()
		grid.alignment = BoxContainer.ALIGNMENT_CENTER
		grid.add_theme_constant_override("separation", 24)
		vbox.add_child(grid)
		for item in items:
			if item is CardData:
				grid.add_child(_make_card_display(item as CardData))
			elif item is WeaponData:
				grid.add_child(_make_weapon_display(item as WeaponData))

	var take_btn := Button.new()
	take_btn.text = "Take Items & Continue"
	take_btn.custom_minimum_size = Vector2(220, 38)
	take_btn.pressed.connect(func(): _finish_chest(items))
	vbox.add_child(take_btn)

func _make_card_display(card: CardData) -> PanelContainer:
	var col   := _rarity_color(card.rarity)
	var panel := _make_item_panel(col)
	var vbox  := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	panel.add_child(vbox)
	_add_lbl(vbox, "📜  Card",        11, Color(0.60, 0.60, 0.70), true)
	_add_lbl(vbox, card.rarity.capitalize(), 11, col, true)
	_add_lbl(vbox, card.dname,        15, col, true)
	_add_lbl(vbox, "%d Energy" % card.cost, 12, Color(1.0, 0.85, 0.30), true)
	vbox.add_child(HSeparator.new())
	var desc := Label.new()
	desc.text          = card.description
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 11)
	desc.add_theme_color_override("font_color", Color(0.80, 0.80, 0.80))
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(desc)
	return panel

func _make_weapon_display(weapon: WeaponData) -> PanelContainer:
	var col   := Color(0.88, 0.88, 0.88) if weapon.tier == 1 else Color(0.30, 0.85, 0.45)
	var panel := _make_item_panel(col)
	var vbox  := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	panel.add_child(vbox)
	_add_lbl(vbox, "⚔  Weapon",           11, Color(0.60, 0.60, 0.70), true)
	_add_lbl(vbox, "Tier %d" % weapon.tier, 11, col, true)
	_add_lbl(vbox, weapon.display_name,    15, col, true)
	vbox.add_child(HSeparator.new())
	var desc := Label.new()
	desc.text          = weapon.description
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 11)
	desc.add_theme_color_override("font_color", Color(0.80, 0.80, 0.80))
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(desc)
	_add_lbl(vbox, "Crit %.0f%%  ×%.1f" % [weapon.crit_chance * 100, weapon.crit_multiplier],
			11, Color(0.65, 0.65, 0.65), true)
	return panel

func _make_item_panel(border_col: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(170, 200)
	var sty := StyleBoxFlat.new()
	sty.bg_color     = Color(0.08, 0.08, 0.14)
	sty.border_color = border_col
	sty.set_border_width_all(2)
	sty.set_corner_radius_all(5)
	sty.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sty)
	return panel

func _finish_chest(items: Array) -> void:
	for item in items:
		if item is CardData:
			RunState.add_card(item as CardData)
		elif item is WeaponData:
			RunState.unlock_weapon_for_unit(RunState.unit.id, (item as WeaponData).id)
	if _ui_layer:
		_ui_layer.queue_free()
		_ui_layer = null
	_walk_unit_out_then(func(): NodeRun.on_card_loot_done(null))

# ─────────────────────────────────────────────────────────────────────────────
# CAMPFIRE
# ─────────────────────────────────────────────────────────────────────────────
func _build_campfire_ui(root: Control) -> void:
	var heal_amount := int(RunState.unit.max_hp * 0.30)
	RunState.unit.heal(heal_amount)
	var panel := _make_panel(root, 0.25, 0.75, 0.60, 0.92, Color(0.90, 0.55, 0.15))
	var vbox  := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	_add_lbl(vbox, "🔥  Campfire Rest",  18, Color(1.0, 0.72, 0.20), true)
	_add_lbl(vbox, "Healed %d HP  (%d / %d)" % [heal_amount, RunState.unit.current_hp, RunState.unit.max_hp],
			14, Color(0.55, 0.92, 0.55), true)
	var btn := Button.new()
	btn.text = "Continue"
	btn.custom_minimum_size = Vector2(150, 36)
	btn.pressed.connect(_finish_campfire)
	vbox.add_child(btn)

func _finish_campfire() -> void:
	if _ui_layer:
		_ui_layer.queue_free()
		_ui_layer = null
	_walk_unit_out_then(func(): NodeRun.on_rest_done(""))

# ─────────────────────────────────────────────────────────────────────────────
# MERCHANT STUB
# ─────────────────────────────────────────────────────────────────────────────
func _build_merchant_ui(root: Control) -> void:
	var panel := _make_panel(root, 0.22, 0.78, 0.55, 0.90, Color(0.55, 0.80, 0.90))
	var vbox  := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)
	_add_lbl(vbox, "🛒  Travelling Merchant", 18, Color(0.85, 0.90, 0.95), true)
	_add_lbl(vbox, "Gold: %d" % RunState.gold, 13, Color(1.0, 0.85, 0.30), true)
	_add_lbl(vbox, "[Merchant wares coming soon]", 12, Color(0.50, 0.50, 0.50), true)
	var btn := Button.new()
	btn.text = "Leave"
	btn.custom_minimum_size = Vector2(130, 36)
	btn.pressed.connect(_finish_merchant)
	vbox.add_child(btn)

func _finish_merchant() -> void:
	if _ui_layer:
		_ui_layer.queue_free()
		_ui_layer = null
	_walk_unit_out_then(func(): NodeRun.on_card_loot_done(null))

# ─────────────────────────────────────────────────────────────────────────────
# UI helpers
# ─────────────────────────────────────────────────────────────────────────────
func _make_panel(root: Control, al: float, ar: float, at: float, ab: float,
		border_col: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.set_anchor(SIDE_LEFT,   al); panel.set_anchor(SIDE_RIGHT,  ar)
	panel.set_anchor(SIDE_TOP,    at); panel.set_anchor(SIDE_BOTTOM, ab)
	var sty := StyleBoxFlat.new()
	sty.bg_color     = Color(0.04, 0.03, 0.02, 0.93)
	sty.border_color = border_col
	sty.set_border_width_all(2)
	sty.set_corner_radius_all(6)
	sty.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sty)
	root.add_child(panel)
	return panel

func _add_lbl(parent: Control, text: String, size: int, col: Color, center: bool) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", col)
	if center:
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(lbl)

func _rarity_color(rarity: String) -> Color:
	match rarity:
		"common":    return Color(0.88, 0.88, 0.88)
		"uncommon":  return Color(0.30, 0.85, 0.45)
		"rare":      return Color(1.00, 0.78, 0.20)
		"legendary": return Color(0.90, 0.45, 1.00)
		_:           return Color(0.60, 0.60, 0.60)

func _class_tag() -> String:
	match RunState.unit.unit_class:
		Enums.UnitClass.FERAL:        return "feral"
		Enums.UnitClass.BRUTE:        return "brute"
		Enums.UnitClass.MAGIC:        return "magic"
		Enums.UnitClass.BERSERKER:    return "feral"
		Enums.UnitClass.HEXBLADE:     return "feral"
		Enums.UnitClass.SAVAGE:       return "brute"
		Enums.UnitClass.SPELLBREAKER: return "brute"
		Enums.UnitClass.SPELLBLADE:   return "magic"
		Enums.UnitClass.BATTLEMAGE:   return "magic"
		_: return "feral"

# ─────────────────────────────────────────────────────────────────────────────
# Animation helpers
# ─────────────────────────────────────────────────────────────────────────────
func _play_idle() -> void:
	if _unit_anim == null or _unit_config == null:
		return
	var idle := _unit_config.pick_idle()
	if idle.is_empty() or not _unit_anim.has_animation(idle):
		return
	if _unit_anim.animation_finished.is_connected(_on_idle_loop.bind(_unit_anim)):
		_unit_anim.animation_finished.disconnect(_on_idle_loop.bind(_unit_anim))
	_unit_anim.play(idle)
	_unit_anim.animation_finished.connect(_on_idle_loop.bind(_unit_anim), CONNECT_ONE_SHOT)

func _play_walk() -> void:
	if _unit_anim == null or _unit_config == null:
		return
	var walk := _unit_config.pick_walk()
	if walk.is_empty() or not _unit_anim.has_animation(walk):
		return
	if _unit_anim.animation_finished.is_connected(_on_idle_loop.bind(_unit_anim)):
		_unit_anim.animation_finished.disconnect(_on_idle_loop.bind(_unit_anim))
	_unit_anim.play(walk)

func _on_idle_loop(finished_name: String, player: AnimationPlayer) -> void:
	if player and is_instance_valid(player):
		player.play(finished_name)
		player.animation_finished.connect(_on_idle_loop.bind(player), CONNECT_ONE_SHOT)

func _find_anim_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child in root.get_children():
		var r := _find_anim_player(child)
		if r:
			return r
	return null

# ─────────────────────────────────────────────────────────────────────────────
# Config loader
# ─────────────────────────────────────────────────────────────────────────────
func _load_config_from_json(model_key: String) -> CombatModelConfig:
	var path := UNIT_CONFIG_DIR + model_key + ".json"
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if not data is Dictionary:
		return null
	var cfg   := CombatModelConfig.new()
	cfg.model_path = data.get("model_path", "")   # written by unit editor on save
	var anims: Dictionary = data.get("animations", {})
	cfg.anims_idle   = _to_str_array(anims.get("idle",    []))
	cfg.anims_walk   = _to_str_array(anims.get("walk",    []))
	cfg.anims_attack = _to_str_array(anims.get("attack",  []))
	cfg.anims_hurt   = _to_str_array(anims.get("get_hit", []))
	cfg.anims_death  = _to_str_array(anims.get("death",   []))
	return cfg

func _to_str_array(raw: Array) -> Array[String]:
	var out: Array[String] = []
	for v in raw:
		out.append(str(v))
	return out
