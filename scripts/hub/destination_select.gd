# destination_select.gd
# res://scripts/hub/destination_select.gd
# Choose an invasion destination or free exploration, generate the run map,
# and call RunState.start_run() to begin.

extends Control

# ── Scene refs ─────────────────────────────────────────────────────────────────
@onready var _aurens_btn:   Button         = $AurensLightMarker
@onready var _dusk_btn:     Button         = $DuskveilMarker
@onready var _mirewood_btn: Button         = $MirewoodMarker
@onready var _ashlands_btn: Button         = $AshlandsMarker
@onready var _info_panel:   PanelContainer = $InfoPanel
@onready var _info_label:   Label          = $InfoPanel/InfoLabel
@onready var _confirm_btn:  Button         = $ConfirmButton
@onready var _back_btn:     Button         = $BackButton
@onready var _explore_btn:  Button         = $ExploreButton

# ── Map generation constants ──────────────────────────────────────────────────

const NON_FACTION_POOL := [
	Enums.NodeType.BATTLE,
	Enums.NodeType.BATTLE,
	Enums.NodeType.BATTLE,
	Enums.NodeType.REST,
	Enums.NodeType.CHEST,
	Enums.NodeType.EVENT,
	Enums.NodeType.ELITE
]

const FACTION_NORMALS := {
	"kingdom_aurens_light": ["skeleton_grunt", "brigand"],
	"veilborne_duskveil":   ["ash_cultist", "forest_sprite"],
	"forest_mirewood":      ["forest_sprite", "stone_golem"],
	"obsidian_ashlands":    ["ash_cultist", "stone_golem"]
}
const FACTION_ELITES := {
	"kingdom_aurens_light": "cursed_knight",
	"veilborne_duskveil":   "veil_stalker",
	"forest_mirewood":      "stone_colossus",
	"obsidian_ashlands":    "ash_brute"
}
const FACTION_BOSSES := {
	"kingdom_aurens_light": "aurens_light_commander",
	"veilborne_duskveil":   "duskveil_shade",
	"forest_mirewood":      "mirewood_elder",
	"obsidian_ashlands":    "ashlands_herald"
}

const EXPLORE_POOL := [
	Enums.NodeType.BATTLE,
	Enums.NodeType.REST,
	Enums.NodeType.ELITE,
	Enums.NodeType.CHEST,
	Enums.NodeType.EVENT
]

const DEST_NAMES := {
	"kingdom_aurens_light": "Kingdom of Auren's Light",
	"veilborne_duskveil":   "Veilborne Duskveil",
	"forest_mirewood":      "Mirewood",
	"obsidian_ashlands":    "Obsidian Ashlands"
}
const DEST_DESC := {
	"kingdom_aurens_light": "Travel through unknown terrain to reach the Kingdom's borders.\nThen push through Farmlands, into the City, and on to the Inner Sanctum.",
	"veilborne_duskveil":   "Travel through unknown terrain to reach the edge of the cursed fog.\nThen push through the Marshlands, into the Deadlands, and on to the Cursed Estate.",
	"forest_mirewood":      "Travel through unknown terrain to reach the forest outskirts.\nThen push through the Forest Outskirts, into the Deep Woods, and on to the Elder Grove.",
	"obsidian_ashlands":    "Travel through unknown terrain to reach the Ashlands border.\nThen push through the Scarred Approach, into the Ashlands, and on to the Herald's Shrine."
}
const EXPLORE_DESC := "Free Exploration — 5 stages, mixed node types, no final boss."

# ── State ─────────────────────────────────────────────────────────────────────
var _selected_destination: String = ""
var _is_explore:           bool   = false
var _hovered_dest:         String = ""

# Runtime UI nodes
var _hover_label:         Label
var _info_style_normal:   StyleBoxFlat
var _info_style_selected: StyleBoxFlat
var _dest_buttons:        Dictionary = {}   # dest_id -> Button
var _sword_icon:          Sprite2D           # animated crossed swords at selected destination
var _sword_timer:         Timer
var _sword_frame:         int = 0
var _sword_playing:       bool = false
var _sword_on_march:      bool = false

