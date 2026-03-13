# deck_builder.gd
# Attach to DeckBuilder (Control, anchors = full rect) in res://scenes/hub/deck_builder.tscn
# Scene only needs the root Control node — all UI is built procedurally.
# Lives in: res://scripts/hub/deck_builder.gd

extends Control

# ── Constants ─────────────────────────────────────────────────────────────────
const DECK_MIN        := 10     # minimum cards to equip
const DECK_MAX        := 15     # maximum cards in a deck
const PANEL_W         := 260.0
const MAX_COPIES      := 2
const MAX_LEGENDARY   := 1

const RARITY_COLOR := {
	"starter":   Color(0.58, 0.58, 0.58),
	"common":    Color(0.88, 0.88, 0.88),
	"uncommon":  Color(0.30, 0.85, 0.45),
	"rare":      Color(1.00, 0.78, 0.20),
	"legendary": Color(0.90, 0.45, 1.00),
}

const POOL_LABEL := {
	"global":  "Global",
	"feral":   "Feral",
	"claws":   "Claws",
	"dagger":  "Dagger",
	"brute":   "Brute",
	"shield":  "Shield",
	"magic":   "Magic",
	"orb":     "Orb",
}

const COMBO_POOLS := {
	"feral|claws":  ["global", "feral", "claws"],
	"feral|dagger": ["global", "feral", "dagger"],
	"brute|shield": ["global", "brute", "shield"],
	"magic|orb":    ["global", "magic",  "orb"],
}

# ── State ─────────────────────────────────────────────────────────────────────
var _class_tag:       String = ""
var _weapon_tag:      String = ""
var _available_ids:   Dictionary = {}   # id → true

var _deck:    Array = []   # Array[CardData] — cards equipped to unit
var _staged:  Array = []   # Array[CardData] — picked from grid, pending add to deck

var _show_unavailable: bool   = false
var _filter_cost:      int    = -1
var _filter_rarity:    String = ""
var _filter_type:      String = ""   # "" | "attack" | "defense" | "utility"

# ── UI refs ───────────────────────────────────────────────────────────────────
var _staged_panel:   Control       = null
var _staged_list:    VBoxContainer = null
var _staged_hdr:     Label         = null
var _staged_add_btn: Button        = null

var _deck_panel:     Control       = null
var _deck_list:      VBoxContainer = null
var _deck_hdr:       Label         = null

var _card_grid:   GridContainer = null
var _status_lbl:  Label         = null
var _equip_btn:   Button        = null

# ─────────────────────────────────────────────────────────────────────────────
func _ready() -> void:
	_class_tag  = Engine.get_meta("pending_class", "feral")
	var unit    = Engine.get_meta("pending_unit", null)
	_weapon_tag = unit.equipped_weapon_tag if unit else "claws"

	# Carry over deck already set on RunState
	if RunState.deck.size() > 0:
		_deck = RunState.deck.duplicate()

	var combo := "%s|%s" % [_class_tag, _weapon_tag]
	# Build the set of permanently unlocked card IDs for this unit
	var unit_ref = Engine.get_meta("pending_unit", null)
	var unlocked_set: Dictionary = {}
	if unit_ref != null:
		for cid in RunState.get_unlocked_card_ids(unit_ref):
			unlocked_set[cid] = true
	# Mark available: starters always, non-starters only if permanently unlocked
	for pool_id in COMBO_POOLS.get(combo, ["global"]):
		for card in CardLibrary.get_pool(pool_id):
			if card.is_starter or unlocked_set.has(card.id):
				_available_ids[card.id] = true

	_build_ui()
	_refresh_card_grid()
	_refresh_staged_panel()
	_refresh_deck_panel()
	_refresh_status()