# ── Ready ─────────────────────────────────────────────────────────────────────
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = false
	# ExploreButton — positioned here since it wasn't set in the tscn
	_explore_btn.position = Vector2(300.0, 555.0)
	_explore_btn.size     = Vector2(400.0, 50.0)
	_explore_btn.text     = "⚔  Free Exploration"
	_explore_btn.add_theme_font_size_override("font_size", 15)
	_explore_btn.flat     = true
	_explore_btn.add_theme_color_override("font_color", Color(0.85, 0.82, 0.65))

	# Build dest button lookup (used by hover and sword placement)
	_dest_buttons = {
		"kingdom_aurens_light": _aurens_btn,
		"veilborne_duskveil":   _dusk_btn,
		"forest_mirewood":      _mirewood_btn,
		"obsidian_ashlands":    _ashlands_btn,
	}

	# Wire faction destination buttons — press + hover
	for dest_id: String in _dest_buttons:
		var btn: Button = _dest_buttons[dest_id]
		var id := dest_id   # capture by value
		btn.pressed.connect(func(): _select_dest(id))
		btn.mouse_entered.connect(func(): _on_hover_enter(id))
		btn.mouse_exited.connect(_on_hover_exit)

	# Wire explore button
	_explore_btn.pressed.connect(func(): _select_dest("explore"))
	_explore_btn.mouse_entered.connect(func(): _on_hover_enter("explore"))
	_explore_btn.mouse_exited.connect(_on_hover_exit)

	# Util buttons
	_confirm_btn.pressed.connect(_on_confirm)
	_confirm_btn.disabled = true
	_back_btn.pressed.connect(_on_back)

	# ── Info panel styles ──────────────────────────────────────────────────────
	_info_style_normal = StyleBoxFlat.new()
	_info_style_normal.bg_color = Color(0.05, 0.03, 0.01, 0.88)
	_info_style_normal.set_border_width_all(1)
	_info_style_normal.border_color = Color(0.45, 0.38, 0.22, 0.65)
	_info_style_normal.set_corner_radius_all(4)
	_info_style_normal.set_content_margin_all(10)

	_info_style_selected = StyleBoxFlat.new()
	_info_style_selected.bg_color = Color(0.07, 0.05, 0.01, 0.92)
	_info_style_selected.set_border_width_all(2)
	_info_style_selected.border_color = Color(0.92, 0.76, 0.18, 1.0)   # gold
	_info_style_selected.set_corner_radius_all(4)
	_info_style_selected.set_content_margin_all(10)

	_info_panel.add_theme_stylebox_override("panel", _info_style_normal)
	_info_panel.visible = false

	# ── Animated crossed swords icon ─────────────────────────────────────────
	_sword_icon = Sprite2D.new()
	var tex = load("res://assets/ui/cavern/crossed_swords_anim.png")
	if tex:
		_sword_icon.texture = tex
	_sword_icon.hframes = 4
	_sword_icon.vframes = 4
	_sword_icon.frame   = 0
	_sword_icon.scale   = Vector2(0.14, 0.14)   # ~70x52px display size
	_sword_icon.visible = false
	_sword_icon.z_index = 10
	add_child(_sword_icon)
	_sword_timer = Timer.new()
	_sword_timer.wait_time = 0.06   # ~16fps
	_sword_timer.one_shot  = false
	_sword_timer.timeout.connect(_on_sword_tick)
	add_child(_sword_timer)
	_hover_label = Label.new()
	_hover_label.add_theme_font_size_override("font_size", 14)
	_hover_label.add_theme_color_override("font_color", Color(0.95, 0.9, 0.7))
	var tip_sty := StyleBoxFlat.new()
	tip_sty.bg_color = Color(0.06, 0.04, 0.02, 0.90)
	tip_sty.set_border_width_all(1)
	tip_sty.border_color = Color(0.65, 0.52, 0.25, 0.85)
	tip_sty.set_corner_radius_all(3)
	tip_sty.set_content_margin_all(6)
	_hover_label.add_theme_stylebox_override("normal", tip_sty)
	_hover_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_label.z_index      = 20
	_hover_label.visible      = false
	add_child(_hover_label)

# ── Process: keep hover label on cursor ───────────────────────────────────────
func _process(_delta: float) -> void:
	if _hover_label and _hover_label.visible:
		_hover_label.position = get_local_mouse_position() + Vector2(14, -32)


# ── Hover enter / exit ────────────────────────────────────────────────────────
func _on_hover_enter(dest_id: String) -> void:
	_hovered_dest = dest_id
	var label_text: String = "Free Exploration" if dest_id == "explore" \
			else DEST_NAMES.get(dest_id, dest_id)
	_hover_label.text    = "  " + label_text + "  "
	_hover_label.visible = true
	# Description panel — gold border only if this dest is already selected
	_show_info(dest_id, dest_id == _selected_destination)

func _on_hover_exit() -> void:
	_hovered_dest        = ""
	_hover_label.visible = false
	# If something is selected keep its info showing; otherwise hide
	if _selected_destination != "":
		_show_info(_selected_destination, true)
	else:
		_info_panel.visible = false

# ── Info panel ────────────────────────────────────────────────────────────────
func _show_info(dest_id: String, is_selected: bool) -> void:
	_info_label.text    = EXPLORE_DESC if dest_id == "explore" else DEST_DESC.get(dest_id, "")
	_info_panel.visible = true
	_info_panel.add_theme_stylebox_override("panel",
			_info_style_selected if is_selected else _info_style_normal)

# ── Selection ─────────────────────────────────────────────────────────────────
func _select_dest(dest_id: String) -> void:
	_selected_destination = dest_id
	_is_explore           = (dest_id == "explore")
	_confirm_btn.disabled = false
	_confirm_btn.text     = "Set Out" if _is_explore else "March"
	_show_info(dest_id, true)
	_place_sword_at(_selected_destination)
	_play_sword()

# ── Sword icon placement & animation ─────────────────────────────────────────

func _place_sword_at(dest_id: String) -> void:
	if _sword_icon == null:
		return
	var btn: Button = _dest_buttons.get(dest_id)
	if btn == null:
		_sword_icon.visible = false
		return
	# Centre icon on the button, offset slightly above centre for visual balance
	_sword_icon.position = btn.get_rect().get_center() + Vector2(0, -20)
	_sword_icon.visible  = true

func _play_sword(on_complete: Callable = Callable()) -> void:
	if _sword_icon == null or not _sword_icon.visible:
		return
	_sword_frame   = 0
	_sword_playing = true
	_sword_icon.frame = 0
	# Store callback to fire when anim finishes
	_sword_timer.set_meta("on_complete", on_complete)
	_sword_timer.start()

func _on_sword_tick() -> void:
	_sword_frame += 1
	if _sword_frame >= 16:
		# Animation done — hold on frame 0 (idle crossed swords, no sparks)
		_sword_icon.frame = 0
		_sword_playing    = false
		_sword_timer.stop()
		var cb: Callable = _sword_timer.get_meta("on_complete", Callable())
		if cb.is_valid():
			cb.call()
		return
	_sword_icon.frame = _sword_frame

# ── Confirm: generate map stages and start run ────────────────────────────────
func _on_confirm() -> void:
	if not RunState.has_active_unit():
		_info_label.text = "No active unit! Visit the Barracks first."
		return

	# Play sword anim one more time, then start the run when it finishes
	_play_sword(func():
		var stages: Array = _build_explore_stages() if _is_explore \
				else _build_invasion_stages(_selected_destination)
		var dest_name: String = "Free Exploration" if _is_explore \
				else DEST_NAMES.get(_selected_destination, _selected_destination)
		RunState.start_run(RunState.active_unit, RunState.deck.duplicate(),
				_selected_destination, dest_name, stages)
		RunManager.go_to_node_map()
	)