# ─────────────────────────────────────────────────────────────────────────────
# UI Build
# ─────────────────────────────────────────────────────────────────────────────
func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	# Hub background visible through overlay
	var hub_bg := TextureRect.new()
	hub_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hub_bg.stretch_mode = TextureRect.STRETCH_SCALE
	hub_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_tex = load("res://assets/ui/cavern/library.png")
	if bg_tex:
		hub_bg.texture = bg_tex
	add_child(hub_bg)

	# Semi-transparent overlay — hub scene is visible behind
	var overlay := ColorRect.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0.04, 0.04, 0.09, 0.45)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	# Top bar
	var top := _build_top_bar()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.custom_minimum_size.y = 54
	add_child(top)

	# Main row: panels + grid
	var row := HBoxContainer.new()
	row.set_anchor(SIDE_LEFT, 0.0); row.set_anchor(SIDE_RIGHT,  1.0)
	row.set_anchor(SIDE_TOP,  0.0); row.set_anchor(SIDE_BOTTOM, 1.0)
	row.set_offset(SIDE_TOP, 54); row.set_offset(SIDE_BOTTOM, -54)
	row.add_theme_constant_override("separation", 0)
	add_child(row)

	# Left col — two always-open panels stacked vertically
	var left_col := VBoxContainer.new()
	left_col.custom_minimum_size = Vector2(PANEL_W, 0)
	left_col.add_theme_constant_override("separation", 2)
	row.add_child(left_col)

	_staged_panel = _build_panel("Staged", true)
	_staged_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.add_child(_staged_panel)

	_deck_panel = _build_panel("My Deck", false)
	_deck_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.add_child(_deck_panel)

	# Card grid area
	var grid_area := _build_grid_area()
	grid_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(grid_area)

	# Bottom bar
	var bot := _build_bottom_bar()
	bot.set_anchor(SIDE_LEFT, 0.0); bot.set_anchor(SIDE_RIGHT,  1.0)
	bot.set_anchor(SIDE_TOP,  1.0); bot.set_anchor(SIDE_BOTTOM, 1.0)
	bot.set_offset(SIDE_TOP, -54); bot.set_offset(SIDE_BOTTOM, 0)
	add_child(bot)

func _build_top_bar() -> Control:
	var bar := PanelContainer.new()
	var sty := StyleBoxFlat.new()
	sty.bg_color = Color(0.06, 0.06, 0.11, 0.45)
	bar.add_theme_stylebox_override("panel", sty)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",   16)
	margin.add_theme_constant_override("margin_right",  16)
	margin.add_theme_constant_override("margin_top",    8)
	margin.add_theme_constant_override("margin_bottom", 8)
	bar.add_child(margin)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	margin.add_child(hbox)

	var title := Label.new()
	title.text = "Deck Builder  —  %s  /  %s" % [
		_class_tag.capitalize(),
		_weapon_tag.replace("_", " ").capitalize()
	]
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.60))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(title)

	# Filter: Type
	var type_opt := OptionButton.new()
	type_opt.add_item("All Types",    0)
	type_opt.add_item("Attack",       1)
	type_opt.add_item("Defense",      2)
	type_opt.add_item("Utility",      3)
	type_opt.custom_minimum_size = Vector2(124, 0)
	type_opt.item_selected.connect(func(i: int):
		var types := ["", "attack", "defense", "utility"]
		_filter_type = types[i]
		_refresh_card_grid()
	)
	hbox.add_child(type_opt)

	# Filter: Rarity
	var rar_opt := OptionButton.new()
	rar_opt.add_item("All Rarities", 0)
	rar_opt.add_item("Common",       1)
	rar_opt.add_item("Uncommon",     2)
	rar_opt.add_item("Rare",         3)
	rar_opt.custom_minimum_size = Vector2(136, 0)
	rar_opt.item_selected.connect(func(i: int):
		var rarities := ["", "common", "uncommon", "rare"]
		_filter_rarity = rarities[i]
		_refresh_card_grid()
	)
	hbox.add_child(rar_opt)

	# Filter: Cost
	var cost_opt := OptionButton.new()
	cost_opt.add_item("Any Cost", 0)
	for c in range(1, 6):
		cost_opt.add_item("Cost  %d" % c, c)
	cost_opt.custom_minimum_size = Vector2(112, 0)
	cost_opt.item_selected.connect(func(i: int):
		_filter_cost = -1 if i == 0 else i
		_refresh_card_grid()
	)
	hbox.add_child(cost_opt)

	# Show unavailable toggle
	var toggle := CheckButton.new()
	toggle.text = "Show Unavailable"
	toggle.toggled.connect(func(on: bool):
		_show_unavailable = on
		_refresh_card_grid()
	)
	hbox.add_child(toggle)

	return bar