# ── Invasion map: 3 non-faction branching + 3 faction linear + 1 boss ─────────
func _build_invasion_stages(dest_id: String) -> Array:
	var stages := []
	var rng    := RandomNumberGenerator.new()
	rng.randomize()

	# Stages 0–2: 1–3 non-faction nodes spread along the path
	# Beat any one to unlock the next stage — others become inaccessible
	for s in 3:
		var options := []
		var count   := rng.randi_range(1, 3)
		var pool    := NON_FACTION_POOL.duplicate()
		pool.shuffle()
		for _i in count:
			var ntype: int = pool[_i % pool.size()]
			var enemy_id   := _pick_normal_enemy(dest_id, rng)
			options.append({
				"type":         ntype,
				"id":           enemy_id,
				"completed":    false,
				"is_faction":   false,
				"faction_tier": 0
			})
		stages.append({ "options": options, "chosen_index": -1 })

	# Stages 3–4: linear faction battles
	var faction_normals: Array = FACTION_NORMALS.get(dest_id, ["skeleton_grunt"])
	for s in 2:
		var enemy_id: String = faction_normals[rng.randi() % faction_normals.size()]
		var node_type: int   = Enums.NodeType.BATTLE if s == 0 else \
				([Enums.NodeType.BATTLE, Enums.NodeType.ELITE, Enums.NodeType.REST][rng.randi() % 3])
		stages.append({
			"options": [{
				"type":         node_type,
				"id":           enemy_id,
				"completed":    false,
				"is_faction":   true,
				"faction_tier": 1
			}],
			"chosen_index": -1
		})

	# Stage 5: faction elite
	var elite_id: String = FACTION_ELITES.get(dest_id, "cursed_knight")
	stages.append({
		"options": [{
			"type":         Enums.NodeType.ELITE,
			"id":           elite_id,
			"completed":    false,
			"is_faction":   true,
			"faction_tier": 2
		}],
		"chosen_index": -1
	})

	# Stage 6: boss
	var boss_id: String = FACTION_BOSSES.get(dest_id, "aurens_light_commander")
	stages.append({
		"options": [{
			"type":         Enums.NodeType.BOSS,
			"id":           boss_id,
			"completed":    false,
			"is_faction":   true,
			"faction_tier": 3
		}],
		"chosen_index": -1
	})

	return stages

func _pick_normal_enemy(_dest_id: String, rng: RandomNumberGenerator) -> String:
	var pool := ["skeleton_grunt", "wolf", "brigand", "stone_golem", "forest_sprite", "ash_cultist"]
	return pool[rng.randi() % pool.size()]

# ── Exploration map: 5 stages, mixed nodes, light faction sprinkle ─────────────
func _build_explore_stages() -> Array:
	var stages       := []
	var rng          := RandomNumberGenerator.new()
	rng.randomize()
	var pool         := EXPLORE_POOL.duplicate()
	pool.shuffle()
	var normals      := ["skeleton_grunt", "wolf", "brigand", "stone_golem", "forest_sprite", "ash_cultist"]
	var elites       := ["cursed_knight", "stone_colossus", "veil_stalker", "ash_brute"]
	var faction_dests := ["kingdom_aurens_light", "veilborne_duskveil", "forest_mirewood", "obsidian_ashlands"]

	for s in 5:
		var ntype: int   = pool[s % pool.size()]
		var is_faction   := (s in [1, 3]) and (rng.randf() < 0.4)
		var enemy_id     := ""
		var faction_tier := 0

		match ntype:
			Enums.NodeType.BATTLE:
				if is_faction:
					var dest: String = faction_dests[rng.randi() % faction_dests.size()]
					var fn: Array    = FACTION_NORMALS.get(dest, normals)
					enemy_id         = fn[rng.randi() % fn.size()]
					faction_tier     = 1
				else:
					enemy_id = normals[rng.randi() % normals.size()]
			Enums.NodeType.ELITE:
				enemy_id = elites[rng.randi() % elites.size()]
			_:
				enemy_id = ""

		stages.append({
			"options": [{
				"type":         ntype,
				"id":           enemy_id,
				"completed":    false,
				"is_faction":   is_faction,
				"faction_tier": faction_tier
			}],
			"chosen_index": -1
		})

	return stages

# ── Back ──────────────────────────────────────────────────────────────────────
func _on_back() -> void:
	RunManager.go_to_hub()