func _build_panel(title: String, is_staged: bool) -> Control:
	var root := PanelContainer.new()
	root.custom_minimum_size = Vector2(PANEL_W, 0)

	var sty := StyleBoxFlat.new()
	sty.bg_color = Color(0.07, 0.07, 0.13, 0.45)
	root.add_theme_stylebox_override("panel", sty)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",   10)
	margin.add_theme_constant_override("margin_right",  10)
	margin.add_theme_constant_override("margin_top",    10)
	margin.add_theme_constant_override("margin_bottom", 10)
	root.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	var hdr := Label.new()
	hdr.add_theme_font_size_override("font_size", 15)
	hdr.add_theme_color_override("font_color", Color(1.0, 0.90, 0.60))
	vbox.add_child(hdr)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)

	if is_staged:
		_staged_list = list
		_staged_hdr  = hdr
		_staged_add_btn = Button.new()
		_staged_add_btn.text = "Add All to Deck  (0)"
		_staged_add_btn.pressed.connect(_on_commit_staged)
		vbox.add_child(_staged_add_btn)
	else:
		_deck_list = list
		_deck_hdr  = hdr

	return root

func _build_grid_area() -> Control:
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 0)

	var sub_lbl := Label.new()
	sub_lbl.text = "   Available for %s — %s   (click a card to stage it)" % [
		_class_tag.capitalize(),
		_weapon_tag.replace("_", " ").capitalize()
	]
	sub_lbl.add_theme_font_size_override("font_size", 12)
	sub_lbl.add_theme_color_override("font_color", Color(0.50, 0.50, 0.60))
	outer.add_child(sub_lbl)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)

	_card_grid = GridContainer.new()
	_card_grid.columns = 4
	_card_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_grid.add_theme_constant_override("h_separation", 10)
	_card_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_card_grid)

	return outer

func _build_bottom_bar() -> Control:
	var bar := PanelContainer.new()
	var sty := StyleBoxFlat.new()
	sty.bg_color = Color(0.06, 0.06, 0.11, 0.45)
	bar.add_theme_stylebox_override("panel", sty)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",   16)
	margin.add_theme_constant_override("margin_right",  16)
	margin.add_theme_constant_override("margin_top",    8)
	margin.add_theme_constant_override("margin_bottom", 8)
	bar.add_child(margin)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 18)
	margin.add_child(hbox)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(spacer)

	_status_lbl = Label.new()
	_status_lbl.add_theme_font_size_override("font_size", 18)
	_status_lbl.add_theme_color_override("font_color", Color(0.80, 0.80, 0.80))
	hbox.add_child(_status_lbl)

	_equip_btn = Button.new()
	_equip_btn.text = "Equip Deck"
	_equip_btn.custom_minimum_size = Vector2(160, 38)
	_equip_btn.disabled = true
	_equip_btn.pressed.connect(_on_equip)
	hbox.add_child(_equip_btn)

	var back_btn := Button.new()
	back_btn.text = "Back"
	back_btn.custom_minimum_size = Vector2(100, 38)
	back_btn.pressed.connect(func(): RunManager.go_to_hub())
	hbox.add_child(back_btn)

	return bar

# ─────────────────────────────────────────────────────────────────────────────
# Card grid
# ─────────────────────────────────────────────────────────────────────────────
func _refresh_card_grid() -> void:
	for child in _card_grid.get_children():
		child.queue_free()

	var cards: Array = []
	if _show_unavailable:
		for pool_id in POOL_LABEL.keys():
			cards.append_array(CardLibrary.get_pool(pool_id))
	else:
		var combo := "%s|%s" % [_class_tag, _weapon_tag]
		for pool_id in COMBO_POOLS.get(combo, ["global"]):
			cards.append_array(CardLibrary.get_pool(pool_id))

	var filtered: Array = cards.filter(func(c: CardData) -> bool:
		if _filter_rarity != "" and c.rarity != _filter_rarity:
			return false
		if _filter_cost != -1 and c.cost != _filter_cost:
			return false
		if _filter_type != "" and _infer_type(c) != _filter_type:
			return false
		return true
	)

	filtered.sort_custom(func(a: CardData, b: CardData) -> bool:
		var av_a := _available_ids.has(a.id)
		var av_b := _available_ids.has(b.id)
		if av_a != av_b:
			return av_a
		if a.cost != b.cost:
			return a.cost < b.cost
		return a.dname < b.dname
	)

	for card: CardData in filtered:
		_card_grid.add_child(_make_card_widget(card))

func _make_card_widget(card: CardData) -> Control:
	var available: bool  = _available_ids.has(card.id)
	var rar_col:   Color = RARITY_COLOR.get(card.rarity, Color.WHITE)
	var in_staged: int   = _staged.filter(
		func(c: CardData) -> bool: return c.id == card.id).size()
	var in_deck:   int   = _deck.filter(
		func(c: CardData) -> bool: return c.id == card.id).size()

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(170, 138)

	var sty := StyleBoxFlat.new()
	sty.bg_color = Color(0.10, 0.10, 0.17, 0.55) if available else Color(0.07, 0.07, 0.10, 0.45)
	sty.set_border_width_all(2)
	sty.border_color = rar_col if available else Color(0.26, 0.26, 0.26)
	sty.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", sty)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	panel.add_child(vbox)

	# Cost + Name
	var top_row := HBoxContainer.new()
	vbox.add_child(top_row)

	var cost_lbl := Label.new()
	cost_lbl.text = " %d " % card.cost
	cost_lbl.add_theme_font_size_override("font_size", 15)
	cost_lbl.add_theme_color_override("font_color",
		Color(1.0, 0.85, 0.30) if available else Color(0.40, 0.40, 0.40))
	top_row.add_child(cost_lbl)

	var name_lbl := Label.new()
	name_lbl.text = card.dname
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color",
		rar_col if available else Color(0.36, 0.36, 0.36))
	name_lbl.clip_text = true
	top_row.add_child(name_lbl)

	# Pool · Type tag
	var tag_lbl := Label.new()
	tag_lbl.text = "%s  ·  %s" % [POOL_LABEL.get(card.pool, card.pool), _infer_type(card).capitalize()]
	tag_lbl.add_theme_font_size_override("font_size", 11)
	tag_lbl.add_theme_color_override("font_color",
		Color(0.48, 0.60, 0.74) if available else Color(0.28, 0.28, 0.28))
	vbox.add_child(tag_lbl)

	# Description
	var desc_lbl := Label.new()
	desc_lbl.text = card.description
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_font_size_override("font_size", 12)
	desc_lbl.add_theme_color_override("font_color",
		Color(0.78, 0.78, 0.78) if available else Color(0.30, 0.30, 0.30))
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(desc_lbl)

	if not available:
		var lock_lbl := Label.new()
		lock_lbl.text = "— Not available —"
		lock_lbl.add_theme_font_size_override("font_size", 11)
		lock_lbl.add_theme_color_override("font_color", Color(0.78, 0.28, 0.28, 0.85))
		vbox.add_child(lock_lbl)
	else:
		var limit   := MAX_LEGENDARY if card.rarity == "legendary" else MAX_COPIES
		var total   := in_staged + in_deck
		var at_cap  := total >= limit

		if total > 0 or at_cap:
			var badge := Label.new()
			var parts: Array = []
			if in_deck   > 0: parts.append("In deck: %d" % in_deck)
			if in_staged > 0: parts.append("Staged: %d"  % in_staged)
			if at_cap:        parts.append("(max %d)"     % limit)
			badge.text = "  ".join(parts)
			badge.add_theme_font_size_override("font_size", 11)
			badge.add_theme_color_override("font_color",
				Color(0.80, 0.35, 0.35) if at_cap else Color(0.38, 0.82, 0.52))
			vbox.add_child(badge)

		if not at_cap:
			var btn := Button.new()
			btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			btn.flat = true
			btn.mouse_default_cursor_shape = Control.CURSOR_ARROW
			btn.pressed.connect(_on_stage_card.bind(card))
			panel.add_child(btn)

	return panel

# ─────────────────────────────────────────────────────────────────────────────
# Staged panel logic
# ─────────────────────────────────────────────────────────────────────────────
func _on_stage_card(card: CardData) -> void:
	if _deck.size() + _staged.size() >= DECK_MAX:
		return
	var limit   := MAX_LEGENDARY if card.rarity == "legendary" else MAX_COPIES
	var in_deck := _deck.filter(func(c: CardData) -> bool: return c.id == card.id).size()
	var staged  := _staged.filter(func(c: CardData) -> bool: return c.id == card.id).size()
	if in_deck + staged >= limit:
		return
	_staged.append(card)
	_refresh_staged_panel()
	_refresh_card_grid()

func _refresh_staged_panel() -> void:
	for child in _staged_list.get_children():
		child.queue_free()

	_staged_hdr.text = "Staged  (%d)" % _staged.size()
	_staged_add_btn.text = "Add All to Deck  (%d)" % _staged.size()

	for i in _staged.size():
		var card: CardData = _staged[i]
		var row := HBoxContainer.new()

		var lbl := Label.new()
		lbl.text = "[%d]  %s" % [card.cost, card.dname]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", RARITY_COLOR.get(card.rarity, Color.WHITE))
		row.add_child(lbl)

		var rem := Button.new()
		rem.text = "✕"
		rem.flat = true
		rem.custom_minimum_size = Vector2(26, 0)
		var idx := i
		rem.pressed.connect(func():
			_staged.remove_at(idx)
			_refresh_staged_panel()
			_refresh_card_grid()
		)
		row.add_child(rem)
		_staged_list.add_child(row)

func _on_commit_staged() -> void:
	var space := DECK_MAX - _deck.size()
	var to_add := mini(_staged.size(), space)
	for i in to_add:
		_deck.append(_staged[i])
	_staged = _staged.slice(to_add)
	_refresh_staged_panel()
	_refresh_deck_panel()
	_refresh_status()
	_refresh_card_grid()

# ─────────────────────────────────────────────────────────────────────────────
# Deck panel logic
# ─────────────────────────────────────────────────────────────────────────────
func _refresh_deck_panel() -> void:
	for child in _deck_list.get_children():
		child.queue_free()

	_deck_hdr.text = "My Deck  (%d / %d)" % [_deck.size(), DECK_MAX]

	for i in _deck.size():
		var card: CardData = _deck[i]
		var row := HBoxContainer.new()

		var lbl := Label.new()
		lbl.text = "[%d]  %s" % [card.cost, card.dname]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", RARITY_COLOR.get(card.rarity, Color.WHITE))
		row.add_child(lbl)

		var rem := Button.new()
		rem.text = "✕"
		rem.flat = true
		rem.custom_minimum_size = Vector2(26, 0)
		var idx := i
		rem.pressed.connect(func():
			_deck.remove_at(idx)
			_refresh_deck_panel()
			_refresh_status()
		)
		row.add_child(rem)
		_deck_list.add_child(row)

# ─────────────────────────────────────────────────────────────────────────────
# Status + Equip
# ─────────────────────────────────────────────────────────────────────────────
func _refresh_status() -> void:
	var n    := _deck.size()
	var ready := n >= DECK_MIN
	var full  := n >= DECK_MAX
	if full:
		_status_lbl.text = "Deck full!  %d / %d" % [n, DECK_MAX]
	else:
		_status_lbl.text = "Deck:  %d  (min %d, max %d)" % [n, DECK_MIN, DECK_MAX]
	_status_lbl.add_theme_color_override("font_color",
		Color(0.35, 0.85, 0.45) if ready else Color(0.80, 0.80, 0.80))
	_equip_btn.disabled = not ready

func _on_equip() -> void:
	RunState.deck = _deck.duplicate()
	RunManager.go_to_hub()

# ─────────────────────────────────────────────────────────────────────────────
# Helpers
# ─────────────────────────────────────────────────────────────────────────────
func _infer_type(card: CardData) -> String:
	var fx: Dictionary = card.effects
	if fx.has("damage") or fx.has("bleed") or fx.has("poison") \
	or fx.has("damage_per_bleed") or fx.has("damage_per_poison") \
	or fx.has("double_enemy_stacks") or fx.has("double_enemy_poison") \
	or fx.has("self_damage"):
		return "attack"
	if fx.has("guard_percent") or fx.has("shield") or fx.has("dodge_next") \
	or fx.has("block") or fx.has("prevent_poison_decay"):
		return "defense"
	return "utility"
